/// The macOS Style layout must never delete, move, rename or fill anything the
/// user did not see and choose: keys faster than the screen, a folder that
/// changes under the pointer, two tabs with files of the same name.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/mac/mac_content.dart';
import 'package:airclone/src/ui/mac/mac_path_bar.dart';
import 'package:airclone/src/ui/mac/mac_tabs.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_columns_rig.dart';
import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _delete = LogicalKeyboardKey.delete;
const _enter = LogicalKeyboardKey.enter;
const _down = LogicalKeyboardKey.arrowDown;

const _views = [
  ViewMode.tree,
  ViewMode.grid,
  ViewMode.gallery,
  ViewMode.columns,
];

/// What [shell] was asked to take away, with its remote.
List<Object?> _gone(Shell shell) => [
  for (final (m, p) in shell.client.calls)
    if (m == 'operations/deletefile' || m == 'operations/purge')
      '${p['fs']}${p['remote']}',
];

/// What was renamed, from and to.
List<Object?> _renamed(Shell shell) => [
  for (final p in shell.client.sent('operations/movefile'))
    '${p['srcFs']}${p['srcRemote']} > ${p['dstFs']}${p['dstRemote']}',
];

/// What the screen says would be deleted.
Finder get _question => find.widgetWithText(FilledButton, 'Delete');

Future<void> _agree(WidgetTester t) async {
  await t.tap(_question);
  await t.pumpAndSettle();
}

Set<String> _picked(Shell shell, [int pane = 0]) {
  final s = shell.state(pane);
  return s.viewMode.byPath ? s.tree.selected : s.selected;
}

/// The same tree on both remotes: [kDrive] in the first tab, [kBox] in the
/// second, and the first in front.
Future<Shell> _twoTabs(WidgetTester t, ViewMode view) async {
  final shell = await pumpMac(t, client: FilesClient());
  shell.pane(0).setViewMode(view);
  final tabs = shell.container.read(windowTabsProvider.notifier)
    ..openNew(remote: kBox);
  await t.pumpAndSettle();
  shell.pane(0).setViewMode(view);
  await t.pumpAndSettle();
  tabs.select(shell.container.read(windowTabsProvider).tabs.first.id);
  await t.pumpAndSettle();
  expect(shell.state(0).remote, kDrive);
  return shell;
}

Finder _tab(String name) =>
    find.descendant(of: find.byType(MacTabs), matching: find.text(name));

void main() {
  void check(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, body, variant: shellPlatform);

  group('keys before the name box is there', () {
    for (final view in _views) {
      check('${view.name}: Enter, then Delete at once, is about the name', (
        t,
      ) async {
        final shell = await pumpMac(t, client: FilesClient());
        shell.pane(0)
          ..setViewMode(view)
          ..selectOnly('beta.txt');
        await t.pumpAndSettle();
        await t.sendKeyEvent(_enter);
        await t.sendKeyEvent(_delete);
        await t.pumpAndSettle();
        expect(_question, findsNothing);
        expect(find.byType(KitRenameField), findsOneWidget);
        expect(_picked(shell), {'beta.txt'});
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(find.byType(KitRenameField), findsNothing);
        // The keys are back with the files.
        await shell.press(_delete);
        expect(_question, findsOneWidget);
        expect(_gone(shell), isEmpty);
      });

      check('${view.name}: letters at once do not jump to another file', (
        t,
      ) async {
        final shell = await pumpMac(t, client: FilesClient());
        shell.pane(0)
          ..setViewMode(view)
          ..selectOnly('beta.txt');
        await t.pumpAndSettle();
        await t.sendKeyEvent(_enter);
        await t.sendKeyEvent(LogicalKeyboardKey.keyU, character: 'u');
        await t.pumpAndSettle();
        expect(_picked(shell), {'beta.txt'});
        expect(find.byType(KitRenameField), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
      });
    }
  });

  group('a name nobody changed stays', () {
    for (final view in _views) {
      check('${view.name}: also with a space at its end', (t) async {
        final client = FilesClient();
        client.folders![''] = [file('Report .bin'), file(' note.bin')];
        final shell = await pumpMac(t, client: client);
        shell.pane(0).setViewMode(view);
        await t.pumpAndSettle();
        for (final endings in [true, false]) {
          shell.container
              .read(layoutOptionsProvider.notifier)
              .change((o) => o.copyWith(extensions: endings));
          for (final name in ['Report .bin', ' note.bin']) {
            shell.pane(0).selectOnly(name);
            await t.pumpAndSettle();
            await shell.press(_enter);
            expect(find.byType(KitRenameField), findsOneWidget);
            await shell.press(_enter);
            expect(find.byType(KitRenameField), findsNothing);
          }
        }
        expect(shell.client.writes, isEmpty);
      });
    }
  });

  group('a name typed in one tab', () {
    for (final view in _views) {
      check('${view.name}: a finger on another tab does not take it along', (
        t,
      ) async {
        final shell = await _twoTabs(t, view);
        shell.pane(0).selectOnly('beta.txt');
        await t.pumpAndSettle();
        await shell.press(_enter);
        await t.enterText(find.byType(EditableText).last, 'mine.txt');
        await t.tap(_tab('box'), kind: PointerDeviceKind.touch);
        await t.pumpAndSettle();
        expect(shell.state(0).remote, kBox);
        expect(find.byType(KitRenameField), findsNothing);
        for (final r in _renamed(shell)) {
          expect(r, 'work:beta.txt > work:mine.txt');
        }
      });

      check('${view.name}: with the same file selected over there', (t) async {
        final shell = await _twoTabs(t, view);
        final tabs = shell.container.read(windowTabsProvider.notifier);
        final ids = [
          for (final tab in shell.container.read(windowTabsProvider).tabs)
            tab.id,
        ];
        shell.pane(0).selectOnly('beta.txt');
        tabs.select(ids[1]);
        await t.pumpAndSettle();
        shell.pane(0).selectOnly('beta.txt');
        tabs.select(ids[0]);
        await t.pumpAndSettle();
        await shell.press(_enter);
        await t.enterText(find.byType(EditableText).last, 'mine.txt');
        tabs.select(ids[1]);
        await t.pumpAndSettle();
        expect(find.byType(KitRenameField), findsNothing);
        for (final r in _renamed(shell)) {
          expect(r, 'work:beta.txt > work:mine.txt');
        }
      });
    }
  });

  check('Delete right after a second click is about the file, not its name', (
    t,
  ) async {
    for (final view in [ViewMode.tree, ViewMode.columns]) {
      final shell = await pumpMac(t, client: FilesClient());
      shell.pane(0)
        ..setViewMode(view)
        ..selectOnly('beta.txt');
      await t.pumpAndSettle();
      final name = view == ViewMode.columns
          ? shell.nameOf('beta.txt')
          : t.getTopLeft(rowText('beta.txt')) + const Offset(4, 5);
      await t.tapAt(name, kind: PointerDeviceKind.mouse);
      await t.sendKeyEvent(_delete);
      await t.pump(const Duration(milliseconds: 900));
      await t.pumpAndSettle();
      expect(_question, findsOneWidget);
      expect(find.byType(KitRenameField), findsNothing);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
    }
  });

  check('Quick Look: Down, then Delete at once, is about the next one', (
    t,
  ) async {
    final shell = await pumpMac(t, client: FilesClient());
    shell.pane(0).selectOnly('alpha.pdf');
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump(const Duration(milliseconds: 300));
    await t.sendKeyEvent(_down);
    final now = _picked(shell).single;
    expect(now, isNot('alpha.pdf'));
    await t.sendKeyEvent(_delete);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(_question);
    await t.pump(const Duration(milliseconds: 300));
    expect(_gone(shell), ['work:$now']);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
  });

  for (final view in [ViewMode.tree, ViewMode.grid, ViewMode.columns]) {
    check(
      '${view.name}: what a screen reader selects on the other side is what '
      'Delete takes',
      (t) async {
        final handle = t.ensureSemantics();
        final shell = await pumpMac(t, client: FilesClient(), dual: true);
        shell.set(activePaneProvider, 0);
        await t.pumpAndSettle();
        shell.pane(0).setViewMode(view);
        shell.pane(1).setViewMode(view);
        shell.pane(0).selectOnly('alpha.pdf');
        await t.pumpAndSettle();
        expect(shell.container.read(activePaneProvider), 0);
        final rows = find.semantics.byLabel(RegExp('^beta.txt'));
        t.semantics.tap(rows.last);
        await t.pumpAndSettle();
        expect(_picked(shell, 1), {'beta.txt'});
        await shell.press(_delete);
        await _agree(t);
        expect(_gone(shell), ['box:beta.txt']);
        handle.dispose();
      },
    );
  }

  group('a folder that changes under the pointer', () {
    check('the menu is for the file that was pressed', (t) async {
      final shell = await pumpColumns(
        t,
        folders: {
          '': ['b.txt', 'c.txt'],
        },
      );
      final mouse = await t.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await mouse.down(shell.nameOf('b.txt'));
      shell.engine.folders[''] = ['a.txt', 'b.txt', 'c.txt'];
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      await mouse.up();
      await t.pumpAndSettle();
      expect(find.text('Copy "b.txt"'), findsOneWidget);
    });

    check('and there is none when that is gone', (t) async {
      final shell = await pumpColumns(
        t,
        folders: {
          '': ['b.txt', 'c.txt'],
        },
      );
      final mouse = await t.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await mouse.down(shell.nameOf('b.txt'));
      shell.engine.folders[''] = ['c.txt'];
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      await mouse.up();
      await t.pumpAndSettle();
      expect(find.textContaining('Copy "'), findsNothing);
      expect(find.text('New Folder'), findsNothing);
    });
  });

  group('a click before the change is drawn', () {
    for (final view in _views) {
      check('${view.name}: takes the file that was there', (t) async {
        final client = FilesClient();
        client.folders![''] = [
          for (final n in 'bcde'.split('')) file('$n.bin'),
        ];
        final shell = await pumpMac(t, client: client);
        shell.pane(0).setViewMode(view);
        await t.pumpAndSettle();
        final item = view == ViewMode.columns
            ? shell.row('c.bin')
            : rowOf('c.bin');
        final at = t.getRect(item);
        client.folders!['']!.add(file('a.bin'));
        await shell.pane(0).refresh();
        await t.tapAt(
          view == ViewMode.columns || view == ViewMode.tree
              ? Offset(at.left + 60, at.center.dy)
              : Offset(at.center.dx, at.top + 12),
          kind: PointerDeviceKind.mouse,
        );
        await t.pumpAndSettle();
        expect(_picked(shell), {'c.bin'});
      });

      check('${view.name}: selects nothing in a folder nobody saw yet', (
        t,
      ) async {
        final shell = await pumpMac(t, client: FilesClient());
        shell.pane(0).setViewMode(view);
        await t.pumpAndSettle();
        final item = view == ViewMode.columns
            ? shell.row('Photos')
            : rowOf('Photos');
        final at = t.getRect(item);
        await shell.pane(0).navigateTo('Photos');
        await t.tapAt(
          view == ViewMode.columns || view == ViewMode.tree
              ? Offset(at.left + 60, at.center.dy)
              : Offset(at.center.dx, at.top + 12),
          kind: PointerDeviceKind.mouse,
        );
        await t.pumpAndSettle();
        // In the columns that folder is still on screen.
        expect(_picked(shell), view == ViewMode.columns ? {'Photos'} : isEmpty);
      });
    }
  });

  check('an arrow right after another view was chosen leaves the keyboard in '
      'the files', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    shell.pane(0)
      ..setViewMode(ViewMode.columns)
      ..selectOnly('beta.txt');
    await t.pumpAndSettle();
    shell.pane(0).setViewMode(ViewMode.grid);
    await t.sendKeyEvent(_down);
    await t.sendKeyEvent(_delete);
    await t.pumpAndSettle();
    expect(_question, findsOneWidget);
    await _agree(t);
    expect(_gone(shell), ['work:beta.txt']);
  });

  group('a drag', () {
    check('what was picked after it stays picked', (t) async {
      final shell = await pumpColumns(t);
      await shell.click('a.txt');
      final files = shell.dragOfSelection;
      shell.dropArea.over(files, shell.inDropArea(shell.nameOf('Photos')));
      await t.pump(const Duration(milliseconds: 800));
      await t.pump();
      expect(shell.columns, ['', 'Photos']);
      shell.dropArea.widget.onOver(null, null);
      await t.pump(const Duration(milliseconds: 100));
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.down(shell.nameOf('2025', of: 'Photos'));
      await mouse.up();
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(shell.picked, {'Photos/2025'});
      expect(shell.columns.last, 'Photos/2025');
    });

    check('goes where the label said, also when the path bar changed', (
      t,
    ) async {
      final shell = await pumpMac(t, client: FilesClient());
      await shell.pane(0).navigateTo('Photos/2025');
      await t.pumpAndSettle();
      final data = PaneDragData(kBox, 'Inbox', [
        RcloneFile.fromJson(file('Inbox/new.txt')),
      ]);
      final bar = find.descendant(
        of: find.byType(MacPathBar),
        matching: find.byWidgetPredicate((w) => w is KitPlaceDropArea),
      );
      expect(bar, findsNWidgets(3));
      final area = t.state<KitPlaceDropAreaState>(bar.at(1))
        ..over(data, t.getCenter(bar.at(1)));
      await t.pump();
      expect(find.text('Copy to Photos'), findsOneWidget);
      await shell.pane(0).navigateTo('Archive');
      await t.pump();
      shell.client.calls.clear();
      t
          .widget<NativePaneDropRegion>(
            find.descendant(
              of: find.byElementPredicate((e) => e == area.context),
              matching: find.byType(NativePaneDropRegion),
            ),
          )
          .onDrop!(data);
      await t.pumpAndSettle();
      expect(
        shell.client.sent('operations/copyfile').single['dstRemote'],
        'Photos/new.txt',
      );
    });
  });

  // The letters of a test are twice as wide as real ones.
  for (final scale in [.5, 1.0]) {
    for (final view in _views) {
      check('${view.name}: a click takes the row it is on at '
          '${(scale * 200).round()}% text', (t) async {
        final names = [
          for (var i = 0; i < 12; i++) '$i ${'long ' * (i % 4)}name.bin',
        ];
        final client = FilesClient();
        client.folders![''] = [for (final n in names) file(n)];
        final shell = await pumpMac(t, client: client, textScale: scale);
        shell.pane(0).setViewMode(view);
        await t.pumpAndSettle();
        final files = t.getRect(find.byType(MacContent));
        var seen = 0;
        for (final name in names) {
          final item = view == ViewMode.columns ? shell.row(name) : rowOf(name);
          if (item.evaluate().isEmpty) continue;
          final at = t.getRect(item);
          if (at.bottom > files.bottom || at.right > files.right) continue;
          final to = view == ViewMode.columns || view == ViewMode.tree
              ? Offset(at.left + 60, at.center.dy)
              : Offset(at.center.dx, at.top + 12);
          await shell.clickAt(to);
          expect(_picked(shell), {name});
          seen++;
        }
        expect(seen, greaterThan(3));
      });
    }
  }
}

/// The Windows Style layout must never delete, move, rename or fill anything the
/// user did not see and choose: keys faster than the screen, a folder that
/// changes under the pointer, two tabs with files of the same name.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart' show ObjectUploader;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_files.dart';
import 'support/mac_files.dart' show FilesClient, file;
import 'support/shell_harness.dart';
import 'support/tv_remote.dart';

const _delete = LogicalKeyboardKey.delete;
const _f2 = LogicalKeyboardKey.f2;
const _escape = LogicalKeyboardKey.escape;

/// What the screen says would be deleted.
Finder get _question => find.widgetWithText(FilledButton, 'Delete');
final _box = find.byType(KitRenameField);

void main() {
  void check(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, body, variant: shellPlatform);

  group('a name typed in one tab', () {
    for (final view in kFlatViews) {
      check('${view.name}: a click on another tab does not take it along', (
        t,
      ) async {
        final shell = await pumpExplorerTabs(t, view);
        shell.pane(0).selectOnly('beta.txt');
        await t.pumpAndSettle();
        await shell.press(_f2);
        await t.enterText(
          find.descendant(of: _box, matching: find.byType(EditableText)),
          'mine.txt',
        );
        await t.tap(
          find.descendant(
            of: find.byType(ExplorerTabStrip),
            matching: find.text('box'),
          ),
          kind: PointerDeviceKind.mouse,
        );
        await t.pumpAndSettle();
        expect(shell.state(0).remote, kBox);
        expect(_box, findsNothing);
        expect(shell.renamed, ['work:beta.txt > work:mine.txt']);
      });
    }
  });

  group('keys before the name box is there', () {
    for (final view in kFlatViews) {
      check('${view.name}: F2, then Delete at once, is about the name', (
        t,
      ) async {
        final shell = await pumpExplorerFiles(t);
        await shell.show(view);
        await t.tapAt(shell.on('beta.txt'), kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        await t.sendKeyEvent(_f2);
        await t.sendKeyEvent(_delete);
        await t.pumpAndSettle();
        expect(_question, findsNothing);
        expect(_box, findsOneWidget);
        expect(shell.picked(), {'beta.txt'});
        await shell.press(_escape);
        expect(_box, findsNothing);
        // The keys are back with the files.
        await shell.press(_delete);
        expect(_question, findsOneWidget);
        expect(shell.gone, isEmpty);
      });

      check('${view.name}: letters at once do not jump to another file', (
        t,
      ) async {
        final shell = await pumpExplorerFiles(t);
        await shell.show(view);
        await t.tapAt(shell.on('beta.txt'), kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        await t.sendKeyEvent(_f2);
        await t.sendKeyEvent(LogicalKeyboardKey.keyU, character: 'u');
        await t.pumpAndSettle();
        expect(shell.picked(), {'beta.txt'});
        expect(_box, findsOneWidget);
      });
    }
  });

  group('a click before the change is drawn', () {
    for (final view in kFlatViews) {
      check('${view.name}: takes the file that was there', (t) async {
        final client = FilesClient();
        client.folders![''] = [
          for (final n in 'bcde'.split('')) file('$n.bin'),
        ];
        final shell = await pumpExplorerFiles(t, client: client);
        await shell.show(view);
        final at = shell.on('c.bin');
        client.folders!['']!.add(file('a.bin'));
        await shell.pane(0).refresh();
        await t.tapAt(at, kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        expect(shell.picked(), {'c.bin'});
      });

      check('${view.name}: takes nothing in a folder nobody saw yet', (
        t,
      ) async {
        final shell = await pumpExplorerFiles(t);
        await shell.show(view);
        final at = shell.on('Photos');
        await shell.pane(0).navigateTo('Photos');
        await t.tapAt(at, kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        expect(shell.picked(), isEmpty);
      });
    }
  });

  group('the tree', () {
    check('a click before another tab is drawn selects nothing there', (
      t,
    ) async {
      final shell = await pumpExplorerTabs(t, ExplorerView.tree);
      final at = shell.on('beta.txt');
      shell.select(1);
      await t.tapAt(at, kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(shell.state(0).remote, kBox);
      expect(shell.picked(), isEmpty);
    });

    check('nor does a button that went down before', (t) async {
      final shell = await pumpExplorerTabs(t, ExplorerView.tree);
      await t.tapAt(shell.on('beta.txt'), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      // On a selected row, which is narrowed to when the button is let go.
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.down(shell.on('beta.txt'));
      shell.select(1);
      await t.pumpAndSettle();
      await mouse.up();
      await t.pumpAndSettle();
      expect(shell.picked(), isEmpty);
    });

    check('an arrow before another tab is drawn selects nothing there', (
      t,
    ) async {
      final shell = await pumpExplorerTabs(t, ExplorerView.tree);
      await t.tapAt(shell.on('beta.txt'), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      shell.select(1);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      expect(shell.picked(), isEmpty);
    });

    check('Down twice at once goes down two rows', (t) async {
      final shell = await pumpExplorerFiles(t);
      await shell.show(ExplorerView.tree);
      await t.tapAt(shell.on('Archive'), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      await shell.press(LogicalKeyboardKey.arrowDown);
      await shell.press(LogicalKeyboardKey.arrowDown);
      final two = shell.picked();
      shell.pane(0).selectOnly('Archive');
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(_delete);
      await t.pumpAndSettle();
      expect(shell.picked(), two);
      expect(find.text('Delete "${two.single}"?'), findsOneWidget);
    });
  });

  check('keys right after a group was folded stay out of it', (t) async {
    final shell = await pumpExplorerFiles(t);
    await shell.show(ExplorerView.details);
    final views = shell.container.read(explorerViewProvider.notifier);
    for (final by in [ExplorerGroupBy.type, ExplorerGroupBy.modified]) {
      views.groupBy(0, by);
      await t.pumpAndSettle();
      await t.tapAt(shell.on('beta.txt'), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      final before = {
        for (final e in find.byType(ExplorerFileItem).evaluate())
          (e.widget as ExplorerFileItem).file.name,
      };
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      final left = {
        for (final e in find.byType(ExplorerFileItem).evaluate())
          (e.widget as ExplorerFileItem).file.name,
      };
      expect(left.length, lessThan(before.length));
      expect(shell.picked().difference(left), isEmpty);
    }
  });

  group('a question that is not drawn yet has the keys already', () {
    for (final view in [ExplorerView.tree, ExplorerView.details]) {
      check('${view.name}: Delete twice asks once', (t) async {
        final shell = await pumpExplorerFiles(t);
        await shell.show(view);
        await t.tapAt(shell.on('beta.txt'), kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        await t.sendKeyEvent(_delete);
        await t.sendKeyEvent(_delete);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pumpAndSettle();
        expect(_question, findsOneWidget);
        expect(shell.picked(), {'beta.txt'});
      });
    }

    check('tree: F2, then Delete, is about the name', (t) async {
      final shell = await pumpExplorerFiles(t);
      await shell.show(ExplorerView.tree);
      await t.tapAt(shell.on('beta.txt'), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      await t.sendKeyEvent(_f2);
      await t.sendKeyEvent(_delete);
      await t.pumpAndSettle();
      expect(_question, findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);
    });
  });

  for (final view in [
    ExplorerView.details,
    ExplorerView.large,
    ExplorerView.tree,
  ]) {
    check(
      '${view.name}: what a screen reader selects on the other side is what '
      'Delete takes',
      (t) async {
        final handle = t.ensureSemantics();
        final shell = await pumpExplorerFiles(
          t,
          dual: true,
          size: const Size(1600, 800),
        );
        await shell.show(view);
        await shell.show(view, pane: 1);
        await t.tapAt(shell.on('alpha.pdf'), kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        expect(shell.container.read(activePaneProvider), 0);
        t.semantics.tap(find.semantics.byLabel(RegExp('^beta.txt')).last);
        await t.sendKeyEvent(_delete);
        await t.pumpAndSettle();
        expect(shell.picked(1), {'beta.txt'});
        await t.tap(_question);
        await t.pumpAndSettle();
        expect(shell.gone, ['box:beta.txt']);
        handle.dispose();
      },
    );
  }

  group('a menu', () {
    for (final view in [...kFlatViews, ExplorerView.tree]) {
      for (final stays in [true, false]) {
        final what = stays
            ? 'for the file that was pressed'
            : 'none when it went';
        check('${view.name}: is $what', (t) async {
          final client = FilesClient();
          client.folders![''] = [
            for (final n in 'bcde'.split('')) file('$n.bin'),
          ];
          final shell = await pumpExplorerFiles(t, client: client);
          await shell.show(view);
          final mouse = await t.createGesture(
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryButton,
          );
          await mouse.down(shell.on('c.bin'));
          final files = client.folders!['']!;
          stays
              ? files.insert(0, file('a.bin'))
              : files.removeWhere((f) => f['Name'] == 'c.bin');
          await shell.pane(0).refresh();
          await t.pumpAndSettle();
          await mouse.up();
          await t.pumpAndSettle();
          final row = find.descendant(
            of: find.byType(KitMenuPanel),
            matching: find.text('Delete'),
          );
          // A row of the tree that moved has let go of the button.
          if (stays && view == ExplorerView.tree && row.evaluate().isEmpty) {
            return;
          }
          expect(row, stays ? findsOneWidget : findsNothing);
          if (!stays) return;
          await t.tap(row);
          await t.pumpAndSettle();
          expect(find.text('Delete "c.bin"?'), findsOneWidget);
        });
      }
    }
  });

  check('Quick Look: to the next one, then Delete at once, is about that', (
    t,
  ) async {
    final shell = await pumpExplorerFiles(t);
    await t.tapAt(shell.on('alpha.pdf'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyEvent(_delete);
    await t.pump(const Duration(milliseconds: 500));
    expect(_question, findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.byTooltip('Delete').last);
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(_question);
    await t.pump(const Duration(milliseconds: 500));
    expect(shell.gone, ['work:beta.txt']);
    await t.sendKeyEvent(_escape);
    await t.pumpAndSettle();
  });

  for (final (device, size) in const [
    (DeviceForm.phone, Size(360, 800)),
    (DeviceForm.tablet, Size(768, 1024)),
  ]) {
    check(
      '${device.name}: a finger that stays down picks the file it went down '
      'on',
      (t) async {
        final client = FilesClient();
        client.folders![''] = [
          for (final n in 'bcde'.split('')) file('$n.bin'),
        ];
        final shell = await pumpShell(
          t,
          skin: Skin.windows,
          size: size,
          client: client,
          prefs: {...kExplorerPrefs, 'layout_${device.name}': 'explorer'},
          overrides: [deviceFormProvider.overrideWith(() => _Device(device))],
        );
        final finger = await t.startGesture(shell.on('c.bin'));
        await t.pump(const Duration(milliseconds: 200));
        client.folders!['']!.insert(0, file('a.bin'));
        await shell.pane(0).refresh();
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
        await finger.up();
        await t.pumpAndSettle();
        expect(shell.picked(), {'c.bin'});
      },
    );
  }

  testWidgets('TV: what was selected in one folder is not selected in the next '
      'one', (t) async {
    final r = await TvRemote.start(t);
    r.client.folders!['Films']!.add(tvEntry('Films/Budget 2026.xlsx'));
    await r.left();
    await r.goTo('work');
    await r.ok();
    await r.goTo('Budget');
    await r.menu();
    await r.goTo('Select');
    await r.ok();
    await r.down();
    await r.menu();
    await r.goTo('Properties');
    await r.ok();
    expect(r.pane.selected, {'Meeting notes 1.md'});
    await r.container.read(paneProvider(0).notifier).navigateTo('Films');
    await r.settle();
    r.container.read(sidePanesProvider.notifier).show(SidePane.details, false);
    await r.settle();
    expect(r.pane.path, 'Films');
    expect(r.pane.selected, isEmpty);
    await endTv(t);
  }, variant: tvPlatform);

  for (final view in [ExplorerView.details, ExplorerView.gallery]) {
    check('${view.name}: all files of one drop go to one folder', (t) async {
      final client = _Uploads();
      final shell = await pumpExplorerFiles(t, client: client);
      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      await shell.show(view);
      final monitor = find.descendant(
        of: find.byType(ExplorerFileArea),
        matching: find.byType(KitDropMonitor),
      );
      if (view.isFlat) {
        t
            .state<KitDropMonitorState>(monitor)
            .over(null, t.getSize(monitor).bottomRight(const Offset(-40, -40)));
        await t.pump();
      }
      final drop = t
          .widget<NativePaneDropRegion>(
            find
                .descendant(
                  of: find.byType(ExplorerFileArea),
                  matching: find.byType(NativePaneDropRegion),
                )
                .first,
          )
          .onOsFileData!;
      for (final name in ['1.txt', '2.txt']) {
        final sent = drop(
          DroppedBytes(name: name, size: 0, bytes: const Stream.empty()),
        );
        await t.pumpAndSettle();
        await sent;
        await shell.pane(0).navigateTo('Archive');
        await t.pumpAndSettle();
      }
      expect(client.sentTo, ['work:Photos/1.txt', 'work:Photos/2.txt']);
      await t.pump(const Duration(seconds: 10));
      await t.pumpAndSettle();
    });
  }
}

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

class _Uploads extends FilesClient implements ObjectUploader {
  final sentTo = <String>[];

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async => sentTo.add('$fs$remote');
}

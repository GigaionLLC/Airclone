/// The column view of the macOS Style layout: what is selected and what is open,
/// where the columns stand, and what they say while a remote is slow or fails.
library;

import 'dart:async';

import 'package:airclone/src/state/replacement_check.dart';
import 'package:airclone/src/state/archive_command.dart';
import 'package:airclone/src/state/archive_service.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/mac/mac_column.dart';
import 'package:airclone/src/ui/mac/mac_column_grip.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/mac/mac_columns.dart';
import 'package:airclone/src/ui/mac/mac_preview.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_columns_rig.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _s = Duration(seconds: 1);

/// A folder of twenty folders with files between them, below two others.
final _long = {
  '': ['Work/'],
  'Work': ['Shoots/'],
  'Work/Shoots': [
    for (var i = 10; i < 30; i++) ...['d$i/', 'f$i.txt'],
  ],
  for (var i = 10; i < 30; i++) 'Work/Shoots/d$i': ['in$i.txt'],
};

class _Archives implements ArchiveService {
  final ran = <String>[];

  @override
  Future<int> runJob(
    ArchiveCommand cmd, {
    bool replaces = false,
    ReplacementCheck? approval,
  }) async {
    ran.add(cmd.args.join(' '));
    return ran.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  void columns(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, body, variant: shellPlatform);

  columns('a click selects and opens, and Back returns from it', (t) async {
    final shell = await pumpColumns(t);
    await shell.click('Photos');
    await shell.click('2026', of: 'Photos');
    expect(shell.columns, ['', 'Photos', 'Photos/2026']);
    expect(shell.picked, {'Photos/2026'});
    await shell.click('a.txt', of: '2026');
    expect(shell.columns.last, 'Photos/2026');
    expect(shell.picked, {'Photos/2026/a.txt'});

    await shell.pane(0).back();
    await t.pumpAndSettle();
    expect(shell.columns, ['', 'Photos']);
    expect(shell.picked, isEmpty, reason: 'going somewhere selects nothing');
    await shell.pane(0).back();
    await t.pumpAndSettle();
    expect(shell.columns, ['']);
    await shell.pane(0).forward();
    await t.pumpAndSettle();
    expect(shell.columns, ['', 'Photos']);
  });

  columns('arrow keys are no steps for Back, Right is one', (t) async {
    final shell = await pumpColumns(t);
    final steps = shell.pane(0).places.length;
    await shell.press(LogicalKeyboardKey.arrowDown);
    await shell.press(LogicalKeyboardKey.arrowDown);
    expect(shell.columns.last, 'Photos');
    await shell.press(LogicalKeyboardKey.arrowUp);
    expect(shell.columns.last, '2026');
    expect(shell.pane(0).places.length, steps);
    await shell.press(LogicalKeyboardKey.arrowRight);
    expect(shell.picked, {'2026/a.txt'});
    expect(shell.pane(0).places.length, steps + 1);
    await shell.press(LogicalKeyboardKey.arrowLeft);
    expect(shell.picked, {'2026'});
  });

  columns('Down, then Right at once, on a slow remote', (t) async {
    final shell = await pumpColumns(t);
    shell.engine.takes = (_) => _s;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(const Duration(milliseconds: 50));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(_s);
    await t.pump(_s);
    await t.pumpAndSettle();
    // Photos comes after 2026, by name.
    expect(shell.picked, {'Photos/2025'});
    expect(shell.engine.listed.first, 'Photos');
    expect(shell.engine.listed, isNot(contains('2026')));
  });

  columns('A, then B, and A answers last: B is shown', (t) async {
    final shell = await pumpColumns(t);
    shell.engine
      ..takes = ((f) => f == 'Photos' ? _s * 3 : _s)
      ..deaf.add('Photos');
    await t.tapAt(shell.nameOf('Photos'), kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 100));
    await t.tapAt(shell.nameOf('2026'), kind: PointerDeviceKind.mouse);
    await t.pump(_s * 5);
    await t.pumpAndSettle();
    expect(shell.columns, ['', '2026']);
    expect(shell.row('a.txt', of: '2026'), findsOneWidget);
    expect(shell.column('Photos'), findsNothing);
  });

  group('selection against open folder:', () {
    Future<Shell> ready(WidgetTester t) async {
      final shell = await pumpColumns(t);
      await shell.click('Photos');
      await shell.click('2026', of: 'Photos');
      expect(shell.picked, {'Photos/2026'});
      expect(shell.state(0).openFolder, 'Photos/2026');
      shell.client.calls.clear();
      return shell;
    }

    columns('Delete takes the selected folder, and names it', (t) async {
      final shell = await ready(t);
      await shell.press(LogicalKeyboardKey.delete);
      expect(shell.client.writes, isEmpty, reason: 'it asks');
      expect(find.textContaining('2026'), findsWidgets);
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await t.pumpAndSettle();
      expect(shell.client.sent('operations/purge').map((p) => p['remote']), [
        'Photos/2026',
      ]);
      expect(shell.client.writes, ['operations/purge']);
      await t.pump(_s * 5);
    });

    columns('Delete of a file two columns on', (t) async {
      final shell = await ready(t);
      await shell.click('a.txt', of: '2026');
      await shell.press(LogicalKeyboardKey.delete);
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await t.pumpAndSettle();
      expect(
        shell.client.sent('operations/deletefile').map((p) => p['remote']),
        ['Photos/2026/a.txt'],
      );
      await t.pump(_s * 5);
    });

    columns('Enter renames the selected folder in place, once', (t) async {
      final shell = await ready(t);
      await shell.press(LogicalKeyboardKey.enter);
      final field = find.descendant(
        of: shell.column('Photos'),
        matching: find.byType(TextField),
      );
      expect(field, findsOneWidget);
      // Keys of the files go to the name now.
      await shell.press(LogicalKeyboardKey.delete);
      expect(find.byType(Dialog), findsNothing);
      await t.enterText(field, 'Trip');
      (shell.client as ColumnClient).onWrite = (method) {
        if (method != 'sync/move') return;
        shell.engine.folders
          ..['Photos'] = ['2025/', 'Trip/', 'a.txt']
          ..['Photos/Trip'] = ['2026/', 'a.txt', 'b.txt'];
      };
      await shell.press(LogicalKeyboardKey.enter);
      await t.pump(_s);
      await t.pumpAndSettle();
      expect(field, findsNothing);
      final moved = shell.client.sent('sync/move').single;
      expect(moved['srcFs'], 'work:Photos/2026/');
      expect(moved['dstFs'], 'work:Photos/Trip/');
      expect(shell.picked, {'Photos/Trip'});
      expect(shell.state(0).openFolder, 'Photos/Trip');
      await t.pump(_s * 5);
    });

    columns('Copy takes the selection, Paste goes into the open folder', (
      t,
    ) async {
      final shell = await ready(t);
      await shell.click('a.txt', of: 'Photos');
      expect(shell.state(0).openFolder, 'Photos');
      await shell.press(LogicalKeyboardKey.keyC, ctrl: true);
      await shell.click('2025', of: 'Photos');
      shell.engine.folders['Photos/2025'] = [];
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      shell.client.calls.clear();
      await shell.press(LogicalKeyboardKey.keyV, ctrl: true);
      final sent = shell.client.sent('operations/copyfile').single;
      expect(sent['srcRemote'], 'Photos/a.txt');
      expect(sent['dstRemote'], 'Photos/2025/a.txt');
      await t.pump(_s * 5);
    });

    columns('Cut and paste moves from the one to the other', (t) async {
      final shell = await ready(t);
      await shell.click('a.txt', of: 'Photos');
      await shell.press(LogicalKeyboardKey.keyX, ctrl: true);
      shell.engine.folders['Photos/2025'] = [];
      await shell.click('2025', of: 'Photos');
      await shell.press(LogicalKeyboardKey.keyV, ctrl: true);
      final sent = shell.client.sent('operations/movefile').single;
      expect(sent['srcRemote'], 'Photos/a.txt');
      expect(sent['dstRemote'], 'Photos/2025/a.txt');
      await t.pump(_s * 5);
    });

    columns('New folder is made in the open folder, and selected', (t) async {
      final shell = await ready(t);
      (shell.client as ColumnClient).onWrite = (method) {
        if (method != 'operations/mkdir') return;
        shell.engine.folders['Photos/2026'] = [
          '2026/',
          'a.txt',
          'untitled folder/',
        ];
        shell.engine.folders['Photos/2026/untitled folder'] = [];
      };
      await shell.press(LogicalKeyboardKey.keyN, ctrl: true, shift: true);
      expect(
        shell.client.sent('operations/mkdir').single['remote'],
        'Photos/2026/untitled folder',
      );
      expect(shell.picked, {'Photos/2026/untitled folder'});
      expect(find.byType(KitRenameField), findsOneWidget);
      await t.pump(_s * 5);
    });

    columns('what every other command would act on', (t) async {
      final shell = await ready(t);
      final s = shell.scope();
      expect(s.groups.single.parentPath, 'Photos');
      expect(s.files.single.name, '2026');
      // Upload, paste and extract into: the folder that is open.
      expect(shell.scope(background: true).folder!.path, 'Photos/2026');
      for (final c in [
        AppCommands.delete,
        AppCommands.rename,
        AppCommands.duplicate,
        AppCommands.copy,
        AppCommands.cut,
      ]) {
        expect(c.blocked(s), isNull, reason: c.id);
      }
      // Nothing selected: they have nothing to do.
      await shell.clickAt(shell.emptyOf('Photos'));
      expect(shell.picked, isEmpty);
      expect(shell.state(0).openFolder, 'Photos');
      final none = shell.scope();
      for (final c in [
        AppCommands.delete,
        AppCommands.rename,
        AppCommands.duplicate,
        AppCommands.copy,
        AppCommands.cut,
      ]) {
        expect(c.blocked(none), isNotNull, reason: c.id);
      }
    });

    columns('Compress and Extract work beside the selected item', (t) async {
      // Not there in the Mac App Store: mac_app_store_test.dart.
      if (!subprocessAllowedHere) return;
      final jobs = _Archives();
      final shell = await pumpColumns(
        t,
        folders: {
          '': ['Photos/', 'set.zip'],
          'Photos': ['2026/', 'set.zip'],
          'Photos/2026': ['set.zip'],
        },
        overrides: [archiveServiceProvider.overrideWithValue(jobs)],
      );
      await shell.click('Photos');
      await shell.click('2026', of: 'Photos');
      unawaited(Future.sync(() => AppCommands.compress.call(shell.scope())));
      await t.pumpAndSettle();
      expect(find.text('work:Photos/2026.zip'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'Compress'));
      await t.pumpAndSettle();
      expect(jobs.ran.single, contains('work:Photos/2026'));
      expect(jobs.ran.single, contains('work:Photos/2026.zip'));

      await shell.click('set.zip', of: '2026');
      await AppCommands.extractHere.call(shell.scope());
      await t.pumpAndSettle();
      expect(jobs.ran.last, contains('work:Photos/2026/set.zip'));
      expect(jobs.ran.last, contains('work:Photos/2026/set'));
      await t.pump(_s * 5);
    });

    columns(
      'Duplicate stays beside the original, a move to the other pane goes '
      'into its open folder',
      (t) async {
        final shell = await pumpColumns(t, dual: true);
        await shell.click('Photos');
        await shell.click('2026', of: 'Photos');
        await shell.click('b.txt', of: '2026');
        shell.client.calls.clear();
        await shell.press(LogicalKeyboardKey.keyD, ctrl: true);
        final copy = shell.client.sent('operations/copyfile').single;
        expect(copy['srcRemote'], 'Photos/2026/b.txt');
        expect(copy['dstRemote'], startsWith('Photos/2026/b'));

        // The other way round: into the folder that is open here.
        shell.pane(1).selectOnly('a.txt');
        shell.engine.folders['Photos/2025'] = [];
        await shell.click('2025', of: 'Photos');
        await AppCommands.copyToOther.call(shell.scope(pane: 1));
        await t.pumpAndSettle();
        final sent = shell.client.sent('operations/copyfile').last;
        expect((sent['srcFs'], sent['srcRemote']), ('box:', 'a.txt'));
        expect(sent['dstRemote'], 'Photos/2025/a.txt');
        await t.pump(_s * 5);
      },
    );

    columns('an empty click, then Delete, Copy and Paste', (t) async {
      final shell = await ready(t);
      await shell.click('a.txt', of: '2026');
      await shell.press(LogicalKeyboardKey.keyC, ctrl: true);
      await shell.clickAt(shell.emptyOf('work'));
      expect(shell.columns, ['']);
      shell.client.calls.clear();
      await shell.press(LogicalKeyboardKey.delete);
      expect(find.byType(Dialog), findsNothing);
      await shell.press(LogicalKeyboardKey.keyC, ctrl: true);
      expect(shell.client.writes, isEmpty);
      // The clipboard has what was copied before, and there is an a.txt here.
      await shell.press(LogicalKeyboardKey.keyV, ctrl: true);
      expect(shell.client.writes, isEmpty, reason: 'it asks about a.txt');
      expect(find.textContaining('a.txt'), findsWidgets);
    });

    columns('three selected open no column, one does again', (t) async {
      final shell = await ready(t);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await shell.click('2025', of: 'Photos');
      await shell.click('a.txt', of: 'Photos');
      expect(shell.picked, hasLength(3));
      expect(shell.columns, ['', 'Photos']);
      await shell.click('2025', of: 'Photos');
      await shell.click('a.txt', of: 'Photos');
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(shell.picked, {'Photos/2026'});
      expect(shell.columns, ['', 'Photos', 'Photos/2026']);
    });

    columns('a right click selects nothing, draws a ring, and its menu keeps '
        'its row', (t) async {
      final shell = await ready(t);
      await shell.click('a.txt', of: 'Photos', buttons: kSecondaryButton);
      expect(shell.picked, {'Photos/2026'});
      MacColumnRow row() => t.widget(shell.row('a.txt', of: 'Photos'));
      expect(row().ringed, isTrue);
      await t.tap(find.text('Delete\u2026').last);
      await t.pumpAndSettle();
      expect(row().ringed, isFalse);
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await t.pumpAndSettle();
      expect(
        shell.client.sent('operations/deletefile').map((p) => p['remote']),
        ['Photos/a.txt'],
      );
      expect(shell.client.sent('operations/purge'), isEmpty);
      await t.pump(_s * 5);
    });

    columns('a right click beside the rows is about that column', (t) async {
      final shell = await ready(t);
      await shell.clickAt(shell.emptyOf('Photos'), buttons: kSecondaryButton);
      expect(shell.state(0).openFolder, 'Photos');
      expect(shell.picked, isEmpty);
    });

    columns('a drop goes to the folder under it, and the label says so', (
      t,
    ) async {
      final shell = await ready(t);
      await shell.click('a.txt', of: '2026');
      shell.engine.folders['Photos/2025'] = [];
      final state = shell.dropArea;
      final files = shell.dragOfSelection;
      state.over(files, shell.inDropArea(shell.nameOf('2025', of: 'Photos')));
      await t.pump();
      expect(find.textContaining('to 2025'), findsOneWidget);
      shell.dropNow(files);
      await t.pumpAndSettle();
      final sent = shell.client.sent('operations/copyfile').single;
      expect(sent['srcRemote'], 'Photos/2026/a.txt');
      expect(sent['dstRemote'], 'Photos/2025/a.txt');
      await t.pump(_s * 5);
    });

    columns('a drop beside the rows goes into that column', (t) async {
      final shell = await ready(t);
      await shell.click('b.txt', of: '2026');
      final files = shell.dragOfSelection;
      shell.dropArea.over(files, shell.inDropArea(shell.emptyOf('Photos')));
      await t.pump();
      expect(find.textContaining('to Photos'), findsOneWidget);
      shell.dropNow(files);
      await t.pumpAndSettle();
      final sent = shell.client.sent('operations/copyfile').single;
      expect(sent['dstRemote'], 'Photos/b.txt');
      await t.pump(_s * 5);
    });

    columns('files held over a folder open it, and it closes again', (t) async {
      final shell = await ready(t);
      await shell.click('a.txt', of: 'work');
      final files = shell.dragOfSelection;
      final area = shell.dropArea;
      area.over(files, shell.inDropArea(shell.nameOf('Photos', of: 'work')));
      await t.pump(MacStyle.hoverOpen);
      await t.pumpAndSettle();
      expect(shell.columns, ['', 'Photos']);
      area.widget.onOver(null, null);
      await t.pump(_s);
      await t.pumpAndSettle();
      expect(shell.columns, ['']);
      expect(shell.picked, {'a.txt'});
      expect(shell.client.writes, isEmpty);
    });
  });

  group('where the columns stand:', () {
    // Three columns of 200 and a fourth do not fit. The side bar is a drawer.
    const narrow = Size(700, 600);

    columns('twenty siblings, files between them: nothing moves', (t) async {
      final shell = await pumpColumns(t, folders: _long, size: narrow);
      // By name folders come first, and the keys pass both.
      await shell.click('Work');
      await shell.click('Shoots');
      await shell.press(LogicalKeyboardKey.arrowRight);
      final at = shell.strip.pixels;
      expect(at, greaterThan(0));
      final frame = t.getRect(shell.column('d10'));
      for (var i = 0; i < 25; i++) {
        await shell.press(LogicalKeyboardKey.arrowDown);
        expect(shell.strip.pixels, at, reason: 'row $i');
      }
      expect(shell.picked, {'Work/Shoots/f15.txt'});
      await shell.press(LogicalKeyboardKey.home);
      expect(shell.strip.pixels, at);
      expect(t.getRect(shell.column('d10')), frame);
    });

    columns('the same in the second pane, and each tab has its place', (
      t,
    ) async {
      final shell = await pumpColumns(t, folders: _long, dual: true);
      shell.pane(1).setViewMode(ViewMode.columns);
      shell.set(activePaneProvider, 1);
      await t.pumpAndSettle();
      for (final key in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowRight,
      ]) {
        await shell.press(key);
      }
      expect(shell.state(1).columnPaths.last, 'Work/Shoots/d10');
      expect(shell.columns, [''], reason: 'the other pane stays as it is');
      final strip = shell.stripOf(1);
      final at = strip.pixels;
      expect(at, greaterThan(0));
      for (var i = 0; i < 25; i++) {
        await shell.press(LogicalKeyboardKey.arrowDown);
        expect(strip.pixels, at, reason: 'row $i');
      }
    });

    columns('another tab and back: the same place, nothing listed again', (
      t,
    ) async {
      final shell = await pumpColumns(t, folders: _long, size: narrow);
      await shell.click('Work');
      await shell.click('Shoots');
      await shell.click('d10');
      final at = shell.strip.pixels;
      expect(at, greaterThan(0));
      final tabs = shell.container.read(windowTabsProvider.notifier)
        ..openNew(remote: kDrive, path: 'Work');
      await t.pumpAndSettle();
      expect(shell.columns, ['Work']);
      await shell.click('Shoots');
      expect(shell.strip.pixels, 0);
      shell.engine.reset();
      tabs.previous();
      await t.pumpAndSettle();
      expect(shell.columns.last, 'Work/Shoots/d10');
      expect(shell.picked, {'Work/Shoots/d10'});
      expect(shell.strip.pixels, at);
      expect(shell.engine.listed, isEmpty);
    });

    columns('the same with "reduce motion"', (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final shell = await pumpColumns(t, folders: _long, size: narrow);
      await shell.click('Work');
      await shell.click('Shoots');
      await shell.press(LogicalKeyboardKey.arrowRight);
      final at = shell.strip.pixels;
      expect(at, greaterThan(0));
      for (var i = 0; i < 25; i++) {
        await shell.press(LogicalKeyboardKey.arrowDown);
        expect(shell.strip.pixels, at);
      }
    });

    columns('scrolled left, what is in view already moves nothing', (t) async {
      final shell = await pumpColumns(t, folders: _long, size: narrow);
      await shell.click('Work');
      await shell.click('Shoots');
      await shell.click('d10');
      shell.strip.jumpTo(0);
      await t.pumpAndSettle();
      await shell.click('Work');
      expect(shell.columns, ['', 'Work']);
      expect(shell.strip.pixels, 0);
      // Nor does the preview, or another size of the window.
      await shell.click('Shoots');
      final at = shell.strip.pixels;
      shell.set(previewPaneVisibleProvider, true);
      await t.pumpAndSettle();
      expect(shell.strip.pixels, at);
      shell.set(previewPaneVisibleProvider, false);
      await t.pumpAndSettle();
      expect(shell.strip.pixels, at);
      await shell.resize(const Size(780, 600));
      expect(shell.strip.pixels, at);
    });

    columns('a smaller window follows the column with the keyboard', (t) async {
      final shell = await pumpColumns(t, folders: _long);
      await shell.click('Work');
      await shell.click('Shoots');
      await shell.click('d10');
      await shell.click('in10.txt');
      expect(shell.strip.pixels, 0);
      await shell.resize(narrow);
      final column = t.getRect(shell.column('d10'));
      expect(column.right, lessThanOrEqualTo(narrow.width));
    });

    columns('from right to left, with the keys swapped', (t) async {
      final shell = await pumpColumns(t);
      // It is behind the page from here on.
      final container = shell.container;
      Set<String> picked() => container.read(paneProvider(0)).tree.selected;
      Navigator.of(t.element(find.byType(MacColumns))).push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => const Directionality(
            textDirection: TextDirection.rtl,
            child: MacColumns(pane: 0),
          ),
        ),
      );
      await t.pumpAndSettle();
      await shell.press(LogicalKeyboardKey.arrowDown);
      await shell.press(LogicalKeyboardKey.arrowLeft);
      expect(picked(), {'2026/a.txt'});
      final first = t.getRect(shell.column('work'));
      expect(first.right, 1280);
      expect(t.getRect(shell.column('2026')).right, lessThan(first.left));
      await shell.press(LogicalKeyboardKey.arrowRight);
      expect(picked(), {'2026'});
    });
  });

  group('states:', () {
    columns('loading, then empty, inside the column', (t) async {
      final shell = await pumpColumns(
        t,
        folders: {
          '': ['Slow/', 'Bad/'],
          'Slow': [],
        },
      );
      shell.engine.takes = (_) => _s;
      await t.tapAt(shell.nameOf('Slow'), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: shell.column('Slow'),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(find.text('Empty folder'), findsNothing);
      await t.pump(_s * 2);
      await t.pumpAndSettle();
      expect(find.text('Empty folder'), findsOneWidget);
    });

    columns('a failure stays in its column, and can be tried again', (t) async {
      final shell = await pumpColumns(t);
      shell.engine.errors['Photos'] = 'googleapi: Error 403: Access denied';
      await shell.click('Photos');
      expect(shell.row('a.txt', of: 'work'), findsOneWidget);
      expect(find.text('Cannot show Photos'), findsOneWidget);
      shell.engine.errors.clear();
      await t.tap(find.text('Try again'));
      await t.pump(_s);
      await t.pumpAndSettle();
      expect(shell.row('2025', of: 'Photos'), findsOneWidget);
    });

    columns('Stop says so in the column', (t) async {
      final shell = await pumpColumns(t);
      shell.engine.takes = (_) => null;
      await t.tapAt(shell.nameOf('Photos'), kind: PointerDeviceKind.mouse);
      await t.pump(const Duration(milliseconds: 300));
      expect(shell.state(0).isListing, isTrue);
      shell.pane(0).stop();
      await t.pump(_s);
      expect(shell.state(0).isListing, isFalse);
      expect(find.text('Photos was not loaded'), findsOneWidget);
    });

    columns('a failed refresh keeps everything, and says it is old', (t) async {
      final shell = await pumpColumns(t);
      await shell.click('Photos');
      await shell.click('2026', of: 'Photos');
      shell.engine.errors.addAll({
        for (final f in ['', 'Photos', 'Photos/2026']) f: 'timed out',
      });
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      expect(shell.columns, ['', 'Photos', 'Photos/2026']);
      expect(shell.picked, {'Photos/2026'});
      expect(shell.row('b.txt', of: '2026'), findsOneWidget);
      // In each of them, and in the status bar.
      expect(find.textContaining('out of date'), findsNWidgets(4));
      expect(shell.state(0).knownNamesIn('Photos/2026'), isNull);
    });

    columns('the selected folder is gone: what was right of it closes', (
      t,
    ) async {
      final shell = await pumpColumns(t);
      await shell.click('Photos');
      await shell.click('2026', of: 'Photos');
      shell.engine.folders['Photos'] = ['2025/', 'a.txt'];
      shell.engine.errors['Photos/2026'] = 'directory not found';
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      expect(shell.columns, ['', 'Photos']);
      expect(shell.picked, isEmpty);
    });

    columns('200 folders are one call', (t) async {
      final shell = await pumpColumns(
        t,
        folders: {
          '': ['Many/'],
          'Many': [for (var i = 0; i < 200; i++) 'd$i/'],
        },
      );
      await shell.click('Many');
      expect(shell.engine.listed, ['Many']);
    });

    columns('a folder its parent does not list is marked', (t) async {
      final shell = await pumpColumns(t);
      shell.engine.folders
        ..['Photos/Shared'] = ['x.txt']
        ..['Photos'] = ['a.txt'];
      await shell.pane(0).navigateTo('Photos/Shared');
      await t.pump(_s);
      await t.pumpAndSettle();
      expect(shell.columns, ['', 'Photos', 'Photos/Shared']);
      final row = t.widget<MacColumnRow>(shell.row('Shared', of: 'Photos'));
      expect((row.open, row.note), (true, 'not listed'));
    });
  });

  group('where they start:', () {
    const deep = 'A/B/C/D/E/F';
    final folders = {
      for (var i = 0; i <= 11; i += 2)
        i == 0 ? '' : deep.substring(0, i - 1): ['${deep[i]}/'],
      deep: ['x.txt'],
    };

    columns('a place starts at itself and never lists its parents', (t) async {
      final shell = await pumpColumns(t, folders: folders);
      await shell.pane(0).goTo(kDrive, 'A/B', place: true);
      await t.pump(_s);
      await t.pumpAndSettle();
      expect(shell.columns, ['A/B']);
      expect(shell.engine.listed, ['A/B']);
      // The folder around it comes in front.
      await shell.press(LogicalKeyboardKey.arrowUp, ctrl: true);
      expect(shell.columns, ['A', 'A/B']);
      expect(shell.picked, {'A/B'});
      expect(shell.state(0).path, 'A');
    });

    columns('a typed path: every folder on the way, the deepest first', (
      t,
    ) async {
      final shell = await pumpColumns(t, folders: folders);
      shell.engine.takes = (_) => const Duration(milliseconds: 100);
      unawaited(shell.pane(0).goTo(kBox, deep));
      await t.pump(_s * 3);
      await t.pumpAndSettle();
      expect(shell.columns, [
        '',
        for (var i = 1; i <= deep.length; i += 2) deep.substring(0, i),
      ]);
      expect(shell.engine.listed.first, deep);
      expect(shell.engine.peak, lessThanOrEqualTo(2));
      for (final folder in shell.columns.take(shell.columns.length - 1)) {
        final name = folder.isEmpty ? 'box' : folder.split('/').last;
        if (shell.state(0).childrenOf(folder)?.isEmpty ?? true) continue;
        final rows = t.widgetList<MacColumnRow>(
          find.descendant(
            of: shell.column(name),
            matching: find.byType(MacColumnRow),
          ),
        );
        expect(rows.single.open, isTrue, reason: folder);
        expect(rows.single.selected, isFalse);
      }
      expect(shell.picked, isEmpty);
    });
  });

  group('widths:', () {
    columns('a dragged width stays for a sibling, and is remembered', (
      t,
    ) async {
      final shell = await pumpColumns(t);
      await shell.click('Photos');
      await shell.click('2026', of: 'Photos');
      final grip = find.byType(MacColumnGrip);
      expect(t.getSize(grip.first).width, 8);
      await t.dragFrom(
        t.getCenter(grip.at(2)),
        const Offset(70, 0),
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      final width = t.getSize(shell.column('2026')).width;
      expect(width, closeTo(269, 1));
      await shell.click('2025', of: 'Photos');
      expect(t.getSize(shell.column('2025')).width, width);
      // Never narrower than 150.
      await t.dragFrom(
        t.getCenter(grip.at(2)),
        const Offset(-400, 0),
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      expect(t.getSize(shell.column('2025')).width, 149);
    });

    columns('a grip works with the keyboard, and fits to the names', (t) async {
      final shell = await pumpColumns(
        t,
        folders: {
          '': ['a very long name that needs a lot of room to be read.txt'],
        },
      );
      final grip = find.byType(MacColumnGrip).first;
      final focus = Focus.of(
        t.element(
          find.descendant(of: grip, matching: find.byType(GestureDetector)),
        ),
      );
      focus.requestFocus();
      await t.pump();
      await shell.press(LogicalKeyboardKey.arrowRight);
      expect(t.getSize(shell.column('work')).width, 209);
      await shell.press(LogicalKeyboardKey.enter);
      expect(t.getSize(shell.column('work')).width, greaterThan(300));
      expect(find.textContaining('\u2026.txt'), findsNothing);
    });
  });

  columns('the preview is the last column, for one file', (t) async {
    final shell = await pumpColumns(t);
    shell.set(previewPaneVisibleProvider, true);
    await shell.click('Photos');
    expect(find.byType(MacPreview), findsNothing);
    final asked = shell.engine.listed.length;
    await shell.click('a.txt', of: 'Photos');
    final preview = t.getRect(find.byType(MacPreview));
    expect(preview.left, t.getRect(shell.column('Photos')).right + 1);
    expect(preview.width, greaterThanOrEqualTo(MacSizes.preview));
    expect(shell.engine.listed.length, asked);
  });

  columns('a box selects in one column, and typing finds a name', (t) async {
    final shell = await pumpColumns(t);
    await shell.click('Photos');
    final from = shell.emptyOf('Photos');
    final mouse = await t.startGesture(from, kind: PointerDeviceKind.mouse);
    await mouse.moveTo(shell.nameOf('2026', of: 'Photos'));
    await t.pump();
    await mouse.up();
    await t.pumpAndSettle();
    expect(shell.picked, {'Photos/2026', 'Photos/a.txt'});
    await t.sendKeyEvent(LogicalKeyboardKey.digit2, character: '2');
    await t.pumpAndSettle();
    expect(shell.picked, {'Photos/2025'});
  });

  columns('a filter is for the column it was typed in', (t) async {
    final shell = await pumpColumns(t);
    await shell.click('Photos');
    shell.pane(0).setFilter('20');
    await t.pumpAndSettle();
    expect(shell.row('a.txt', of: 'Photos'), findsNothing);
    expect(shell.row('a.txt', of: 'work'), findsOneWidget);
    await shell.click('2026', of: 'Photos');
    expect(shell.row('a.txt', of: '2026'), findsOneWidget);
    shell.pane(0).setFilter('zzz');
    await t.pumpAndSettle();
    expect(find.text('No names match'), findsOneWidget);
    expect(shell.picked, isEmpty, reason: 'what is not shown is not selected');
    await shell.click('2026', of: 'work');
    expect(shell.state(0).filter, '');
  });

  columns('100,000 files answer the keys', (t) async {
    final shell = await pumpColumns(
      t,
      folders: {
        '': ['Many/'],
        'Many': [for (var i = 100000; i < 200000; i++) 'photo $i.jpg'],
      },
    );
    await shell.click('Many');
    await shell.press(LogicalKeyboardKey.arrowRight);
    final watch = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
    }
    debugPrint('20 keys over 100,000 files: ${watch.elapsedMilliseconds} ms');
    expect(shell.picked, {'Many/photo 100020.jpg'});
    // Generous: other work runs on the same computer.
    expect(watch.elapsed, lessThan(_s * 4));
    await shell.press(LogicalKeyboardKey.end);
    expect(shell.row('photo 199999.jpg'), findsOneWidget);
  });

  columns('a slow second click on the name renames', (t) async {
    final shell = await pumpColumns(t);
    final field = find.descendant(
      of: find.byType(MacColumns),
      matching: find.byType(TextField),
    );
    await shell.click('a.txt', of: 'work');
    expect(field, findsNothing);
    await shell.click('a.txt', of: 'work');
    expect(field, findsOneWidget);
    await shell.press(LogicalKeyboardKey.escape);
    expect(shell.picked, {'a.txt'});
    expect(shell.client.writes, isEmpty);
  });

  columns('a screen reader hears columns, rows and what is open', (t) async {
    final semantics = t.ensureSemantics();
    final shell = await pumpColumns(t);
    await shell.click('Photos');
    await shell.click('2026', of: 'Photos');
    expect(find.bySemanticsLabel('2026, column 3, 3 items'), findsOneWidget);
    final open = t.getSemantics(shell.row('Photos', of: 'work'));
    expect(open.label, 'Photos, folder');
    expect(open.value, 'open');
    expect(find.bySemanticsLabel('Width of 2026'), findsOneWidget);
    semantics.dispose();
  });
}

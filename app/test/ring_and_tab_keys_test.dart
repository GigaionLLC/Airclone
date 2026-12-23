/// Review: tries claimed faults of Ctrl+V in the navigation pane of Windows
/// Style, and of the keys of a classic tree. A failing test is a proven fault;
/// those named "control" have to pass.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_row.dart';
import 'package:airclone/src/ui/tree_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_files.dart';
import 'support/mac_files.dart' show FilesClient;
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

void main() {
  void check(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, (t) async {
        await body(t);
        await t.pump(const Duration(seconds: 10));
        await t.pumpAndSettle();
      }, variant: shellPlatform);

  /// Where one.jpg was sent.
  List<String> sent(Shell shell) => [
    for (final (m, p) in shell.client.calls)
      if (m == 'operations/movefile' || m == 'operations/copyfile')
        '${p['dstFs']}${p['dstRemote']}',
  ];

  String? ring(WidgetTester t) => [
    for (final e in find.byType(ExplorerNavPaneRow).evaluate())
      if (e.widget case ExplorerNavPaneRow(ring: true, :final item)) item.label,
  ].firstOrNull;

  String? lit(WidgetTester t) => [
    for (final e in find.byType(ExplorerNavPaneRow).evaluate())
      if (e.widget case ExplorerNavPaneRow(current: true, :final item))
        item.label,
  ].firstOrNull;

  Finder navRow(String name) => find.descendant(
    of: find.byType(ExplorerNavPane),
    matching: find.text(name),
  );

  bool inNav() =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<ExplorerNavPane>() !=
      null;

  Future<void> toNav(Shell shell) async {
    for (var i = 0; i < 8 && !inNav(); i++) {
      await shell.press(_K.f6);
    }
    expect(inNav(), isTrue);
  }

  Future<void> click(WidgetTester t, Finder what) async {
    await t.tap(what, kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
  }

  /// work:Photos/one.jpg is cut, and work:Archive is open.
  Future<Shell> cut(WidgetTester t) async {
    final shell = await pumpExplorerFiles(t);
    await shell.pane(0).navigateTo('Photos');
    await t.pumpAndSettle();
    await t.tapAt(shell.on('one.jpg'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    await shell.press(_K.keyX, ctrl: true);
    expect(shell.container.read(clipboardControllerProvider).isCut, isTrue);
    await shell.pane(0).navigateTo('Archive');
    await t.pumpAndSettle();
    return shell;
  }

  void showsArchive(WidgetTester t, Shell shell) {
    expect((shell.state(0).remote, shell.state(0).path), (kDrive, 'Archive'));
    expect(lit(t), 'work');
    expect(ring(t), isNull);
  }

  group('1. Ctrl+V with no ring goes into the open folder', () {
    check('control: nothing was clicked', (t) async {
      final shell = await cut(t);
      showsArchive(t, shell);
      await shell.press(_K.keyV, ctrl: true);
      expect(sent(shell), ['work:Archive/one.jpg']);
    });

    check('a row was clicked, then the Back button', (t) async {
      final shell = await cut(t);
      await click(t, navRow('box'));
      expect(shell.state(0).remote, kBox);
      await click(
        t,
        find
            .byWidgetPredicate(
              (w) => w is Tooltip && (w.message ?? '').startsWith('Back'),
            )
            .first,
      );
      showsArchive(t, shell);
      await shell.press(_K.keyV, ctrl: true);
      expect(sent(shell), ['work:Archive/one.jpg']);
    });

    check('a row was clicked, then Backspace', (t) async {
      final shell = await cut(t);
      await click(t, navRow('box'));
      expect(shell.state(0).remote, kBox);
      await shell.press(_K.backspace);
      showsArchive(t, shell);
      await shell.press(_K.keyV, ctrl: true);
      expect(sent(shell), ['work:Archive/one.jpg']);
    });

    check('the ring was on a row, then another was unfolded', (t) async {
      final shell = await cut(t);
      await toNav(shell);
      for (var i = 0; i < 12 && ring(t) != 'box'; i++) {
        await shell.press(_K.arrowUp);
      }
      expect(ring(t), 'box');
      final row = find.ancestor(
        of: navRow('work'),
        matching: find.byType(ExplorerNavPaneRow),
      );
      await click(
        t,
        find.descendant(of: row, matching: find.byTooltip('Expand')),
      );
      expect((shell.state(0).remote, shell.state(0).path), (kDrive, 'Archive'));
      // The open folder has a row of its own now.
      expect((ring(t), lit(t)), (null, 'Archive'));
      await shell.press(_K.keyV, ctrl: true);
      expect(sent(shell), ['work:Archive/one.jpg']);
    });

    check('the Cloud heading was clicked', (t) async {
      final shell = await cut(t);
      await click(t, navRow('Cloud'));
      await click(t, navRow('Cloud'));
      showsArchive(t, shell);
      await shell.press(_K.keyV, ctrl: true);
      expect(sent(shell), ['work:Archive/one.jpg']);
    });
  });

  group('2. Ctrl+V goes into the row with the ring', () {
    for (final open in ['', 'Archive']) {
      check('${open.isEmpty ? 'control: ' : ''}box, with box:$open open', (
        t,
      ) async {
        final shell = await cut(t);
        await shell.pane(0).open(kBox, path: open);
        await t.pumpAndSettle();
        expect((shell.state(0).remote, shell.state(0).path), (kBox, open));
        await toNav(shell);
        await shell.press(_K.arrowDown);
        expect(ring(t), isNot('box'));
        await shell.press(_K.arrowUp);
        expect((ring(t), lit(t)), ('box', 'box'));
        expect(navRow('Archive'), findsNothing, reason: 'box is folded');
        await shell.press(_K.keyV, ctrl: true);
        expect(sent(shell), ['box:one.jpg']);
      });
    }
  });

  group('3. classic, two panes, the right one a tree', () {
    Future<Shell> pump(WidgetTester t, {required int active}) async {
      final shell = await pumpShell(
        t,
        dual: true,
        size: const Size(1800, 900),
        client: FilesClient(),
      );
      shell.pane(1).setViewMode(ViewMode.tree);
      shell.pane(0).selectOnly('Photos');
      shell.pane(1).selectTreeOnly('Archive');
      shell.set(activePaneProvider, active);
      await t.pumpAndSettle();
      bool there() =>
          FocusManager.instance.primaryFocus?.debugLabel == 'tree view';
      var tabs = 0;
      for (; tabs < 200 && !there(); tabs++) {
        await shell.press(_K.tab);
      }
      expect(there(), isTrue, reason: 'Tab reaches the tree');
      debugPrint(
        'Tab x$tabs, active pane '
        '${shell.container.read(activePaneProvider)}',
      );
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<TreeView>()!
            .index,
        1,
      );
      return shell;
    }

    for (final active in [1, 0]) {
      final what = active == 1 ? 'control: lit' : 'not lit';
      check('$what: an arrow moves in the tree', (t) async {
        final shell = await pump(t, active: active);
        final was = shell.state(1).tree.cursor;
        await shell.press(_K.arrowDown);
        expect(shell.state(1).tree.cursor, isNot(was));
      });

      check('$what: Enter unfolds the folder of the tree', (t) async {
        final shell = await pump(t, active: active);
        await shell.press(_K.enter);
        expect(
          (shell.state(0).path, shell.state(1).tree.expanded.join()),
          ('', 'Archive'),
        );
      });

      check('$what: Ctrl+X cuts what is selected in the tree', (t) async {
        final shell = await pump(t, active: active);
        await shell.press(_K.keyX, ctrl: true);
        final clip = shell.container.read(clipboardControllerProvider);
        expect(
          (clip.remote, clip.folders.expand((g) => g.files).first.name),
          (kBox, 'Archive'),
        );
      });
    }
  });
}

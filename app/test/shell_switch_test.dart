/// The one width that decides between the phone shell and the desktop shell,
/// and what must survive crossing it.
///
/// Dragging a window edge past 700 px, or unfolding a phone, swaps the whole
/// tree under the user. Everything they were doing lives in providers so that
/// it is still there on the other side; these tests are what keeps it there.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/file_grid.dart';
import 'package:airclone/src/ui/file_row.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:airclone/src/ui/jobs_dock.dart';
import 'package:airclone/src/ui/mobile_home.dart';
import 'package:airclone/src/ui/tab_strip.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/ui/tree_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shell_harness.dart';

const _phone = Size(699, 800);
const _desktop = Size(700, 800);

/// Exactly one shell is up, and it is this one.
void _expectShell({required bool phone}) {
  expect(find.byType(HomeScreen), findsOneWidget);
  expect(find.byType(MobileHomeScreen), phone ? findsOneWidget : findsNothing);
  expect(find.byType(NavigationBar), phone ? findsOneWidget : findsNothing);
  // The desktop's status bar and top bar.
  expect(
    find.textContaining('engine ok'),
    phone ? findsNothing : findsOneWidget,
  );
  expect(
    find.byTooltip('Dual-pane view (commander)'),
    phone ? findsNothing : findsOneWidget,
  );
}

/// At 700 px the sidebar leaves the path bar 46 px, too few for any remote's
/// name, and the row overflows. That is how the app is today and not what these
/// tests are about, so they give the pane the whole window.
void _hideSidebar(Shell shell) => shell.set(sidebarVisibleProvider, false);

/// Everything about a pane the user would miss.
Object _snapshot(Shell shell, int i) {
  final s = shell.state(i);
  return (
    s.remote,
    s.path,
    s.tabs.map((t) => t.label).join('|'),
    s.activeTab,
    s.viewMode,
    (s.selected.toList()..sort()).join('|'),
    (s.tree.selected.toList()..sort()).join('|'),
    (s.tree.expanded.toList()..sort()).join('|'),
    shell.pane(i).canBack,
    s.entries.map((e) => e.name).join('|'),
  );
}

void main() {
  for (final skin in Skin.values) {
    testWidgets('${skin.name}: 699 px is a phone and 700 px a desktop', (
      tester,
    ) async {
      final shell = await pumpShell(
        tester,
        skin: skin,
        size: _phone,
        open: null,
      );
      _expectShell(phone: true);
      await shell.resize(_desktop);
      _expectShell(phone: false);
      await shell.resize(_phone);
      _expectShell(phone: true);
      expect(tester.takeException(), isNull);
    }, variant: shellPlatform);
  }

  testWidgets('height does not decide it', (tester) async {
    final shell = await pumpShell(
      tester,
      size: const Size(1280, 500),
      open: null,
    );
    _expectShell(phone: false);
    await shell.resize(const Size(699, 1600));
    _expectShell(phone: true);
  }, variant: shellPlatform);

  for (final (mode, view) in [
    (ViewMode.list, FileRow),
    (ViewMode.grid, FileGrid),
    (ViewMode.tree, TreeView),
  ]) {
    testWidgets('crossing keeps remote, folder, tabs, selection and the '
        '${mode.name} view', (tester) async {
      final shell = await pumpShell(tester);
      _hideSidebar(shell);
      final pane = shell.pane(0);
      // First tab: another remote, left at its root. Second: a folder with one
      // file picked, in the view under test.
      await pane.open(kBox);
      pane.newTab();
      await pane.open(kDrive);
      await pane.navigateTo('Photos');
      pane
        ..setViewMode(mode)
        ..selectOnly('two.txt');
      await tester.pumpAndSettle();
      final before = _snapshot(shell, 0);
      expect(shell.state(0).tabs.map((t) => t.label), ['box', 'Photos']);
      expect(shell.state(0).selectionCount, 1);
      final listings = shell.client.sent('operations/list').length;

      for (final (size, phone) in [
        (_phone, true),
        (_desktop, false),
        (_phone, true),
        (const Size(1280, 800), false),
      ]) {
        await shell.resize(size);
        _expectShell(phone: phone);
        expect(_snapshot(shell, 0), before, reason: '$size');

        // And it is on SCREEN, not only in memory.
        expect(find.byType(view), findsWidgets, reason: '$size');
        expect(find.text('one.txt'), findsOneWidget);
        expect(find.text('two.txt'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(PaneTabStrip),
            matching: find.text('box'),
          ),
          findsOneWidget,
        );
        if (mode != ViewMode.grid) {
          expect(
            [
              for (final r in tester.widgetList<FileRow>(find.byType(FileRow)))
                (r.file.name, r.selected),
            ],
            [('one.txt', false), ('two.txt', true)],
          );
        }
        expect(tester.takeException(), isNull, reason: '$size');
      }
      // Nothing was listed again: on a cloud remote that costs a request and a
      // spinner every time the window crosses the line.
      expect(shell.client.sent('operations/list'), hasLength(listings));

      // The tab in the background came along too.
      pane.switchTab(0);
      await tester.pumpAndSettle();
      expect((shell.state(0).remote, shell.state(0).path), (kBox, ''));
      expect(find.text('alpha.txt'), findsOneWidget);
    }, variant: shellPlatform);
  }

  testWidgets('what is done on the phone side is there on the desktop side', (
    tester,
  ) async {
    final shell = await pumpShell(tester, size: _phone, open: null);
    _hideSidebar(shell);
    await tester.tap(find.text('work'));
    await tester.pumpAndSettle();
    await shell.pane(0).navigateTo('Photos');
    shell.pane(0).selectOnly('one.txt');
    await tester.pumpAndSettle();
    final before = _snapshot(shell, 0);

    await shell.resize(_desktop);
    _expectShell(phone: false);
    expect(_snapshot(shell, 0), before);
    expect(
      find.text(
        '2 items   ·   1 selected · 2.0 KB   ·   '
        '3.0 KB free of 4.0 KB',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('the desktop comes back arranged as it was left', (tester) async {
    final shell = await pumpShell(
      tester,
      size: const Size(1600, 900),
      dual: true,
    );
    await shell.pane(1).navigateTo('Photos');
    shell.set(activePaneProvider, 1);
    await tester.tap(find.byTooltip('Show details (Ctrl+I)'));
    await tester.tap(find.byTooltip('Hide transfers'));
    await tester.tap(find.byTooltip('Hide sidebar'));
    await tester.pumpAndSettle();
    final left = _snapshot(shell, 0);
    final right = _snapshot(shell, 1);
    final panes = [
      for (var i = 0; i < 2; i++)
        tester.getRect(find.byType(BrowserPane).at(i)),
    ];

    // The phone has a split of its own, off by default: one pane, the left one.
    await shell.resize(_phone);
    _expectShell(phone: true);
    expect(shell.container.read(mobileSplitProvider), isFalse);
    expect(tester.widget<BrowserPane>(find.byType(BrowserPane)).index, 0);

    await shell.resize(const Size(1600, 900));
    expect(_snapshot(shell, 0), left);
    expect(_snapshot(shell, 1), right);
    expect(shell.container.read(activePaneProvider), 1);
    expect(find.byType(InspectorPanel), findsOneWidget);
    expect(find.byType(JobsDock), findsNothing);
    expect(find.byTooltip('Show sidebar'), findsOneWidget);
    expect([
      for (var i = 0; i < 2; i++)
        tester.getRect(find.byType(BrowserPane).at(i)),
    ], panes);
    expect(tester.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('each pane has one scroll view on its controller either side', (
    tester,
  ) async {
    // The controller outlives both shells. Two lists on it at once - the old
    // shell still mounted beside the new one - is an assertion in debug and a
    // jumping list in release.
    final shell = await pumpShell(tester);
    _hideSidebar(shell);
    final scroll = shell.container.read(paneScrollProvider(0));
    for (final size in [_phone, _desktop, _phone]) {
      await shell.resize(size);
      expect(scroll.positions, hasLength(1), reason: '$size');
    }
    expect(tester.takeException(), isNull);
  }, variant: shellPlatform);
}

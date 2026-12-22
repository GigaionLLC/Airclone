/// The frame of the macOS Style layout: everything can be reached, the keys act
/// where they should, and its views stay its own.
library;

import 'dart:io' show Directory, File;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/arranged_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/thumbnail_commands.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/icons/command_glyphs.dart';
import 'package:airclone/src/ui/mac/mac_file_area.dart';
import 'package:airclone/src/ui/mac/mac_menus.dart';
import 'package:airclone/src/ui/mac/mac_path_bar.dart';
import 'package:airclone/src/ui/mac/mac_preview.dart';
import 'package:airclone/src/ui/mac/mac_shell.dart';
import 'package:airclone/src/ui/mac/mac_sidebar.dart';
import 'package:airclone/src/ui/mac/mac_start_page.dart';
import 'package:airclone/src/ui/mac/mac_status_bar.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/mac/mac_tabs.dart';
import 'package:airclone/src/ui/mac/mac_toolbar.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

extension on Shell {
  Future<void> use(AppLayout layout) async {
    await container
        .read(savedLayoutsProvider.notifier)
        .set(DeviceForm.desktop, layout);
    await tester.pumpAndSettle();
  }

  CommandScope scope({
    CommandPlace? place,
    int? clickedTab,
    bool background = false,
  }) {
    final home = tester.element(find.byType(HomeScreen));
    return CommandScope(
      home,
      home as WidgetRef,
      place: place,
      clickedTab: clickedTab,
      background: background,
    );
  }

  Future<void> press(LogicalKeyboardKey key, {bool ctrl = false}) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }
}

Future<Shell> _mac(
  WidgetTester t, {
  Size size = const Size(1280, 800),
  Brightness brightness = Brightness.light,
  Remote? open = kDrive,
  double textScale = 0.5,
  bool advanced = false,
}) async {
  final shell = await pumpShell(
    t,
    skin: Skin.macos,
    size: size,
    brightness: brightness,
    open: open,
    textScale: textScale,
    prefs: {'show_experimental_layouts': true, 'advanced_mode': advanced},
  );
  await shell.use(AppLayout.mac);
  return shell;
}

void main() {
  // A store build leaves the layout out by not asking for `macSpec`. That only
  // holds while nothing else brings in its code.
  test('only the list of layouts knows this one', () {
    final knows = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          if (f.uri.pathSegments case final at
              when at[at.length - 2] != 'mac' &&
                  RegExp('import .*[/\'"]mac/').hasMatch(f.readAsStringSync()))
            at.last,
    ];
    expect(knows, ['layout_spec.dart']);
  });

  if (!kMacLayoutInBuild) return;

  testWidgets('nothing the app can do is out of reach', (t) async {
    final shell = await _mac(t, advanced: true);
    shell.client.features = {'PublicLink': true, 'CleanUp': true, 'Move': true};
    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    final s = shell.scope();
    final reached = <AppCommand>{
      // On the toolbar, by the search, or a button of their own.
      ...[AppCommands.back, AppCommands.forward, AppCommands.search],
      ...[AppCommands.viewIcons, AppCommands.viewFolders],
      ...[AppCommands.viewColumns, AppCommands.viewOneLarge],
      AppCommands.searchSubfolders,
    };
    void walk(AppCommand c) {
      if (reached.add(c)) c.children?.call(s).expand((g) => g).forEach(walk);
    }

    for (final menu in MacMenu.values) {
      macMenuGroups(menu).expand((g) => g).forEach(walk);
    }
    // For the keyboard, which has them in its table.
    final keys = {
      AppCommands.openItem,
      AppCommands.nextRegion,
      AppCommands.previousRegion,
      AppCommands.nextTab,
      AppCommands.previousTab,
    };
    for (final c in keys) {
      expect(s.spec.keys.of(c.id), isNotEmpty, reason: c.id);
    }
    // Go to Folder does it here.
    final elsewhere = {AppCommands.editAddress};
    expect([
      for (final c in AppCommands.all)
        if (c.isIn(s.spec) &&
            !reached.contains(c) &&
            !keys.contains(c) &&
            !elsewhere.contains(c))
          c.id,
    ], isEmpty);
    // And none without an icon, where one is asked for.
    expect([
      for (final c in AppCommands.all)
        if (c.isIn(s.spec) &&
            c.icon != null &&
            !kCommandGlyphs.containsKey(c.id) &&
            !c.id.startsWith('sort'))
          c.id,
    ], isEmpty);
    expect(ThumbnailCommands.all.every(reached.contains), isTrue);
  }, variant: shellPlatform);

  testWidgets('the frame: every part is there, in its place', (t) async {
    final shell = await _mac(t);
    final bar = t.getRect(find.byType(MacToolbar));
    expect(
      bar.height,
      MacStyle.of(t.element(find.byType(MacTabs))).size.toolbar,
    );
    final side = t.getRect(find.byType(MacSidebar));
    expect((side.top, side.width), (0, MacSizes.sidebarWidth));
    expect(bar.left, greaterThanOrEqualTo(side.right));
    expect(t.getRect(find.byType(MacStatusBar)).bottom, 800);
    expect(find.byType(MacPathBar), findsOneWidget);
    expect(t.getSize(find.byType(MacTabs)), Size(bar.width, 0));

    AppCommands.newTab.call(shell.scope());
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(MacTabs)).height, greaterThan(20));
    expect(find.byType(MacStartPage), findsOneWidget);

    // Each switch does something here.
    for (final (command, part) in [
      (AppCommands.navPane, MacSidebar),
      (AppCommands.pathBar, MacPathBar),
      (AppCommands.statusBar, MacStatusBar),
    ]) {
      command.call(shell.scope());
      await t.pumpAndSettle();
      expect(find.byType(part), findsNothing);
      command.call(shell.scope());
      await t.pumpAndSettle();
      expect(find.byType(part), findsOneWidget);
    }
    AppCommands.previewPane.call(shell.scope());
    await t.pumpAndSettle();
    expect(find.byType(MacPreview), findsOneWidget);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  for (final brightness in Brightness.values) {
    testWidgets('no part is cut off, ${brightness.name}', (t) async {
      // The letters of the test font are twice as wide as real ones, so half a
      // size is 100% and a whole one 200%.
      for (final text in [.5, 1.0]) {
        final shell = await _mac(t, brightness: brightness, textScale: text);
        AppCommands.previewPane.call(shell.scope());
        shell.container.read(windowTabsProvider.notifier).openNew(remote: kBox);
        await t.pumpAndSettle();
        for (final width in [1600.0, 1280.0, 960.0, 800.0, 700.0]) {
          await shell.resize(Size(width, 600));
          expect(find.byType(MacWideShell), findsOneWidget);
          expect(t.takeException(), isNull, reason: '$width at $text');
        }
        await shell.resize(const Size(600, 800));
        expect(find.byType(MacWideShell), findsNothing);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);
  }

  testWidgets('keys: four views, F6, and Enter that renames', (t) async {
    final shell = await _mac(t);
    for (final (key, mode) in [
      (LogicalKeyboardKey.digit1, ViewMode.grid),
      (LogicalKeyboardKey.digit3, ViewMode.columns),
      (LogicalKeyboardKey.digit4, ViewMode.gallery),
      (LogicalKeyboardKey.digit2, ViewMode.tree),
    ]) {
      await shell.press(key, ctrl: true);
      expect(shell.state(0).viewMode, mode);
      final on = [
        for (final v in AppCommands.views)
          // The sizes of the icons are a choice of their own.
          if (!v.id.startsWith('view.icons') &&
              v.applies(shell.scope()) &&
              v.isOn!(shell.scope()))
            v.id,
      ];
      expect(on, hasLength(1), reason: '$mode: $on');
      expect(find.byType(MacFileArea), findsOneWidget);
    }

    bool onPlace() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<MacSidebar>() !=
        null;
    final seen = <bool>{};
    for (var i = 0; i < 4; i++) {
      await shell.press(LogicalKeyboardKey.f6);
      seen.add(onPlace());
    }
    expect(seen, {true, false}, reason: 'it goes round');

    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.enter);
    expect(find.text('Rename'), findsWidgets);
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('with the keyboard on a place, Delete is not for the files', (
    t,
  ) async {
    final shell = await _mac(t);
    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    final row = find.descendant(
      of: find.byType(MacSidebar),
      matching: find.text('box'),
    );
    Focus.of(t.element(row)).requestFocus();
    await t.pumpAndSettle();
    for (final key in [LogicalKeyboardKey.delete, LogicalKeyboardKey.f2]) {
      await shell.press(key);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(Dialog), findsNothing);
    }
    expect(shell.state(0).selectionCount, 1);
    // Enter opens the place, and renames nothing.
    await shell.press(LogicalKeyboardKey.enter);
    expect(shell.state(0).remote, kBox);
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('a folder in a folder is deleted there, and nowhere else', (
    t,
  ) async {
    final shell = await _mac(t);
    await shell.pane(0).toggleExpand('Photos');
    await t.pumpAndSettle();
    shell.pane(0).selectTreeOnly('Photos/two.txt');
    await t.pumpAndSettle();
    AppCommands.delete.call(shell.scope());
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    expect(
      [
        for (final p in shell.client.sent('operations/deletefile'))
          (p['fs'], p['remote']),
      ],
      [('work:', 'Photos/two.txt')],
    );
    expect(shell.client.writes, ['operations/deletefile']);
  }, variant: shellPlatform);

  testWidgets('the four views do not follow into another layout', (t) async {
    final shell = await _mac(t);
    for (final mode in [ViewMode.gallery, ViewMode.columns, ViewMode.list]) {
      shell.pane(0).setViewMode(mode);
      final mine = shell.state(0).viewMode;
      // The list folds here: it is the tree under one name.
      expect(mine, mode == ViewMode.list ? ViewMode.tree : mode);
      await shell.use(AppLayout.explorer);
      expect(shell.state(0).viewMode, ViewMode.list);
      await shell.use(AppLayout.mac);
      expect(shell.state(0).viewMode, mine);
    }
    // Also when the app started here and nothing is remembered of the other.
    final memory = shell.container;
    memory.read(windowTabsProvider.notifier).openNew(remote: kBox);
    await t.pumpAndSettle();
    expect(shell.state(0).viewMode, ViewMode.tree);
    await shell.use(AppLayout.explorer);
    expect(memory.read(arrangedLayoutProvider), AppLayout.explorer);
    expect(shell.state(0).viewMode, ViewMode.list);
  }, variant: shellPlatform);

  testWidgets('a new sort by date or size starts with the newest or largest', (
    t,
  ) async {
    final shell = await _mac(t);
    (SortKey, bool) sorted() =>
        (shell.state(0).sortKey, shell.state(0).ascending);
    AppCommands.sortSize.call(shell.scope());
    expect(sorted(), (SortKey.size, false));
    AppCommands.sortModified.call(shell.scope());
    expect(sorted(), (SortKey.modified, false));
    AppCommands.sortName.call(shell.scope());
    expect(sorted(), (SortKey.name, true));
    shell.pane(0).setSort(SortKey.name, ascending: true);
    expect(sorted(), (SortKey.name, true));
    shell.pane(0).setSort(SortKey.name);
    expect(sorted(), (SortKey.name, false));
  }, variant: shellPlatform);

  testWidgets('title, tab, path bar and status agree on the open folder', (
    t,
  ) async {
    final shell = await _mac(t);
    shell.container.read(windowTabsProvider.notifier).openNew(remote: kDrive);
    await t.pumpAndSettle();
    shell.pane(0).setViewMode(ViewMode.columns);
    await shell.pane(0).openColumn('Photos');
    await t.pumpAndSettle();
    expect(shell.state(0).path, '');
    for (final part in [MacToolbar, MacTabs, MacPathBar]) {
      expect(
        find.descendant(of: find.byType(part), matching: find.text('Photos')),
        findsOneWidget,
        reason: '$part',
      );
    }
    expect(find.text('1 selected in work'), findsOneWidget);
    shell.pane(0).selectTreeOnly('Photos/two.txt');
    await t.pumpAndSettle();
    expect(find.text('1 of 2 selected'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('behind another window it is painted as one', (t) async {
    await _mac(t);
    bool active() => MacScope.of(t.element(find.byType(MacTabs))).windowActive;
    expect(active(), isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(active(), isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(active(), isTrue);
  }, variant: shellPlatform);

  testWidgets('Quick Look is offered for a folder too', (t) async {
    final shell = await _mac(t);
    shell.pane(0).selectOnly('Photos');
    await t.pumpAndSettle();
    expect(AppCommands.preview.applies(shell.scope()), isTrue);
    // Opening it still opens it.
    AppCommands.openItem.call(shell.scope());
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Photos');
    await shell.use(AppLayout.explorer);
    shell.pane(0).goHome();
    await shell.pane(0).goTo(kDrive, '');
    shell.pane(0).selectOnly('Photos');
    expect(AppCommands.preview.applies(shell.scope()), isFalse);
  }, variant: shellPlatform);
}

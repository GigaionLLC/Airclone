import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/advanced_mode.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/remote_features.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/column_header.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/command_menus.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

/// Every surface of today's app that is an action, and the commands that keep
/// it reachable in a layout without today's toolbar and top bar. What is only
/// shown (live stats, engine status, banners) or lives in Settings has none.
const _surfaces = <String, List<String>>{
  'cloud remotes': ['open', 'openNewTab', 'openOtherPane'],
  'add or encrypt a remote': ['addRemote', 'importRemotes', 'encryptRemote'],
  'a server for once': ['quickConnect', 'saveQuick', 'disconnectQuick'],
  'remote menu': [
    'testRemote',
    'editRemote',
    'signInAgain',
    'duplicateRemote',
    'deleteRemote',
  ],
  'local folders': ['addLocation', 'removeLocation'],
  'favorites': ['pin'],
  'copy, move, sync, two-way dialog': ['sync'],
  'marked sync source': ['setSyncSource', 'syncToHere'],
  'folder tools': [
    'compare',
    'uploadUrl',
    'uploadFile',
    'networkStream',
    'folderSize',
    'storageBreakdown',
    'emptyTrash',
    'findDuplicates',
  ],
  'dual pane': ['splitView'],
  'to the other pane': ['copyToOther', 'moveToOther'],
  'jobs dock': ['transfersPanel'],
  'bandwidth limit': ['bandwidth'],
  'saved tasks, scheduler, backup wizard': ['savedTasks', 'backupWizard'],
  'mount': ['mount'],
  'serve on the network': ['serve'],
  'public link': ['share', 'publicLink'],
  'console': ['console', 'consoleTab'],
  'settings (config, security, tray, updates ...)': ['settings'],
  'checksums, archives, paths, other pane': [
    'checksums',
    'compress',
    'extractHere',
    'extractTo',
    'listArchive',
    'copyPath',
    'openOtherPane',
  ],
  'keyboard help and palette': ['keyboardHelp', 'palette'],
  'top bar': ['navPane', 'details'],
  'context menu': [
    'showInFolder',
    'preview',
    'openWith',
    'openExternal',
    'reveal',
    'download',
    'showThumbnail',
    'copyTo',
    'moveTo',
  ],
};

/// Commands with a home of their own outside the menus: the navigation row, the
/// tab row, the Details button and the keyboard.
final _ownHome = {
  // Shift+Del, beside Delete.
  'deleteForGood',
  'back',
  'forward',
  'up',
  'editAddress',
  'search',
  'searchSubfolders',
  // For the key tables, and for layouts that put them in menus of their own.
  'openItem',
  'getInfo',
  'goToFolder',
  'duplicate',
  'moveHere',
  'nextTab',
  'previousTab',
  'nextRegion',
  'previousRegion',
  // Only in layouts that name them, in menus of their own.
  ...MoreCommands.allIds,
};

extension on Shell {
  /// HomeScreen's element is both its context and its `ref`.
  CommandScope scope({
    int? pane,
    EntryLoc? clicked,
    CommandPlace? place,
    int? clickedTab,
    bool background = false,
  }) {
    final element = tester.element(find.byType(HomeScreen));
    return CommandScope(
      element,
      element as WidgetRef,
      pane: pane,
      clicked: clicked,
      place: place,
      clickedTab: clickedTab,
      background: background,
    );
  }

  Future<void> canDo(Remote remote, Map<String, bool> features) async {
    client.features = features;
    container.invalidate(remoteFeaturesProvider);
    await container.read(remoteFeaturesProvider(remote.fs).future);
  }
}

List<String> _ids(CommandScope s, List<List<AppCommand>> groups) => [
  for (final g in menuGroups(s, groups)) ...g.map((c) => c.id),
];

void main() {
  test('every action of today has a command', () {
    final ids = {for (final c in AppCommands.all) c.id};
    for (final MapEntry(key: surface, value: wanted) in _surfaces.entries) {
      for (final id in wanted) {
        expect(ids, contains(id), reason: surface);
      }
    }
  });

  // The keys: layout_keys_test.dart.
  test('ids are used once', () {
    final ids = [for (final c in AppCommands.all) c.id];
    expect(ids.toSet().length, ids.length);
  });

  testWidgets('every command is in a menu, on the bar or in a row', (
    tester,
  ) async {
    final shell = await pumpShell(tester);
    shell.pane(0).toggleSelect('alpha.txt');
    final s = shell.scope();
    final found = <AppCommand>{};
    void walk(AppCommand c) {
      if (found.add(c)) c.children?.call(s).expand((g) => g).forEach(walk);
    }

    [
      [
        [AppCommands.newMenu, AppCommands.details],
      ],
      CommandMenus.bar,
      CommandMenus.overflow,
      CommandMenus.itemStrip,
      CommandMenus.item,
      CommandMenus.folder,
      CommandMenus.place,
      CommandMenus.tab,
    ].expand((m) => m).expand((g) => g).forEach(walk);
    final reached = {for (final c in found) c.id, ..._ownHome};
    expect([
      for (final c in AppCommands.all)
        if (!reached.contains(c.id)) c.id,
    ], isEmpty);
  }, variant: shellPlatform);

  testWidgets('what a remote cannot do is hidden or says why', (tester) async {
    final shell = await pumpShell(tester);
    shell.pane(0).toggleSelect('alpha.txt');
    await shell.canDo(kDrive, {'Move': true});
    var s = shell.scope();
    expect(_ids(s, CommandMenus.item), isNot(contains('publicLink')));
    expect(AppCommands.share.blocked(s), contains('public links'));
    expect(AppCommands.emptyTrash.blocked(s), contains('no trash'));

    await shell.canDo(kDrive, {'PublicLink': true, 'CleanUp': true});
    s = shell.scope();
    expect(_ids(s, CommandMenus.item), contains('publicLink'));
    expect(AppCommands.share.blocked(s), isNull);
    expect(AppCommands.emptyTrash.blocked(s), isNull);
  }, variant: shellPlatform);

  testWidgets('everybody has the advanced commands; the simple mode, which is '
      'deprecated, leaves them out', (tester) async {
    const advanced = {
      'mount',
      'serve',
      'savedTasks',
      'setSyncSource',
      'console',
      'consoleTab',
    };
    Set<String> shown(Shell shell) {
      final s = shell.scope(background: true);
      return {
        ..._ids(s, CommandMenus.overflow),
        ..._ids(s, AppCommands.transfer.children!(s)),
      };
    }

    void all(Shell shell) {
      expect(shown(shell), containsAll(advanced));
    }

    all(await pumpShell(tester));
    await tester.pumpWidget(const SizedBox());
    final simple = await pumpShell(
      tester,
      overrides: [advancedModeSwitchProvider.overrideWithValue(true)],
    );
    expect(shown(simple).intersection(advanced), isEmpty);
    await simple.container.read(advancedModeProvider.notifier).set(true);
    all(simple);
  }, variant: shellPlatform);

  testWidgets('the menus follow what was clicked', (tester) async {
    final shell = await pumpShell(tester);
    shell.pane(0).toggleSelect('alpha.txt');
    final st = shell.state(0);
    EntryLoc at(String name) => EntryLoc(
      parentPath: '',
      file: st.entries.firstWhere((e) => e.name == name),
      siblings: st.entries,
      visibleSiblings: st.entries,
    );

    // Outside the selection: that entry alone. In it: the selection.
    final folder = shell.scope(clicked: at('Photos'));
    expect(folder.files.map((f) => f.name), ['Photos']);
    expect(_ids(folder, CommandMenus.item), contains('openNewTab'));
    expect(_ids(folder, CommandMenus.item), isNot(contains('preview')));
    shell.pane(0).toggleSelect('beta.txt');
    final both = shell.scope(clicked: at('beta.txt'));
    expect(both.files, hasLength(2));
    expect(AppCommands.rename.blocked(both), isNotNull);
    expect(_ids(both, CommandMenus.item), isNot(contains('checksums')));

    // The background means the folder, whatever is selected.
    final back = shell.scope(background: true);
    expect(back.files, isEmpty);
    expect(back.folder, (remote: kDrive, path: ''));
    expect(AppCommands.sync.label(back), contains('this folder'));

    final cloud = shell.scope(place: const CommandPlace(PlaceKind.cloud, kBox));
    expect(_ids(cloud, CommandMenus.place), contains('deleteRemote'));
    final disk = shell.scope(place: CommandPlace(PlaceKind.disk, kDisk.remote));
    expect(_ids(disk, CommandMenus.place), isNot(contains('deleteRemote')));
    expect(_ids(disk, CommandMenus.place), isNot(contains('removeLocation')));
  }, variant: shellPlatform);

  testWidgets('to the other pane: only in split view, and not in place', (
    tester,
  ) async {
    final shell = await pumpShell(tester, dual: true);
    shell.pane(0).toggleSelect('alpha.txt');
    await tester.pump();
    var s = shell.scope(pane: 0);
    expect(AppCommands.copyToOther.applies(s), isTrue);
    expect(AppCommands.copyToOther.blocked(s), isNull);
    expect(AppCommands.copyToOther.label(s), 'Copy to the other side');
    expect(AppCommands.copyToOther.detail!(s), 'box:');
    await shell.pane(1).open(kDrive);
    s = shell.scope(pane: 0);
    expect(AppCommands.copyToOther.blocked(s), contains('same folder'));
    shell.set(singlePaneProvider, true);
    expect(AppCommands.copyToOther.applies(shell.scope()), isFalse);
  }, variant: shellPlatform);

  testWidgets('"Open in other pane" shows that pane, with and without window '
      'tabs', (tester) async {
    for (final windowTabs in [false, true]) {
      final shell = await pumpShell(tester, size: const Size(1800, 900));
      if (windowTabs) {
        shell.container.read(windowTabsProvider.notifier).enter();
      }
      shell.pane(0).toggleSelect('Photos');
      AppCommands.openOtherPane.call(shell.scope());
      await tester.pumpAndSettle();
      expect(shell.container.read(singlePaneProvider), isFalse);
      expect(shell.container.read(activePaneProvider), 1);
      expect(shell.state(1).path, 'Photos');
      expect(shell.state(0).path, '', reason: 'this pane stays where it was');
      await tester.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets('a console tab has no other pane to open a place in', (
    tester,
  ) async {
    final shell = await pumpShell(tester);
    shell.container.read(windowTabsProvider.notifier).enter();
    shell.pane(0).newConsoleTab();
    await tester.pump();
    final s = shell.scope(place: const CommandPlace(PlaceKind.cloud, kBox));
    expect(AppCommands.openOtherPane.blocked(s), contains('console'));
    await tester.pumpWidget(const SizedBox());
  }, variant: shellPlatform);

  testWidgets('every menu can be built when no folder is open', (tester) async {
    final shell = await pumpShell(tester, open: null);
    final s = shell.scope();
    void build(AppCommand c) {
      if (!c.applies(s)) return;
      c
        ..blocked(s)
        ..label(s)
        ..icon?.call(s)
        ..detail?.call(s);
      c.children?.call(s).expand((g) => g).forEach(build);
    }

    AppCommands.all.forEach(build);
  }, variant: shellPlatform);

  testWidgets('a folder is never pasted into itself', (tester) async {
    final shell = await pumpShell(tester);
    shell.pane(0).toggleSelect('Photos');
    expect(AppCommands.paste.blocked(shell.scope()), contains('first'));
    AppCommands.cut.call(shell.scope());
    expect(shell.container.read(clipboardControllerProvider).isCut, isTrue);
    expect(AppCommands.paste.blocked(shell.scope()), contains('already'));
    final into = AppCommands.pasteInto.blocked(shell.scope());
    expect(into, contains('inside itself'));
  }, variant: shellPlatform);

  testWidgets('pasting on a place lists that place first', (tester) async {
    final shell = await pumpShell(tester);
    shell.pane(0).toggleSelect('alpha.txt');
    AppCommands.copy.call(shell.scope());
    shell.client.calls.clear();
    AppCommands.pasteInto.call(
      shell.scope(place: const CommandPlace(PlaceKind.cloud, kBox)),
    );
    await tester.pumpAndSettle();
    // alpha.txt is there too, so it asks instead of overwriting.
    expect(
      shell.client.sent('operations/list').map((p) => p['fs']),
      contains('box:'),
    );
    expect(shell.client.writes, isEmpty);
    expect(find.textContaining('already exist'), findsWidgets);
  }, variant: shellPlatform);

  testWidgets('Delete asks first', (tester) async {
    final shell = await pumpShell(tester);
    shell.pane(0).toggleSelect('alpha.txt');
    AppCommands.delete.call(shell.scope());
    await tester.pumpAndSettle();
    expect(shell.client.writes, isEmpty);
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('sort, view and selection', (tester) async {
    final shell = await pumpShell(tester);
    void run(AppCommand c) => c.call(shell.scope());

    run(AppCommands.sortDescending);
    run(AppCommands.sortSize);
    expect(shell.state(0).sortKey, SortKey.size);
    expect(shell.state(0).ascending, isFalse, reason: 'the direction stays');
    run(AppCommands.sortSize);
    expect(shell.state(0).ascending, isFalse, reason: 'and does not flip');
    run(AppCommands.sortAscending);
    expect(shell.state(0).ascending, isTrue);

    run(AppCommands.viewGallery);
    expect(shell.state(0).viewMode, ViewMode.media);
    expect(AppCommands.viewGallery.isOn!(shell.scope()), isTrue);
    run(AppCommands.viewDetails);

    shell.pane(0).toggleSelect('alpha.txt');
    run(AppCommands.invertSelection);
    expect(shell.state(0).selected, {'Photos', 'beta.txt', 'gamma.txt'});
    run(AppCommands.selectNone);
    expect(shell.state(0).selected, isEmpty);
    await tester.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('tab commands act on window tabs when they are on', (
    tester,
  ) async {
    final shell = await pumpShell(tester);
    expect(_ids(shell.scope(), CommandMenus.tab), [
      'newTab',
      'splitView',
      'splitOrientation',
      'duplicateTab',
      'closeTab',
      'closeOtherTabs',
      'closeTabsRight',
      'reopenTab',
    ]);
    shell.container.read(windowTabsProvider.notifier).enter();
    WindowTabsState tabs() => shell.container.read(windowTabsProvider);
    final first = tabs().tabs.single.id;
    // Closing the last tab leaves an empty one, which cannot be closed.
    expect(AppCommands.closeTab.blocked(shell.scope()), isNull);
    AppCommands.closeTab.call(shell.scope());
    expect(tabs().tabs.single.sides.single.isHome, isTrue);
    expect(AppCommands.closeTab.blocked(shell.scope()), isNotNull);
    AppCommands.reopenTab.call(shell.scope());
    AppCommands.closeOtherTabs.call(shell.scope(clickedTab: first));

    AppCommands.duplicateTab.call(shell.scope(clickedTab: first));
    AppCommands.newTab.call(shell.scope());
    expect(tabs().tabs, hasLength(3));
    AppCommands.closeTabsRight.call(shell.scope(clickedTab: first));
    expect(tabs().tabs.map((t) => t.id), [first]);
    AppCommands.reopenTab.call(shell.scope());
    expect(tabs().tabs, hasLength(2));
    await tester.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('keys run commands, but not while typing', (tester) async {
    final shell = await pumpShell(tester);
    KeyEventResult press(LogicalKeyboardKey key) => runCommandKey(
      KeyDownEvent(
        logicalKey: key,
        physicalKey: PhysicalKeyboardKey.f5,
        timeStamp: Duration.zero,
      ),
      shell.scope,
    );
    await shell.pane(0).navigateTo('Photos');
    await tester.pumpAndSettle();
    expect(press(LogicalKeyboardKey.backspace), KeyEventResult.handled);
    await tester.pumpAndSettle();
    expect(shell.state(0).path, '');

    AppCommands.search.call(shell.scope());
    await tester.pumpAndSettle();
    expect(press(LogicalKeyboardKey.backspace), KeyEventResult.ignored);
    expect(press(LogicalKeyboardKey.delete), KeyEventResult.ignored);
    expect(press(LogicalKeyboardKey.f5), KeyEventResult.handled);
    await tester.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('the palette command opens the palette', (tester) async {
    final shell = await pumpShell(tester);
    AppCommands.palette.call(shell.scope());
    await tester.pumpAndSettle();
    expect(find.text('Search here and in subfolders'), findsOneWidget);
  }, variant: shellPlatform);
}

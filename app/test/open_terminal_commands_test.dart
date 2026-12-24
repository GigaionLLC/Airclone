/// "Open in Terminal" in the menus of the four looks: where it is, for which
/// folders, and what happens when it is chosen. With `--dart-define=shots=true`
/// it leaves pictures in `build/explorer_shots/terminal_*.png`.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/diagnostics.dart';
import 'package:airclone/src/state/host_platform.dart';
import 'package:airclone/src/state/mount_controller.dart';
import 'package:airclone/src/state/open_terminal.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/command_menus.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/commands/palette_commands.dart';
import 'package:airclone/src/ui/linux/linux_menus.dart';
import 'package:airclone/src/ui/mac/mac_menus.dart';
import 'package:airclone/src/ui/shell/sidebar_remote_tile.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_shot.dart';
import 'support/fake_terminal.dart';
import 'support/linux_rig.dart';
import 'support/mac_files.dart';
import 'support/shell_harness.dart';

const _shots = bool.fromEnvironment('shots');
const _label = 'Open in Terminal';
const _powerShell =
    r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe';

final _disk = kDisk.remote;

class _Mounted extends ShellClient {
  /// By mount point.
  final mounted = <String, String>{};

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => method == 'mount/listmounts'
      ? {
          'mountPoints': [
            for (final MapEntry(:key, :value) in mounted.entries)
              {'MountPoint': key, 'Fs': value},
          ],
        }
      : super.rpc(method, params);
}

Future<Shell> _pump(
  WidgetTester t,
  AppLayout layout, {
  Remote? open,
  ShellClient? client,
  FakeTerminalSystem? system,
  bool possible = true,
  String? blocked,
}) async {
  final shell = await pumpShell(
    t,
    open: open ?? _disk,
    client: client,
    textScale: _shots ? 1 : 0.5,
    prefs: {'show_experimental_layouts': true},
    overrides: [
      terminalSystemProvider.overrideWithValue(
        system ?? FakeTerminalSystem(programs: {_powerShell}),
      ),
      openTerminalPossibleProvider.overrideWithValue(possible),
      openTerminalBlockedProvider.overrideWithValue(blocked),
    ],
  );
  await shell.use(layout);
  return shell;
}

EntryLoc _entry(Shell shell, String name) {
  final s = shell.state(0);
  return EntryLoc(
    parentPath: s.openFolder,
    file: s.entries.firstWhere((f) => f.name == name),
    siblings: s.entries,
    visibleSiblings: s.visibleEntries,
  );
}

/// Every command that can be reached from [groups], through submenus too.
List<AppCommand> _reached(CommandScope s, List<List<AppCommand>> groups) => [
  for (final group in menuGroups(s, groups))
    for (final c in group) ...[
      c,
      if (c.children case final inside?) ..._reached(s, inside(s)),
    ],
];

bool _has(CommandScope s, List<List<AppCommand>> groups) =>
    _reached(s, groups).any((c) => c.label(s) == _label);

typedef _Menus = ({
  List<List<AppCommand>> item,
  List<List<AppCommand>> empty,
  List<List<AppCommand>> place,
  List<List<AppCommand>> main,
});

_Menus _menusOf(AppLayout layout) => switch (layout) {
  AppLayout.mac => (
    item: macMenuGroups(MacMenu.item),
    empty: macMenuGroups(MacMenu.folder),
    place: macMenuGroups(MacMenu.place),
    main: macMenuGroups(MacMenu.more),
  ),
  AppLayout.linux => (
    item: linuxMenuGroups(LinuxMenu.item),
    empty: linuxMenuGroups(LinuxMenu.empty),
    place: linuxMenuGroups(LinuxMenu.place),
    main: linuxMenuGroups(LinuxMenu.main),
  ),
  _ => (
    item: CommandMenus.item,
    empty: CommandMenus.folder,
    place: CommandMenus.place,
    main: CommandMenus.overflow,
  ),
};

const _withMenus = [AppLayout.explorer, AppLayout.mac, AppLayout.linux];

/// Below the four files, and above the transfers of the Airclone look.
const _emptySpace = Offset(800, 420);

void main() {
  if (_shots) setUpAll(loadExplorerFonts);

  Future<void> rightClick(WidgetTester t, Offset at) async {
    await t.tapAt(at, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
  }

  for (final layout in AppLayout.values) {
    testWidgets('${layout.name}: a click opens the folder that is open', (
      t,
    ) async {
      final system = FakeTerminalSystem(programs: {_powerShell});
      final shell = await _pump(t, layout, system: system);
      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      await rightClick(t, _emptySpace);
      if (_shots) {
        await explorerShot(t, 'terminal_${layout.name}_empty', whole: true);
      }
      if (layout == AppLayout.mac) {
        await t.tap(find.text('More').last);
        await t.pumpAndSettle();
        if (_shots) {
          await explorerShot(t, 'terminal_mac_empty_more', whole: true);
        }
      }
      await t.tap(find.text(_label).last);
      await t.pumpAndSettle();
      final got = system.started.single;
      expect((got.exe, got.folder), (_powerShell, r'X:\Photos'));
    }, variant: shellPlatform);

    testWidgets('${layout.name}: a folder of a cloud has none', (t) async {
      final shell = await _pump(t, layout, open: kDrive);
      expect(shell.state(0).remote, kDrive);
      await rightClick(t, _emptySpace);
      expect(
        find.text(layout == AppLayout.mac ? 'New Folder' : 'New'),
        layout == AppLayout.airclone ? findsNothing : findsWidgets,
      );
      if (layout == AppLayout.airclone) {
        expect(find.text('New folder'), findsOneWidget);
      }
      if (layout == AppLayout.mac) {
        await t.tap(find.text('More').last);
        await t.pumpAndSettle();
        expect(find.text('Copy as Pathname'), findsOneWidget);
      }
      expect(find.text(_label), findsNothing);
    }, variant: shellPlatform);
  }

  testWidgets('airclone: a folder in the list, and the toolbar', (t) async {
    final system = FakeTerminalSystem(programs: {_powerShell});
    final shell = await _pump(t, AppLayout.airclone, system: system);
    await rightClick(t, t.getCenter(find.text('alpha.txt')));
    expect(find.text('Copy path'), findsOneWidget);
    expect(find.text(_label), findsNothing);
    await t.tapAt(const Offset(2, 2));
    await t.pumpAndSettle();

    await rightClick(t, t.getCenter(find.text('Photos')));
    if (_shots) await explorerShot(t, 'terminal_airclone_item', whole: true);
    await t.tap(find.text(_label));
    await t.pumpAndSettle();
    expect(system.started.single.folder, r'X:\Photos');

    // Its tools are one menu when there is room for the bar, and "More" if not.
    await shell.pane(0).navigateTo('Photos');
    await t.pumpAndSettle();
    final tools = find.text('Tools');
    await t.tap(
      tools.evaluate().isEmpty ? find.byIcon(Icons.more_horiz).first : tools,
    );
    await t.pumpAndSettle();
    if (_shots) await explorerShot(t, 'terminal_airclone_tools', whole: true);
    await t.tap(find.text(_label));
    await t.pumpAndSettle();
    expect(system.started, hasLength(2));
    expect(system.started.last.folder, r'X:\Photos');
  }, variant: shellPlatform);

  // Each side has a folder of its own.
  for (final layout in AppLayout.values) {
    testWidgets('${layout.name}: split, it is about the side in use', (
      t,
    ) async {
      final system = FakeTerminalSystem(programs: {_powerShell});
      final shell = await _pump(t, layout, system: system);
      shell.set(singlePaneProvider, false);
      shell.set(jobsDockExpandedProvider, false);
      await shell.pane(0).navigateTo('Photos');
      await shell.pane(1).open(_disk);
      await t.pumpAndSettle();
      final sides = t.getRect(find.byKey(const ValueKey('sides')));
      for (final (side, folder) in [(1, 'X:\\'), (0, r'X:\Photos')]) {
        await rightClick(
          t,
          Offset(
            sides.left + sides.width * (.25 + side / 2),
            sides.bottom - 60,
          ),
        );
        expect(shell.container.read(activePaneProvider), side);
        if (layout == AppLayout.mac) {
          await t.tap(find.text('More').last);
          await t.pumpAndSettle();
        }
        await t.tap(find.text(_label).last);
        await t.pumpAndSettle();
        expect(system.started.last.folder, folder);
        // The menus of the window and the palette.
        AppCommands.openTerminalHere.call(shell.scope());
        await t.pumpAndSettle();
        expect(system.started.last.folder, folder);
      }
      expect(system.started, hasLength(4));

      // In the menu of a side of the Airclone look too.
      if (layout != AppLayout.airclone) return;
      for (final (side, folder) in [(0, r'X:\Photos'), (1, 'X:\\')]) {
        await t.tap(find.byTooltip('More actions').at(side));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text(_label));
        await t.tap(find.text(_label));
        await t.pumpAndSettle();
        expect(system.started.last.folder, folder);
      }
    }, variant: shellPlatform);
  }

  testWidgets('airclone: the menu of a disk in the side bar', (t) async {
    final system = FakeTerminalSystem(programs: {_powerShell});
    await _pump(t, AppLayout.airclone, open: kDrive, system: system);
    Future<void> menuOf(String name) async {
      await rightClick(
        t,
        t.getCenter(
          find.descendant(
            of: find.byType(SidebarRemoteTile),
            matching: find.text(name),
          ),
        ),
      );
    }

    await menuOf(kDrive.name);
    expect(find.text('Test connection'), findsOneWidget);
    expect(find.text(_label), findsNothing);
    await t.tapAt(const Offset(2, 2));
    await t.pumpAndSettle();
    await menuOf(_disk.name);
    await t.tap(find.text(_label));
    await t.pumpAndSettle();
    expect(system.started.single.folder, 'X:\\');
  }, variant: shellPlatform);

  testWidgets('airclone: in the sheet of a narrow window', (t) async {
    final system = FakeTerminalSystem(programs: {_powerShell});
    final shell = await _pump(t, AppLayout.airclone, system: system);
    await shell.pane(0).navigateTo('Photos');
    await shell.resize(const Size(600, 800));
    await t.tap(find.byTooltip('More actions'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text(_label));
    await t.pumpAndSettle();
    await t.tap(find.text(_label));
    await t.pumpAndSettle();
    expect(system.started.single.folder, r'X:\Photos');
  }, variant: shellPlatform);

  testWidgets('linux: with it the main menu still shows the settings', (
    t,
  ) async {
    final shell = await _pump(t, AppLayout.linux);
    await shell.resize(const Size(1280, 700));
    await t.tap(find.byTooltip('Main menu'));
    await t.pumpAndSettle();
    expect(find.text(_label).hitTestable(), findsOneWidget);
    expect(find.text('Settings').hitTestable(), findsOneWidget);
  }, variant: shellPlatform);

  for (final layout in _withMenus) {
    testWidgets('${layout.name}: one folder has it, files do not', (t) async {
      final shell = await _pump(t, layout);
      final menus = _menusOf(layout);
      final photos = shell.scope(clicked: _entry(shell, 'Photos'));
      expect(_has(photos, menus.item), isTrue);
      final file = shell.scope(clicked: _entry(shell, 'alpha.txt'));
      expect(_has(file, menus.item), isFalse);
      expect(_has(shell.scope(background: true), menus.empty), isTrue);
      final place = shell.scope(
        place: CommandPlace(PlaceKind.favorite, _disk, path: 'Photos'),
      );
      expect(_has(place, menus.place), isTrue);
      final cloud = shell.scope(
        place: const CommandPlace(PlaceKind.cloud, kDrive),
      );
      expect(_has(cloud, menus.place), isFalse);

      if (_shots) {
        await rightClick(t, t.getCenter(find.text('Photos').last));
        if (layout != AppLayout.explorer) {
          await t.tap(find.text('More').last);
          await t.pumpAndSettle();
        }
        await explorerShot(t, 'terminal_${layout.name}_item', whole: true);
        return;
      }

      // The menus of the window are about the open folder.
      shell.pane(0)
        ..toggleSelect('alpha.txt')
        ..toggleSelect('Photos');
      expect(_has(shell.scope(), menus.main), isTrue);
      expect(_has(shell.scope(), menus.item), isFalse);
    }, variant: shellPlatform);
  }

  testWidgets('the palette has it once, for the folder that is meant', (
    t,
  ) async {
    final system = FakeTerminalSystem(programs: {_powerShell});
    final shell = await _pump(t, AppLayout.explorer, system: system);
    Future<String> folder() async {
      final rows = paletteCommands(shell.scope());
      rows.singleWhere((r) => r.label == _label).run();
      await t.pumpAndSettle();
      return system.started.last.folder;
    }

    expect(await folder(), r'X:\');
    shell.pane(0).toggleSelect('alpha.txt');
    expect(await folder(), r'X:\');
    shell.pane(0).selectOnly('Photos');
    expect(await folder(), r'X:\Photos');
  }, variant: shellPlatform);

  testWidgets('a folder that was found opens where it is', (t) async {
    final system = FakeTerminalSystem(programs: {_powerShell});
    final shell = await _pump(
      t,
      AppLayout.explorer,
      client: FilesClient(),
      system: system,
    );
    shell.pane(0)
      ..setFilter('2025')
      ..setSearchScope(SearchScope.subfolders);
    await t.pumpAndSettle();
    final search = shell.state(0).search;
    expect(search.inSubfolders, isTrue);
    final hit = search.hits.singleWhere((h) => h.entry.isDir);
    shell.pane(0).selectHit(hit);
    await t.pumpAndSettle();
    AppCommands.openTerminal.call(shell.scope());
    await t.pumpAndSettle();
    expect(system.started.single.folder, r'X:\Photos\2025');
    // Beside the results it is the folder that was searched.
    AppCommands.openTerminalHere.call(shell.scope(background: true));
    await t.pumpAndSettle();
    expect(system.started.last.folder, r'X:\');
  }, variant: shellPlatform);

  testWidgets('without an open folder there is none', (t) async {
    final shell = await _pump(t, AppLayout.explorer);
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    expect(shell.state(0).remote, isNull);
    for (final c in [AppCommands.openTerminal, AppCommands.openTerminalHere]) {
      expect(c.applies(shell.scope()), isFalse);
    }
  }, variant: shellPlatform);

  testWidgets('hidden where terminals cannot be opened', (t) async {
    final shell = await _pump(t, AppLayout.explorer, possible: false);
    expect(shell.state(0).remote, _disk);
    for (final c in [AppCommands.openTerminal, AppCommands.openTerminalHere]) {
      expect(c.applies(shell.scope()), isFalse);
    }
  }, variant: shellPlatform);

  testWidgets('a Flatpak without the permission shows it and says why', (
    t,
  ) async {
    final why = terminalBlockedReason(
      flatpak: true,
      hostCommands: false,
      snap: false,
    )!;
    final system = FakeTerminalSystem(programs: {_powerShell});
    final shell = await _pump(t, AppLayout.linux, system: system, blocked: why);
    final s = shell.scope(background: true);
    expect(AppCommands.openTerminal.applies(s), isTrue);
    expect(AppCommands.openTerminal.blocked(s), why);
    if (_shots) {
      await rightClick(t, _emptySpace);
      await explorerShot(t, 'terminal_linux_blocked', whole: true);
      await t.tapAt(const Offset(2, 2));
      await t.pumpAndSettle();
    }

    // Its menus have no rows that are off, so this one says it when chosen.
    await shell.use(AppLayout.airclone);
    await rightClick(t, _emptySpace);
    await t.tap(find.text(_label));
    await t.pumpAndSettle();
    expect(find.text('$why.'), findsOneWidget);
    expect(system.started, isEmpty);
  }, variant: shellPlatform);

  testWidgets('says so when it did not work', (t) async {
    final shell = await _pump(
      t,
      AppLayout.explorer,
      system: FakeTerminalSystem(missing: {'X:\\'}),
    );
    AppCommands.openTerminalHere.call(shell.scope());
    await t.pumpAndSettle();
    expect(find.textContaining('not there any more'), findsOneWidget);
  }, variant: shellPlatform);

  group('a mounted remote', () {
    final point = HostPlatform.isWindows ? 'M:' : '/mnt/work';
    // The fake is a Windows computer everywhere, so it gets a drive.
    final system = FakeTerminalSystem(
      os: HostPlatform.isWindows
          ? TargetPlatform.windows
          : TargetPlatform.linux,
      programs: {_powerShell, '/usr/bin/xterm'},
    );
    final photos = HostPlatform.isWindows ? r'M:\Photos' : '/mnt/work/Photos';

    testWidgets('opens in the mount, as long as it is there', (t) async {
      final client = _Mounted();
      final shell = await _pump(
        t,
        AppLayout.explorer,
        open: kDrive,
        client: client,
        system: system,
      );
      await shell.pane(0).navigateTo('Photos');
      // Looking does not start the poll of the mounts.
      expect(AppCommands.openTerminalHere.applies(shell.scope()), isFalse);
      expect(shell.container.exists(mountControllerProvider), isFalse);

      client.mounted[point] = 'work:';
      shell.container.read(mountControllerProvider);
      await t.pump(const Duration(seconds: 3));
      final s = shell.scope();
      expect(AppCommands.openTerminalHere.applies(s), isTrue);
      AppCommands.openTerminalHere.call(s);
      await t.pumpAndSettle();
      expect(system.started.single.folder, photos);

      // Another remote is not on this mount.
      final other = shell.scope(
        place: const CommandPlace(PlaceKind.cloud, kBox),
      );
      expect(AppCommands.openTerminal.applies(other), isFalse);

      // Gone since the menu was opened.
      attachGlobalDiagnostics(
        shell.container.read(diagnosticsProvider.notifier),
      );
      client.mounted.clear();
      AppCommands.openTerminalHere.call(s);
      await t.pumpAndSettle();
      expect(system.started, hasLength(1));
      expect(find.textContaining('work is not mounted'), findsOneWidget);
      // The log can be sent to others, so it has no name in it.
      final logged = shell.container
          .read(diagnosticsProvider)
          .singleWhere((e) => e.area == 'open-terminal');
      expect(logged.detail, 'The remote is not mounted any more.');
      expect(logged.message, isNot(contains('work')));
    }, variant: shellPlatform);

    testWidgets('a remote with the same name in capitals is not on it', (
      t,
    ) async {
      final client = _Mounted()..mounted[point] = 'work:';
      const other = Remote(name: 'Work', type: 'drive', fs: 'Work:');
      final shell = await _pump(
        t,
        AppLayout.explorer,
        open: other,
        client: client,
        system: FakeTerminalSystem(programs: {_powerShell}),
      );
      shell.container.read(mountControllerProvider);
      await t.pump(const Duration(seconds: 3));
      expect(shell.container.read(mountControllerProvider), hasLength(1));
      expect(AppCommands.openTerminalHere.applies(shell.scope()), isFalse);
    }, variant: shellPlatform);

    testWidgets('a folder there gets the time that its cloud needs', (t) async {
      final slow = FakeTerminalSystem(
        os: system.os,
        programs: system.programs,
        silent: {photos},
      );
      final client = _Mounted()..mounted[point] = 'work:';
      final shell = await _pump(
        t,
        AppLayout.explorer,
        open: kDrive,
        client: client,
        system: slow,
      );
      await shell.pane(0).navigateTo('Photos');
      shell.container.read(mountControllerProvider);
      await t.pump(const Duration(seconds: 3));
      AppCommands.openTerminalHere.call(shell.scope());
      await t.pumpAndSettle();
      expect(slow.started.single.folder, photos);
    }, variant: shellPlatform);

    testWidgets('an alias to a folder of this computer counts as a cloud', (
      t,
    ) async {
      const alias = Remote(name: 'films', type: 'alias', fs: 'films:');
      final shell = await _pump(t, AppLayout.explorer, open: alias);
      expect(AppCommands.openTerminalHere.applies(shell.scope()), isFalse);
    }, variant: shellPlatform);
  });
}

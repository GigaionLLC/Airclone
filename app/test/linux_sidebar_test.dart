/// The side bar of the Linux Style layout: its groups, its keys, what is dropped
/// on it, its bookmarks and its unmount button.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/mount_controller.dart';
import 'package:airclone/src/state/recent_locations.dart';
import 'package:airclone/src/state/reconnect.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/unmount_action.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/linux/linux_button.dart';
import 'package:airclone/src/ui/linux/linux_jobs_row.dart';
import 'package:airclone/src/ui/linux/linux_remote_state.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone/src/ui/linux/linux_sidebar_drop.dart';
import 'package:airclone/src/ui/linux/linux_sidebar_row.dart';
import 'package:airclone/src/ui/overflow_name.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

Bookmark _pin(String path) =>
    Bookmark(name: 'work', type: 'drive', fs: 'work:', path: path);

RcloneFile _folder(String path) => RcloneFile.fromJson({
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': true,
  'Size': -1,
});

const _home = LocalLocation(
  remote: Remote(name: 'Home', type: 'local', fs: '/home/me/', isLocal: true),
  kind: LocalKind.home,
);

class _WithHome extends UserLocations {
  @override
  List<LocalLocation> build() => const [_home, kLocation];
}

/// Mounted at X:, with files on their way up, and a sign-in that can expire.
class _Remote extends ShellClient {
  bool mounted = false;
  int waiting = 0;
  bool expired = false;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final fs = params?['fs'];
    switch (method) {
      case 'mount/listmounts':
        return {
          'mountPoints': [
            if (mounted) {'MountPoint': 'X:', 'Fs': 'work:'},
          ],
        };
      case 'vfs/stats':
        return {
          'diskCache': {'uploadsInProgress': waiting, 'uploadsQueued': 0},
        };
      case 'mount/unmount':
        calls.add((method, params!));
        mounted = false;
        return {};
      case 'operations/list' when expired && fs == 'box:':
        throw RcloneException(method, 'couldn\'t fetch token: invalid_grant');
    }
    return super.rpc(method, params);
  }
}

void main() {
  Finder inSide(String text) =>
      find.descendant(of: find.byType(LinuxSidebar), matching: find.text(text));
  Finder row(String text) =>
      find.ancestor(of: inSide(text), matching: find.byType(LinuxSidebarRow));
  LinuxSidebarRow rowOf(WidgetTester t, String text) => t.widget(row(text));
  List<String> rows(WidgetTester t) => [
    for (final r in t.widgetList<LinuxSidebarRow>(
      find.descendant(
        of: find.byType(LinuxSidebar),
        matching: find.byType(LinuxSidebarRow),
      ),
    ))
      r.label,
  ];
  KitPlaceDropAreaState area(WidgetTester t, String text) => t.state(
    find.ancestor(of: inSide(text), matching: find.byType(KitPlaceDropArea)),
  );
  BookmarksController pins(Shell s) =>
      s.container.read(bookmarksProvider.notifier);
  List<String> pinned(Shell s) => [
    for (final b in s.container.read(bookmarksProvider)) b.path,
  ];
  String? focused() => FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<LinuxSidebarRow>()
      ?.label;
  Future<void> focus(WidgetTester t, String text) async {
    Focus.of(t.element(inSide(text))).requestFocus();
    await t.pumpAndSettle();
  }

  /// Files held over the row [text], as the system would tell it.
  void hold(WidgetTester t, String text, PaneDragData? files) {
    t
        .widget<LinuxPlaceDrop>(
          find.ancestor(
            of: inSide(text),
            matching: find.byType(LinuxPlaceDrop),
          ),
        )
        .onOver!(files);
    area(t, text).over(files, t.getCenter(inSide(text)));
  }

  group('groups', () {
    testWidgets('three, with a line between; an empty one is gone', (t) async {
      final shell = await pumpLinux(
        t,
        overrides: [userLocationsProvider.overrideWith(_WithHome.new)],
      );
      pins(shell).add(_pin('Photos'));
      await t.pumpAndSettle();
      expect(rows(t), [
        ...['Home', 'All locations'],
        ...['Projects', 'Photos'],
        ...['box', 'work', 'Disk (X:)'],
        'Transfers',
      ]);
      Finder lines() => find.byType(LinuxSidebarLine);
      expect(lines(), findsNWidgets(2));
      // The measured places: a row of 36 every 38, the first one 52 from the
      // top, and a line with 6 above and below.
      final home = t.getRect(row('Home'));
      expect(home.top + 1, 53);
      expect(t.getRect(row('All locations')).top - home.top, 38);
      expect(
        t.getRect(row('Projects')).top - t.getRect(row('All locations')).bottom,
        13,
      );
    }, variant: shellPlatform);

    testWidgets('no bookmarks, no locations: one line', (t) async {
      await pumpLinux(
        t,
        overrides: [userLocationsProvider.overrideWith(_None.new)],
      );
      expect(rows(t), [
        ...['All locations', 'box', 'work', 'Disk (X:)'],
        'Transfers',
      ]);
      expect(find.byType(LinuxSidebarLine), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('only the deepest place that holds the folder is marked', (
      t,
    ) async {
      final shell = await pumpLinux(t);
      List<String> open() => [
        for (final r in t.widgetList<LinuxSidebarRow>(
          find.byType(LinuxSidebarRow),
        ))
          if (r.open) r.label,
      ];
      expect(open(), ['work']);
      pins(shell).add(_pin('Photos'));
      await shell.pane(0).goTo(kDrive, 'Photos');
      await t.pumpAndSettle();
      expect(open(), ['Photos']);
      shell.pane(0).goHome();
      await t.pumpAndSettle();
      expect(open(), ['All locations']);
    }, variant: shellPlatform);

    testWidgets('recent folders only while they are kept', (t) async {
      final shell = await pumpLinux(t);
      expect(inSide('Recent folders'), findsNothing);
      await shell.container.read(recentsEnabledProvider.notifier).set(true);
      await t.pumpAndSettle();
      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      await shell.pane(0).goTo(kBox, '');
      await t.pumpAndSettle();
      await t.tap(inSide('Recent folders'));
      await t.pumpAndSettle();
      final menu = find.byType(KitMenuPanel);
      await t.tap(
        find.descendant(of: menu, matching: find.text('work/Photos')),
      );
      await t.pumpAndSettle();
      expect((shell.state(0).remote, shell.state(0).path), (kDrive, 'Photos'));
    }, variant: shellPlatform);

    testWidgets('60 remotes scroll; the strip and the jobs stay', (t) async {
      final shell = await pumpLinux(
        t,
        overrides: [
          remotesProvider.overrideWith(
            (_) => [
              for (var i = 0; i < 60; i++)
                Remote(name: 'remote $i', type: 's3', fs: 'remote $i:'),
            ],
          ),
        ],
      );
      final menu = find.byTooltip('Main menu');
      final before = t.getRect(menu);
      await focus(t, 'All locations');
      await shell.press(_K.end);
      expect(focused(), 'Disk (X:)');
      expect(t.getRect(inSide('Disk (X:)')).bottom, lessThan(800));
      expect(t.getRect(menu), before);
      await shell.press(_K.arrowUp);
      expect(focused(), 'remote 59');
      await shell.press(_K.home);
      expect(focused(), 'All locations');
      expect(t.getRect(inSide('All locations')).top, greaterThan(46));
    }, variant: shellPlatform);
  });

  group('rows', () {
    testWidgets('a long name is whole, and the tooltip has the place', (
      t,
    ) async {
      final shell = await pumpLinux(t);
      const name = 'A very long name of a folder that nobody can read in full';
      pins(shell).add(_pin('Trips/$name'));
      await t.pumpAndSettle();
      final wide = find.byWidgetPredicate(
        (w) => w is LinuxSidebarRow && w.label == name,
      );
      final shown = t.renderObject<RenderOverflowName>(
        find.descendant(of: wide, matching: find.byType(OverflowName)),
      );
      expect(shown.lines.join(), name);
      expect(shown.inked.right, lessThanOrEqualTo(shown.size.width + 1));
      expect(find.byTooltip('work:Trips/$name'), findsOneWidget);
      expect(find.byTooltip(name), findsNothing, reason: 'not two at once');
    }, variant: shellPlatform);

    testWidgets('middle click and Ctrl+click open a tab behind', (t) async {
      final shell = await pumpLinux(t);
      WindowTabsState tabs() => shell.container.read(windowTabsProvider);
      await t.tap(inSide('box'), buttons: kTertiaryButton);
      await t.pumpAndSettle();
      expect((tabs().tabs.length, tabs().current), (2, 0));
      expect(tabs().tabs[1].label, 'box');
      await t.sendKeyDownEvent(_K.controlLeft);
      await t.tap(inSide('box'));
      await t.sendKeyUpEvent(_K.controlLeft);
      await t.pumpAndSettle();
      expect((tabs().tabs.length, tabs().current), (3, 0));
      expect(shell.state(0).remote, kDrive);
      await t.tap(inSide('box'));
      await t.pumpAndSettle();
      expect((tabs().tabs.length, shell.state(0).remote), (3, kBox));
    }, variant: shellPlatform);

    testWidgets('arrows, the menu key and Enter; Delete is not for them', (
      t,
    ) async {
      final shell = await pumpLinux(t);
      shell.pane(0).selectOnly('alpha.txt');
      await focus(t, 'work');
      await shell.press(_K.arrowUp);
      expect(focused(), 'box');
      await shell.press(_K.contextMenu);
      expect(find.text('Test connection'), findsOneWidget);
      await shell.press(_K.escape);
      expect(focused(), 'box');
      await shell.press(_K.delete);
      expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
      expect(shell.state(0).selected, {'alpha.txt'});
      final asked = shell.container.read(explorerFileAskProvider(0));
      await shell.press(_K.enter);
      expect(shell.state(0).remote, kBox);
      final ask = shell.container.read(explorerFileAskProvider(0));
      expect(ask, isNot(asked), reason: 'the files are to take the keyboard');
      expect(ask!.$1, ExplorerFileAsk.focus);
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('a sign-in that expired is marked until it lists again', (
      t,
    ) async {
      final client = _Remote()..expired = true;
      final shell = await pumpLinux(
        t,
        client: client,
        overrides: [remoteUsesSignInProvider.overrideWith((_, _) => true)],
      );
      expect(find.byType(LinuxSignInMark), findsNothing);
      await t.tap(inSide('box'));
      await t.pumpAndSettle();
      final mark = find.descendant(
        of: row('box'),
        matching: find.byType(LinuxSignInMark),
      );
      expect(mark, findsOneWidget);
      expect(rowOf(t, 'box').state, 'Needs a new sign-in');
      // It stays after going elsewhere, and says nothing of the others.
      await t.tap(inSide('work'));
      await t.pumpAndSettle();
      expect(find.byType(LinuxSignInMark), findsOneWidget);
      client.expired = false;
      await t.tap(inSide('box'));
      await t.pumpAndSettle();
      expect(shell.state(0).error, isNull);
      expect(find.byType(LinuxSignInMark), findsNothing);
    }, variant: shellPlatform);
  });

  group('unmount', () {
    Finder button() => find.byWidgetPredicate(
      (w) => w is LinuxRowButton && w.glyph.name == 'eject',
    );

    testWidgets('waits for uploads, says so, and can be called off', (t) async {
      final client = _Remote();
      final shell = await pumpLinux(t, client: client);
      expect(button(), findsNothing);
      client
        ..mounted = true
        ..waiting = 2;
      // As the dialog that mounts does, and then it is closed.
      shell.container.read(mountControllerProvider);
      await t.pump(const Duration(seconds: 3));
      AppCommands.addRemote.call(shell.scope());
      await t.pumpAndSettle();
      await shell.press(_K.escape);
      expect(button(), findsOneWidget);
      expect(
        find.ancestor(of: button(), matching: find.byType(LinuxSidebarRow)),
        findsOneWidget,
      );
      expect(find.byTooltip('Unmount X:'), findsOneWidget);

      await t.tap(button());
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(shell.container.read(unmountWaitsProvider), {'X:': 2});
      expect(find.byTooltip(RegExp('Waiting for 2 files')), findsOneWidget);
      expect(client.sent('mount/unmount'), isEmpty);
      // Pressed again it stays.
      await t.tap(button());
      await t.pump(kUnmountPoll * 2);
      client.waiting = 0;
      await t.pump(kUnmountPoll * 2);
      expect(client.sent('mount/unmount'), isEmpty);
      expect(client.mounted, isTrue);

      await t.tap(button());
      await t.pumpAndSettle();
      expect(client.sent('mount/unmount').single['mountPoint'], 'X:');
      expect(button(), findsNothing);
      expect(shell.state(0).remote, kDrive, reason: 'it was not opened');
      await t.pump(const Duration(seconds: 6));
    }, variant: shellPlatform);
  });

  group('drops', () {
    testWidgets('go into the place they are dropped on, and nowhere else', (
      t,
    ) async {
      final shell = await pumpLinux(t);
      pins(shell).add(_pin('Photos'));
      await shell.pane(0).goTo(kBox, '');
      await t.pumpAndSettle();
      final alpha = shell.state(0).entries.firstWhere((f) => !f.isDir);
      t
          .widget<NativePaneDropRegion>(
            find
                .descendant(
                  of: find.byWidget(area(t, 'Photos').widget),
                  matching: find.byType(NativePaneDropRegion),
                )
                .first,
          )
          .onDrop!(PaneDragData(kBox, '', [alpha]));
      await t.pumpAndSettle();
      final sent = shell.client.sent('operations/copyfile').single;
      expect((sent['srcFs'], sent['srcRemote']), ('box:', 'alpha.txt'));
      expect((sent['dstFs'], sent['dstRemote']), ('work:', 'Photos/alpha.txt'));
      expect(shell.client.writes, ['operations/copyfile']);
      await t.pump(const Duration(seconds: 2));
    }, variant: shellPlatform);

    testWidgets('what cannot take them turns pale', (t) async {
      final shell = await pumpLinux(t);
      pins(shell).add(_pin('Photos'));
      await t.pumpAndSettle();
      List<String> pale() => [
        for (final r in t.widgetList<LinuxSidebarRow>(
          find.byType(LinuxSidebarRow),
        ))
          if (r.pale) r.label,
      ];
      expect(pale(), isEmpty);
      hold(t, 'box', PaneDragData(kDrive, '', [_folder('Photos')]));
      await t.pump();
      // Not into itself, not where it is already.
      expect(pale(), ['All locations', 'Photos', 'work']);
      expect(find.text('Copy to box'), findsOneWidget);
      t
          .widget<LinuxPlaceDrop>(
            find.ancestor(
              of: inSide('box'),
              matching: find.byType(LinuxPlaceDrop),
            ),
          )
          .onLeft!();
      await t.pump(const Duration(milliseconds: 100));
      expect(pale(), isEmpty);
      await t.pump(const Duration(seconds: 2));
    }, variant: shellPlatform);

    testWidgets('held, it opens: a disk after half a second, a remote after '
        'a whole one, and what is open is not listed again', (t) async {
      final shell = await pumpLinux(t);
      final files = PaneDragData(kDrive, '', [_folder('Photos')]);
      final asked = shell.client.sent('operations/list').length;
      hold(t, 'work', files);
      await t.pump(const Duration(seconds: 2));
      expect(shell.client.sent('operations/list'), hasLength(asked));

      hold(t, 'box', files);
      await t.pump(const Duration(milliseconds: 900));
      expect(shell.state(0).remote, kDrive);
      expect(
        find.descendant(of: row('box'), matching: find.byType(LinuxRing)),
        findsOneWidget,
      );
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(shell.state(0).remote, kBox);

      hold(t, 'Disk (X:)', files);
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(shell.state(0).remote, kDisk.remote);
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);
  });

  group('bookmarks', () {
    /// The gaps, from the top down.
    List<LinuxPinGapState> gaps(WidgetTester t) {
      final all = t
          .stateList<LinuxPinGapState>(find.byType(LinuxPinGap))
          .toList();
      double top(State s) => (s.context.findRenderObject()! as RenderBox)
          .localToGlobal(Offset.zero)
          .dy;
      return all..sort((a, b) => top(a).compareTo(top(b)));
    }

    testWidgets('a folder dropped between two goes between them', (t) async {
      final shell = await pumpLinux(t);
      for (final p in ['c', 'a']) {
        pins(shell).add(_pin(p));
      }
      await t.pumpAndSettle();
      final all = shell.state(0).entries;
      final files = PaneDragData(kDrive, '', all);
      // The two lines and the room below. The gaps between bookmarks come with
      // a folder.
      expect(gaps(t), hasLength(3));
      gaps(t).first.over(files, const Offset(50, 150));
      await t.pump();
      expect(find.text('Add to Bookmarks'), findsOneWidget);
      expect(gaps(t), hasLength(6));
      gaps(t)[2].over(files, t.getTopLeft(row('c')));
      await t.pump();
      gaps(t)[2].drop(files);
      await t.pumpAndSettle();
      // The files among them are left alone.
      expect(pinned(shell), ['a', 'Photos', 'c']);
      expect(rows(t).sublist(1, 5), ['Projects', 'a', 'Photos', 'c']);
      expect(shell.client.writes, isEmpty);
      // At the end, one that is there already: it moves.
      gaps(t).last.drop(PaneDragData(kDrive, '', [_folder('a')]));
      await t.pumpAndSettle();
      expect(pinned(shell), ['Photos', 'c', 'a']);
      await t.pump(const Duration(seconds: 1));
    }, variant: shellPlatform);

    testWidgets('a file is not a bookmark', (t) async {
      final shell = await pumpLinux(t);
      final file = shell.state(0).entries.firstWhere((f) => !f.isDir);
      final files = PaneDragData(kDrive, '', [file]);
      gaps(t).last
        ..over(files, const Offset(50, 500))
        ..drop(files);
      await t.pump();
      expect(find.text('Add to Bookmarks'), findsNothing);
      expect(pinned(shell), isEmpty);
      await t.pump(const Duration(seconds: 1));
    }, variant: shellPlatform);

    testWidgets('they get another order, by hand and from the menu', (t) async {
      final shell = await pumpLinux(t);
      for (final p in ['c', 'b', 'a']) {
        pins(shell).add(_pin(p));
      }
      await t.pumpAndSettle();
      final mouse = await t.startGesture(
        t.getCenter(inSide('a')),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 0; i < 4; i++) {
        await mouse.moveBy(const Offset(0, 20));
        await t.pump();
      }
      await mouse.up();
      await t.pumpAndSettle();
      expect(pinned(shell), ['b', 'c', 'a']);
      expect(shell.state(0).path, '', reason: 'it was not opened');
      await t.tap(inSide('a'), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      await t.tap(find.text('Move up'));
      await t.pumpAndSettle();
      expect(pinned(shell), ['b', 'a', 'c']);
    }, variant: shellPlatform);
  });

  testWidgets('the main menu, in order, at its button', (t) async {
    final shell = await pumpLinux(t, prefs: {'advanced_mode': true});
    await t.tap(find.byTooltip('Main menu'));
    await t.pumpAndSettle();
    final button = t.widget<LinuxButton>(
      find.ancestor(
        of: find.byTooltip('Main menu'),
        matching: find.byType(LinuxButton),
      ),
    );
    expect(button.on, isTrue);
    final panel = t.widget<KitMenuPanel>(find.byType(KitMenuPanel));
    final labels = [
      for (final r in panel.level.rows)
        if (r is KitMenuItem) r.label else '|',
    ];
    expect(labels.first, 'New tab');
    expect(labels.where((l) => l == '|'), hasLength(5));
    final order = [
      for (final l in [
        'Encrypt',
        'Console in a new tab',
        'Saved tasks',
        'Split',
        'Settings',
      ])
        labels.indexWhere((x) => x.contains(l)),
    ];
    expect(order, isNot(contains(-1)), reason: '$labels');
    expect(order, [...order]..sort());
    await shell.press(_K.escape);
    expect(find.byType(KitMenuPanel), findsNothing);

    // (q) is the palette.
    final asked = shell.container.read(paletteRequestProvider);
    await t.tap(find.byTooltip('Go to a place or command'));
    await t.pumpAndSettle();
    expect(shell.container.read(paletteRequestProvider), asked + 1);
  }, variant: shellPlatform);

  testWidgets('the main menu has the console once, at every width', (t) async {
    final shell = await pumpLinux(t);
    for (final (width, label, tab) in [
      // The header has a button for the one below the files.
      (1280.0, 'Console in a new tab', true),
      (720.0, 'Console', false),
      (500.0, 'Console', true),
    ]) {
      await shell.resize(Size(width, 800));
      final before = shell.state(0).tabs.length;
      await t.tap(find.byTooltip('Main menu').hitTestable());
      await t.pumpAndSettle();
      final rows = find.descendant(
        of: find.byType(KitMenuPanel),
        matching: find.textContaining('Console'),
      );
      expect(rows, findsOneWidget, reason: '$width');
      expect(t.widget<Text>(rows).data, label, reason: '$width');
      await t.ensureVisible(rows);
      await t.tap(rows);
      await t.pumpAndSettle();
      expect(shell.state(0).activeIsConsole, tab, reason: '$width');
      expect(shell.state(0).consolePanel != null, !tab, reason: '$width');
      if (tab) {
        shell.pane(0).closeTab(shell.state(0).activeTab);
      } else {
        shell.pane(0).toggleConsole();
      }
      await t.pumpAndSettle();
      expect(shell.state(0).tabs.length, before);
    }
  }, variant: shellPlatform);

  testWidgets('the edge: dragged within its limits, by keys, and back', (
    t,
  ) async {
    final shell = await pumpLinux(t);
    double wide() => t.getSize(find.byType(LinuxSidebar)).width;
    Offset edge() => Offset(wide() - 3, 500);
    expect(wide(), 256);
    Future<void> drag(double by) async {
      await t.dragFrom(edge(), Offset(by, 0), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
    }

    await drag(-40);
    expect(wide(), 216);
    await drag(300);
    expect(wide(), 420);
    await drag(-400);
    expect(wide(), 180);
    expect(shell.container.read(sidebarWidthProvider), 180);
    await t.tapAt(edge());
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(edge());
    await t.pumpAndSettle();
    expect(wide(), 256);
    await shell.resize(const Size(1000, 700));
    expect(wide(), 200);
  }, variant: shellPlatform);

  testWidgets('large text', (t) async {
    final shell = await pumpLinux(
      t,
      textScale: 2,
      size: const Size(1000, 700),
      client: _Remote()..mounted = true,
    );
    // The test font is twice as wide as a real one, which Airclone's own shell,
    // there for a moment, has no room for.
    t.takeException();
    await shell.press(_K.f9);
    pins(shell).add(_pin('Photos'));
    shell.container.read(mountControllerProvider);
    await t.pump(const Duration(seconds: 3));
    await shell.press(_K.f9);
    expect(t.takeException(), isNull);
    expect(
      t.getSize(find.byType(LinuxSidebarRow).first).height,
      greaterThan(50),
    );
    expect(find.byType(LinuxJobsRow), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('from right to left', (t) async {
    final shell = await pumpLinux(t);
    pins(shell).add(_pin('Photos'));
    await shell.press(_K.f9);
    final entry = OverlayEntry(
      builder: (_) => const Directionality(
        textDirection: TextDirection.rtl,
        child: Align(
          alignment: Alignment.centerRight,
          child: LinuxSidebar(width: 256),
        ),
      ),
    );
    Overlay.of(shell.scope().context, rootOverlay: true).insert(entry);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final at = t.getRect(row('work'));
    expect(t.getRect(inSide('work')).right, at.right - 44);
    final menu = find.descendant(
      of: find.byType(LinuxSidebar),
      matching: find.byTooltip('Main menu'),
    );
    expect(t.getCenter(menu).dx, lessThan(1100));
    // The edge is on the other side.
    await t.dragFrom(
      const Offset(1280 - 256 + 3, 500),
      const Offset(40, 0),
      kind: PointerDeviceKind.mouse,
    );
    expect(shell.container.read(sidebarWidthProvider), 216);
    entry.remove();
    await t.pumpAndSettle();
  }, variant: shellPlatform);
}

class _None extends UserLocations {
  @override
  List<LocalLocation> build() => const [];
}

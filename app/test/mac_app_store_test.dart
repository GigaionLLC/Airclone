/// The macOS Style layout as the Mac App Store has it: by which names, and in a
/// sandbox, where only the folders that the user added can be read.
///
/// Meant to pass in each of the four builds:
///
///     flutter test test/mac_app_store_test.dart
///     flutter test --dart-define=AIRCLONE_MAS=true test/mac_app_store_test.dart
///     flutter test --dart-define=AIRCLONE_MAS_WEB=true test/mac_app_store_test.dart
///     flutter test --dart-define=AIRCLONE_IOS_STORE=true test/mac_app_store_test.dart
///
/// The sandbox itself needs a Mac. Here it is what the app is told about it.
library;

import 'dart:io' show Directory, File;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/closed_folder.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/mac_bookmarks.dart';
import 'package:airclone/src/state/mount_policy.dart';
import 'package:airclone/src/state/native_actions_policy.dart';
import 'package:airclone/src/state/serve_policy.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/icons/app_icon.dart';
import 'package:airclone/src/ui/layout_kit/address.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/folder_failed.dart';
import 'package:airclone/src/ui/layout_kit/menu.dart';
import 'package:airclone/src/ui/licenses.dart';
import 'package:airclone/src/ui/look_intro.dart';
import 'package:airclone/src/ui/mac/mac_compact_browse.dart';
import 'package:airclone/src/ui/mac/mac_menus.dart';
import 'package:airclone/src/ui/mac/mac_shell.dart';
import 'package:airclone/src/ui/mac/mac_sidebar.dart';
import 'package:airclone/src/ui/mac/mac_sidebar_sections.dart'
    show kMacAddFolder;
import 'package:airclone/src/ui/mac/mac_start_page.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/mac_rig.dart';
import 'support/shell_harness.dart';
import 'support/side_rig.dart';

const _style = 'macOS Style';

/// Folders of this computer, as a new user of the sandboxed app has them.
class _NoFolders extends UserLocations {
  @override
  List<LocalLocation> build() => const [];
}

/// What the sandbox forbids or hides, on a computer that has none.
final _sandbox = [
  foldersNeedGrantProvider.overrideWithValue(true),
  mountEnabledProvider.overrideWithValue(false),
  serveEnabledProvider.overrideWithValue(false),
  drivesProvider.overrideWithValue(const []),
  userLocationsProvider.overrideWith(_NoFolders.new),
];

/// An engine as rclone is over a folder that macOS keeps closed: no files, and no
/// word about why.
ShellClient _silent() => ShellClient()..folders = {'': []};

/// Every text on the screen, the ones out of sight included.
List<String> _texts(WidgetTester t) => [
  for (final w in t.widgetList<Text>(find.byType(Text, skipOffstage: false)))
    w.data ?? w.textSpan?.toPlainText() ?? '',
];

/// The words of every row of every menu, with what is behind them.
Set<String> _menuWords(CommandScope s) {
  final words = <String>{};
  void walk(List<KitMenuEntry> rows) {
    for (final row in rows.whereType<KitMenuItem>()) {
      words.add(row.label);
      if (row.children case final more?) walk(more());
    }
  }

  for (final menu in MacMenu.values) {
    if (menu == MacMenu.place) continue;
    walk(macMenuRows(s, macMenuGroups(menu)));
  }
  return words;
}

void main() {
  final row = kLookRows.singleWhere((r) => r.layout == AppLayout.mac);

  group('the name', () {
    test('in the Mac App Store it is only "$_style"', () {
      final words = [
        row.fullName,
        row.sentence,
        ?row.phoneSentence,
        ?row.tvSentence,
        lookName(row.look),
      ];
      if (kInMacAppStore) {
        expect(row.fullName, _style);
        expect(row.modelledOn, isNull);
        for (final text in words) {
          expect(text.toLowerCase(), isNot(contains('finder')));
          expect(text.toLowerCase(), isNot(contains('like')));
        }
      } else {
        expect(row.fullName, '$_style (like Finder)');
        expect(
          row.sentence,
          'Arranged like it, with folders side by side in columns.',
        );
      }
      expect(row.isRetired, isFalse);
      expect(row.suggestedOn, isEmpty, reason: 'nobody is given it unasked');
    });

    test('the page of licenses compares no style with a program there', () {
      expect(
        kAppLegalese,
        kInMacAppStore ? isNot(contains('modelled')) : contains('modelled'),
      );
      expect(kAppLegalese, contains('not made by, or connected with,'));
    });

    test('nothing else in the app says "Finder"', () {
      final says = <String>[
        for (final f in Directory('lib').listSync(recursive: true))
          if (f is File && f.path.endsWith('.dart'))
            for (final line in f.readAsLinesSync())
              if (line.contains('Finder') && !line.trim().startsWith('//'))
                '${f.uri.pathSegments.last}: ${line.trim()}',
      ];
      expect(
        says,
        unorderedEquals([
          // Not in the Mac App Store.
          "look_intro.dart: modelledOn: kInMacAppStore ? null : 'Finder',",
          // The name of a command that a sandboxed app has not got.
          "app_commands.dart: TargetPlatform.macOS => 'Show in Finder',",
          // A group of the side bar that a sandboxed app has not got.
          "mac_side.dart: SideBarGroup.explorer: 'From Finder',",
          "explorer_places.dart: ? 'From Finder'",
        ]),
      );
    });
  });

  testWidgets('the page with the looks and Settings offer it by that name', (
    t,
  ) async {
    await pumpApp(t, prefs: const {'layout_desktop': 'explorer'});
    await t.pumpAndSettle();
    final home = t.element(find.byType(HomeScreen));
    showLookIntro(home, LookIntroReason.settings).ignore();
    await t.pumpAndSettle();
    expect(
      _texts(t).where((s) => s == _style),
      hasLength(kMacLayoutInBuild ? 1 : 0),
    );
    // The names of the others stay.
    expect(find.text('Like Windows Explorer'), findsOneWidget);
    expect(find.text('Like Nautilus'), findsOneWidget);
    final named = _texts(t).where((s) => s.contains('Finder'));
    expect(named, kMacLayoutInBuild && !kInMacAppStore ? isNotEmpty : isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();

    showSettingsDialog(home);
    await t.pumpAndSettle();
    final offered = [
      for (final i
          in t
              .widget<DropdownButton<Look>>(find.byType(DropdownButton<Look>))
              .items!)
        (i.child as Text).data!,
    ];
    expect(offered, [
      'Windows Style (like Windows Explorer)',
      if (kMacLayoutInBuild) row.fullName,
      'Linux Style (like Nautilus)',
    ]);
  }, variant: shellPlatform);

  group('what is not there', () {
    test('the app itself: no programs, mounts or servers', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      if (kMacAppStoreBuild) {
        expect(c.read(revealEnabledProvider), isFalse);
        expect(c.read(archiveEnabledProvider), isFalse);
      }
      // In its Web UI neither: the engine there is the one of the app.
      if (kInMacAppStore) {
        expect(c.read(mountEnabledProvider), isFalse);
        expect(c.read(serveEnabledProvider), isFalse);
      }
      // What a browser would get wrong with the flag of the app.
      if (kMacAppStoreWebUi && !kMacAppStoreBuild) {
        expect(configMustBeAppPrivateHere, isFalse);
      }
    });

    test('a folder is added again: the new grant counts', () async {
      SharedPreferences.setMockInitialValues(const {});
      final c = ProviderContainer(
        overrides: [userLocationsProvider.overrideWith(_NoFolders.new)],
      );
      addTearDown(c.dispose);
      final places = c.read(userLocationsProvider.notifier);
      places.addFolder('/Users/me/Work', bookmark: 'old');
      places.addFolder('/Users/me/Work', bookmark: 'new');
      final now = c.read(userLocationsProvider).single;
      expect((now.remote.fs, now.bookmark), ('/Users/me/Work/', 'new'));
      await pumpEventQueue();
      final stored = await SharedPreferences.getInstance();
      expect(stored.getString('user_locations'), contains('"new"'));
    });

    test('a folder that macOS keeps closed says what to do', () {
      String why({required bool needsGrant}) => folderFailureReason(
        // From `closed_folder.dart`: rclone itself says nothing.
        'open /Users/me/Work: operation not permitted',
        remote: 'Work',
        isLocal: true,
        atTop: true,
        needsGrant: needsGrant,
      );
      expect(why(needsGrant: true), contains('Add the folder again'));
      expect(
        why(needsGrant: false),
        contains(kMacAppStoreWebUi ? 'added in the app' : 'permission'),
      );
    });

    test('a path that is in no added folder', () {
      const work = Remote(
        name: 'Work',
        type: 'local',
        fs: '/Users/me/Work/',
        isLocal: true,
      );
      TypedAddress read(String typed, Remote? from) => readAddress(
        typed,
        current: from,
        places: const [work, kDrive],
        onlyAdded: true,
      );
      for (final from in [null, work]) {
        for (final typed in ['/Users/me/Downloads', '/', '~/Downloads', '~']) {
          final to = read(typed, from);
          expect(to.remote, isNull, reason: typed);
          expect(to.problem, contains('only folders that you added'));
        }
        final inside = read('/Users/me/Work/2026', from);
        expect((inside.remote, inside.path), (work, '2026'));
      }
      // Counted from the open folder, and from the top of a cloud, as before.
      expect(read('2026', work).path, '2026');
      expect(read('/Photos', kDrive).remote, kDrive);
    });
  });

  if (!kMacLayoutInBuild) return;

  testWidgets('menus have nothing that the sandbox forbids', (t) async {
    final shell = await pumpMac(t, open: kLocation.remote, overrides: _sandbox);
    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    final words = _menuWords(shell.scope());
    expect(words, contains('Get Info'));
    expect(words, contains('Add Folder to Sidebar\u2026'));
    // The system opens it, which a sandboxed app may ask for.
    expect(words, contains('Open with Default App'));
    final forbidden = [
      RegExp('Mount|Eject'),
      RegExp('Serve'),
      if (kMacAppStoreBuild) ...[
        RegExp('Compress|Extract|List Contents'),
        RegExp('Finder|File Manager|File Explorer'),
      ],
    ];
    for (final what in forbidden) {
      expect(words.where(what.hasMatch), isEmpty, reason: what.pattern);
    }
    // Nor by a key or in the list of commands.
    for (final c in AppCommands.all) {
      if (const {'mount', 'serve'}.contains(c.id) ||
          kMacAppStoreBuild &&
              const {
                ...{'reveal', 'compress', 'extractHere', 'extractTo'},
                'listArchive',
              }.contains(c.id)) {
        expect(c.applies(shell.scope()), isFalse, reason: c.id);
      }
    }
  }, variant: shellPlatform);

  for (final view in ['icons', 'columns']) {
    testWidgets('a folder that macOS closed is not called empty: $view', (
      t,
    ) async {
      const channel = MethodChannel('airclone/native');
      final asked = <String>[];
      debugBookmarksRequired = true;
      addTearDown(() => debugBookmarksRequired = null);
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        asked.add(call.method);
        return switch (call.method) {
          'grantFolder' || 'resolveBookmark' => const {
            'path': '/p',
            'bookmark': 'new',
            'isStale': false,
          },
          'startAccess' => true,
          _ => null,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final client = _silent();
      final shell = await pumpMac(
        t,
        open: null,
        client: client,
        overrides: [
          ..._sandbox,
          closedFolderCheckProvider.overrideWithValue(
            ClosedFolderCheck(
              on: true,
              probe: (folder) async => asked.contains('startAccess')
                  ? null
                  : 'open $folder: operation not permitted',
            ),
          ),
        ],
      );
      final command = view == 'icons'
          ? AppCommands.viewIcons
          : AppCommands.viewColumns;
      command.call(shell.scope());
      await shell.pane(0).open(kLocation.remote);
      await t.pumpAndSettle();
      expect(find.text('Empty folder'), findsNothing);
      expect(find.text('Cannot show Projects'), findsOneWidget);
      expect(find.textContaining('Add the folder again to'), findsOneWidget);

      await t.tap(find.text('Add the folder again\u2026'));
      await t.pumpAndSettle();
      expect(asked, contains('grantFolder'));
      expect(
        shell.container.read(userLocationsProvider).single.bookmark,
        'new',
      );
      // Open now, and really empty.
      expect(find.text('Empty folder'), findsOneWidget);
    }, variant: shellPlatform);
  }

  testWidgets('without a folder of this computer it says how to add one', (
    t,
  ) async {
    final shell = await pumpMac(t, open: null, overrides: _sandbox);
    Finder add(Type part) => find.descendant(
      of: find.byType(part),
      matching: find.text('Add a folder\u2026'),
    );
    expect(add(MacSidebar), findsOneWidget);
    expect(add(MacStartPage), findsOneWidget);
    expect(
      find.text('Airclone opens only the folders that you add.'),
      findsOneWidget,
    );
    // No disk stands there that nobody could open.
    expect(find.text('Locations'), findsNothing);
    // In a narrow window too.
    await shell.resize(const Size(420, 800));
    expect(add(MacCompactBrowse), findsOneWidget);
    expect(t.takeException(), isNull);
    // Cloud can go above that group, which has nothing but this row.
    double y(String title) => t.getTopLeft(find.text(title)).dy;
    expect(y('Favorites'), lessThan(y('Cloud')));
    await t.tap(find.text('box'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Move the group'));
    await t.pumpAndSettle();
    await t.tap(find.text('Move up').last);
    await t.pumpAndSettle();
    expect(y('Cloud'), lessThan(y('Favorites')));
  }, variant: shellPlatform);

  testWidgets('that row belongs to Favorites, wherever that group is', (
    t,
  ) async {
    final rig = SideRig(t, await pumpMac(t, overrides: _sandbox));
    final add = find.descendant(
      of: rig.list,
      matching: find.text(kMacAddFolder),
    );
    double y(Finder f) => t.getCenter(f).dy;
    // A drop on it pins a folder, so nothing else says how to do that.
    expect(find.text('Drag a folder here to pin it'), findsNothing);
    await rig.drop(boxDrag(['a']), rig.room.first);
    await rig.drop(boxDrag(['b']), rig.room.first);
    expect(rig.pinned, ['a', 'b']);
    expect(y(rig.row('b')), lessThan(y(add)));
    expect(y(add), lessThan(y(rig.row('[clouds]'))));

    await rig.drag(rig.row('[pins]'), rig.row('work'), At.bottom);
    expect(rig.rows, ['[clouds]', 'box', 'work', '[pins]', 'a', 'b']);
    expect(y(rig.row('b')), lessThan(y(add)));
    // The keys go over it too.
    await t.tap(find.descendant(of: rig.list, matching: find.text('Cloud')));
    await t.pumpAndSettle();
    expect(rig.rows, ['[clouds]', '[pins]', 'a', 'b']);
    await t.tap(
      find.descendant(of: rig.list, matching: find.text('Favorites')),
    );
    await t.pumpAndSettle();
    expect(add, findsNothing);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('a folder of the Mac cannot be pinned by a drop: what to use', (
    t,
  ) async {
    debugBookmarksRequired = true;
    addTearDown(() => debugBookmarksRequired = null);
    final rig = SideRig(t, await pumpMac(t, overrides: _sandbox));
    KitOutsideDrag.instance.hasFolders = true;
    addTearDown(() => KitOutsideDrag.instance.hasFolders = null);
    await rig.hold(null, rig.room.first);
    final says = rig.said.single;
    final named = RegExp('“(.+?)” under “(.+?)”').firstMatch(says)!;
    for (final n in [1, 2]) {
      expect(
        find.descendant(of: rig.list, matching: find.text(named[n]!)),
        findsOneWidget,
        reason: says,
      );
    }
    expect(rig.takes(rig.room.first), isFalse);
  }, variant: shellPlatform);

  testWidgets('the name and the icon of the app on top of the side bar', (
    t,
  ) async {
    final shell = await pumpMac(t, overrides: _sandbox, textScale: 1);
    final name = find.descendant(
      of: find.byType(MacSidebar),
      matching: find.text('Airclone'),
    );
    final here = kInMacAppStore ? findsOneWidget : findsNothing;
    expect(name, here);
    expect(find.byType(AircloneIcon), here);
    if (!kInMacAppStore) return;
    for (final width in [
      MacSizes.sidebarMinWidth,
      MacSizes.sidebarWidth,
      MacSizes.sidebarMaxWidth,
    ]) {
      shell.container.read(sidebarWidthProvider.notifier).state = width;
      for (final scale in [1.0, 3.0]) {
        t.platformDispatcher.textScaleFactorTestValue = scale;
        await t.pumpAndSettle();
        final bar = t.getRect(find.byType(MacSidebar));
        final icon = t.getRect(find.byType(AircloneIcon));
        final text = t.getRect(name);
        expect(icon.center.dx, bar.left + MacSizes.sidebarIconCenter);
        expect(text.left, greaterThan(icon.right));
        expect(text.right, lessThanOrEqualTo(bar.right), reason: '$width');
        expect(text.center.dy, closeTo(icon.center.dy, 1));
        expect(t.takeException(), isNull);
      }
    }
    t.platformDispatcher.clearTextScaleFactorTestValue();
    // Over the files, in a smaller window, as well.
    await shell.resize(const Size(800, 700));
    expect(name, findsNothing);
    AppCommands.navPane.call(shell.scope());
    await t.pumpAndSettle();
    expect(name, findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('elsewhere that row is not there', (t) async {
    await pumpMac(t, open: null);
    expect(find.text('Add a folder\u2026'), findsNothing);
    expect(find.text('Locations'), findsWidgets);
  }, variant: shellPlatform);

  testWidgets('Go to Folder explains a path it may not open', (t) async {
    final shell = await pumpMac(t, overrides: _sandbox, open: null);
    AppCommands.goToFolder.call(shell.scope());
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, '/Users/me/Downloads');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.textContaining('only folders that you added'), findsOneWidget);
    expect(shell.state(0).remote, isNull);
  }, variant: shellPlatform);

  testWidgets('a narrow window without a camera says so', (t) async {
    await pumpMac(t, open: null, size: const Size(420, 800));
    await t.tap(find.bySemanticsLabel('More').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Import with a QR code\u2026'));
    await t.pumpAndSettle();
    expect(find.text('QR import needs a camera'), findsOneWidget);
    expect(find.byType(MacShell, skipOffstage: false), findsOneWidget);
  }, variant: shellPlatform);
}

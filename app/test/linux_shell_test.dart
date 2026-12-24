/// The frame of the Linux Style layout with its parts, its menus, and that a
/// delete there takes what is selected in the folder that is open.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/state/linux_options.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/thumbnail_commands.dart';
import 'package:airclone/src/ui/icons/command_glyphs.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/linux/linux_bubble.dart';
import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:airclone/src/ui/linux/linux_header.dart';
import 'package:airclone/src/ui/linux/linux_menus.dart';
import 'package:airclone/src/ui/linux/linux_narrow_shell.dart';
import 'package:airclone/src/ui/linux/linux_path_field.dart';
import 'package:airclone/src/ui/linux/linux_pattern_dialog.dart';
import 'package:airclone/src/ui/linux/linux_pill.dart';
import 'package:airclone/src/ui/linux/linux_places_page.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone/src/ui/linux/linux_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 2048,
};

/// Folders between files, and hidden ones.
ShellClient _mixed() => ShellClient()
  ..folders = {
    '': [
      _entry('Beach', dir: true),
      _entry('Work', dir: true),
      _entry('.config', dir: true),
      _entry('.profile'),
      _entry('apple.txt'),
      _entry('coast.jpg'),
      _entry('zebra.pdf'),
    ],
    'Beach': [_entry('Beach/apple.txt'), _entry('Beach/tent.txt')],
    'Dots': [_entry('Dots/.a'), _entry('Dots/.b')],
  };

/// What was asked to be deleted, by what it is and where.
List<String> _deleted(ShellClient c) => [
  for (final (method, p) in c.calls)
    if (method == 'operations/deletefile' || method == 'operations/purge')
      '${method.split('/').last} ${p['fs']}${p['remote']}',
]..sort();

/// Says yes to the question, by its button.
Future<void> _sayYes(WidgetTester t) async {
  await t.pumpAndSettle();
  await t.tap(find.widgetWithText(FilledButton, 'Delete').last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('the frame: every part is there, in its place', (t) async {
    final shell = await pumpLinux(t);
    final side = t.getRect(find.byType(LinuxSidebar));
    expect((side.left, side.top, side.width, side.height), (0, 0, 256, 800));
    final header = t.getRect(find.byType(LinuxHeader));
    expect((header.left, header.top, header.height), (257, 0, 46));
    expect(find.byType(LinuxFileArea), findsOneWidget);
    expect(t.getSize(find.byType(LinuxTabs)).height, 0);
    expect(t.getSize(find.byType(LinuxPill)), Size.zero);

    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    expect(find.text('"alpha.txt" selected (2.0 KB)'), findsOneWidget);
    final pill = t.getRect(find.byType(LinuxPill));
    expect((pill.right, pill.bottom), (1276, 796));

    await shell.press(_K.keyT, ctrl: true);
    expect(t.getSize(find.byType(LinuxTabs)).height, 40);
    await shell.press(_K.f9);
    expect(find.byType(LinuxSidebar), findsNothing);
    expect(t.getRect(find.byType(LinuxHeader)).left, 0);
    await shell.press(_K.f9);
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    expect(find.byType(LinuxPlacesPage), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('it fits from 683 wide with large text, and is narrow below', (
    t,
  ) async {
    // As wide as real letters at 200%: see `pumpLinux`.
    final shell = await pumpLinux(t, textScale: 1);
    for (final size in const [
      Size(683, 480),
      Size(960, 600),
      Size(1600, 900),
    ]) {
      await shell.resize(size);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: '$size');
      expect(find.byType(LinuxHeader), findsOneWidget, reason: '$size');
    }
    await shell.resize(const Size(600, 800));
    await t.pumpAndSettle();
    expect(find.byType(LinuxNarrowShell), findsOneWidget);
    // Out of it only with some room to spare.
    await shell.resize(const Size(698, 800));
    await t.pumpAndSettle();
    expect(find.byType(LinuxNarrowShell), findsOneWidget);
    await shell.resize(const Size(720, 800));
    await t.pumpAndSettle();
    expect(find.byType(LinuxNarrowShell), findsNothing);
    expect(find.byType(LinuxHeader), findsOneWidget);
    expect(shell.state(0).remote, kDrive);
  }, variant: shellPlatform);

  testWidgets('a split shows both sides where there is room', (t) async {
    final shell = await pumpLinux(t);
    AppCommands.splitView.call(shell.scope());
    await shell.pane(1).open(kDrive);
    await t.pumpAndSettle();
    expect(find.byType(LinuxFileArea), findsNWidgets(2));
    // Too narrow for them beside each other, and too low for one above the other.
    await shell.resize(const Size(560, 300));
    await t.pumpAndSettle();
    expect(find.byType(LinuxFileArea), findsOneWidget);
    expect(shell.container.read(singlePaneProvider), isFalse);
    await shell.resize(const Size(1280, 800));
    await t.pumpAndSettle();
    expect(find.byType(LinuxFileArea), findsNWidgets(2));
  }, variant: shellPlatform);

  testWidgets('the header is about the active side of a split', (t) async {
    final client = _mixed();
    final shell = await pumpLinux(t, client: client);
    AppCommands.splitView.call(shell.scope());
    await shell.pane(1).open(kDrive);
    await shell.pane(1).navigateTo('Beach');
    await t.pumpAndSettle();
    Finder part(String name) => find.descendant(
      of: find.byType(LinuxPathField),
      matching: find.text(name),
    );
    shell.set(activePaneProvider, 0);
    await t.pumpAndSettle();
    expect(part('Beach'), findsNothing);
    shell.set(activePaneProvider, 1);
    await t.pumpAndSettle();
    expect(part('Beach'), findsOneWidget);
    await t.tap(part('work'));
    await t.pumpAndSettle();
    expect((shell.state(0).path, shell.state(1).path), ('', ''));
    // A letter searches there too, and only there.
    await t.sendKeyEvent(_K.keyZ, character: 'z');
    await t.pumpAndSettle();
    expect((shell.state(0).filter, shell.state(1).filter), ('', 'z'));
  }, variant: shellPlatform);

  testWidgets('F6 goes round header, side bar and files', (t) async {
    final shell = await pumpLinux(t);
    final seen = <Type>[];
    for (var i = 0; i < 6; i++) {
      await shell.press(_K.f6);
      final at = FocusManager.instance.primaryFocus!.context!;
      bool within<T extends Widget>() =>
          at.findAncestorWidgetOfExactType<T>() != null;
      seen.add(
        within<LinuxSidebar>()
            ? LinuxSidebar
            : within<LinuxHeader>()
            ? LinuxHeader
            : LinuxFileArea,
      );
    }
    expect(seen.take(3).toSet(), hasLength(3));
    expect(seen.skip(3), seen.take(3));
  }, variant: shellPlatform);

  testWidgets('the details get wider at their edge, within limits', (t) async {
    final shell = await pumpLinux(t);
    AppCommands.details.call(shell.scope());
    await t.pumpAndSettle();
    final panel = find.byType(InspectorPanel);
    expect(t.getSize(panel).width, 300);
    final edge = t.getTopLeft(panel) + const Offset(3, 300);
    await t.dragFrom(edge, const Offset(-80, 0), touchSlopX: 0);
    await t.pumpAndSettle();
    expect(t.getSize(panel).width, 380);
    await t.dragFrom(
      t.getTopLeft(panel) + const Offset(3, 300),
      const Offset(300, 0),
      touchSlopX: 0,
    );
    await t.pumpAndSettle();
    expect(t.getSize(panel).width, 220);
  }, variant: shellPlatform);

  group('delete', () {
    testWidgets('hidden files off: Select all takes none of them', (t) async {
      final client = _mixed();
      final shell = await pumpLinux(t, client: client);
      MoreCommands.hiddenItems.call(shell.scope());
      await t.pumpAndSettle();
      expect(MoreCommands.hiddenItems.label(shell.scope()), contains('2 here'));
      await shell.press(_K.keyA, ctrl: true);
      await shell.press(_K.delete);
      expect(_deleted(client), isEmpty);
      await _sayYes(t);
      expect(_deleted(client), [
        'deletefile work:apple.txt',
        'deletefile work:coast.jpg',
        'deletefile work:zebra.pdf',
        'purge work:Beach',
        'purge work:Work',
      ]);
    }, variant: shellPlatform);

    testWidgets('in a folder open in place: the file there, not its twin', (
      t,
    ) async {
      final client = _mixed();
      final shell = await pumpLinux(t, client: client);
      shell.container
          .read(linuxOptionsProvider.notifier)
          .change((o) => o.copyWith(foldersOpen: true));
      await t.pumpAndSettle();
      await shell.pane(0).expandNode('Beach');
      shell.pane(0).selectTreeOnly('Beach/apple.txt');
      await t.pumpAndSettle();
      await shell.press(_K.delete);
      await _sayYes(t);
      expect(_deleted(client), ['deletefile work:Beach/apple.txt']);
    }, variant: shellPlatform);

    testWidgets('not with the keyboard on a place', (t) async {
      final client = _mixed();
      final shell = await pumpLinux(t, client: client);
      shell.pane(0).selectOnly('apple.txt');
      await t.pumpAndSettle();
      final row = find.descendant(
        of: find.byType(LinuxSidebar),
        matching: find.text('box'),
      );
      Focus.of(t.element(row)).requestFocus();
      await t.pumpAndSettle();
      await shell.press(_K.delete);
      expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
      expect(_deleted(client), isEmpty);
    }, variant: shellPlatform);

    testWidgets('by pattern: only what is on the screen', (t) async {
      final client = _mixed();
      final shell = await pumpLinux(t, client: client);
      final pane = shell.pane(0);
      expect(linuxSelectMatching(pane, shell.state(0), '*p*'), 4);
      expect(shell.state(0).selected, {
        '.profile',
        'apple.txt',
        'coast.jpg',
        'zebra.pdf',
      });
      shell.container
          .read(layoutOptionsProvider.notifier)
          .change((o) => o.copyWith(hiddenItems: false));
      await t.pumpAndSettle();
      expect(linuxSelectMatching(pane, shell.state(0), '*'), 5);
      expect(shell.state(0).selected, isNot(contains('.profile')));
      expect(linuxSelectMatching(pane, shell.state(0), 'nothing'), 0);
      expect(shell.state(0).hasSelection, isFalse);
    }, variant: shellPlatform);
  });

  testWidgets('a folder with nothing but hidden files says so', (t) async {
    final shell = await pumpLinux(t, client: _mixed());
    shell.container
        .read(layoutOptionsProvider.notifier)
        .change((o) => o.copyWith(hiddenItems: false));
    await shell.pane(0).navigateTo('Dots');
    await t.pumpAndSettle();
    expect(find.text('2 hidden files'), findsOneWidget);
    await t.tap(find.text('Show hidden files'));
    await t.pumpAndSettle();
    expect(find.text('.a'), findsOneWidget);
  }, variant: shellPlatform);

  group('menus', () {
    testWidgets('F10: the open folder, whatever is selected', (t) async {
      final shell = await pumpLinux(t);
      await shell.pane(0).navigateTo('Photos');
      shell.pane(0).selectOnly('one.txt');
      await t.pumpAndSettle();
      await shell.press(_K.f10);
      final rows = [
        for (final p in t.widgetList<KitMenuPanel>(find.byType(KitMenuPanel)))
          for (final r in p.level.rows.whereType<KitMenuItem>()) r.label,
      ];
      expect(rows, containsAll(['Refresh', 'Pin to Bookmarks', 'Properties']));
      expect(rows, isNot(contains('Delete\u2026')));
      expect(
        rows.indexOf('New') < rows.indexOf('Refresh') &&
            rows.indexOf('Refresh') < rows.indexOf('Properties'),
        isTrue,
      );
    }, variant: shellPlatform);

    testWidgets('a submenu takes the place of its menu, with a way back', (
      t,
    ) async {
      final shell = await pumpLinux(t);
      await shell.press(_K.f10);
      KitMenuPanel panel() => t.widget(find.byType(KitMenuPanel));
      List<String> rows() => [
        for (final r in panel().level.rows.whereType<KitMenuItem>()) r.label,
      ];
      final first = rows();
      Offset at() {
        final menu = t.getRect(find.byKey(panel().level.panelKey));
        return Offset(menu.center.dx, menu.top);
      }

      final before = at();
      await t.tap(find.text('New'));
      await t.pumpAndSettle();
      // One menu, not two beside each other, where the first one was.
      expect(find.byType(KitMenuPanel), findsOneWidget);
      expect(rows().take(2), ['New', 'Folder']);
      // Both are centered on the button, whichever is the wider one.
      expect(at(), before);
      await t.tap(find.text('New'));
      await t.pumpAndSettle();
      expect(rows(), first);

      // The same by keys: into it past the way back, out, and closed.
      await shell.press(_K.arrowDown);
      while (panel().level.item(panel().level.cursor!)!.label != 'New') {
        await shell.press(_K.arrowDown);
      }
      await shell.press(_K.arrowRight);
      expect(panel().level.item(panel().level.cursor!)!.label, 'Folder');
      await shell.press(_K.arrowLeft);
      expect(panel().level.item(panel().level.cursor!)!.label, 'New');
      await shell.press(_K.escape);
      expect(find.byType(KitMenuPanel), findsNothing);
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('its target stays when the selection changes meanwhile', (
      t,
    ) async {
      final shell = await pumpLinux(t);
      shell.pane(0).selectOnly('alpha.txt');
      final s = shell.scope();
      final rows = linuxMenuRows(s, linuxMenuGroups(LinuxMenu.item));
      shell.pane(0).selectOnly('beta.txt');
      rows
          .whereType<KitMenuItem>()
          .firstWhere((r) => r.label == 'Delete\u2026')
          .onSelected!();
      await _sayYes(t);
      expect(_deleted(shell.client), ['deletefile work:alpha.txt']);
    }, variant: shellPlatform);

    testWidgets('every command there is has a place, or a reason', (t) async {
      final shell = await pumpLinux(t, prefs: {'advanced_mode': true});
      shell.pane(0).toggleSelect('alpha.txt');
      final s = shell.scope();
      final reached = <AppCommand>{};
      // The console has rows of its own there, by the size of the window.
      bool has(AppCommand c) => reached.any((r) => r.id == c.id);
      void walk(AppCommand c) {
        if (reached.add(c)) c.children?.call(s).expand((g) => g).forEach(walk);
      }

      for (final m in LinuxMenu.values) {
        linuxMenuGroups(m).expand((g) => g).forEach(walk);
      }
      final elsewhere = {
        // Buttons and fields.
        AppCommands.back, AppCommands.forward, AppCommands.view,
        AppCommands.viewIcons, AppCommands.viewFolders,
        AppCommands.search, AppCommands.searchSubfolders,
        MoreCommands.iconsLarger, MoreCommands.iconsSmaller,
        MoreCommands.folderMenu, MoreCommands.goHome,
        // Keys, or the same as something that is in a menu.
        AppCommands.openItem, AppCommands.goToFolder, AppCommands.properties,
        AppCommands.nextTab, AppCommands.previousTab,
        // Shift+Delete, beside Delete.
        AppCommands.deleteForGood,
        // At the end of the list of transfers: "Show all".
        AppCommands.transfersPanel,
        AppCommands.nextRegion, AppCommands.previousRegion,
        MoreCommands.iconsNormal, ...MoreCommands.numberedTabs,
        // The view menu has these six at once.
        AppCommands.sort, AppCommands.sortName, AppCommands.sortModified,
        AppCommands.sortType, AppCommands.sortSize,
        AppCommands.sortAscending, AppCommands.sortDescending,
        // Views and panes of the other layouts.
        AppCommands.show, AppCommands.openFile,
        AppCommands.groupBy, ...AppCommands.groupings,
        for (final v in AppCommands.views)
          if (v != AppCommands.viewGallery) v,
        // In Settings.
        ThumbnailCommands.never,
      };
      expect([
        for (final c in AppCommands.all)
          if (c.isIn(s.spec) && !has(c) && !elsewhere.contains(c)) c.id,
      ], isEmpty);
      // And an icon, where a button may show one.
      expect([
        for (final c in AppCommands.all)
          if (c.isIn(s.spec) &&
              c.icon != null &&
              // Only in Windows Style.
              !{'openFile', 'groupBy', 'view.content'}.contains(c.id) &&
              !kCommandGlyphs.containsKey(c.id))
            c.id,
      ], isEmpty);
    }, variant: shellPlatform);
  });

  testWidgets('a bubble answers, and closes by Escape and beside it', (
    t,
  ) async {
    final shell = await pumpLinux(t);
    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    final answers = <int?>[];
    Future<void> open(Rect at) async {
      showLinuxBubble<int>(
        shell.scope().context,
        anchor: at,
        width: 340,
        label: 'Rename',
        builder: (_, close) => TextButton(
          autofocus: true,
          onPressed: () => close(3),
          child: const Text('Three'),
        ),
      ).then(answers.add);
      await t.pumpAndSettle();
    }

    const button = Rect.fromLTWH(600, 100, 40, 40);
    await open(button);
    final low = t.getRect(find.byType(LinuxBubble));
    expect((low.top, low.width, low.center.dx), (140, 340, 620));
    // Keys in it are not for the files.
    await shell.press(_K.delete);
    expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
    await t.tap(find.text('Three'));
    await t.pumpAndSettle();
    await open(button);
    await shell.press(_K.escape);
    await open(const Rect.fromLTWH(1240, 760, 40, 30));
    final high = t.getRect(find.byType(LinuxBubble));
    expect((high.bottom, high.right), (760, 1272));
    await t.tapAt(const Offset(500, 300));
    await t.pumpAndSettle();
    expect(answers, [3, null, null]);
    expect(find.byType(LinuxBubble), findsNothing);
    expect(shell.state(0).selected, {'alpha.txt'});
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('tabs, folder and selection stay when a tab is closed', (
    t,
  ) async {
    final shell = await pumpLinux(t);
    shell.pane(0).selectOnly('beta.txt');
    await shell.press(_K.keyT, ctrl: true);
    await shell.press(_K.keyW, ctrl: true);
    expect(shell.container.read(windowTabsProvider).tabs, hasLength(1));
    expect(shell.state(0).selected, {'beta.txt'});
  }, variant: shellPlatform);
}

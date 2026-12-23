/// The macOS Style layout in use, as one thing: every row of every menu, every
/// key in every view, and what only goes right when its parts agree, such as
/// the selection after a search, or the order that Quick Look steps through.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/commands/primary_key.dart';
import 'package:airclone/src/ui/layout_kit/menu.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/mac/mac_column.dart';
import 'package:airclone/src/ui/mac/mac_drawer.dart';
import 'package:airclone/src/ui/mac/mac_entries.dart';
import 'package:airclone/src/ui/mac/mac_icon_view.dart';
import 'package:airclone/src/ui/mac/mac_item.dart';
import 'package:airclone/src/ui/mac/mac_keys.dart';
import 'package:airclone/src/ui/mac/mac_menus.dart';
import 'package:airclone/src/ui/mac/mac_quick_look.dart';
import 'package:airclone/src/ui/mac/mac_region.dart';
import 'package:airclone/src/ui/mac/mac_sidebar.dart';
import 'package:airclone/src/ui/mac/mac_sidebar_row.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/mac/mac_toolbar.dart';
import 'package:airclone/src/ui/mac/mac_transfers_popover.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_columns_rig.dart' show ColumnRig;
import 'support/mac_files.dart';
import 'support/mac_pictures.dart' show PictureJobs;
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _delete = LogicalKeyboardKey.delete;
const _escape = LogicalKeyboardKey.escape;
const _space = LogicalKeyboardKey.space;

/// These leave the app: another program, a picker or a sheet of the system.
const _leaves = {'openExternal', 'openWith', 'reveal', 'share', 'download'};

/// What [shell] was asked to take away.
List<Object?> _gone(Shell shell) => [
  for (final (m, p) in shell.client.calls)
    if (m == 'operations/deletefile' || m == 'operations/purge') p['remote'],
];

/// The rows of [menu] that can be chosen, with those of its submenus, by the
/// words on the way there.
Map<String, KitMenuItem> _rowsOf(List<KitMenuEntry> menu, [String at = '']) => {
  for (final row in menu.whereType<KitMenuItem>())
    if (row.children case final below?)
      ..._rowsOf(below(), '$at${row.label} > ')
    else if (row.blocked == null)
      '$at${row.label}': row,
};

EntryLoc _loc(Shell shell, String name) {
  final s = shell.state(0);
  return EntryLoc(
    parentPath: s.path,
    file: s.entries.firstWhere((f) => f.name == name),
    siblings: s.entries,
    visibleSiblings: s.visibleEntries,
  );
}

Future<void> _agree(WidgetTester t) async {
  await t.tap(find.widgetWithText(FilledButton, 'Delete'));
  await t.pumpAndSettle();
}

/// Some moments, for what never comes to rest, such as a preview that loads.
Future<void> _moments(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  group('every row of', () {
    for (final (menu, views) in [
      (MacMenu.item, [ViewMode.tree, ViewMode.columns]),
      (MacMenu.folder, [ViewMode.grid, ViewMode.columns]),
      (MacMenu.place, [ViewMode.tree]),
      (MacMenu.tab, [ViewMode.tree]),
      (MacMenu.more, [ViewMode.tree, ViewMode.columns]),
    ]) {
      for (final view in views) {
        testWidgets('the menu ${menu.name}, ${view.name}', (t) async {
          CommandScope scopeIn(Shell shell) => switch (menu) {
            MacMenu.item => shell.scope(clicked: _loc(shell, 'beta.txt')),
            MacMenu.folder => shell.scope(background: true),
            MacMenu.place => shell.scope(
              place: const CommandPlace(PlaceKind.cloud, kBox),
            ),
            MacMenu.tab => shell.scope(clickedTab: 0),
            _ => shell.scope(),
          };
          Future<Shell> start() async {
            final shell = await pumpMac(t, client: FilesClient());
            shell.pane(0).setViewMode(view);
            await t.pumpAndSettle();
            shell.pane(0).selectOnly('alpha.pdf');
            shell.container
                .read(windowTabsProvider.notifier)
                .openNew(remote: kBox);
            await t.pumpAndSettle();
            final tabs = shell.container.read(windowTabsProvider);
            shell.container
                .read(windowTabsProvider.notifier)
                .select(tabs.tabs.first.id);
            await t.pumpAndSettle();
            return shell;
          }

          Map<String, KitMenuItem> rows(Shell shell) =>
              _rowsOf(macMenuRows(scopeIn(shell), macMenuGroups(menu)));

          final names = rows(await start()).keys.toList();
          expect(names.length, greaterThan(4));
          final skipped = [
            for (final id in _leaves)
              macCommandLabel(
                AppCommands.all.firstWhere((c) => c.id == id),
                scopeIn(await start()),
              ),
          ];
          for (final name in names) {
            if (skipped.any((s) => name.endsWith(s))) continue;
            await t.pumpWidget(const SizedBox());
            final shell = await start();
            shell.client.calls.clear();
            rows(shell)[name]!.onSelected!();
            await _moments(t);
            expect(t.takeException(), isNull, reason: name);
            // A question comes before anything is taken away.
            expect(_gone(shell), isEmpty, reason: name);
            await t.sendKeyEvent(_escape);
            await _moments(t);
            expect(t.takeException(), isNull, reason: '$name, closed');
          }
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 10));
        }, variant: shellPlatform);
      }
    }
  });

  group('every key', () {
    for (final view in [
      ViewMode.tree,
      ViewMode.grid,
      ViewMode.columns,
      ViewMode.gallery,
      null,
    ]) {
      testWidgets('in ${view?.name ?? 'the start page'}', (t) async {
        for (final picked in [null, 'Photos', 'beta.txt']) {
          if (view == null && picked != null) break;
          final shell = await pumpMac(t, client: FilesClient());
          final pane = shell.pane(0);

          /// As it was before the key.
          Future<void> again() async {
            for (var i = 0; i < 2; i++) {
              await t.sendKeyEvent(_escape);
              await t.pump(const Duration(milliseconds: 300));
            }
            final tabs = shell.container.read(windowTabsProvider.notifier);
            tabs.select(shell.container.read(windowTabsProvider).tabs.first.id);
            pane.closeSearch();
            (shell.client as FilesClient).folders = FilesClient().folders;
            if (view == null) {
              pane.goHome();
            } else {
              await pane.goTo(kDrive, '');
              pane.setViewMode(view);
              await pane.refresh();
              picked == null ? pane.clearSelection() : pane.selectOnly(picked);
            }
            await _moments(t);
            macFocusFiles(shell.scope().ref);
            await _moments(t);
            shell.client.calls.clear();
          }

          for (final id in macKeys.table.keys) {
            final key = macKeys
                .of(id)
                .firstWhere(
                  (k) => k.isHere,
                  orElse: () => const CommandKey(LogicalKeyboardKey.f24),
                );
            await again();
            final held = [
              if (key.primary || key.control) LogicalKeyboardKey.controlLeft,
              if (key.shift) LogicalKeyboardKey.shiftLeft,
              if (key.alt) LogicalKeyboardKey.altLeft,
            ];
            for (final k in held) {
              await t.sendKeyDownEvent(k);
            }
            await t.sendKeyEvent(key.trigger);
            for (final k in held.reversed) {
              await t.sendKeyUpEvent(k);
            }
            await _moments(t);
            final why = '${key.words} for $id with $picked';
            expect(t.takeException(), isNull, reason: why);
            expect(_gone(shell), isEmpty, reason: why);
            if (id == 'delete') {
              // The keys do arrive: this one asks.
              expect(
                find.byType(Dialog),
                picked == null ? findsNothing : findsOneWidget,
                reason: why,
              );
            }
            if (picked == null) {
              // Nothing is selected, so there is nothing to act on.
              expect(
                shell.client.writes,
                id == 'newFolder' && view != null
                    ? ['operations/mkdir']
                    : isEmpty,
                reason: why,
              );
            }
          }
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 6));
        }
      }, variant: shellPlatform);
    }
  });

  group('one selection:', () {
    testWidgets('after a search the columns select what they show, and Delete '
        'takes that', (t) async {
      final client = FilesClient();
      final shell = await pumpMac(t, client: client);
      final pane = shell.pane(0);
      pane.setViewMode(ViewMode.columns);
      await t.pumpAndSettle();
      await shell.click('Photos', of: 'work');
      await shell.click('one.jpg', of: 'Photos');
      expect(shell.picked, {'Photos/one.jpg'});
      pane
        ..setSearchScope(SearchScope.subfolders)
        ..setFilter('beach');
      await t.pumpAndSettle();
      expect(find.byType(MacColumn), findsNothing);
      expect(namesOf(t), ['beach.jpg']);
      pane.closeSearch();
      await t.pumpAndSettle();
      expect(shell.columns, ['', 'Photos']);
      expect(shell.picked, {'Photos/one.jpg'});
      Set<String> blue() => {
        for (final row in t.widgetList<MacColumnRow>(find.byType(MacColumnRow)))
          if (row.selected) row.file.name,
      };
      expect(blue(), {'one.jpg'}, reason: 'the engine has it too');
      await shell.press(_delete);
      client.folders!['Photos']!.removeWhere((e) => e['Name'] == 'one.jpg');
      await _agree(t);
      expect(_gone(shell), ['Photos/one.jpg']);
      expect(blue(), isEmpty);
      // What does not look selected is not taken.
      shell.client.calls.clear();
      await shell.press(_delete);
      expect(find.byType(Dialog), findsNothing);
      expect(_gone(shell), isEmpty);
    }, variant: shellPlatform);

    testWidgets('a folder that was open in the columns is again', (t) async {
      final shell = await pumpMac(t, client: FilesClient());
      shell.pane(0).setViewMode(ViewMode.columns);
      await t.pumpAndSettle();
      await shell.click('Photos', of: 'work');
      await shell.click('2025', of: 'Photos');
      shell.pane(0)
        ..setSearchScope(SearchScope.subfolders)
        ..setFilter('a');
      await t.pumpAndSettle();
      shell.pane(0).closeSearch();
      await t.pumpAndSettle();
      expect(shell.columns, ['', 'Photos', 'Photos/2025']);
      expect(shell.picked, {'Photos/2025'});
      expect(shell.state(0).openFolder, 'Photos/2025');
    }, variant: shellPlatform);
  });

  group('one order:', () {
    testWidgets('lists, columns and Quick Look count alike', (t) async {
      final shell = await pumpMac(t, client: FilesClient());
      final list = namesOf(t);
      expect(
        list.indexOf('Photo 2.txt'),
        lessThan(list.indexOf('Photo 10.txt')),
      );
      List<String> column() => [
        for (final row in t.widgetList<MacColumnRow>(find.byType(MacColumnRow)))
          row.file.name,
      ];
      shell.pane(0).setViewMode(ViewMode.columns);
      await t.pumpAndSettle();
      expect(column(), list);
      for (final (key, up) in [
        (SortKey.size, false),
        (SortKey.type, true),
        (SortKey.modified, false),
      ]) {
        shell.pane(0).setSort(key, ascending: up);
        await t.pumpAndSettle();
        final now = column();
        shell.pane(0).setViewMode(ViewMode.tree);
        await t.pumpAndSettle();
        expect(namesOf(t), now, reason: '$key');
        shell.pane(0).setViewMode(ViewMode.columns);
        await t.pumpAndSettle();
      }
    }, variant: shellPlatform);

    testWidgets('Quick Look steps as the arrows do, in every view', (t) async {
      final shell = await pumpMac(t, client: FilesClient());
      for (final (view, next) in [
        (ViewMode.tree, LogicalKeyboardKey.arrowDown),
        (ViewMode.grid, LogicalKeyboardKey.arrowRight),
        (ViewMode.columns, LogicalKeyboardKey.arrowDown),
        (ViewMode.gallery, LogicalKeyboardKey.arrowRight),
      ]) {
        shell.pane(0).setViewMode(view);
        await _moments(t);
        shell.pane(0).selectOnly('Photo 2.txt');
        await _moments(t);
        await t.sendKeyEvent(_space);
        await _moments(t);
        expect(find.byType(MacQuickLookPanel), findsOneWidget);
        expect(find.text('5 of 7'), findsOneWidget, reason: '$view');
        await t.sendKeyEvent(next);
        await _moments(t);
        expect(find.text('6 of 7'), findsOneWidget, reason: '$view');
        final s = shell.state(0);
        expect(view.byPath ? s.tree.selected : s.selected, {
          'Photo 10.txt',
        }, reason: '$view');
        await t.sendKeyEvent(_space);
        await _moments(t);
        expect(find.byType(MacQuickLookPanel), findsNothing);
      }
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);

    testWidgets('deleted in Quick Look: the next one on screen follows', (
      t,
    ) async {
      final client = FilesClient();
      final shell = await pumpMac(t, client: client);
      shell.pane(0).selectOnly('Photo 2.txt');
      await t.pumpAndSettle();
      await t.sendKeyEvent(_space);
      await _moments(t);
      await t.sendKeyEvent(_delete);
      await _moments(t);
      client.folders!['']!.removeWhere((e) => e['Name'] == 'Photo 2.txt');
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await _moments(t);
      expect(_gone(shell), ['Photo 2.txt']);
      expect(shell.state(0).tree.selected, {'Photo 10.txt'});
    }, variant: shellPlatform);

    testWidgets('the header Kind sorts, and another layout goes by name', (
      t,
    ) async {
      final shell = await pumpMac(t, client: FilesClient());
      await t.tap(find.text('Kind'));
      await t.pumpAndSettle();
      expect(shell.state(0).sortKey, SortKey.type);
      final kinds = [
        for (final e in find.byType(MacItemSemantics).evaluate())
          macKind((e.widget as MacItemSemantics).item.file),
      ].skip(2).toList();
      expect(kinds, [...kinds]..sort());
      await t.tap(find.text('Kind'));
      await t.pumpAndSettle();
      expect(shell.state(0).ascending, isFalse);
    }, variant: shellPlatform);
  });

  group('names in the columns as in the list:', () {
    testWidgets('without their endings, which a rename keeps', (t) async {
      final shell = await pumpMac(t, client: FilesClient());
      shell.pane(0).setViewMode(ViewMode.columns);
      await t.pumpAndSettle();
      await shell.click('beta.txt', of: 'work');
      final options = shell.container.read(layoutOptionsProvider.notifier);
      options.change((o) => o.copyWith(extensions: false));
      await t.pumpAndSettle();
      expect(
        find.descendant(of: shell.row('beta.txt'), matching: find.text('beta')),
        findsOneWidget,
      );
      await shell.press(LogicalKeyboardKey.enter);
      await t.enterText(find.byType(KitRenameField), 'gamma');
      await shell.press(LogicalKeyboardKey.enter);
      expect(
        shell.client.sent('operations/movefile').single['dstRemote'],
        'gamma.txt',
      );
      expect(shell.picked, {'gamma.txt'});
    }, variant: shellPlatform);

    testWidgets('pale while they are cut', (t) async {
      final shell = await pumpMac(t, client: FilesClient());
      shell.pane(0).setViewMode(ViewMode.columns);
      await t.pumpAndSettle();
      await shell.click('beta.txt', of: 'work');
      await shell.press(LogicalKeyboardKey.keyX, ctrl: true);
      bool pale(String name) =>
          t.widget<MacColumnRow>(shell.row(name, of: 'work')).faded;
      expect((pale('beta.txt'), pale('alpha.pdf')), (true, false));
      shell.container.read(clipboardControllerProvider.notifier).clear();
      await t.pumpAndSettle();
      expect(pale('beta.txt'), isFalse);
    }, variant: shellPlatform);
  });

  group('a window from 600 to 960:', () {
    Finder place(String name) =>
        find.byWidgetPredicate((w) => w is MacSidebarRow && w.label == name);

    testWidgets('the side bar comes over the files and goes again', (t) async {
      final shell = await pumpMac(t, client: FilesClient());
      shell.pane(0).selectOnly('beta.txt');
      await shell.resize(const Size(700, 600));
      expect(find.byType(MacSidebar), findsNothing);
      await t.tap(find.byTooltip(RegExp('^Show Sidebar')));
      await t.pumpAndSettle();
      expect(find.byType(MacSidebar), findsOneWidget);
      // Its keys are for the places, not for the file behind it.
      await shell.press(_delete);
      expect(find.byType(Dialog), findsNothing);
      await shell.press(_escape);
      expect(find.byType(MacSidebar), findsNothing);
      expect(shell.state(0).tree.selected, {'beta.txt'});
      // The files have the keyboard back.
      await shell.press(LogicalKeyboardKey.arrowDown);
      expect(shell.state(0).tree.selected, {'Photo 2.txt'});

      // The key, and a press beside it.
      await shell.press(LogicalKeyboardKey.keyS, ctrl: true, alt: true);
      expect(find.byType(MacSidebar), findsOneWidget);
      await t.tapAt(const Offset(600, 300));
      await t.pumpAndSettle();
      expect(find.byType(MacSidebar), findsNothing);

      // A place that was opened.
      AppCommands.navPane.call(shell.scope());
      await t.pumpAndSettle();
      await t.tap(place('box'));
      await t.pumpAndSettle();
      expect(shell.state(0).remote, kBox);
      expect(find.byType(MacSidebar), findsNothing);
      await shell.press(LogicalKeyboardKey.arrowDown);
      expect(shell.state(0).hasSelection, isTrue);

      // Wide again: as it was, since a drawer is no setting.
      await shell.resize(const Size(1280, 800));
      expect(find.byType(MacSidebar), findsOneWidget);
      expect(find.byType(MacDrawer), findsNothing);
      expect(shell.container.read(sidebarVisibleProvider), isTrue);
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);

    testWidgets('to other layouts and back, narrow and wide', (t) async {
      final shell = await pumpMac(t, client: FilesClient());
      await shell.resize(const Size(800, 600));
      shell.pane(0).setSort(SortKey.type, ascending: true);
      AppCommands.navPane.call(shell.scope());
      await t.pumpAndSettle();
      expect(find.byType(MacSidebar), findsOneWidget);
      for (final other in [
        AppLayout.airclone,
        AppLayout.explorer,
        AppLayout.linux,
      ]) {
        await shell.use(other);
        expect(t.takeException(), isNull, reason: other.name);
        // That order is not one of theirs, except in Linux Style.
        expect(
          shell.state(0).sortKey == SortKey.type,
          other == AppLayout.linux,
        );
        await shell.resize(const Size(1280, 800));
        await shell.use(AppLayout.mac);
        expect(find.byType(MacSidebar), findsOneWidget, reason: other.name);
        expect(shell.state(0).sortKey, SortKey.type);
        await shell.resize(const Size(800, 600));
        expect(find.byType(MacSidebar), findsNothing, reason: other.name);
        expect(t.takeException(), isNull, reason: other.name);
      }
    }, variant: shellPlatform);

    testWidgets('an edge dragged around the limit does not flicker', (t) async {
      final shell = await pumpMac(t);
      var changes = 0;
      var was = true;
      for (final width in [958.0, 962.0, 958.0, 970.0, 959.0, 990.0]) {
        await shell.resize(Size(width, 600));
        final now = find.byType(MacSidebar).evaluate().isNotEmpty;
        if (now != was) changes++;
        was = now;
      }
      expect(changes, 2);
      // Narrower than this layout and back.
      await shell.resize(const Size(500, 600));
      await shell.resize(const Size(1280, 800));
      expect(find.byType(MacSidebar), findsOneWidget);
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);

    testWidgets('Alt has the menu, and that has what left the toolbar', (
      t,
    ) async {
      final shell = await pumpMac(
        t,
        client: FilesClient(),
        // Large text and a small window: only the menu is left.
        textScale: 1.5,
        overrides: [jobsControllerProvider.overrideWith(PictureJobs.new)],
      );
      await shell.pane(0).goTo(kDrive, 'A folder with quite a long name');
      await shell.resize(const Size(600, 500));
      expect(find.byTooltip(RegExp('^Transfers')), findsNothing);
      await shell.press(LogicalKeyboardKey.altLeft);
      expect(find.text('View'), findsOneWidget);
      await t.tap(find.textContaining('Transfers: '));
      await t.pumpAndSettle();
      expect(find.byType(MacTransfersPopover), findsOneWidget);
      final list = t.getRect(find.byType(MacTransfersPopover));
      expect(list.left, greaterThanOrEqualTo(0));
      expect(list.right, lessThanOrEqualTo(600));
      // Making the window larger keeps it, and Esc closes it.
      await shell.resize(const Size(1280, 800));
      expect(find.byType(MacTransfersPopover), findsOneWidget);
      await shell.press(_escape);
      expect(find.byType(MacTransfersPopover), findsNothing);
      expect(find.byType(MacMoreButton), findsOneWidget);
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);
  });

  testWidgets('the status bar counts the column a filter is for', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    shell.pane(0).setViewMode(ViewMode.columns);
    await t.pumpAndSettle();
    await shell.click('Photos', of: 'work');
    await shell.clickAt(shell.emptyOf('Photos'));
    expect(find.textContaining('3 items'), findsOneWidget);
    shell.pane(0).setFilter('one');
    await t.pumpAndSettle();
    expect(find.textContaining('1 of 3 items'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('the slider in the status bar and Ctrl with the wheel size the '
      'icons', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    expect(find.byType(Slider), findsNothing);
    shell.pane(0).setViewMode(ViewMode.grid);
    shell.pane(0).selectOnly('beta.txt');
    await t.pumpAndSettle();
    double wide() => t.widget<MacIconTile>(find.byType(MacIconTile).first).icon;
    expect(wide(), MacSizes.iconBox);
    await t.drag(find.byType(Slider), const Offset(300, 0));
    await t.pumpAndSettle();
    expect(wide(), MacSizes.iconAt(MacIconSizeSlider.most));
    // The keyboard stayed in the files.
    await shell.press(LogicalKeyboardKey.arrowRight);
    expect(shell.state(0).selected, {'Photo 2.txt'});
    final mouse = TestPointer(9, PointerDeviceKind.mouse);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendEventToBinding(
      mouse.hover(t.getCenter(find.byType(MacIconTile).first)),
    );
    await t.sendEventToBinding(mouse.scroll(const Offset(0, 60)));
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(wide(), lessThan(MacSizes.iconAt(MacIconSizeSlider.most)));
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('a place on the start page is the first column', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    shell.pane(0).setViewMode(ViewMode.columns);
    await shell.pane(0).goTo(kDrive, 'Photos/2025');
    await t.pumpAndSettle();
    expect(shell.columns, ['', 'Photos', 'Photos/2025']);
    // A part of the path that is not in a column any more: from the top.
    await shell.pane(0).goTo(kDrive, 'Photos', place: true);
    await t.pumpAndSettle();
    expect(shell.columns, ['Photos']);
    await shell.pane(0).goTo(kDrive, 'Archive');
    await t.pumpAndSettle();
    expect(shell.columns, ['', 'Archive']);
  }, variant: shellPlatform);
}

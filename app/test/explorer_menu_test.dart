import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/explorer/explorer_menu.dart';
import 'package:airclone/src/ui/explorer/explorer_menu_commands.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_command_rig.dart';
import 'support/explorer_names.dart';
import 'support/explorer_shot.dart';
import 'support/shell_harness.dart'
    show kBox, kDisk, kLocation, kDrive, shellPlatform;

void main() {
  setUpAll(loadExplorerFonts);

  group('the menu itself', () {
    Future<List<String>> open(CommandRig r, Offset at) async {
      final ran = <String>[];
      ExplorerMenuItem item(
        String label, {
        String? blocked,
        List<ExplorerMenuEntry>? children,
      }) => ExplorerMenuItem(
        label: label,
        blocked: blocked,
        children: children == null ? null : () => children,
        onSelected: () => ran.add(label),
      );
      showExplorerMenu(r.page, at, [
        item('Alpha'),
        item('Blocked', blocked: 'Because'),
        item(
          'Branch',
          children: [
            item('Leaf one'),
            item('Leaf two', children: [item('Deep')]),
            for (var i = 3; i < 9; i++) item('Leaf $i'),
          ],
        ),
        const ExplorerMenuSeparator(),
        item('Beta'),
        item('Other', children: [item('Twig')]),
      ]);
      await r.settle();
      return ran;
    }

    Future<TestGesture> mouse(WidgetTester t) async {
      final m = await t.createGesture(kind: PointerDeviceKind.mouse);
      await m.addPointer(location: const Offset(5, 5));
      addTearDown(m.removePointer);
      return m;
    }

    testWidgets('keyboard, and focus goes back', (t) async {
      final r = await pumpCommands(t);
      r.files.requestFocus();
      await t.pump();
      final ran = await open(r, const Offset(300, 200));
      expect(r.lit('Alpha'), isFalse, reason: 'opened with the mouse');
      await r.key(LogicalKeyboardKey.arrowDown);
      expect(r.lit('Alpha'), isTrue);
      await r.key(LogicalKeyboardKey.arrowDown);
      expect(r.lit('Branch'), isTrue, reason: 'skips the disabled row');
      await r.key(LogicalKeyboardKey.arrowRight);
      expect(r.lit('Leaf one'), isTrue);
      await r.key(LogicalKeyboardKey.arrowLeft);
      expect(find.text('Leaf one'), findsNothing);
      expect(r.lit('Branch'), isTrue);
      await r.key(LogicalKeyboardKey.end);
      expect(r.lit('Other'), isTrue);
      await r.key(LogicalKeyboardKey.arrowDown);
      expect(r.lit('Alpha'), isTrue, reason: 'wraps');
      await r.key(LogicalKeyboardKey.keyB);
      expect(r.lit('Branch'), isTrue);
      await r.key(LogicalKeyboardKey.keyB);
      expect(r.lit('Beta'), isTrue);
      await r.key(LogicalKeyboardKey.home);
      await r.key(LogicalKeyboardKey.keyB);
      await r.key(LogicalKeyboardKey.enter);
      expect(find.text('Leaf one'), findsOneWidget);
      await r.key(LogicalKeyboardKey.escape);
      expect(find.text('Leaf one'), findsNothing);
      expect(find.text('Alpha'), findsOneWidget, reason: 'one level at a time');
      expect(ran, isEmpty);
      await r.key(LogicalKeyboardKey.home);
      await r.key(LogicalKeyboardKey.enter);
      expect(find.text('Alpha'), findsNothing);
      expect(ran, ['Alpha']);
      expect(r.files.hasPrimaryFocus, isTrue);
    });

    testWidgets('submenus wait 400 ms and forgive a diagonal move', (t) async {
      final r = await pumpCommands(t);
      final ran = await open(r, const Offset(300, 200));
      final m = await mouse(t);
      final branch = t.getCenter(r.row('Branch'));
      await m.moveTo(branch);
      await t.pump(const Duration(milliseconds: 350));
      expect(find.text('Leaf one'), findsNothing);
      await t.pump(const Duration(milliseconds: 60));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Leaf one'), findsOneWidget);

      // Down and to the right, across Beta and Other, towards Leaf 8.
      final goal = t.getCenter(r.row('Leaf 8'));
      for (var i = 1; i <= 10; i++) {
        await m.moveTo(Offset.lerp(branch, goal, i / 10)!);
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(find.text('Twig'), findsNothing);
      expect(r.lit('Leaf 8'), isTrue);
      expect(r.lit('Branch'), isTrue, reason: 'its owner stays highlighted');

      // Resting on another row does switch.
      await m.moveTo(t.getCenter(r.row('Other')));
      await t.pump(const Duration(milliseconds: 450));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Leaf 8'), findsNothing);
      await r.choose('Twig');
      expect(ran, ['Twig']);
      expect(find.text('Alpha'), findsNothing);
    });

    testWidgets('a disabled row says why and does nothing', (t) async {
      final r = await pumpCommands(t);
      final ran = await open(r, const Offset(300, 200));
      final m = await mouse(t);
      await m.moveTo(t.getCenter(r.row('Blocked')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
      expect(find.text('Because'), findsOneWidget);
      await r.choose('Blocked');
      expect(find.text('Alpha'), findsOneWidget);
      expect(ran, isEmpty);
    });

    testWidgets('stays on screen, and scrolls when too tall', (t) async {
      final r = await pumpCommands(t);
      final screen = Offset.zero & const Size(1280, 800);
      for (final at in const [
        Offset(1275, 795),
        Offset(1275, 5),
        Offset(2, 795),
        Offset(2, 2),
      ]) {
        await open(r, at);
        final panel = t.getRect(
          find
              .ancestor(
                of: r.row('Alpha'),
                matching: find.byType(IntrinsicWidth),
              )
              .first,
        );
        expect(screen.expandToInclude(panel), screen, reason: '$at');
        await r.choose('Branch');
        final leaf = t.getRect(r.row('Leaf 8'));
        expect(screen.expandToInclude(leaf), screen, reason: '$at');
        await r.key(LogicalKeyboardKey.escape);
        await r.key(LogicalKeyboardKey.escape);
      }
      showExplorerMenu(r.page, const Offset(600, 500), [
        for (var i = 0; i < 80; i++) ExplorerMenuItem(label: 'Row $i'),
      ]);
      await r.settle();
      final bar = t.widget<RawScrollbar>(
        find.ancestor(
          of: find.text('Row 0'),
          matching: find.byType(RawScrollbar),
        ),
      );
      expect(bar.thumbVisibility, isTrue, reason: 'says that there is more');
      await r.key(LogicalKeyboardKey.end);
      expect(t.getRect(find.text('Row 79')).bottom, lessThan(793));
    });

    testWidgets('survives the app closing under it', (t) async {
      final r = await pumpCommands(t);
      await open(r, const Offset(300, 200));
      await t.pumpWidget(const SizedBox());
      expect(t.takeException(), isNull);
      // And the next app can open one.
      final again = await pumpCommands(t);
      await open(again, const Offset(300, 200));
      expect(find.text('Alpha'), findsOneWidget);
    });
  });

  EntryLoc entry(CommandRig r, String name) {
    final all = r.state(0).entries;
    return EntryLoc(
      parentPath: '',
      file: all.firstWhere((e) => e.name == name),
      siblings: all,
      visibleSiblings: all,
    );
  }

  testWidgets('on a file, on a folder and on nothing', (t) async {
    final r = await pumpCommands(t, split: true);
    r.container.read(activePaneProvider.notifier).state = 1;
    void item([String? name]) => showExplorerItemMenu(
      r.page,
      r.ref,
      pane: 0,
      at: const Offset(500, 150),
      clicked: name == null ? null : entry(r, name),
    );
    item('alpha.txt');
    await r.settle();
    expect(r.container.read(activePaneProvider), 0);
    final file = r.menuWith('Properties');
    expect(file.take(5), ['Cut', 'Copy', 'Rename', 'Share', 'Delete']);
    expect(
      file,
      containsAllInOrder([
        'Open',
        'Open in another app…',
        'Copy to box',
        'Move to box',
        'Transfer',
        'Copy as path',
        'Ctrl+Shift+C',
        'Checksums…',
      ]),
    );
    expect(file, isNot(contains('Preview')), reason: 'Open does that');
    expect(file, isNot(contains('Open in new tab')));
    await explorerShot(t, 'menu_item_light');
    await r.choose('Copy');
    expect(r.container.read(clipboardControllerProvider).files, hasLength(1));

    item('Photos');
    await r.settle();
    final folder = r.menuWith('Properties');
    expect(folder.take(4), ['Cut', 'Copy', 'Paste', 'Rename']);
    expect(folder, containsAllInOrder(['Open', 'Open in new tab']));
    await r.choose('Open');
    await t.pumpAndSettle();
    expect(r.state(0).path, 'Photos');

    // Nothing is selected: the folder's own menu.
    item();
    await r.settle();
    expect(find.text('Sort by'), findsOneWidget);
    await r.choose('View');
    await explorerShot(t, 'menu_folder_light');
    await r.choose('Media gallery');
    expect(r.state(0).viewMode, ViewMode.media);
  }, variant: shellPlatform);

  testWidgets('the strip stays by the pointer when the menu opens up', (
    t,
  ) async {
    final r = await pumpCommands(t);
    showExplorerItemMenu(
      r.page,
      r.ref,
      pane: 0,
      at: const Offset(500, 780),
      clicked: entry(r, 'alpha.txt'),
    );
    await r.settle();
    expect(
      t.getCenter(r.row('Cut')).dy,
      greaterThan(t.getCenter(r.row('Properties')).dy),
    );
    await r.key(LogicalKeyboardKey.home);
    await r.key(LogicalKeyboardKey.arrowRight);
    expect(r.lit('Copy'), isTrue);
  }, variant: shellPlatform);

  testWidgets('places: what each kind can do', (t) async {
    final r = await pumpCommands(t);
    Future<List<String>> place(ExplorerPlace p) async {
      showExplorerPlaceMenu(
        r.page,
        r.ref,
        place: p,
        at: const Offset(100, 200),
      );
      await r.settle();
      return r.menuWith('Copy as path');
    }

    const cloud = ExplorerPlace(
      kind: ExplorerPlaceKind.remote,
      remote: kBox,
      label: 'box',
    );
    expect(
      await place(cloud),
      containsAll(['Test connection', 'Edit connection…', 'Delete remote']),
    );
    await r.key(LogicalKeyboardKey.escape);
    for (final p in [
      cloud.child('Photos'),
      ExplorerPlace(
        kind: ExplorerPlaceKind.drive,
        remote: kDisk.remote,
        label: 'Disk',
      ),
    ]) {
      final rows = await place(p);
      expect(rows, contains('Pin to Quick access'), reason: p.label);
      expect(rows, isNot(contains('Delete remote')), reason: p.label);
      expect(rows, isNot(contains('Remove from navigation pane')));
      await r.key(LogicalKeyboardKey.escape);
    }
    // The navigation pane has this one already.
    final known = await place(
      ExplorerPlace(
        kind: ExplorerPlaceKind.location,
        remote: kLocation.remote,
        label: 'Projects',
      ),
    );
    expect(known, isNot(contains('Pin to Quick access')));
    await r.key(LogicalKeyboardKey.escape);
    await place(cloud.child('Photos'));
    await r.choose('Open in new tab');
    await t.pumpAndSettle();
    expect(r.container.read(windowTabsProvider).tabs, hasLength(2));
    expect((r.state(0).remote, r.state(0).path), (kBox, 'Photos'));
  }, variant: shellPlatform);

  testWidgets('tabs: the one that was clicked', (t) async {
    final r = await pumpCommands(t);
    final tabs = r.container.read(windowTabsProvider.notifier);
    List<String> labels() => [
      for (final x in r.container.read(windowTabsProvider).tabs) x.label,
    ];
    Future<void> tab(int i, String label) async {
      showExplorerTabMenu(
        r.page,
        r.ref,
        tabId: r.container.read(windowTabsProvider).tabs[i].id,
        at: const Offset(100, 60),
      );
      await r.settle();
      await r.choose(label);
      await t.pumpAndSettle();
    }

    await tab(0, 'Close tab');
    expect(labels(), ['This PC'], reason: 'the last one leaves an empty tab');
    await tab(0, 'Close tab');
    expect(labels(), ['This PC'], reason: 'which stays');
    await r.key(LogicalKeyboardKey.escape);
    await tab(0, 'Reopen closed tab');
    tabs.closeOthers(r.container.read(windowTabsProvider).tabs.first.id);
    expect(labels(), ['work']);
    tabs.openNew(remote: kDrive, path: 'Photos');
    await t.pumpAndSettle();
    await tab(0, 'Duplicate tab');
    expect(labels(), ['work', 'work', 'Photos']);
    await tab(1, 'Close tabs to the right');
    expect(labels(), ['work', 'work']);
    await tab(0, 'Reopen closed tab');
    expect(labels(), ['work', 'work', 'Photos']);
    await tab(2, 'Close other tabs');
    expect(labels(), ['Photos']);
  }, variant: shellPlatform);

  testWidgets('dark', (t) async {
    final r = await pumpCommands(t, brightness: Brightness.dark);
    showExplorerItemMenu(
      r.page,
      r.ref,
      pane: 0,
      at: const Offset(500, 100),
      clicked: entry(r, 'Photos'),
    );
    await r.settle();
    await r.choose('Transfer');
    await explorerShot(t, 'menu_item_dark');
    expect(r.container.read(singlePaneProvider), isTrue);
  }, variant: shellPlatform);
}

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/ui/column_header.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/command_menus.dart';
import 'package:airclone/src/ui/explorer/explorer_command_icons.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_command_rig.dart';
import 'support/explorer_shot.dart';
import 'support/shell_harness.dart' show kBox, kDrive, shellPlatform;

/// Commands this layout has under another name, or not at all.
const _otherLayouts = {
  ...{'openItem', 'getInfo', 'goToFolder', 'duplicate', 'moveHere'},
  ...{'nextTab', 'previousTab'},
};

void main() {
  setUpAll(loadExplorerFonts);

  testWidgets('disabled buttons say why, and then work', (t) async {
    final r = await pumpCommands(t);
    expect(r.tip('rename'), 'Rename (F2)\nSelect one item to rename');
    expect(r.tip('paste'), contains('Cut or copy something first'));
    await r.press('delete');
    expect(find.byType(Dialog), findsNothing);

    r.pane(0).toggleSelect('alpha.txt');
    await t.pump();
    expect(r.tip('rename'), 'Rename (F2)');
    await r.press('copy');
    expect(r.container.read(clipboardControllerProvider).files, hasLength(1));
    r.pane(0).toggleSelect('beta.txt');
    await t.pump();
    expect(r.tip('rename'), contains('Select one item'));

    // It is the app's own Delete, which asks.
    await r.press('delete');
    await t.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget);
    expect(r.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('fits every width, and nothing becomes unreachable', (t) async {
    for (final split in [false, true]) {
      final r = await pumpCommands(t, split: split);
      final wanted = {
        'cut': 'Cut',
        'copy': 'Copy',
        'paste': 'Paste',
        'rename': 'Rename',
        'share': 'Share',
        'delete': 'Delete',
        'sort': 'Sort',
        'view': 'View',
        'transfer': 'Transfer',
        if (split) 'copyToOther': 'Copy to box',
        if (split) 'moveToOther': 'Move to box',
      };
      var before = 0;
      for (final w in [420, 520, 640, 700, 860, 1000, 1200, 1500, 2560]) {
        await r.resize(w.toDouble());
        expect(t.takeException(), isNull, reason: 'split $split at $w');
        expect(r.button('new'), findsOneWidget);
        final gone = {...wanted}
          ..removeWhere((id, _) => r.button(id).evaluate().isNotEmpty);
        expect(wanted.length - gone.length, greaterThanOrEqualTo(before));
        before = wanted.length - gone.length;
        if (!split && r.button('transfer').evaluate().isNotEmpty) {
          expect(r.button('view'), findsOneWidget, reason: 'View goes last');
        }
        final more = t.getRect(r.button('more'));
        expect(
          more.right,
          lessThanOrEqualTo(t.getRect(r.button('details')).left),
        );
        await r.press('more');
        final rows = r.menuWith('Select all');
        for (final label in gone.values) {
          expect(rows, contains(label), reason: '$label at $w');
        }
        await r.key(LogicalKeyboardKey.escape);
        expect(find.text('Select all'), findsNothing);
      }
      expect(before, wanted.length, reason: 'all of them in a wide window');
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets('large text still fits', (t) async {
    final r = await pumpCommands(t, split: true, textScale: 1.6);
    for (final w in [420.0, 900.0, 1400.0]) {
      await r.resize(w);
      expect(t.takeException(), isNull);
      await r.press('new');
      expect(find.text('Add a remote…'), findsOneWidget);
      expect(t.takeException(), isNull);
      await r.key(LogicalKeyboardKey.escape);
    }
  }, variant: shellPlatform);

  /// Everything a bar with [s] can lead to: its buttons, "See more", submenus.
  testWidgets('everything the app can do is on the bar or in See more', (
    t,
  ) async {
    final r = await pumpCommands(t, split: true);
    r.pane(0).toggleSelect('alpha.txt');
    await r.settle();
    await r.press('more');
    final rows = r.menuWith('Select all');
    expect(
      t.getRect(r.row('Selected item')).top,
      greaterThan(t.getRect(r.button('more')).bottom),
      reason: 'a long menu does not cover its button',
    );
    await explorerShot(t, 'commands_more_light');
    await r.choose('Selected item');
    rows.addAll(r.menuWith('Checksums…'));
    await r.key(LogicalKeyboardKey.escape);
    await r.choose('Split orientation');
    rows.addAll(r.menuWith('Adaptive'));
    await r.key(LogicalKeyboardKey.escape);
    await r.key(LogicalKeyboardKey.escape);

    final s = r.scope();
    final onBar = <AppCommand>{};
    void walk(AppCommand c) {
      if (onBar.add(c)) c.children?.call(s).expand((g) => g).forEach(walk);
    }

    [
      [AppCommands.newMenu, AppCommands.console, AppCommands.details],
      ...CommandMenus.bar,
    ].expand((g) => g).forEach(walk);
    // The navigation row, and what only means something on one place or tab.
    const elsewhere = {
      ...{'back', 'forward', 'up', 'refresh', 'editAddress'},
      ...{'search', 'searchSubfolders', 'pasteInto'},
      ...{'newTab', 'duplicateTab', 'closeTab', 'closeOtherTabs'},
      ...{'closeTabsRight', 'reopenTab'},
      // On a remote that is what Open does.
      'preview',
      // Shift+Del, beside Delete.
      'deleteForGood',
      ..._otherLayouts,
    };
    expect([
      for (final c in AppCommands.all)
        if (c.applies(s) &&
            !onBar.contains(c) &&
            !elsewhere.contains(c.id) &&
            !rows.contains(c.label(s)))
          c.id,
    ], isEmpty);
  }, variant: shellPlatform);

  testWidgets('Sort sorts, also from See more', (t) async {
    final r = await pumpCommands(t, size: const Size(420, 700));
    expect(r.button('sort'), findsNothing);
    await r.press('more');
    await r.choose('Sort');
    await explorerShot(t, 'commands_overflow_light');
    await r.choose('Size');
    expect((r.state(0).sortKey, r.state(0).ascending), (SortKey.size, false));
    await r.resize(1280);
    await r.press('sort');
    await r.choose('Ascending');
    expect((r.state(0).sortKey, r.state(0).ascending), (SortKey.size, true));
  }, variant: shellPlatform);

  testWidgets('View shows what is on, on the button too', (t) async {
    final r = await pumpCommands(t);
    await r.press('view');
    await explorerShot(t, 'commands_view_light');
    await r.choose('Large icons');
    expect(r.state(0).viewMode, ViewMode.grid);
    expect(
      find.descendant(
        of: r.button('view'),
        matching: find.byIcon(FluentIcons.image_20_regular),
      ),
      findsOneWidget,
    );
    await r.press('details');
    expect(r.container.read(inspectorVisibleProvider), isTrue);
  }, variant: shellPlatform);

  testWidgets('one click closes a menu and acts, or toggles it', (t) async {
    final r = await pumpCommands(t);
    await r.press('sort');
    expect(find.text('Ascending'), findsOneWidget);
    await r.press('sort');
    expect(find.text('Ascending'), findsNothing);
    await r.press('sort');
    await r.press('view');
    expect(find.text('Ascending'), findsNothing);
    expect(find.text('Extra large icons'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('buttons work from the keyboard', (t) async {
    final r = await pumpCommands(t);
    Focus.of(
      t.element(
        find
            .descendant(
              of: r.button('sort'),
              matching: find.byType(GestureDetector),
            )
            .first,
      ),
    ).requestFocus();
    await t.pump();
    final button = FocusManager.instance.primaryFocus;
    await r.key(LogicalKeyboardKey.enter);
    expect(r.lit('Name'), isTrue, reason: 'keyboard starts on a row');
    await r.key(LogicalKeyboardKey.arrowDown);
    await r.key(LogicalKeyboardKey.enter);
    expect(r.state(0).sortKey, SortKey.modified);
    expect(FocusManager.instance.primaryFocus, button);
  }, variant: shellPlatform);

  testWidgets("Transfer has the app's own dialog", (t) async {
    final r = await pumpCommands(t, split: true);
    // Wide enough for the button, however wide the letters of the test are.
    await r.resize(1900);
    r.pane(0).toggleSelect('alpha.txt');
    await t.pump();
    await r.press('transfer');
    await r.choose('Copy to…');
    await explorerShot(t, 'commands_transfer_light');
    expect(find.text('Disk (X:)'), findsOneWidget);
    await r.key(LogicalKeyboardKey.escape);
    await r.choose('Copy / Move / Sync selection…');
    await t.pumpAndSettle();
    expect(find.text('Two-way sync'), findsOneWidget);
    expect(r.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('split view: buttons name and send to the other pane', (t) async {
    final r = await pumpCommands(t, split: true, size: const Size(1900, 800));
    expect(r.tip('copyToOther'), contains('Select something to copy'));
    await r.pane(1).open(kBox, path: 'Photos');
    r.pane(0).toggleSelect('alpha.txt');
    await r.settle();
    expect(find.text('Copy to Photos'), findsOneWidget);
    expect(find.text('Move to Photos'), findsOneWidget);
    expect(r.tip('copyToOther'), 'Copy to Photos\nbox:Photos');
    Offset arrow(IconData icon) => t.getCenter(
      find.descendant(of: r.button('copyToOther'), matching: find.byIcon(icon)),
    );
    expect(
      arrow(FluentIcons.arrow_right_16_regular).dx,
      greaterThan(t.getCenter(find.text('Copy to Photos')).dx),
    );
    await explorerShot(t, 'commands_split_light');
    await r.press('copyToOther');
    await t.pumpAndSettle();
    expect(r.client.writes, ['operations/copyfile']);

    // From the right pane it points left.
    r.container.read(activePaneProvider.notifier).state = 1;
    await r.settle();
    expect(
      arrow(FluentIcons.arrow_left_16_regular).dx,
      lessThan(t.getCenter(find.text('Copy to work')).dx),
    );
    await r.pane(0).open(kDrive);
    await r.pane(1).open(kDrive);
    r.pane(1).toggleSelect('alpha.txt');
    await r.settle();
    expect(r.tip('moveToOther'), contains('Both sides show the same folder'));

    r.container.read(singlePaneProvider.notifier).state = true;
    await r.settle();
    expect(r.button('copyToOther'), findsNothing);
  }, variant: shellPlatform);

  testWidgets('every command has a Fluent icon', (t) async {
    final r = await pumpCommands(t, split: true);
    r.pane(0).toggleSelect('alpha.txt');
    await r.settle();
    final s = r.scope();
    final all = [
      for (final c in AppCommands.all)
        if (c.isIn(s.spec) && !_otherLayouts.contains(c.id)) c,
      ...AppCommands.copyTo.children!(s).expand((g) => g),
    ];
    expect([
      for (final c in all)
        if (c.icon != null &&
            explorerCommandIcon(c, s)?.fontPackage != 'fluentui_system_icons')
          c.id,
    ], isEmpty);
  }, variant: shellPlatform);

  testWidgets('dark', (t) async {
    final r = await pumpCommands(t, brightness: Brightness.dark, split: true);
    r.pane(0).toggleSelect('alpha.txt');
    await r.settle();
    await r.press('new');
    await explorerShot(t, 'commands_new_dark');
  }, variant: shellPlatform);
}

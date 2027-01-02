/// The menus of the Linux Style layout: what is in them, in which order, and
/// that each keeps to what it was opened for.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/layout_kit/menu.dart';
import 'package:airclone/src/ui/linux/linux_menus.dart';
import 'package:airclone/src/ui/linux/linux_properties.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_look_client.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

/// The rows as text, `-` between groups and submenus as `Name >`.
List<String> _rows(CommandScope s, LinuxMenu menu) =>
    _text(linuxMenuRows(s, linuxMenuGroups(menu)));

List<String> _text(List<KitMenuEntry> rows) => [
  for (final r in rows)
    switch (r) {
      KitMenuSeparator() => '-',
      KitMenuItem(:final label, :final children) =>
        children == null ? label : '$label >',
    },
];

KitMenuItem _row(List<KitMenuEntry> rows, String label) =>
    rows.whereType<KitMenuItem>().firstWhere((r) => r.label == label);

List<String> _under(CommandScope s, LinuxMenu menu, String label) =>
    _text(_row(linuxMenuRows(s, linuxMenuGroups(menu)), label).children!());

EntryLoc _entry(Shell shell, String name) {
  final s = shell.state(0);
  return EntryLoc(
    parentPath: '',
    file: s.entries.firstWhere((f) => f.name == name),
    siblings: s.entries,
    visibleSiblings: s.visibleEntries,
  );
}

Future<void> _choose(WidgetTester t, String label) async {
  await t.tap(find.text(label).last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a file, a folder and several items', (t) async {
    final shell = await pumpLinux(t, client: LookClient());
    CommandScope on(String name) => shell.scope(clicked: _entry(shell, name));

    expect(_rows(on('a.txt'), LinuxMenu.item), [
      'Open',
      startsWith('Open '),
      'Preview',
      '-',
      'Cut',
      'Copy',
      'Move to\u2026 >',
      'Copy to\u2026 >',
      '-',
      'Rename\u2026',
      'Duplicate',
      'Compress\u2026 (downloads first)',
      '-',
      'Share',
      'Download',
      'Transfer >',
      'More >',
      '-',
      'Delete\u2026',
      '-',
      'Properties',
    ]);
    final folder = _rows(on('Photos'), LinuxMenu.item);
    expect(folder.take(3), ['Open >', 'Preview', '-']);
    expect(folder, isNot(contains('Open')));
    expect(_under(on('Photos'), LinuxMenu.item, 'Open'), [
      'Open',
      'Open in new tab',
      'Open on the other side',
    ]);
    expect(
      _under(on('Photos'), LinuxMenu.item, 'More'),
      containsAll(['Pin to Bookmarks', 'Folder size', 'Copy as path']),
    );
    expect(
      _under(on('a.txt'), LinuxMenu.item, 'More'),
      containsAll(['Copy as path', 'Checksums\u2026']),
    );
    shell.pane(0).setSelection({'a.txt', 'b.txt'});
    final several = _rows(on('b.txt'), LinuxMenu.item);
    expect(several, isNot(contains('Open')));
    expect(several, contains('Delete\u2026'));
    final rename = _row(
      linuxMenuRows(on('b.txt'), linuxMenuGroups(LinuxMenu.item)),
      'Rename\u2026',
    );
    expect(rename.enabled, isFalse);
    expect(rename.blocked, contains('one item'));
    // One that is not selected is on its own.
    expect(on('c.txt').files.single.name, 'c.txt');
    for (final menu in LinuxMenu.values) {
      expect(_rows(on('a.txt'), menu).join(), isNot(contains('Move to trash')));
    }
  }, variant: shellPlatform);

  testWidgets('empty space, the open folder, the view, a place, a tab', (
    t,
  ) async {
    final shell = await pumpLinux(
      t,
      client: LookClient()..features = {'CleanUp': true},
      prefs: {'advanced_mode': true},
    );
    await shell.pane(0).navigateTo('Photos');
    shell.pane(0).selectOnly('a.txt');
    await t.pumpAndSettle();
    final behind = shell.scope(background: true);
    expect(_rows(behind, LinuxMenu.empty), [
      'New >',
      '-',
      'Paste into "Photos"',
      'Select all',
      '-',
      'Transfer >',
      '-',
      'Properties',
    ]);
    expect(_rows(behind, LinuxMenu.folder), [
      'New >',
      'Upload from URL\u2026',
      '-',
      'Refresh',
      'Pin to Bookmarks',
      'Copy as path',
      'Up',
      'Edit address',
      'Open in new tab',
      '-',
      'Paste into "Photos"',
      'Select all',
      'Select none',
      'Invert selection',
      'Select items matching\u2026',
      '-',
      'Copy / Move / Sync this folder\u2026',
      'Set as sync source',
      '-',
      'Folder size',
      'Storage breakdown\u2026',
      'Find duplicate files\u2026',
      'Empty trash\u2026',
      '-',
      'Properties',
    ]);
    // Opening them leaves the selection alone.
    expect(shell.state(0).selected, {'a.txt'});

    expect(
      _rows(shell.scope(), LinuxMenu.view),
      contains('Split orientation >'),
    );
    expect(_rows(shell.scope(), LinuxMenu.view).take(10), [
      'A-Z',
      'Z-A',
      'Last modified',
      'First modified',
      'Size',
      'Type',
      '-',
      'Show hidden files',
      '-',
      'Visible columns\u2026',
    ]);
    shell.pane(0).setViewMode(ViewMode.grid);
    expect(
      _rows(shell.scope(), LinuxMenu.view),
      allOf(
        contains('Captions\u2026'),
        isNot(contains('Visible columns\u2026')),
      ),
    );

    final place = shell.scope(place: const CommandPlace(PlaceKind.cloud, kBox));
    final rows = _rows(place, LinuxMenu.place);
    expect(rows.take(4), [
      'Open',
      'Open in new tab',
      'Open on the other side',
      '-',
    ]);
    expect(rows, contains('Empty trash\u2026'));
    expect(rows.last, 'Delete remote');
    final disk = shell.scope(place: CommandPlace(PlaceKind.disk, kDisk.remote));
    expect(_rows(disk, LinuxMenu.place), isNot(contains('Empty trash\u2026')));
    expect(_rows(shell.scope(), LinuxMenu.tab), [
      'New tab',
      'Split',
      'Split orientation >',
      'Duplicate tab',
      'Reopen closed tab',
      '-',
      'Move tab left',
      'Move tab right',
      '-',
      'Close tab',
      'Close other tabs',
      'Close tabs to the right',
    ]);
  }, variant: shellPlatform);

  testWidgets('a menu, and a submenu opened late, keep their target', (
    t,
  ) async {
    final client = LookClient();
    final shell = await pumpLinux(t, client: client);
    await shell.pane(0).navigateTo('Photos');
    shell.pane(0).selectOnly('two.txt');
    await t.pumpAndSettle();
    Future<void> open() async {
      final s = shell.scope();
      unawaited(
        showLinuxMenu(s.context, LinuxMenu.item, s, at: const Offset(400, 100)),
      );
      await t.pumpAndSettle();
    }

    // Something else is selected while it is open.
    await open();
    shell.pane(0).selectOnly('a.txt');
    await t.pump();
    await _choose(t, 'Copy to\u2026');
    await _choose(t, 'box');
    final sent = client.sent('operations/copyfile').single;
    expect(
      (sent['srcFs'], sent['srcRemote'], sent['dstFs'], sent['dstRemote']),
      ('work:', 'Photos/two.txt', 'box:', 'two.txt'),
    );

    shell.pane(0).selectOnly('a.txt');
    await open();
    shell.pane(0).selectOnly('two.txt');
    await t.pump();
    await _choose(t, 'Delete\u2026');
    expect(client.deleted, isEmpty);
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    // Not the file of that name one folder up.
    expect(client.deleted, ['work:Photos/a.txt']);
  }, variant: shellPlatform);

  testWidgets('Paste goes where it says', (t) async {
    final client = LookClient();
    final shell = await pumpLinux(t, client: client);
    final s = shell.scope(clicked: _entry(shell, 'd.bin'));
    AppCommands.copy.call(s);
    await t.pumpAndSettle();
    expect(shell.container.read(clipboardControllerProvider).isNotEmpty, true);

    // Into a folder that was right-clicked, not into the open one.
    final into = shell.scope(clicked: _entry(shell, 'Photos'));
    _row(
      linuxMenuRows(into, linuxMenuGroups(LinuxMenu.item)),
      'Paste into "Photos"',
    ).onSelected!();
    await t.pumpAndSettle();
    expect(
      client.sent('operations/copyfile').single['dstRemote'],
      'Photos/d.bin',
    );
    expect(client.sent('operations/copyfile').single['srcRemote'], 'd.bin');
  }, variant: shellPlatform);

  testWidgets('Empty trash is about the remote it was chosen on', (t) async {
    final client = LookClient()..features = {'CleanUp': true};
    final shell = await pumpLinux(t, client: client);
    final box = shell.scope(place: const CommandPlace(PlaceKind.cloud, kBox));
    unawaited(Future.sync(() => AppCommands.emptyTrash.call(box)));
    await t.pumpAndSettle();
    expect(find.textContaining('"box"'), findsOneWidget);
    expect(client.sent('operations/cleanup'), isEmpty);
    await t.tap(find.text('Empty'));
    await t.pumpAndSettle();
    expect(client.sent('operations/cleanup').single['fs'], 'box:');
    // Of the open folder it is the remote that is open.
    unawaited(Future.sync(() => AppCommands.emptyTrash.call(shell.scope())));
    await t.pumpAndSettle();
    await t.tap(find.text('Empty'));
    await t.pumpAndSettle();
    expect(client.sent('operations/cleanup').last['fs'], 'work:');
  }, variant: shellPlatform);

  testWidgets('the open folder in a tab, and the size of a clicked one', (
    t,
  ) async {
    final client = LookClient();
    final shell = await pumpLinux(t, client: client);
    await shell.pane(0).navigateTo('Photos');
    await t.pumpAndSettle();
    linuxOpenFolderInTab.call(shell.scope(background: true));
    await t.pumpAndSettle();
    final tabs = shell.container.read(windowTabsProvider);
    expect((tabs.tabs.length, tabs.current), (2, 0));
    expect(tabs.tabs[1].label, 'Photos');

    await shell.pane(0).navigateTo('');
    await t.pumpAndSettle();
    linuxFolderSize.call(shell.scope(clicked: _entry(shell, 'Photos')));
    await t.pumpAndSettle();
    expect(find.byType(LinuxProperties), findsOneWidget);
    expect(client.sent('operations/size').single['fs'], 'work:Photos');
    expect(find.textContaining('3 files'), findsOneWidget);
  }, variant: shellPlatform);
}

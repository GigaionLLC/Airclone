import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/mac/mac_columns.dart';
import 'package:airclone/src/ui/mac/mac_list_header.dart';
import 'package:airclone/src/ui/mac/mac_list_row.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

Future<void> _search(WidgetTester t, Shell shell, String text) async {
  shell.pane(0)
    ..setFilter(text)
    ..setSearchScope(SearchScope.subfolders);
  await t.pumpAndSettle();
}

List<String> _where(WidgetTester t) => [
  for (final row in t.widgetList<MacListRow>(find.byType(MacListRow)))
    '${row.item.where}/${row.item.file.name}',
];

void main() {
  testWidgets('a list with where each one is, which sorts', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    await _search(t, shell, 'jpg');
    expect(_where(t).toSet(), {
      'Photos/one.jpg',
      'Photos/two.jpg',
      'Photos \u203a 2025/beach.jpg',
    });
    expect(
      t.widget<MacListHeader>(find.byType(MacListHeader)).columns.keys,
      MacListColumn.results,
    );
    Future<void> title(String text) async {
      await t.tap(
        find.descendant(
          of: find.byType(MacListHeader),
          matching: find.text(text),
        ),
      );
      await t.pumpAndSettle();
    }

    await title('Name');
    expect(namesOf(t), ['beach.jpg', 'one.jpg', 'two.jpg']);
    await title('Name');
    expect(namesOf(t), ['two.jpg', 'one.jpg', 'beach.jpg']);
    await title('Where');
    expect(namesOf(t).last, 'beach.jpg');
  }, variant: shellPlatform);

  testWidgets('from every view, and back to it as it was', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    for (final mode in [
      ViewMode.tree,
      ViewMode.grid,
      ViewMode.gallery,
      ViewMode.columns,
    ]) {
      shell.pane(0)
        ..setViewMode(mode)
        ..clearSelection()
        ..selectOnly('Archive');
      await t.pumpAndSettle();
      expect(shell.state(0).selectionCount, 1, reason: '$mode');
      await _search(t, shell, 'jpg');
      expect(find.byType(MacListRow), findsNWidgets(3));
      expect(find.byType(MacColumns), findsNothing);
      // A second one still ends where the first began.
      await clickFile(t, 'one.jpg');
      shell.pane(0).setFilter('beach');
      await t.pumpAndSettle();
      expect(find.byType(MacListRow), findsOneWidget);
      shell.pane(0).closeSearch();
      await t.pumpAndSettle();
      expect(shell.state(0).viewMode, mode);
      expect(
        mode.byPath ? shell.state(0).tree.selected : shell.state(0).selected,
        {'Archive'},
        reason: '$mode',
      );
    }
  }, variant: shellPlatform);

  testWidgets('what was scrolled to and folded out comes back', (t) async {
    final client = FilesClient();
    client.folders!['']!.addAll([
      for (var i = 100; i < 300; i++) file('q$i.txt'),
    ]);
    final shell = await pumpMac(t, client: client);
    await shell.pane(0).expandNode('Photos');
    shell.pane(0).selectOnly('q250.txt');
    await t.pumpAndSettle();
    final at = t.getTopLeft(rowOf('q250.txt'));
    await _search(t, shell, 'jpg');
    shell.pane(0).closeSearch();
    await t.pumpAndSettle();
    expect(t.getTopLeft(rowOf('q250.txt')), at);
    expect(shell.state(0).tree.expanded, {'Photos'});
  }, variant: shellPlatform);

  testWidgets('Delete takes the one that was found, where it is', (t) async {
    final client = FilesClient();
    final shell = await pumpMac(t, client: client);
    shell.pane(0).selectOnly('beta.txt');
    await _search(t, shell, 'jpg');
    // Nothing is selected, so nothing goes.
    await shell.press(LogicalKeyboardKey.delete);
    expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
    await clickFile(t, 'one.jpg');
    // Ctrl and Shift add none: they are in many folders.
    await clickFile(t, 'beach.jpg', ctrl: true);
    expect(shell.state(0).search.selectedPath, 'Photos/2025/beach.jpg');
    await shell.press(LogicalKeyboardKey.delete);
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    expect(client.writes, ['operations/deletefile']);
    expect(
      client.sent('operations/deletefile').single['remote'],
      'Photos/2025/beach.jpg',
    );
  }, variant: shellPlatform);

  testWidgets('renaming one asks in a dialog, about the right folder', (
    t,
  ) async {
    final client = FilesClient();
    final shell = await pumpMac(t, client: client);
    await _search(t, shell, 'one');
    await clickFile(t, 'one.jpg');
    await shell.press(LogicalKeyboardKey.enter);
    expect(find.byType(KitRenameField), findsNothing);
    await t.enterText(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      'first.jpg',
    );
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(
      client.sent('operations/movefile').single['dstRemote'],
      'Photos/first.jpg',
    );
  }, variant: shellPlatform);

  testWidgets('opening a folder that was found ends the search', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    await _search(t, shell, '2025');
    final at = t.getRect(rowOf('2025')).centerLeft + const Offset(60, 0);
    await t.tapAt(at, kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 60));
    await t.tapAt(at, kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Photos/2025');
    expect(shell.state(0).search.inSubfolders, isFalse);
    expect(namesOf(t), ['beach.jpg']);
    expect(shell.state(0).hasSelection, isFalse);
  }, variant: shellPlatform);

  testWidgets('searching, stopped, failed and nothing found say so', (t) async {
    final client = FilesClient();
    final shell = await pumpMac(t, client: client);
    client.wait = const Duration(seconds: 3);
    shell.pane(0)
      ..setFilter('jpg')
      ..setSearchScope(SearchScope.subfolders);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Searching work'), findsOneWidget);
    await t.tap(find.text('Stop'));
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('The search was stopped'), findsOneWidget);
    client
      ..wait = null
      ..failList = {'': 'connection reset'};
    await t.tap(find.text('Search again'));
    await t.pumpAndSettle();
    expect(find.text('The search failed'), findsOneWidget);
    client.failList = {};
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.byType(MacListRow), findsNWidgets(3));
    shell.pane(0).setFilter('nowhere');
    await t.pumpAndSettle();
    expect(find.text('Nothing found'), findsOneWidget);
    await t.pump(const Duration(seconds: 9));
  }, variant: shellPlatform);
}

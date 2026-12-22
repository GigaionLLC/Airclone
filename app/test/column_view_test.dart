/// The column view's rules: what is selected, which folder is open, and what
/// another view makes of it. Two folders are on screen at once, so mixing them
/// up would delete the wrong thing.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

Map<String, dynamic> _e(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 1,
};

final _folders = {
  '': [_e('Photos', dir: true), _e('Music', dir: true), _e('a.txt')],
  'Photos': [_e('Photos/2025', dir: true), _e('Photos/2026', dir: true)],
  'Photos/2026': [_e('Photos/2026/dune.jpg'), _e('Photos/2026/sea.jpg')],
  'Music': [_e('Music/song.mp3')],
};

Future<Shell> _pump(WidgetTester t) async {
  final shell = await pumpShell(t, client: ShellClient()..folders = _folders);
  shell.pane(0).setViewMode(ViewMode.columns);
  await shell.pane(0).openColumn('Photos');
  await shell.pane(0).openColumn('Photos/2026');
  await t.pumpAndSettle();
  return shell;
}

CommandScope _scope(Shell s) {
  final home = s.tester.element(find.byType(HomeScreen));
  return CommandScope(home, home as WidgetRef);
}

void main() {
  testWidgets('the selection and the open folder are two folders', (t) async {
    final shell = await _pump(t);
    final s = shell.state(0);
    expect(s.columnPaths, ['', 'Photos', 'Photos/2026']);
    expect(s.openFolder, 'Photos/2026');
    expect(s.selectionFolder, 'Photos');
    // The getter that would be joined to the pane's folder stays empty.
    expect(s.selectedEntries, isEmpty);
    final group = selectionGroups(s).single;
    expect((group.parentPath, group.names.single), ('Photos', '2026'));
    final scope = _scope(shell);
    expect(scope.one!.path, 'Photos/2026');
  }, variant: shellPlatform);

  testWidgets('Paste goes to the open folder, Duplicate beside the original', (
    t,
  ) async {
    final shell = await _pump(t);
    AppCommands.copy.call(_scope(shell));
    // The folder is open: it cannot go into itself.
    expect(AppCommands.paste.blocked(_scope(shell)), isNotNull);
    shell.pane(0).selectTreeOnly('Photos/2026/dune.jpg');
    AppCommands.copy.call(_scope(shell));
    await AppCommands.paste.call(_scope(shell));
    await t.pumpAndSettle();
    final paste = shell.client.sent('operations/copyfile').last;
    expect(paste['srcRemote'], 'Photos/2026/dune.jpg');
    expect(paste['dstRemote'], 'Photos/2026/dune (2).jpg');

    shell.client.calls.clear();
    shell.pane(0).selectTreeOnly('Photos/2026/sea.jpg');
    await AppCommands.duplicate.call(_scope(shell));
    await t.pumpAndSettle();
    final copy = shell.client.sent('operations/copyfile').single;
    expect(copy['srcRemote'], 'Photos/2026/sea.jpg');
    expect(copy['dstRemote'], 'Photos/2026/sea (2).jpg');
    await t.pump(const Duration(seconds: 5));
  }, variant: shellPlatform);

  testWidgets('another folder in an earlier column drops what is right of it', (
    t,
  ) async {
    final shell = await _pump(t);
    shell.pane(0).selectTreeOnly('Photos/2026/sea.jpg');
    await shell.pane(0).openColumn('Music');
    expect(shell.state(0).columnPaths, ['', 'Music']);
    expect(shell.state(0).tree.selected, {'Music'});
    // Its listing is kept, so going back asks nothing.
    final asked = shell.client.sent('operations/list').length;
    await shell.pane(0).openColumn('Photos');
    expect(shell.client.sent('operations/list').length, asked);

    // Moving by keys opens a column without touching a selection still there.
    await shell.pane(0).openColumn('Photos/2026', select: false);
    expect(shell.state(0).tree.selected, {'Photos'});
    shell.pane(0).selectTreeOnly('Photos/2026/sea.jpg');
    shell.pane(0).closeColumnsAfter('Photos');
    expect(shell.state(0).columnPaths, ['', 'Photos']);
    expect(shell.state(0).hasSelection, isFalse, reason: 'it is off screen');
  }, variant: shellPlatform);

  testWidgets('Select all takes one column', (t) async {
    final shell = await _pump(t);
    shell.pane(0).selectAll();
    expect(shell.state(0).tree.selected, {'Photos/2025', 'Photos/2026'});
    expect(shell.state(0).columnPaths, ['', 'Photos']);
  }, variant: shellPlatform);

  testWidgets(
    'the list opens at the folder of the selection, and Back returns',
    (t) async {
      final shell = await _pump(t);
      final asked = shell.client.sent('operations/list').length;
      shell.pane(0).setViewMode(ViewMode.list);
      var s = shell.state(0);
      expect(s.path, 'Photos');
      expect(s.selected, {'2026'});
      expect(s.entries, hasLength(2));
      expect(s.tree.selected, isEmpty);
      expect(shell.client.sent('operations/list').length, asked);
      await shell.pane(0).back();
      await t.pumpAndSettle();
      s = shell.state(0);
      expect((s.path, s.entries.length), ('', 3));
    },
    variant: shellPlatform,
  );

  testWidgets('from a list, what is selected stays selected', (t) async {
    final shell = await pumpShell(t);
    shell.pane(0)
      ..toggleSelect('alpha.txt')
      ..setViewMode(ViewMode.columns);
    expect(shell.state(0).tree.selected, {'alpha.txt'});
    shell.pane(0).setViewMode(ViewMode.tree);
    expect(shell.state(0).tree.selected, {'alpha.txt'});
    shell.pane(0).setViewMode(ViewMode.grid);
    expect(shell.state(0).selected, {'alpha.txt'});
  }, variant: shellPlatform);
}

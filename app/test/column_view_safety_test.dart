// The column view shows a selected folder and that folder's contents at once.
// These tests hold the two apart: whatever is deleted, renamed, copied or
// inspected is the selection, and whatever is created or received goes into the
// open folder.
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/column_lister.dart';
import 'package:airclone/src/state/column_view.dart';
import 'package:airclone/src/state/entry_selection.dart';
import 'package:airclone/src/state/list_navigation.dart';
import 'package:airclone/src/state/tree_state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/column_engine.dart';

const _work = Remote(name: 'work', type: 'drive', fs: 'work:');

void main() {
  late ColumnEngine engine;
  late ColumnLister lister;
  late ColumnView view;

  /// The full paths an operation on the selection would touch, each built from
  /// the row's own folder.
  List<String> targets() => [
    for (final MapEntry(key: folder, value: files) in groupByParent(
      view.state.selectedRows,
    ).entries)
      for (final f in files) folder.isEmpty ? f.name : '$folder/${f.name}',
  ];

  void safety(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      // The same names on three levels: a path put together wrongly still
      // exists, and would be deleted without an error.
      engine = ColumnEngine()
        ..folders.addAll({
          '': ['Photos/', '2026/', 'a.txt'],
          'Photos': ['2025/', '2026/', 'a.txt'],
          'Photos/2025': ['a.txt'],
          'Photos/2026': ['2026/', 'a.txt', 'b.txt'],
          'Photos/2026/2026': ['a.txt'],
          '2026': ['a.txt'],
        });
      lister = ColumnLister(client: () => engine);
      view = ColumnView(lister, remote: _work)..openAt('');
      await tester.pump(const Duration(seconds: 1));
      await body(tester);
      view.dispose();
      lister.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  }

  Future<void> open(WidgetTester tester, List<String> clicks) async {
    for (final path in clicks) {
      view.click(path);
      await tester.pump(const Duration(seconds: 1));
    }
  }

  safety('a selected folder is the target, its contents are where things go', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026']);
    expect(targets(), ['Photos/2026']);
    expect(view.state.selectedRows.single.parentPath, 'Photos');
    expect(view.state.openFolder, 'Photos/2026');
    expect(view.state.folders, ['', 'Photos', 'Photos/2026']);
  });

  safety('a selected file is the target, its folder is where things go', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026', 'Photos/2026/a.txt']);
    expect(targets(), ['Photos/2026/a.txt']);
    expect(view.state.openFolder, 'Photos/2026');
  });

  safety('several rows open no column', (tester) async {
    await open(tester, ['Photos', 'Photos/2026']);
    view.click('Photos/2025', toggle: true);
    expect(targets(), ['Photos/2025', 'Photos/2026']);
    expect(view.state.openFolder, 'Photos');
    // Back to one folder, and its column is there again.
    view.click('Photos/2025', toggle: true);
    expect(targets(), ['Photos/2026']);
    expect(view.state.openFolder, 'Photos/2026');
  });

  safety('selecting in an earlier column drops the ones after it', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026', 'Photos/2026/2026']);
    view.click('a.txt');
    expect(targets(), ['a.txt']);
    expect(view.state.openFolder, '');
    expect(view.state.folders, ['']);
  });

  safety('Ctrl and Shift never reach into a second column', (tester) async {
    await open(tester, ['Photos', 'Photos/2026', 'Photos/2026/a.txt']);
    view.click('Photos/a.txt', toggle: true);
    expect(targets(), ['Photos/a.txt']);
    await open(tester, ['Photos/2026', 'Photos/2026/a.txt']);
    view.click('Photos/a.txt', extend: true);
    expect(targets(), ['Photos/a.txt']);
  });

  safety('going to a folder selects nothing, so Delete does nothing', (
    tester,
  ) async {
    view.openAt('Photos/2026');
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), isEmpty);
    expect(view.state.openFolder, 'Photos/2026');
  });

  safety('a click beside the rows makes that column the open one', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026']);
    view.clickEmpty('Photos');
    expect(targets(), isEmpty);
    expect(view.state.openFolder, 'Photos');
  });

  safety('Left from a file selects the folder it is in, in that parent', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026', 'Photos/2026/a.txt']);
    view.move(ListMove.left);
    expect(targets(), ['Photos/2026']);
    expect(view.state.openFolder, 'Photos/2026');
    view.move(ListMove.left);
    expect(targets(), ['Photos']);
    expect(view.state.openFolder, 'Photos');
  });

  safety('Left before the parent is listed has no target yet', (tester) async {
    view.openAt('Photos/2026');
    await tester.pump(const Duration(seconds: 1));
    engine.takes = (_) => const Duration(seconds: 5);
    view.leave();
    expect(targets(), isEmpty);
    await tester.pump(const Duration(seconds: 10));
    expect(targets(), ['Photos/2026']);
  });

  safety('a first column below the top: Left stops there, Up goes on', (
    tester,
  ) async {
    final inside = ColumnView(lister, remote: _work, first: 'Photos/2026')
      ..openAt('Photos/2026');
    await tester.pump(const Duration(seconds: 1));
    expect(inside.state.folders, ['Photos/2026']);
    inside
      ..click('Photos/2026/2026')
      ..leave();
    expect(inside.state.folders, ['Photos/2026', 'Photos/2026/2026']);
    expect(inside.state.selection.selected, {'Photos/2026/2026'});

    inside.up();
    // Nothing is a target before the parent is listed.
    expect(inside.state.selectedRows, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(inside.state.folders, ['Photos', 'Photos/2026']);
    expect(inside.state.selectedRows.single.parentPath, 'Photos');
    expect(inside.state.selectedRows.single.file.name, '2026');
    inside
      ..up()
      ..up();
    await tester.pump(const Duration(seconds: 1));
    expect(inside.state.folders, ['', 'Photos']);
    expect(inside.state.selectedRows.single.path, 'Photos');
    inside.dispose();
  });

  safety('showing an earlier column takes what is selected in it along', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026', 'Photos/2026/a.txt']);
    view.showColumn('Photos');
    expect(view.state.openFolder, 'Photos');
    expect(targets(), isEmpty);

    await open(tester, ['Photos/2026']);
    view.deselect();
    expect(targets(), isEmpty);
    expect(view.state.openFolder, 'Photos/2026');
    view
      ..click('Photos/a.txt')
      ..invertSelection();
    expect(targets(), ['Photos/2025', 'Photos/2026']);
    expect(view.state.openFolder, 'Photos');
  });

  safety(
    'a column whose folder is gone closes, and nothing in it is a target',
    (tester) async {
      await open(tester, ['Photos', 'Photos/2026', 'Photos/2026/a.txt']);
      engine.errors['Photos/2026'] = 'directory not found';
      view.reload(['Photos/2026']);
      await tester.pump(const Duration(seconds: 1));
      expect(view.state.openFolder, 'Photos');
      expect(targets(), isEmpty);
    },
  );

  safety('files that come in one by one are selected together', (tester) async {
    await open(tester, ['Photos', 'Photos/2025']);
    view
      ..deselect()
      ..selectAllWhenListed(['Photos/2025/x.txt', 'Photos/2025/y.txt']);
    engine.folders['Photos/2025'] = ['a.txt', 'x.txt'];
    view.reload(['Photos/2025']);
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), ['Photos/2025/x.txt']);
    engine.folders['Photos/2025'] = ['a.txt', 'x.txt', 'y.txt'];
    view.reload(['Photos/2025']);
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), ['Photos/2025/x.txt', 'Photos/2025/y.txt']);
    // Something else picked since: no more.
    view.selectAllWhenListed(['Photos/2025/z.txt']);
    view.click('Photos/2025/a.txt');
    engine.folders['Photos/2025']!.add('z.txt');
    view.reload(['Photos/2025']);
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), ['Photos/2025/a.txt']);
  });

  safety('a folder listed before the first file is there keeps waiting', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2025']);
    view
      ..deselect()
      ..selectAllWhenListed(['Photos/2025/x.txt']);
    engine.folders['Photos/2025'] = ['a.txt'];
    view.reload(['Photos/2025']);
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), isEmpty);
    engine.folders['Photos/2025'] = ['a.txt', 'x.txt'];
    view.reload(['Photos/2025']);
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), ['Photos/2025/x.txt']);
  });

  safety('what disappears from a folder is no longer selected', (tester) async {
    await open(tester, ['Photos', 'Photos/a.txt']);
    engine.folders['Photos'] = ['2025/', '2026/'];
    view.refresh();
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), isEmpty);
    expect(view.state.selection.isEmpty, isTrue);
    // It comes back under the same name, and not selected.
    engine.folders['Photos'] = ['2025/', '2026/', 'a.txt'];
    view.refresh();
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), isEmpty);
  });

  safety('an open folder that disappears closes, with all below it', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026', 'Photos/2026/a.txt']);
    engine.folders['Photos'] = ['2025/', 'a.txt'];
    view.reload(['Photos']);
    await tester.pump(const Duration(seconds: 1));
    expect(view.state.openFolder, 'Photos');
    expect(targets(), isEmpty);
    expect(view.state.listings.keys, isNot(contains('Photos/2026')));
  });

  safety('a filter and hidden items take rows out of the selection', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026', 'Photos/2026/a.txt']);
    view.click('Photos/2026/b.txt', toggle: true);
    expect(targets(), hasLength(2));
    view.setShown((folder, f) => f.name != 'a.txt');
    expect(targets(), ['Photos/2026/b.txt']);
    view.selectAll();
    expect(targets(), ['Photos/2026/2026', 'Photos/2026/b.txt']);
    // Names that are taken include the ones not shown.
    expect(view.state.knownNamesIn('Photos/2026'), contains('a.txt'));
  });

  safety('rows of another column cannot be put into the selection', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026']);
    view.selectIn(
      'Photos/2026',
      EntrySelection(selected: const ['Photos/2026/a.txt', 'Photos/a.txt']),
    );
    expect(targets(), ['Photos/2026/a.txt']);
  });

  safety('names are only known from a listing made while the column is open', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026']);
    expect(view.state.knownNamesIn('Photos/2026'), contains('b.txt'));
    view.click('Photos/2025');
    expect(view.state.knownNamesIn('Photos/2026'), isNull);

    // Shown at once from memory, but somebody may have added files since.
    engine.takes = (_) => const Duration(seconds: 5);
    view.click('Photos/2026');
    expect(view.state.rowsIn('Photos/2026'), hasLength(3));
    expect(view.state.knownNamesIn('Photos/2026'), isNull);
    await tester.pump(const Duration(seconds: 10));
    expect(view.state.knownNamesIn('Photos/2026'), hasLength(3));

    view.reload(['Photos/2026']);
    expect(view.state.knownNamesIn('Photos/2026'), isNull);
    engine.errors['Photos/2026'] = 'timed out';
    await tester.pump(const Duration(seconds: 10));
    expect(view.state.rowsIn('Photos/2026'), hasLength(3));
    expect(view.state.knownNamesIn('Photos/2026'), isNull);
  });

  safety('a renamed folder stays open and selected under its new name', (
    tester,
  ) async {
    await open(tester, ['Photos', 'Photos/2026']);
    engine.folders
      ..['Photos'] = ['2025/', 'Trip/', 'a.txt']
      ..['Photos/Trip'] = engine.folders.remove('Photos/2026')!;
    view.renamed('Photos/2026', 'Photos/Trip');
    expect(targets(), ['Photos/Trip']);
    expect(view.state.openFolder, 'Photos/Trip');
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), ['Photos/Trip']);
    expect(view.state.rowsIn('Photos/Trip'), hasLength(3));
  });

  safety('a folder just made is selected when it is listed, unless the user '
      'went on', (tester) async {
    await open(tester, ['Photos', 'Photos/2026']);
    engine.folders['Photos/2026'] = ['2026/', 'a.txt', 'b.txt', 'New/'];
    view
      ..reload(['Photos/2026'])
      ..selectWhenListed('Photos/2026/New');
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), ['Photos/2026/New']);

    engine.folders['Photos/2026']!.add('Newer/');
    view
      ..clickEmpty('Photos/2026')
      ..reload(['Photos/2026'])
      ..selectWhenListed('Photos/2026/Newer')
      ..click('Photos/2026/a.txt');
    await tester.pump(const Duration(seconds: 1));
    expect(targets(), ['Photos/2026/a.txt']);
  });
}

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/file_grid.dart';
import 'package:airclone/src/ui/file_row.dart';
import 'package:airclone/src/ui/media_gallery.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone/src/ui/pane_search_box.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _remote = Remote(name: 'gd', type: 'drive', fs: 'gd:');
const _quick = Duration(milliseconds: 100);

RcloneFile _file(String name, {bool dir = false}) =>
    RcloneFile(name: name, path: name, isDir: dir, size: 1);

/// A two-level folder of rows wired the way the pane wires them: [path] is
/// where it is, and opening a folder replaces the rows at once.
class _List extends StatefulWidget {
  const _List({this.tapOpensFolder = true});
  final bool tapOpensFolder;
  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> {
  String path = '';
  final selected = <String>{};
  final log = <String>[];

  List<RcloneFile> get _rows => path.isEmpty
      ? [_file('dir', dir: true), _file('a.jpg'), _file('b.jpg')]
      : [_file('inner', dir: true), _file('c.jpg')];

  void toggle(String n) {
    log.add('toggle $n');
    setState(() => selected.contains(n) ? selected.remove(n) : selected.add(n));
  }

  void open(RcloneFile f) {
    log.add('open ${f.name}');
    if (widget.tapOpensFolder) setState(() => path = f.name);
  }

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      for (final f in _rows)
        FileRow(
          file: f,
          selected: selected.contains(f.name),
          selectionMode: false,
          tapOpensFolder: widget.tapOpensFolder,
          dragData: PaneDragData(_remote, path, [f]),
          onOpen: () => open(f),
          onToggle: () => toggle(f.name),
          onPreview: () => log.add('preview ${f.name}'),
          onContextMenu: (_) {},
          onDropInto: (_) {},
        ),
    ],
  );
}

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: child),
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  _ListState state(WidgetTester tester) => tester.state(find.byType(_List));

  testWidgets('a click on a file selects it at once', (tester) async {
    await _pump(tester, const _List());
    await tester.tap(find.text('a.jpg'));
    expect(state(tester).selected, {'a.jpg'});
    await tester.pump(kDoubleTapTimeout);
    expect(state(tester).log, ['toggle a.jpg']);
  });

  testWidgets('a double-click opens and leaves the selection as it was', (
    tester,
  ) async {
    await _pump(tester, const _List());
    await tester.tap(find.text('b.jpg'));
    await tester.pump(const Duration(seconds: 1));
    for (final name in ['a.jpg', 'b.jpg']) {
      state(tester).log.clear();
      await tester.tap(find.text(name));
      await tester.pump(_quick);
      await tester.tap(find.text(name));
      await tester.pump(const Duration(seconds: 1));
      expect(state(tester).log.last, 'preview $name');
      expect(state(tester).log.where((l) => l.startsWith('preview')).length, 1);
      expect(state(tester).selected, {'b.jpg'});
    }
  });

  testWidgets('two slow clicks, or quick clicks on two rows, just select', (
    tester,
  ) async {
    await _pump(tester, const _List());
    await tester.tap(find.text('a.jpg'));
    await tester.pump(_quick);
    await tester.tap(find.text('b.jpg'));
    expect(state(tester).selected, {'a.jpg', 'b.jpg'});
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('b.jpg'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(state(tester).selected, {'a.jpg'});
    expect(state(tester).log, isNot(contains(startsWith('preview'))));
  });

  testWidgets('a folder opens on the first click, and the second click of a '
      'double-click does not reach the rows that replaced it', (tester) async {
    await _pump(tester, const _List());
    final at = tester.getCenter(find.text('dir'));
    await tester.tapAt(at);
    expect(state(tester).path, 'dir');
    await tester.pump(_quick);
    await tester.tapAt(at); // now over "inner"
    await tester.pump(const Duration(seconds: 1));
    expect(state(tester).log, ['open dir']);
    // The next real click works.
    await tester.tapAt(at);
    await tester.pump(const Duration(seconds: 1));
    expect(state(tester).log, ['open dir', 'open inner']);
  });

  testWidgets('in the tree a folder click selects and a double-click opens', (
    tester,
  ) async {
    await _pump(tester, const _List(tapOpensFolder: false));
    await tester.tap(find.text('dir'));
    expect(state(tester).selected, {'dir'});
    await tester.pump(_quick);
    await tester.tap(find.text('dir'));
    await tester.pump(const Duration(seconds: 1));
    expect(state(tester).selected, isEmpty);
    expect(state(tester).log.last, 'open dir');
  });

  testWidgets('pressing Enter twice is not a double-click', (tester) async {
    await _pump(tester, const _List());
    Focus.of(tester.element(find.text('a.jpg'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(_quick);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(seconds: 1));
    expect(state(tester).log, ['toggle a.jpg', 'toggle a.jpg']);
  });

  testWidgets('a double-click on a search result gives the highlight back to '
      'the one that had it', (tester) async {
    final log = <String>[];
    SearchHit hit(String n) =>
        SearchHit(entry: _file(n), relParent: '', parentPath: '');
    await _pump(
      tester,
      SearchResultsList(
        state: BrowserState(
          remote: _remote,
          filter: 'jpg',
          search: PaneSearch(
            scope: SearchScope.subfolders,
            status: SearchScanStatus.done,
            hits: [hit('a.jpg'), hit('b.jpg')],
            selectedPath: 'b.jpg',
          ),
        ),
        onOpen: (_) {},
        onPreview: (h) => log.add('preview ${h.absPath}'),
        onSelect: (h) => log.add('select ${h.absPath}'),
        onRestoreSelected: (h) => log.add('restore ${h?.absPath}'),
        onContextMenu: (_, _) {},
      ),
    );
    await tester.tap(find.textContaining('a.jpg'));
    await tester.pump(_quick);
    await tester.tap(find.textContaining('a.jpg'));
    await tester.pump(const Duration(seconds: 1));
    expect(log, ['select a.jpg', 'restore b.jpg', 'preview a.jpg']);
  });

  for (final media in [false, true]) {
    testWidgets('${media ? 'gallery' : 'grid'}: a click selects at once, a '
        'double-click opens', (tester) async {
      final log = <String>[];
      final entries = [_file('a.jpg')];
      final browser = BrowserState(remote: _remote, entries: entries);
      void onToggle(RcloneFile f) => log.add('toggle');
      void onPreview(RcloneFile f) => log.add('preview');
      await _pump(
        tester,
        media
            ? MediaGallery(
                entries: entries,
                state: browser,
                remote: _remote,
                gridSize: 112,
                onOpen: (_) {},
                onToggle: onToggle,
                onSwitchToList: () {},
                onPreview: onPreview,
                onContextMenu: (_, _) {},
                onDropInto: (_, _) {},
                thumbRequestFor: (_) => null,
              )
            : FileGrid(
                entries: entries,
                state: browser,
                remote: _remote,
                gridSize: 112,
                onOpen: (_) {},
                onToggle: onToggle,
                onPreview: onPreview,
                onContextMenu: (_, _) {},
                onDropInto: (_, _) {},
                thumbRequestFor: (_) => null,
              ),
      );
      final tile = find.descendant(
        of: find.byType(media ? MediaGallery : FileGrid),
        matching: find.byType(InkWell),
      );
      await tester.tap(tile);
      expect(log, ['toggle']);
      await tester.pump(_quick);
      await tester.tap(tile);
      await tester.pump(const Duration(seconds: 1));
      expect(log, ['toggle', 'toggle', 'preview']);
    });
  }
}

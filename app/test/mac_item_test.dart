/// The parts every view of files in the macOS Style layout draws.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/mac/mac_item.dart';
import 'package:airclone/src/ui/mac/mac_message.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _style = TextStyle(fontSize: 10);
const _remote = Remote(name: 'work', type: 'drive', fs: 'work:');

RcloneFile _file(String name, {bool dir = false, int size = 10}) =>
    RcloneFile(name: name, path: name, isDir: dir, size: size);

Future<BuildContext> _context(WidgetTester t) async {
  late BuildContext at;
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          at = context;
          return const SizedBox();
        },
      ),
    ),
  );
  return at;
}

void main() {
  testWidgets('a long name keeps its ending', (t) async {
    final context = await _context(t);
    // Every letter of the test font is 10 wide.
    String cut(String name, double room, [int lines = 1]) =>
        macShortName(context, name, style: _style, room: room, lines: lines);
    expect(cut('dune.jpg', 80), 'dune.jpg');
    expect(cut('2026-05-04 holiday.png', 120), '2026-\u2026ay.png');
    expect(cut('a long folder name', 100), 'a lon\u2026name');
    // Nothing longer than the room, whatever it is made of.
    for (final name in [
      '\u5f88\u957f\u7684\u6587\u4ef6\u540d\u5b57.txt',
      'family \u{1F468}\u200D\u{1F469}\u200D\u{1F467} pictures.jpeg',
      'no-dot-at-all-in-this-very-long-name',
      '.a-hidden-file-with-a-long-name',
    ]) {
      final short = cut(name, 90);
      expect(short, contains('\u2026'), reason: name);
      expect(macTextWidth(context, short, _style), lessThanOrEqualTo(90));
    }
    expect(cut('some-very-long-file-name-here.png', 100, 2), endsWith('.png'));
    expect(cut('x.png', 3), '\u2026');
  });

  testWidgets('a name that was cut is whole for a screen reader', (t) async {
    const name = 'a-very-long-file-name-that-does-not-fit.png';
    await t.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(width: 100, child: MacName(name, style: _style)),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.text(name), findsNothing);
    expect(find.bySemanticsLabel(name), findsOneWidget);
    expect(find.byTooltip(name), findsOneWidget);
  });

  testWidgets('dates and sizes', (t) async {
    final context = await _context(t);
    final now = DateTime(2026, 6, 10, 9);
    String date(DateTime? at, {bool long = false}) =>
        macDate(context, at, now: now, long: long);
    expect(date(DateTime(2026, 6, 10, 0, 5)), 'Today at 12:05 AM');
    expect(date(DateTime(2026, 6, 9, 23, 59)), 'Yesterday at 11:59 PM');
    expect(date(DateTime(2026, 6, 3, 16, 11)), 'Jun 3, 2026');
    expect(
      date(DateTime(2026, 6, 3, 16, 11), long: true),
      'Jun 3, 2026 at 4:11 PM',
    );
    // Tomorrow, from a clock that is ahead.
    expect(date(DateTime(2026, 6, 11, 1)), 'Jun 11, 2026');
    expect(date(null), '--');
    expect(macSize(_file('a', size: 0)), '0 B');
    expect(macSize(_file('a', size: -1)), '--');
    expect(macSize(_file('a', dir: true)), '--');
    expect(macKind(_file('a', dir: true)), 'Folder');
  });

  test('empty only after a listing that succeeded', () {
    BrowserState at({
      List<RcloneFile> rows = const [],
      bool loading = false,
      String? error,
      TreeState tree = TreeState.empty,
    }) => BrowserState(
      remote: _remote,
      entries: rows,
      loading: loading,
      error: error,
      viewMode: ViewMode.columns,
      tree: tree,
    );
    final rows = [_file('a')];
    expect(macFolderState(at(), ''), MacFolderState.empty);
    expect(macFolderState(at(loading: true), ''), MacFolderState.loading);
    expect(macFolderState(at(error: 'no'), ''), MacFolderState.failed);
    // A failed refresh keeps what was there.
    expect(
      macFolderState(at(rows: rows, error: 'no'), ''),
      MacFolderState.shown,
    );
    expect(macFolderState(at(), 'Photos'), MacFolderState.notAsked);
    expect(
      macFolderState(at(tree: const TreeState(loading: {'Photos'})), 'Photos'),
      MacFolderState.loading,
    );
    expect(
      macFolderState(
        at(tree: const TreeState(errors: {'Photos': 'no'})),
        'Photos',
      ),
      MacFolderState.failed,
    );
    expect(
      macFolderState(
        at(tree: const TreeState(children: {'Photos': []})),
        'Photos',
      ),
      MacFolderState.empty,
    );
  });
}

/// The files of the Explorer layout over the real [HomeScreen]: hidden items,
/// the ends of names, boxes to tick, groups, Content, and what a double-click
/// and the middle button do.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/hidden_files.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/state/os_integration.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_row_search.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:airclone/src/ui/preview_dialog.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_shot.dart';
import 'support/shell_harness.dart';

const _on = <String, Object>{
  'show_experimental_layouts': true,
  'layout_desktop': 'explorer',
};

Map<String, dynamic> _entry(
  String path, {
  bool dir = false,
  int size = 2048,
  DateTime? time,
}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : size,
  'ModTime': (time ?? DateTime(2001, 2, 3)).toUtc().toIso8601String(),
};

class _Os extends OsIntegration {
  final opened = <String>[];
  bool works = true;

  @override
  Future<bool> openWithDefaultApp(String path) async {
    opened.add(path);
    return works;
  }
}

/// Also answers a search through the subfolders.
class _Client extends ShellClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final answer = await super.rpc(method, params);
    return (params?['opt'] as Map?)?['recurse'] == true
        ? {
            'list': [for (final f in folders!.values) ...f],
          }
        : answer;
  }
}

ShellClient _client() {
  final now = DateTime.now();
  return _Client()
    ..folders = {
      '': [
        _entry('.git', dir: true),
        _entry('Docs', dir: true, time: now),
        _entry('.env', time: now),
        _entry('a.txt', time: now),
        _entry('b.txt'),
        _entry('c.pdf', size: 0),
      ],
      'Docs': [_entry('Docs/.x'), _entry('Docs/report.txt')],
      '.git': [],
    };
}

final _header = find.byKey(const ValueKey('explorer check all'));
final _headings = find.byType(ExplorerGroupHeading);

extension on Shell {
  WindowTabsState get tabs => container.read(windowTabsProvider);
  Set<String> get picked => state(0).selected;

  Future<void> settle() async {
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> options(LayoutOptions Function(LayoutOptions o) how) async {
    container.read(layoutOptionsProvider.notifier).change(how);
    await settle();
  }

  Future<void> show(ExplorerView view, [ExplorerGroupBy? by]) async {
    final views = container.read(explorerViewProvider.notifier);
    views.choose(0, view);
    if (by != null) views.groupBy(0, by);
    await settle();
  }

  Finder item(String name) => find.byWidgetPredicate(
    (w) => w is ExplorerFileItem && w.file.name == name,
  );
  ExplorerFileItem widget(String name) =>
      tester.widget<ExplorerFileItem>(item(name));
  List<String> get rows => [
    for (final w in tester.widgetList<ExplorerFileItem>(
      find.byType(ExplorerFileItem),
    ))
      w.file.name,
  ];
  Offset at(String name) =>
      tester.getTopLeft(item(name)) + const Offset(60, 12);
  List<String> get headings => [
    for (final w in tester.widgetList<ExplorerGroupHeading>(_headings))
      '${w.title}${w.folded ? ' >' : ''}',
  ];
  Offset heading(String title) =>
      tester.getCenter(find.widgetWithText(ExplorerGroupHeading, title));
  Offset arrow(String title) =>
      tester.getBottomLeft(find.widgetWithText(ExplorerGroupHeading, title)) +
      const Offset(12, -12);

  Future<void> click(Offset at, {int button = kPrimaryButton}) async {
    await tester.tapAt(at, buttons: button, kind: PointerDeviceKind.mouse);
    await settle();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> doubleClick(Offset at) async {
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await settle();
  }

  Future<void> key(LogicalKeyboardKey k, {bool ctrl = false}) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(k);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle();
  }

  List<String> get renamed => [
    for (final p in client.sent('operations/movefile'))
      '${p['srcRemote']} > ${p['dstRemote']}',
  ];
}

Future<Shell> _pump(
  WidgetTester t, {
  Remote open = kDrive,
  ShellClient? client,
  _Os? os,
  HiddenFlagsReader? flags,
  Size size = const Size(1400, 900),
  double textScale = .5,
  Brightness brightness = Brightness.light,
}) => pumpShell(
  t,
  brightness: brightness,
  textScale: textScale,
  prefs: _on,
  skin: Skin.windows,
  size: size,
  client: client ?? _client(),
  open: open,
  overrides: [
    osIntegrationProvider.overrideWithValue(os ?? _Os()),
    hiddenFlagsProvider.overrideWithValue(flags),
  ],
);

void main() {
  group('hidden items', () {
    testWidgets('shown: paler. Left out: gone, counted, not selected', (
      t,
    ) async {
      final s = await _pump(t);
      expect(s.rows, containsAll(['.git', '.env', 'a.txt']));
      expect(s.widget('.env').hidden, isTrue);
      expect(s.widget('a.txt').hidden, isFalse);
      expect(find.text('6 items'), findsOneWidget);
      await s.click(s.at('a.txt'));
      await s.key(LogicalKeyboardKey.keyA, ctrl: true);
      expect(s.picked, hasLength(6));

      await s.options((o) => o.copyWith(hiddenItems: false));
      expect(s.rows, ['Docs', 'a.txt', 'b.txt', 'c.pdf']);
      expect(s.picked, {'Docs', 'a.txt', 'b.txt', 'c.pdf'});
      expect(find.text('4 items (2 hidden)'), findsOneWidget);
      s.set(inspectorVisibleProvider, true);
      s.pane(0).clearSelection();
      await s.settle();
      expect(find.text('4 (2 hidden)'), findsOneWidget);
      s.set(inspectorVisibleProvider, false);
      await s.settle();
      await s.click(s.at('a.txt'));

      await s.key(LogicalKeyboardKey.escape);
      await s.key(LogicalKeyboardKey.keyA, ctrl: true);
      await s.key(LogicalKeyboardKey.delete);
      expect(find.textContaining('Delete 4 items'), findsOneWidget);
      await s.click(t.getCenter(find.widgetWithText(FilledButton, 'Delete')));
      expect(
        {
          for (final m in ['operations/deletefile', 'operations/purge'])
            for (final p in s.client.sent(m)) p['remote'],
        },
        {'Docs', 'a.txt', 'b.txt', 'c.pdf'},
      );
      await t.pumpAndSettle(const Duration(seconds: 5));
    }, variant: shellPlatform);

    testWidgets('a folder with nothing else, and a filter that finds one', (
      t,
    ) async {
      final client = _client();
      client.folders!['Docs'] = [_entry('Docs/.x')];
      final s = await _pump(t, client: client);
      await s.options((o) => o.copyWith(hiddenItems: false));
      s.pane(0).setFilter('.env');
      await s.settle();
      expect(
        find.text('No matches. 1 hidden item is not shown.'),
        findsOneWidget,
      );
      await s.pane(0).navigateTo('Docs');
      await s.settle();
      expect(
        find.text('This folder is empty. 1 hidden item is not shown.'),
        findsOneWidget,
      );
      expect(find.text('0 items (1 hidden)'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('in the tree', (t) async {
      final s = await _pump(t);
      await s.show(ExplorerView.tree);
      await s.pane(0).expandNode('Docs');
      await s.settle();
      expect(s.rows, contains('.x'));
      s.pane(0).selectAll();
      await s.options((o) => o.copyWith(hiddenItems: false));
      expect(s.rows, ['Docs', 'report.txt', 'a.txt', 'b.txt', 'c.pdf']);
      expect(s.state(0).tree.selected, isNot(contains('Docs/.x')));
    }, variant: shellPlatform);

    testWidgets('a rename says that a hidden file has the name', (t) async {
      final s = await _pump(t);
      await s.options((o) => o.copyWith(hiddenItems: false));
      await s.click(s.at('a.txt'));
      await s.key(LogicalKeyboardKey.f2);
      final box = find.descendant(
        of: s.item('a.txt'),
        matching: find.byType(TextField),
      );
      await t.enterText(box, '.env');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await s.settle();
      expect(
        find.text('A hidden file named ".env" already exists here.'),
        findsOneWidget,
      );
      expect(s.renamed, isEmpty);
      await s.key(LogicalKeyboardKey.escape);
    }, variant: shellPlatform);

    testWidgets('on a Windows disk Windows says what is hidden', (t) async {
      final s = await _pump(
        t,
        open: kDisk.remote,
        flags: (folders) async => {
          for (final f in folders) f: {'b.txt'},
        },
      );
      await s.options((o) => o.copyWith(hiddenItems: false));
      expect(s.rows, contains('.git'));
      expect(s.rows, isNot(contains('b.txt')));
    }, variant: shellPlatform);
  });

  group('names without their end', () {
    testWidgets('a rename keeps the end', (t) async {
      final s = await _pump(t);
      await s.options((o) => o.copyWith(extensions: false));
      expect(s.widget('a.txt').name, 'a');
      expect(s.widget('.env').name, '.env');
      await s.click(s.at('a.txt'));
      await s.key(LogicalKeyboardKey.f2);
      final box = find.descendant(
        of: s.item('a.txt'),
        matching: find.byType(TextField),
      );
      expect(t.widget<TextField>(box).controller!.text, 'a');
      // The whole name is what counts: b.txt is there already.
      await t.enterText(box, 'b');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await s.settle();
      expect(find.textContaining('named "b.txt" already'), findsOneWidget);
      await t.enterText(box, 'new');
      // Turned on again while the name is typed: the end must not get lost.
      await s.options((o) => o.copyWith(extensions: true));
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await s.settle();
      expect(s.renamed, ['a.txt > new.txt']);
    }, variant: shellPlatform);

    testWidgets('and so does the dialog, in the tree', (t) async {
      final s = await _pump(t);
      await s.options((o) => o.copyWith(extensions: false));
      await s.show(ExplorerView.tree);
      await s.click(s.at('a.txt'));
      await s.key(LogicalKeyboardKey.f2);
      final box = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(t.widget<TextField>(box).controller!.text, 'a');
      await t.enterText(box, 'new');
      await t.tap(find.widgetWithText(FilledButton, 'Rename'));
      await s.settle();
      expect(s.renamed, ['a.txt > new.txt']);
    }, variant: shellPlatform);

    testWidgets('a question about deleting says the whole name', (t) async {
      final s = await _pump(t);
      await s.options((o) => o.copyWith(extensions: false));
      await s.click(s.at('a.txt'));
      await s.key(LogicalKeyboardKey.delete);
      expect(find.text('Delete "a.txt"?'), findsOneWidget);
      await s.click(t.getCenter(find.text('Cancel')));
    }, variant: shellPlatform);
  });

  group('boxes to tick', () {
    Finder boxOf(Shell s, String name) => find.descendant(
      of: s.item(name),
      matching: find.byKey(const ValueKey('explorer item box')),
    );
    final glyph = find.byType(Icon);

    testWidgets('a click changes one item, and the one on top all', (t) async {
      final s = await _pump(t);
      expect(boxOf(s, 'a.txt'), findsNothing);
      final without = t.getTopLeft(find.text('a.txt').first);
      await s.options((o) => o.copyWith(checkBoxes: true));
      expect(
        t.getTopLeft(find.text('a.txt').first).dx - without.dx,
        ExplorerFileItem.boxRoom,
      );
      Finder drawn(String name) =>
          find.descendant(of: boxOf(s, name), matching: glyph);
      expect(drawn('a.txt'), findsNothing);
      await s.click(t.getCenter(boxOf(s, 'a.txt')));
      await s.click(t.getCenter(boxOf(s, 'c.pdf')));
      expect(s.picked, {'a.txt', 'c.pdf'});
      expect(drawn('a.txt'), findsOneWidget);
      expect(drawn('b.txt'), findsNothing);
      // Two quick ones do not open it.
      await s.doubleClick(t.getCenter(boxOf(s, 'c.pdf')));
      expect(s.picked, {'a.txt', 'c.pdf'});

      await s.click(t.getCenter(_header));
      expect(s.picked, isEmpty);
      await s.click(t.getCenter(_header));
      expect(s.picked, hasLength(6));
    }, variant: shellPlatform);

    testWidgets('they are there in every view', (t) async {
      final s = await _pump(t);
      await s.options((o) => o.copyWith(checkBoxes: true));
      for (final v in ExplorerView.values) {
        if (v == ExplorerView.gallery) continue;
        s.pane(0).clearSelection();
        await s.show(v);
        await s.click(t.getCenter(boxOf(s, 'a.txt')));
        await s.click(t.getCenter(boxOf(s, 'b.txt')));
        expect(v == ExplorerView.tree ? s.state(0).tree.selected : s.picked, {
          'a.txt',
          'b.txt',
        }, reason: v.label);
        expect(t.takeException(), isNull);
      }
    }, variant: shellPlatform);
  });

  testWidgets('Content: one column, with the facts at the end', (t) async {
    final s = await _pump(t);
    await s.show(ExplorerView.content);
    final row = t.getRect(s.item('a.txt'));
    expect(row.height, 48);
    expect(t.getRect(s.item('b.txt')).top, row.bottom);
    expect(row.width, greaterThan(700));
    Finder on(String text) =>
        find.descendant(of: s.item('a.txt'), matching: find.text(text));
    expect(on('Text document'), findsOneWidget);
    expect(on('Size: 2.0 KB'), findsOneWidget);
    expect(
      find.descendant(
        of: s.item('a.txt'),
        matching: find.textContaining('Date modified: '),
      ),
      findsOneWidget,
    );
    await s.click(s.at('a.txt'));
    await s.key(LogicalKeyboardKey.arrowDown);
    expect(s.picked, {'b.txt'});
  }, variant: shellPlatform);

  group('groups', () {
    testWidgets('fold, and what is folded is not selected', (t) async {
      final s = await _pump(t);
      await s.show(ExplorerView.details, ExplorerGroupBy.modified);
      expect(s.headings, ['Today', 'A long time ago']);
      expect(s.rows, ['Docs', '.env', 'a.txt', '.git', 'b.txt', 'c.pdf']);

      await s.click(s.at('a.txt'));
      await s.key(LogicalKeyboardKey.keyA, ctrl: true);
      await s.click(s.arrow('Today'));
      expect(s.headings, ['Today >', 'A long time ago']);
      expect(s.rows, ['.git', 'b.txt', 'c.pdf']);
      expect(s.picked, {'.git', 'b.txt', 'c.pdf'});
      // Whatever asks for all of them.
      s.pane(0).selectAll();
      await s.settle();
      expect(s.picked, {'.git', 'b.txt', 'c.pdf'});
      s.pane(0).invertSelection();
      await s.settle();
      expect(s.picked, isEmpty);
      // One that is to be shown comes into view.
      s.pane(0).selectOnly('a.txt');
      await s.settle();
      expect(s.headings, ['Today', 'A long time ago']);
      expect(s.picked, {'a.txt'});
    }, variant: shellPlatform);

    testWidgets('a file that moves to a folded group is let go of', (t) async {
      final client = _client();
      final s = await _pump(t, client: client);
      await s.show(ExplorerView.details, ExplorerGroupBy.modified);
      await s.click(s.arrow('A long time ago'));
      await s.click(s.at('a.txt'));
      await s.key(LogicalKeyboardKey.keyA, ctrl: true);
      expect(s.picked, {'Docs', '.env', 'a.txt'});
      client.folders![''] = [
        for (final f in client.folders!['']!)
          f['Name'] == 'a.txt' ? _entry('a.txt') : f,
      ];
      await s.pane(0).refresh();
      await s.settle();
      expect(s.picked, {'Docs', '.env'});
      await s.key(LogicalKeyboardKey.delete);
      expect(find.textContaining('Delete 2 items'), findsOneWidget);
      await s.click(t.getCenter(find.text('Cancel')));
    }, variant: shellPlatform);

    testWidgets('midnight moves a file to a folded group', (t) async {
      var now = DateTime(2026, 12, 21, 23, 59);
      ExplorerFileArea.now = () => now;
      addTearDown(() => ExplorerFileArea.now = DateTime.now);
      final client = ShellClient()
        ..folders = {
          '': [
            _entry('new.txt', time: DateTime(2026, 12, 21, 12)),
            _entry('old.txt', time: DateTime(2026, 12, 20, 12)),
            _entry('older.txt'),
          ],
        };
      final s = await _pump(t, client: client);
      await s.show(ExplorerView.details, ExplorerGroupBy.modified);
      expect(s.headings, ['Today', 'Yesterday', 'A long time ago']);
      await s.click(s.arrow('Yesterday'));
      await s.click(s.at('new.txt'));
      await s.key(LogicalKeyboardKey.keyA, ctrl: true);
      expect(s.picked, {'new.txt', 'older.txt'});
      now = DateTime(2026, 12, 22, 0, 1);
      // Anything that draws the files again.
      await s.options((o) => o.copyWith(checkBoxes: true));
      expect(s.rows, isNot(contains('new.txt')));
      expect(s.picked, {'older.txt'});
    }, variant: shellPlatform);

    testWidgets('Enter opens what was selected after a heading had the keys', (
      t,
    ) async {
      final os = _Os();
      final s = await _pump(t, open: kDisk.remote, os: os);
      await s.show(ExplorerView.details, ExplorerGroupBy.modified);
      await s.click(s.at('a.txt'));
      await s.key(LogicalKeyboardKey.arrowLeft);
      expect(s.headings.first, 'Today >');
      s.pane(0).selectOnly('b.txt');
      await s.settle();
      await s.key(LogicalKeyboardKey.enter);
      expect(s.picked, {'b.txt'});
      expect(os.opened, ['X:/b.txt']);
    }, variant: shellPlatform);

    testWidgets('all folded is not an empty folder', (t) async {
      final s = await _pump(t);
      await s.show(ExplorerView.content, ExplorerGroupBy.modified);
      await s.click(s.arrow('Today'));
      await s.click(s.arrow('A long time ago'));
      expect(s.rows, isEmpty);
      expect(s.headings, ['Today >', 'A long time ago >']);
      expect(find.textContaining('empty'), findsNothing);
      await s.doubleClick(s.heading('Today'));
      expect(s.headings.first, 'Today');
    }, variant: shellPlatform);

    testWidgets('a click on a heading selects what is under it', (t) async {
      final s = await _pump(t);
      await s.show(ExplorerView.details, ExplorerGroupBy.modified);
      await s.click(s.heading('Today'));
      expect(s.picked, {'Docs', '.env', 'a.txt'});
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await s.click(s.heading('A long time ago'));
      expect(s.picked, hasLength(6));
      await s.click(s.heading('Today'));
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(s.picked, {'.git', 'b.txt', 'c.pdf'});
      // Folded: what is selected is on screen again.
      await s.click(s.arrow('Today'));
      await s.click(s.heading('Today'));
      expect(s.headings, ['Today', 'A long time ago']);
      expect(s.picked, {'Docs', '.env', 'a.txt'});
    }, variant: shellPlatform);

    testWidgets('the arrows fold, and skip what is folded', (t) async {
      final s = await _pump(t);
      await s.show(ExplorerView.details, ExplorerGroupBy.type);
      expect(s.headings, [
        'File folder',
        'File',
        'PDF document',
        'Text document',
      ]);
      await s.click(s.at('c.pdf'));
      await s.key(LogicalKeyboardKey.arrowLeft);
      expect(s.headings[2], 'PDF document >');
      expect(s.picked, isEmpty);
      await s.key(LogicalKeyboardKey.arrowUp);
      expect(s.picked, {'.env'});
      await s.key(LogicalKeyboardKey.arrowDown);
      expect(s.picked, isEmpty, reason: 'on the folded heading');
      await s.key(LogicalKeyboardKey.arrowDown);
      expect(s.picked, {'a.txt'});
      await s.key(LogicalKeyboardKey.arrowUp);
      await s.key(LogicalKeyboardKey.arrowRight);
      expect(s.headings[2], 'PDF document');
      await s.key(LogicalKeyboardKey.arrowRight);
      expect(s.picked, {'c.pdf'});
      await s.key(LogicalKeyboardKey.arrowLeft);
      await s.key(LogicalKeyboardKey.space);
      expect(s.picked, {'c.pdf'}, reason: 'selects the group');
      expect(s.headings[2], 'PDF document');
    }, variant: shellPlatform);

    testWidgets('another folder starts unfolded, other views have none', (
      t,
    ) async {
      final s = await _pump(t);
      await s.show(ExplorerView.details, ExplorerGroupBy.name);
      expect(s.headings, ['A - H']);
      await s.click(s.arrow('A - H'));
      await s.pane(0).navigateTo('Docs');
      await s.settle();
      expect(s.headings, ['Q - Z']);
      await s.show(ExplorerView.tiles);
      expect(_headings, findsNothing);
    }, variant: shellPlatform);

    testWidgets('the selection box goes past headings', (t) async {
      final s = await _pump(t);
      await s.show(ExplorerView.content, ExplorerGroupBy.modified);
      final area = t.getRect(find.byType(ExplorerFileArea));
      final g = await t.startGesture(
        Offset(area.left + 200, t.getBottomLeft(s.item('c.pdf')).dy + 40),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveTo(t.getCenter(s.item('b.txt')));
      await t.pump();
      expect(s.picked, {'b.txt', 'c.pdf'});
      await g.moveTo(t.getCenter(s.item('a.txt')));
      await t.pump();
      await g.up();
      await s.settle();
      expect(s.picked, {'a.txt', '.git', 'b.txt', 'c.pdf'});
    }, variant: shellPlatform);

    testWidgets('of 10,000 files only those on screen are built', (t) async {
      final client = ShellClient()
        ..folders = {
          '': [
            for (var i = 0; i < 10000; i++)
              _entry('${i.isEven ? 'a' : 'z'} $i.txt', size: i),
          ],
        };
      final s = await _pump(t, client: client);
      await s.show(ExplorerView.details, ExplorerGroupBy.name);
      expect(s.rows.length, lessThan(80));
      await s.key(LogicalKeyboardKey.end);
      expect(s.picked, {'z 9999.txt'});
      expect(s.rows, contains('z 9999.txt'));
    }, variant: shellPlatform);
  });

  group('opening', () {
    testWidgets('a file on this computer opens in its app', (t) async {
      final os = _Os();
      final s = await _pump(t, open: kDisk.remote, os: os);
      await s.doubleClick(s.at('a.txt'));
      expect(os.opened, ['X:/a.txt']);
      expect(find.byType(PreviewContent), findsNothing);
      await s.key(LogicalKeyboardKey.enter);
      expect(os.opened, ['X:/a.txt', 'X:/a.txt']);
      os.works = false;
      await s.key(LogicalKeyboardKey.enter);
      expect(
        find.byType(PreviewContent),
        findsOneWidget,
        reason: 'no app for it',
      );
    }, variant: shellPlatform);

    testWidgets('the list of keys does not promise a preview', (t) async {
      final s = await _pump(t);
      await s.key(LogicalKeyboardKey.f1);
      expect(find.text('SELECT AND OPEN'), findsOneWidget);
      expect(find.textContaining('preview file'), findsNothing);
    }, variant: shellPlatform);

    testWidgets('one on a remote opens in the preview', (t) async {
      final os = _Os();
      final s = await _pump(t, os: os);
      await s.doubleClick(s.at('a.txt'));
      expect(os.opened, isEmpty);
      expect(find.byType(PreviewContent), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('the middle button opens a folder in a tab behind', (t) async {
      final s = await _pump(t);
      for (final v in [ExplorerView.details, ExplorerView.tree]) {
        await s.show(v);
        final before = s.tabs.tabs.length;
        await s.click(s.at('Docs'), button: kMiddleMouseButton);
        expect(s.tabs.tabs, hasLength(before + 1), reason: v.label);
        expect(s.tabs.current, 0);
        expect(s.state(0).path, '');
        await s.click(s.at('a.txt'), button: kMiddleMouseButton);
        expect(s.tabs.tabs, hasLength(before + 1));
        expect(s.state(0).hasSelection, isFalse);
      }
    }, variant: shellPlatform);
  });

  testWidgets('fits in small windows and with large text', (t) async {
    for (final (size, text) in [
      (const Size(1400, 900), 1.0),
      (const Size(620, 500), .5),
      (const Size(420, 700), .5),
      (const Size(420, 700), 1.0),
    ]) {
      final s = await _pump(t, size: size, textScale: text);
      await s.options((o) => o.copyWith(checkBoxes: true, compact: text == .5));
      for (final v in [ExplorerView.details, ExplorerView.content]) {
        await s.show(v, ExplorerGroupBy.modified);
        expect(s.headings, hasLength(2));
        await s.click(s.at('a.txt'));
        await s.key(LogicalKeyboardKey.keyA, ctrl: true);
        expect(s.picked, hasLength(6));
        await s.click(s.arrow('Today'));
        expect(s.picked, hasLength(3));
        await s.click(s.arrow('Today'));
      }
      expect(t.takeException(), isNull, reason: '$size at $text');
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  for (final b in Brightness.values) {
    testWidgets('pictures, ${b.name}', (t) async {
      await t.runAsync(loadExplorerFonts);
      final s = await _pump(t, textScale: 1, brightness: b);
      await s.options((o) => o.copyWith(checkBoxes: true, extensions: false));
      await s.show(ExplorerView.details, ExplorerGroupBy.modified);
      await s.click(t.getCenter(find.byType(ExplorerFileItem).at(2)));
      await explorerShot(t, 'files_details_${b.name}', whole: true);
      await s.show(ExplorerView.content);
      await s.click(s.arrow('Today'));
      await s.options((o) => o.copyWith(hiddenItems: false));
      await explorerShot(t, 'files_content_${b.name}', whole: true);
      await s.show(ExplorerView.tiles);
      await s.click(t.getCenter(find.byType(ExplorerFileItem).first));
      await explorerShot(t, 'files_tiles_${b.name}', whole: true);
    }, variant: shellPlatform);
  }

  testWidgets('Enter in the search box looks in the subfolders', (t) async {
    final s = await _pump(t);
    final box = find.descendant(
      of: find.byType(ExplorerSearchBox),
      matching: find.byType(TextField),
    );
    await t.enterText(box, 'report');
    await t.pump();
    expect(s.state(0).search.inSubfolders, isFalse);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(s.state(0).search.inSubfolders, isTrue);
    expect(t.widget<TextField>(box).controller!.text, 'report');
    for (var i = 0; i < 20 && s.state(0).search.hits.isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    await s.settle();
    expect(s.state(0).search.selectedPath, 'Docs/report.txt');
  }, variant: shellPlatform);
}

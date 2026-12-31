import 'dart:async';
import 'dart:convert';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/remote_features.dart';
import 'package:airclone/src/state/thumbnail_prefs.dart';
import 'package:airclone/src/state/undecryptable_names.dart';
import 'package:airclone/src/state/view_memory.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_drag.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tree.dart';
import 'package:airclone/src/ui/folder_thumbnail.dart';
import 'package:airclone/src/ui/media_gallery.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/ui/thumbnail_image.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_names.dart';
import 'support/explorer_shot.dart';

const _drive = Remote(name: 'work', type: 'drive', fs: 'work:');
const _box = Remote(name: 'box', type: 'dropbox', fs: 'box:');
final _windows = TargetPlatformVariant.only(TargetPlatform.windows);

Map<String, dynamic> _entry(
  String path, {
  bool dir = false,
  int size = 2048,
  String? time,
}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : size,
  'ModTime': time ?? '2026-03-04T05:06:00Z',
};

class _Client implements RcloneClient {
  final calls = <(String, Map<String, dynamic>)>[];
  Map<String, bool> features = {'Move': true, 'DirMove': true};
  String? failure;
  Completer<void>? hold;
  int hideNames = 0;

  final folders = <String, List<Map<String, dynamic>>>{
    '': [
      _entry('Photos', dir: true),
      _entry('Archive', dir: true),
      _entry('Photo 10.txt', size: 10),
      _entry('Photo 2.txt', size: 5000),
      _entry('alpha.pdf', size: 300, time: '2026-05-01T00:00:00Z'),
      _entry('beta.txt', size: 20, time: '2025-01-01T00:00:00Z'),
    ],
    'Photos': [_entry('Photos/one.txt'), _entry('Photos/two.txt')],
    'Archive': [],
  };

  List<Map<String, dynamic>> sent(String method) => [
    for (final (m, p) in calls)
      if (m == method) p,
  ];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    calls.add((method, p));
    if (method == 'operations/list') {
      if (hold case final h?) await h.future;
      if (failure case final f?) throw Exception(f);
      for (var i = 0; i < hideNames; i++) {
        noteUndecryptableName();
      }
      if ((p['opt'] as Map?)?['recurse'] == true) {
        return {
          'list': [for (final f in folders.values) ...f],
        };
      }
      return {'list': folders[p['remote']] ?? const []};
    }
    if (method == 'operations/movefile') {
      final from = p['srcRemote'] as String;
      final to = p['dstRemote'] as String;
      final list = folders['']!;
      final i = list.indexWhere((e) => e['Path'] == from);
      if (i >= 0) list[i] = {...list[i], 'Path': to, 'Name': to};
      return {};
    }
    return switch (method) {
      'operations/fsinfo' => {'Features': features},
      'job/status' => {'finished': true, 'success': true},
      _ => p['_async'] == true ? {'jobid': calls.length} : {},
    };
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/$remote', const {});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

class _Area {
  _Area(this.t, this.client);
  final WidgetTester t;
  final _Client client;
  final menus = <String>[];

  ProviderContainer get container =>
      ProviderScope.containerOf(t.element(find.byType(ExplorerFileArea)));
  BrowserState get state => container.read(paneProvider(0));
  BrowserController get pane => container.read(paneProvider(0).notifier);
  ExplorerViews get views => container.read(explorerViewProvider.notifier);

  /// The names highlighted on screen.
  Set<String> get lit => {
    for (final w in t.widgetList<ExplorerFileItem>(
      find.byType(ExplorerFileItem),
    ))
      if (w.selected) w.file.name,
  };
  List<String> get order => [
    for (final w in t.widgetList<ExplorerFileItem>(
      find.byType(ExplorerFileItem),
    ))
      w.file.name,
  ];
  String? get focused => [
    for (final w in t.widgetList<ExplorerFileItem>(
      find.byType(ExplorerFileItem),
    ))
      if (w.focused) w.file.name,
  ].firstOrNull;

  /// What is highlighted, after checking that the pane would act on just that.
  Set<String> get picked {
    expect(state.selected, lit, reason: 'the pane acts on what is shown');
    expect({for (final f in state.selectedEntries) f.name}, lit);
    return lit;
  }

  Finder item(String name) => find.byWidgetPredicate(
    (w) => w is ExplorerFileItem && w.file.name == name,
  );

  Offset at(String name) => t.getTopLeft(item(name)) + const Offset(40, 12);

  Future<void> click(String name, {int button = kPrimaryButton}) async {
    // Slowly, so two of these are not a double-click.
    await t.pump(const Duration(seconds: 1));
    final g = await t.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: button,
    );
    await g.addPointer(location: at(name));
    clock += const Duration(seconds: 1);
    await g.down(at(name), timeStamp: clock);
    await t.pump();
    await g.up(timeStamp: clock);
    await g.removePointer();
    await t.pump(const Duration(milliseconds: 100));
  }

  Duration clock = Duration.zero;

  Future<void> doubleClick(String name) async {
    final p = at(name);
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: p);
    clock += const Duration(seconds: 1);
    for (var i = 0; i < 2; i++) {
      clock += const Duration(milliseconds: 100);
      await g.down(p, timeStamp: clock);
      await t.pump();
      await g.up(timeStamp: clock);
    }
    await g.removePointer();
    await t.pumpAndSettle();
  }

  Future<void> key(
    LogicalKeyboardKey k, {
    LogicalKeyboardKey? hold,
    LogicalKeyboardKey? and,
    String? character,
  }) async {
    if (hold != null) await t.sendKeyDownEvent(hold);
    if (and != null) await t.sendKeyDownEvent(and);
    await t.sendKeyEvent(k, character: character);
    if (and != null) await t.sendKeyUpEvent(and);
    if (hold != null) await t.sendKeyUpEvent(hold);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }

  Future<void> show(ExplorerView v) async {
    views.choose(0, v);
    await t.pumpAndSettle();
  }
}

Future<_Area> _pump(
  WidgetTester t, {
  _Client? client,
  Size size = const Size(900, 600),
  Map<String, Object> prefs = const {},
  Brightness brightness = Brightness.light,
  Remote? open = _drive,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final area = _Area(t, client ?? _Client());
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        engineControllerProvider.overrideWith(() => _Engine(area.client)),
      ],
      child: RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(Skin.windows, brightness),
          home: Scaffold(
            body: ExplorerFileArea(
              pane: 0,
              onItemMenu: (EntryLoc item, at) =>
                  area.menus.add('item ${item.path}'),
              onFolderMenu: (at) => area.menus.add('folder'),
            ),
          ),
        ),
      ),
    ),
  );
  if (open != null) {
    unawaited(area.pane.open(open));
    if (area.client.hold == null) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
  }
  return area;
}

void main() {
  const ctrl = LogicalKeyboardKey.controlLeft;
  const shift = LogicalKeyboardKey.shiftLeft;
  const alt = LogicalKeyboardKey.altLeft;

  group('order and views', () {
    testWidgets('names in the order people count; columns sort for real', (
      t,
    ) async {
      final a = await _pump(t);
      expect(a.order, [
        'Archive',
        'Photos',
        'alpha.pdf',
        'beta.txt',
        'Photo 2.txt',
        'Photo 10.txt',
      ]);
      expect(find.text('5 KB'), findsOneWidget);
      expect(find.text('PDF document'), findsOneWidget);
      expect(find.text('File folder'), findsNWidgets(2));

      await t.tap(find.text('Size'));
      await t.pumpAndSettle();
      expect(a.state.sortKey, SortKey.size);
      expect(a.state.ascending, isFalse, reason: 'the largest first');
      expect(a.order.sublist(2), [
        'Photo 2.txt',
        'alpha.pdf',
        'beta.txt',
        'Photo 10.txt',
      ]);
      await t.tap(find.text('Size'));
      await t.pumpAndSettle();
      expect(a.state.ascending, isTrue);
      expect(a.order[2], 'Photo 10.txt');
      expect(a.order.take(2), ['Archive', 'Photos'], reason: 'folders first');

      await t.tap(find.text('Type'));
      await t.pumpAndSettle();
      expect(a.order[2], 'alpha.pdf');
      await t.tap(find.text('Type'));
      await t.pumpAndSettle();
      expect(a.order.last, 'alpha.pdf');

      await t.tap(find.text('Name'));
      await t.pumpAndSettle();
      expect((a.state.sortKey, a.state.ascending), (SortKey.name, true));
      expect(a.order.last, 'Photo 10.txt');
    }, variant: _windows);

    testWidgets(
      'every view draws, and the pane\'s saved view stays as it was',
      (t) async {
        final a = await _pump(
          t,
          prefs: {
            'view_memory_v1': jsonEncode({
              'work': const ViewPref(
                viewMode: 'grid',
                sortKey: 'size',
                ascending: false,
                gridSize: 112,
              ).toJson(),
            }),
          },
          open: null,
        );
        a.container.read(viewMemoryProvider);
        await t.pumpAndSettle();
        await a.pane.open(_drive);
        await t.pumpAndSettle();
        for (final v in ExplorerView.values) {
          await a.show(v);
          expect(t.takeException(), isNull, reason: v.name);
          expect(a.views.viewOf(a.state), v);
          expect(a.state.viewMode, v.mode);
          if (v.isFlat) expect(a.order, hasLength(6), reason: v.name);
          expect(
            find.text('Date modified').evaluate().isNotEmpty,
            v == ExplorerView.details || v == ExplorerView.tree,
          );
        }
        expect(find.byType(ExplorerTreeView), findsOneWidget);
        await a.show(ExplorerView.gallery);
        expect(find.byType(MediaGallery), findsOneWidget);
        await a.show(ExplorerView.tiles);

        final saved = a.container.read(viewMemoryProvider)['work']!;
        expect(
          (saved.viewMode, saved.gridSize, saved.sortKey),
          ('grid', 112.0, 'size'),
        );
        final p = await SharedPreferences.getInstance();
        expect(p.getString('view_memory_v1'), contains('"viewMode":"grid"'));
        expect(p.getString('explorer_view_v1'), contains('tiles'));

        // Another remote has its own, and coming back brings this one back.
        await a.pane.open(_box);
        await t.pumpAndSettle();
        await a.show(ExplorerView.small);
        await a.pane.open(_drive);
        await t.pumpAndSettle();
        expect(a.views.viewOf(a.state), ExplorerView.tiles);

        a.views.restoreClassic(0);
        expect(
          (a.state.viewMode, a.state.gridSize, a.state.sortKey),
          (ViewMode.grid, 112.0, SortKey.size),
        );
      },
      variant: _windows,
    );

    testWidgets('pictures and folder covers follow the switch per remote', (
      t,
    ) async {
      final client = _Client();
      client.folders['']!.add(_entry('cat.jpg'));
      final a = await _pump(t, client: client);
      await a.container
          .read(thumbnailPrefsProvider.notifier)
          .setFolders(FolderPictures.everywhere);
      expect(find.byType(ThumbnailImage), findsNothing, reason: 'too small');
      a.views.choose(0, ExplorerView.large);
      await t.pump();
      expect(find.byType(ThumbnailImage), findsOneWidget);
      expect(find.byType(FolderThumbnail), findsNWidgets(2));
      await a.container.read(thumbnailPrefsProvider.notifier).toggle('work:');
      await t.pump();
      expect(find.byType(ThumbnailImage), findsNothing);
      expect(find.byType(FolderThumbnail), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    }, variant: _windows);

    testWidgets('a shared view command is followed', (t) async {
      final a = await _pump(t);
      a.pane
        ..setViewMode(ViewMode.grid)
        ..setGridSize(168);
      await t.pumpAndSettle();
      expect(a.views.viewOf(a.state), ExplorerView.extraLarge);
      expect(a.container.read(viewMemoryProvider)['work']!.viewMode, 'list');
      expect(
        a.container.read(explorerViewProvider)['work']!.view.name,
        'extraLarge',
      );
    }, variant: _windows);

    testWidgets('Ctrl and the wheel change the size', (t) async {
      final a = await _pump(t);
      final p = t.getCenter(find.byType(ExplorerFileArea));
      Future<void> roll(double by) async {
        await t.sendKeyDownEvent(ctrl);
        await t.sendEventToBinding(
          PointerScrollEvent(position: p, scrollDelta: Offset(0, by)),
        );
        await t.sendKeyUpEvent(ctrl);
        await t.pumpAndSettle();
      }

      await roll(-100);
      expect(a.views.viewOf(a.state), ExplorerView.list);
      await roll(-100);
      expect(a.views.viewOf(a.state), ExplorerView.small);
      await roll(100);
      await roll(100);
      await roll(100);
      expect(a.views.viewOf(a.state), ExplorerView.tiles);
      await roll(100);
      await roll(100);
      expect(a.views.viewOf(a.state), ExplorerView.content, reason: 'the end');
    }, variant: _windows);

    testWidgets('columns resize, and scroll sideways when narrow', (t) async {
      final a = await _pump(t, size: const Size(360, 400));
      final edge = find.byKey(const ValueKey('explorer column edge name'));
      final before = t.getCenter(edge).dx;
      await t.drag(edge, const Offset(60, 0));
      await t.pumpAndSettle();
      expect(t.getCenter(edge).dx, before + 60);
      expect(t.takeException(), isNull);
      final title = t.getTopLeft(find.text('Size')).dx;
      await a.click('beta.txt');
      await a.key(LogicalKeyboardKey.arrowRight);
      expect(t.getTopLeft(find.text('Size')).dx, title - 60);
    }, variant: _windows);
  });

  group('selection', () {
    testWidgets('clicks work like Explorer at once', (t) async {
      final a = await _pump(t);
      await a.click('alpha.pdf');
      expect(a.picked, {'alpha.pdf'});
      await a.click('alpha.pdf');
      expect(a.picked, {'alpha.pdf'}, reason: 'a click never deselects');
      await t.sendKeyDownEvent(shift);
      await a.click('Photo 2.txt');
      await t.sendKeyUpEvent(shift);
      expect(a.picked, {'alpha.pdf', 'beta.txt', 'Photo 2.txt'});
      await t.sendKeyDownEvent(ctrl);
      await a.click('beta.txt');
      await a.click('Photos');
      await t.sendKeyUpEvent(ctrl);
      expect(a.picked, {'alpha.pdf', 'Photo 2.txt', 'Photos'});
      await a.click('beta.txt');
      expect(a.picked, {'beta.txt'});
    }, variant: _windows);

    testWidgets('a right click selects first', (t) async {
      final a = await _pump(t);
      await a.click('alpha.pdf');
      await a.click('beta.txt', button: kSecondaryButton);
      expect(a.picked, {'beta.txt'});
      await a.key(LogicalKeyboardKey.keyA, hold: ctrl);
      await a.click('alpha.pdf', button: kSecondaryButton);
      expect(a.picked, hasLength(6), reason: 'the menu is for all of them');
      expect(a.menus, ['item beta.txt', 'item alpha.pdf']);
      final g = await t.startGesture(
        const Offset(850, 560),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await g.up();
      await t.pump();
      expect(a.menus.last, 'folder');
      expect(a.picked, isEmpty);
    }, variant: _windows);

    testWidgets('only rows that show stay selected', (t) async {
      final a = await _pump(t);
      await a.click('Photos');
      await a.key(LogicalKeyboardKey.keyA, hold: ctrl);
      expect(a.picked, hasLength(6));
      a.pane.setFilter('photo');
      await t.pumpAndSettle();
      expect(a.picked, {'Photos', 'Photo 2.txt', 'Photo 10.txt'});
      a.client.folders['']!.removeWhere((e) => e['Name'] == 'Photo 2.txt');
      await a.pane.refresh();
      await t.pumpAndSettle();
      expect(a.picked, {'Photos', 'Photo 10.txt'});
      a.pane.setFilter('');
      await t.pumpAndSettle();
      expect(a.picked, {'Photos', 'Photo 10.txt'});
    }, variant: _windows);

    testWidgets('two entries with one name go together', (t) async {
      final client = _Client();
      client.folders[''] = [_entry('a.txt'), _entry('a.txt'), _entry('b.txt')];
      final a = await _pump(t, client: client);
      final twins = a.item('a.txt');
      await t.tap(twins.last, kind: PointerDeviceKind.mouse);
      await t.pump();
      expect(a.state.selected, {'a.txt'});
      expect(t.widgetList<ExplorerFileItem>(twins).map((w) => w.selected), [
        true,
        true,
      ]);
      await a.key(LogicalKeyboardKey.arrowDown);
      expect(a.picked, {'b.txt'}, reason: 'the keyboard gets past them');
      await a.key(LogicalKeyboardKey.arrowUp);
      await a.key(LogicalKeyboardKey.space, hold: ctrl);
      expect(a.picked, isEmpty);
    }, variant: _windows);

    testWidgets('a box selects, and Ctrl adds to what was there', (t) async {
      final a = await _pump(t);
      await a.show(ExplorerView.large);
      await a.click('Photo 10.txt');
      final from = t.getBottomRight(a.item('Photos')) + const Offset(4, 60);
      final g = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await g.moveTo(t.getCenter(a.item('Archive')));
      await t.pump();
      expect(
        find.byKey(const ValueKey('explorer selection box')),
        findsOneWidget,
      );
      expect(a.picked, {'Archive', 'Photos'});
      await g.moveTo(t.getCenter(a.item('Photos')));
      await t.pump();
      expect(a.picked, {'Photos'}, reason: 'rows go when the box shrinks');
      await g.up();
      await t.pump();
      await t.sendKeyDownEvent(ctrl);
      final h = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await h.moveTo(t.getCenter(a.item('Archive')));
      await t.pump();
      expect(a.picked, {'Archive'});
      await h.up();
      await t.sendKeyUpEvent(ctrl);
      await t.pump();
    }, variant: _windows);

    testWidgets('a box near the edge scrolls', (t) async {
      final client = _Client();
      client.folders[''] = [for (var i = 0; i < 200; i++) _entry('f $i.txt')];
      final a = await _pump(t, client: client);
      final g = await t.startGesture(
        const Offset(700, 100),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveTo(const Offset(600, 595));
      await t.pump();
      final first = a.state.selected.length;
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 30));
      }
      expect(a.state.selected.length, greaterThan(first + 5));
      await g.up();
      await t.pumpAndSettle();
    }, variant: _windows);

    test('thousands of rows are selected in few steps', () async {
      final client = _Client();
      client.folders[''] = [for (var i = 0; i < 6000; i++) _entry('f $i')];
      SharedPreferences.setMockInitialValues({});
      TestWidgetsFlutterBinding.ensureInitialized();
      final c = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Engine(client)),
        ],
      );
      addTearDown(c.dispose);
      final pane = c.read(paneProvider(0).notifier);
      await pane.open(_drive);
      final all = c.read(paneProvider(0)).entries;
      var steps = 0;
      c.listen(paneProvider(0), (_, _) => steps++);
      void to(Set<String> names) {
        selectExactly(pane, c.read(paneProvider(0)).selected, names);
        expect(c.read(paneProvider(0)).selected, names);
      }

      final names = [for (final f in all) f.name];
      to(names.toSet());
      expect(steps, 1);
      to(names.skip(3).toSet());
      expect(steps, lessThan(6));
      to({names[5]});
      to({});
      expect(steps, lessThan(8));
      to(names.take(3000).toSet());
    });
  });

  group('opening and the keyboard', () {
    testWidgets('double-click and Enter open, Backspace and Alt+Up leave', (
      t,
    ) async {
      final a = await _pump(t);
      await a.doubleClick('Photos');
      expect(a.state.path, 'Photos');
      expect(a.picked, isEmpty);
      await a.key(LogicalKeyboardKey.arrowDown);
      expect(a.picked, {'one.txt'});
      await a.key(LogicalKeyboardKey.backspace);
      await t.pumpAndSettle();
      expect(a.state.path, '');
      expect(a.focused, 'Photos', reason: 'where the user came from');
      expect(a.picked, {'Photos'});
      await a.key(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(a.state.path, 'Photos');
      await a.key(LogicalKeyboardKey.arrowUp, hold: alt);
      await t.pumpAndSettle();
      expect(a.state.path, '');
      await a.key(LogicalKeyboardKey.arrowLeft, hold: alt);
      await t.pumpAndSettle();
      expect(a.state.path, 'Photos');
    }, variant: _windows);

    testWidgets('Enter previews a file, in the order on screen', (t) async {
      final a = await _pump(t);
      await a.click('Photo 2.txt');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(
        find.byWidgetPredicate((w) => '${w.runtimeType}' == '_QuickLook'),
        findsOneWidget,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(a.picked, {'Photo 2.txt'});
    }, variant: _windows);

    testWidgets('arrows, Shift, Ctrl and typing', (t) async {
      final a = await _pump(t);
      await a.click('Photos');
      await a.key(LogicalKeyboardKey.arrowDown);
      expect(a.picked, {'alpha.pdf'});
      expect(a.focused, 'alpha.pdf');
      await a.key(LogicalKeyboardKey.arrowDown, hold: shift);
      expect(a.picked, {'alpha.pdf', 'beta.txt'});
      await a.key(LogicalKeyboardKey.end, hold: ctrl);
      expect(a.picked, {'alpha.pdf', 'beta.txt'});
      expect(a.focused, 'Photo 10.txt');
      await a.key(LogicalKeyboardKey.space, hold: ctrl);
      expect(a.picked, {'alpha.pdf', 'beta.txt', 'Photo 10.txt'});
      await a.key(LogicalKeyboardKey.home);
      expect(a.picked, {'Archive'});
      for (final ch in 'photo 1'.split('')) {
        await t.sendKeyEvent(
          ch == ' '
              ? LogicalKeyboardKey.space
              : ch == '1'
              ? LogicalKeyboardKey.digit1
              : LogicalKeyboardKey(ch.codeUnitAt(0)),
          character: ch,
        );
      }
      await t.pump();
      expect(a.picked, {'Photo 10.txt'});
      await a.key(LogicalKeyboardKey.escape);
      expect(a.picked, isEmpty);
    }, variant: _windows);

    testWidgets('arrows follow the lines of icons and of List', (t) async {
      final a = await _pump(t, size: const Size(360, 130));
      await a.show(ExplorerView.large); // three a line
      await a.click('Archive');
      await a.key(LogicalKeyboardKey.arrowRight);
      expect(a.picked, {'Photos'});
      await a.key(LogicalKeyboardKey.arrowDown);
      expect(a.picked, {'Photo 2.txt'});
      await a.show(ExplorerView.list); // four a column
      await a.key(LogicalKeyboardKey.home);
      await a.key(LogicalKeyboardKey.arrowDown);
      expect(a.picked, {'Photos'});
      await a.key(LogicalKeyboardKey.arrowRight);
      expect(a.picked, {'Photo 10.txt'});
    }, variant: _windows);

    testWidgets('after a delete the keyboard is on the next row', (t) async {
      final a = await _pump(t);
      await a.click('beta.txt');
      a.client.folders['']!.removeWhere((e) => e['Name'] == 'beta.txt');
      await a.pane.refresh();
      await t.pumpAndSettle();
      expect(a.picked, isEmpty);
      expect(a.focused, 'Photo 2.txt');
    }, variant: _windows);
  });

  group('renaming in place', () {
    EditableText box(WidgetTester t) =>
        t.widget<EditableText>(find.byType(EditableText));

    testWidgets('F2 selects the stem, Enter renames on the remote', (t) async {
      final a = await _pump(t);
      await a.click('beta.txt');
      await a.key(LogicalKeyboardKey.f2);
      final value = box(t).controller.value;
      expect(value.selection.textInside(value.text), 'beta');
      await t.enterText(find.byType(EditableText), 'gamma.txt');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      final sent = a.client.sent('operations/movefile').single;
      expect((sent['srcRemote'], sent['dstRemote']), ('beta.txt', 'gamma.txt'));
      expect(find.byType(ExplorerRenameField), findsNothing);
      expect(a.picked, {'gamma.txt'});
      await a.key(LogicalKeyboardKey.home);
      expect(a.picked, {'Archive'}, reason: 'the keyboard is back');
    }, variant: _windows);

    testWidgets('a name that is taken is refused and Escape gives up', (
      t,
    ) async {
      final a = await _pump(t);
      await a.click('beta.txt');
      await a.key(LogicalKeyboardKey.f2);
      await t.enterText(find.byType(EditableText), 'alpha.pdf');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(find.textContaining('already exists here'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(EditableText), findsNothing);
      expect(a.client.sent('operations/movefile'), isEmpty);
      expect(a.picked, {'beta.txt'});
    }, variant: _windows);

    testWidgets('Delete in the name box edits the name', (t) async {
      final a = await _pump(t);
      await a.click('beta.txt');
      await a.key(LogicalKeyboardKey.f2);
      await a.key(LogicalKeyboardKey.backspace);
      expect(a.state.path, '');
      expect(find.byType(ExplorerRenameField), findsOneWidget);
      expect(a.picked, {'beta.txt'});
      await a.click('alpha.pdf');
      await t.pumpAndSettle();
      expect(find.byType(ExplorerRenameField), findsNothing);
    }, variant: _windows);
  });

  group('states', () {
    testWidgets('loading is mentioned after 300 ms, under the titles', (
      t,
    ) async {
      final client = _Client()..hold = Completer<void>();
      await _pump(t, client: client);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Date modified'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 310));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      client.hold!.complete();
      await t.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('beta.txt'), findsOneWidget);
    }, variant: _windows);

    testWidgets('empty, no matches, and a search of subfolders', (t) async {
      final a = await _pump(t);
      await a.pane.navigateTo('Archive');
      await t.pumpAndSettle();
      expect(find.text('This folder is empty.'), findsOneWidget);
      await a.pane.navigateTo('');
      a.pane.setFilter('one');
      await t.pumpAndSettle();
      expect(find.text('No matches'), findsOneWidget);
      await t.tap(find.text('Search subfolders for "one"'));
      await t.pumpAndSettle();
      expect(find.text('one.txt'), findsOneWidget);
      t.binding.focusManager.primaryFocus?.unfocus();
      a.container.read(explorerFileAskProvider(0).notifier).state = (
        ExplorerFileAsk.focusFirst,
        1,
      );
      await t.pump();
      await t.pump();
      expect(a.state.search.selectedPath, 'Photos/one.txt');
      await t.tap(
        find.text('one.txt'),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pump();
      expect(a.menus, ['item Photos/one.txt']);
      await a.key(LogicalKeyboardKey.escape);
      await a.key(LogicalKeyboardKey.escape);
      expect(a.state.search.inSubfolders, isFalse);
    }, variant: _windows);

    testWidgets(
      'results of the subfolders look like files, with their folder',
      (t) async {
        final a = await _pump(t);
        a.client.folders['Photos']!.add(_entry('Photos/one', dir: true));
        a.pane.setFilter('one');
        a.pane.setSearchScope(SearchScope.subfolders);
        await t.pumpAndSettle();
        expect(a.order, unorderedEquals(['one.txt', 'one']));
        for (final title in ['Name', 'Folder', 'Type', 'Size']) {
          expect(find.text(title), findsOneWidget);
        }
        expect(find.text('Photos'), findsNWidgets(2));
        expect(find.byType(Checkbox), findsNothing);
        // The search box has this choice already.
        expect(find.byType(SegmentedButton<SearchScope>), findsNothing);
        expect(t.getSize(a.item('one')).height, 32, reason: 'as in Details');

        // By size and back: folders stay first, and the folder behind the
        // results keeps its order.
        a.client.folders['Photos']!.add(_entry('Photos/a one.txt', size: 9));
        a.pane.retrySearch();
        await t.pumpAndSettle();
        final behind = (a.state.sortKey, a.state.ascending);
        await t.tap(find.text('Name'));
        await t.pumpAndSettle();
        expect(a.order, ['one', 'a one.txt', 'one.txt']);
        await t.tap(find.text('Name'));
        await t.pumpAndSettle();
        expect(a.order, ['one', 'one.txt', 'a one.txt']);
        expect((a.state.sortKey, a.state.ascending), behind);

        await a.click('one.txt');
        expect(a.lit, {'one.txt'});
        await a.click('one', button: kSecondaryButton);
        expect(a.menus, ['item Photos/one']);
        expect(a.lit, {'one'});
        await a.doubleClick('one');
        expect(a.state.path, 'Photos/one');
        expect(a.state.search.inSubfolders, isFalse);
      },
      variant: _windows,
    );

    testWidgets('a search that is going on can be stopped and started again', (
      t,
    ) async {
      final a = await _pump(t);
      a.client.hold = Completer<void>();
      a.pane.setFilter('one');
      a.pane.setSearchScope(SearchScope.subfolders);
      await t.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('every folder in it'), findsOneWidget);
      await t.tap(find.text('Stop'));
      await t.pump();
      expect(find.text('The search was stopped.'), findsOneWidget);
      a.client.hold!.complete();
      a.client.hold = null;
      await t.tap(find.text('Search again'));
      await t.pumpAndSettle();
      expect(a.order, ['one.txt']);
    }, variant: _windows);

    testWidgets('a folder the user stopped is not called a failure', (t) async {
      final a = await _pump(t);
      a.client.hold = Completer<void>();
      unawaited(a.pane.navigateTo('Photos'));
      await t.pump(const Duration(milliseconds: 500));
      a.pane.stop();
      await t.pump();
      expect(find.text('Photos was not loaded'), findsOneWidget);
      expect(find.text('You stopped it before it had loaded.'), findsOneWidget);
      expect(find.textContaining('went wrong'), findsNothing);
      expect(find.text('Details'), findsNothing);
      a.client.hold!.complete();
      a.client.hold = null;
      await t.tap(find.text('Load it'));
      await t.pumpAndSettle();
      expect(find.text('one.txt'), findsOneWidget);
    }, variant: _windows);

    testWidgets('a failed refresh keeps the rows; a failed listing says why', (
      t,
    ) async {
      final a = await _pump(t);
      a.client.failure = 'remote went away';
      await a.pane.refresh();
      await t.pumpAndSettle();
      expect(find.textContaining('may be out of date'), findsOneWidget);
      expect(find.text('beta.txt'), findsOneWidget);
      await a.pane.navigateTo('Photos');
      await t.pumpAndSettle();
      expect(find.text('Cannot show Photos'), findsOneWidget);
      expect(find.textContaining('remote went away'), findsNothing);
      await t.tap(find.text('Details'));
      await t.pumpAndSettle();
      expect(find.textContaining('remote went away'), findsOneWidget);
      expect(find.text('Date modified'), findsOneWidget);
      a.client.failure = null;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('one.txt'), findsOneWidget);
    }, variant: _windows);
  });

  testWidgets('names a crypt remote could not read are never "empty"', (
    t,
  ) async {
    final client = _Client()..hideNames = 2;
    final a = await _pump(
      t,
      client: client,
      open: const Remote(name: 'safe', type: 'crypt', fs: 'safe:'),
    );
    expect(find.textContaining('2 items hidden here'), findsOneWidget);
    await a.pane.navigateTo('Archive');
    await t.pumpAndSettle();
    expect(find.text('2 items hidden'), findsOneWidget);
    expect(find.text('This folder is empty.'), findsNothing);
  }, variant: _windows);

  group('the tree', () {
    Finder row(String name) => find.byWidgetPredicate(
      (w) => w is ExplorerFileItem && w.file.name == name,
    );
    Future<_Area> tree(WidgetTester t) async {
      final a = await _pump(t);
      await a.show(ExplorerView.tree);
      await a.pane.expandNode('Photos');
      await t.pumpAndSettle();
      return a;
    }

    testWidgets('has the titles and order of Details', (t) async {
      final a = await tree(t);
      expect(a.order, [
        'Archive',
        'Photos',
        'one.txt',
        'two.txt',
        'alpha.pdf',
        'beta.txt',
        'Photo 2.txt',
        'Photo 10.txt',
      ]);
      await t.tap(find.text('Type'));
      await t.pumpAndSettle();
      expect(a.order.skip(4).first, 'alpha.pdf');
      await t.tap(find.text('Name'));
      await t.pumpAndSettle();
      await t.tap(find.text('Name'));
      await t.pumpAndSettle();
      expect(a.order.take(4), ['Photos', 'two.txt', 'one.txt', 'Archive']);
      final left = t.getTopLeft(find.text('one.txt')).dx;
      expect(left, greaterThan(t.getTopLeft(find.text('Photos')).dx));
    }, variant: _windows);

    testWidgets('works from the keyboard', (t) async {
      final a = await tree(t);
      await a.click('Photos');
      expect(a.state.tree.selected, {'Photos'});
      await a.key(LogicalKeyboardKey.arrowDown);
      expect(a.state.tree.selected, {'Photos/one.txt'});
      await a.key(LogicalKeyboardKey.arrowDown, hold: shift);
      expect(a.state.tree.selected, {'Photos/one.txt', 'Photos/two.txt'});
      await a.key(LogicalKeyboardKey.arrowLeft);
      expect(a.state.tree.selected, {'Photos'});
      await a.key(LogicalKeyboardKey.arrowLeft);
      expect(a.state.tree.expanded, isEmpty);
      await a.key(LogicalKeyboardKey.enter);
      expect(a.state.tree.expanded, {'Photos'});
      await a.key(LogicalKeyboardKey.keyB, character: 'b');
      expect(a.state.tree.selected, {'beta.txt'});
      await a.key(LogicalKeyboardKey.contextMenu);
      expect(a.menus, ['item beta.txt']);
      await a.key(LogicalKeyboardKey.escape);
      expect(a.state.tree.selected, isEmpty);
    }, variant: _windows);

    testWidgets('a click selects only, Ctrl adds, the arrow only unfolds', (
      t,
    ) async {
      final a = await tree(t);
      await a.click('beta.txt');
      await a.click('one.txt');
      expect(a.state.tree.selected, {'Photos/one.txt'});
      await t.sendKeyDownEvent(ctrl);
      await a.click('beta.txt');
      await t.sendKeyUpEvent(ctrl);
      expect(a.state.tree.selected, {'Photos/one.txt', 'beta.txt'});
      final arrow = t.getTopLeft(row('Archive')) + const Offset(16, 16);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: arrow);
      await mouse.down(arrow);
      await mouse.up();
      await mouse.removePointer();
      await t.pumpAndSettle();
      expect(a.state.tree.expanded, {'Photos', 'Archive'});
      expect(a.state.tree.selected, {'Photos/one.txt', 'beta.txt'});
      expect(find.text('This folder is empty.'), findsOneWidget);
      await a.doubleClick('Photos');
      expect(a.state.tree.expanded, {'Archive'});
    }, variant: _windows);

    testWidgets('a finger selects when lifted, and holding it opens the menu', (
      t,
    ) async {
      final a = await tree(t);
      final finger = await t.startGesture(a.at('beta.txt'));
      await t.pump();
      expect(a.state.tree.selected, isEmpty);
      await finger.moveBy(const Offset(0, -60));
      await finger.up();
      await t.pumpAndSettle();
      expect(a.state.tree.selected, isEmpty, reason: 'it scrolled');
      await t.tapAt(a.at('beta.txt'));
      await t.pumpAndSettle();
      expect(a.state.tree.selected, {'beta.txt'});
      await t.longPressAt(a.at('one.txt'));
      await t.pumpAndSettle();
      expect(a.menus, ['item Photos/one.txt']);
      expect(a.state.tree.selected, {'Photos/one.txt'});
      await t.tapAt(t.getTopLeft(row('Archive')) + const Offset(16, 16));
      await t.pumpAndSettle();
      expect(a.state.tree.expanded, {'Photos', 'Archive'});
    }, variant: _windows);

    testWidgets('a drop moves or copies as in the other views', (t) async {
      final a = await tree(t);
      final monitor = t.state<ExplorerDropMonitorState>(
        find.byType(ExplorerDropMonitor),
      );
      final files = PaneDragData(_drive, '', [
        RcloneFile.fromJson(_entry('beta.txt')),
      ]);
      monitor.over(
        files,
        a.at('Photos') - t.getTopLeft(find.byType(ExplorerDropMonitor)),
      );
      await t.pump();
      expect(find.text('Move to Photos'), findsOneWidget);
      t
          .widget<NativePaneDropRegion>(find.byType(NativePaneDropRegion).first)
          .onDrop!(files);
      await t.pumpAndSettle();
      expect(
        a.client.sent('operations/movefile').single['dstRemote'],
        'Photos/beta.txt',
      );
      expect(a.client.sent('operations/copyfile'), isEmpty);
    }, variant: _windows);
  });

  testWidgets('a screen reader can select, open and hear what is selected', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    final a = await _pump(t);
    for (final view in [
      ExplorerView.details,
      ExplorerView.medium,
      ExplorerView.tree,
    ]) {
      await a.show(view);
      a.pane.clearSelection();
      await t.pumpAndSettle();
      expect(find.semantics.byLabel('Files in work'), findsOne);
      final item = find.semantics.byLabel(RegExp('^alpha.pdf'));
      expect(item, findsOne, reason: view.name);
      expect(
        item.evaluate().single,
        isSemantics(isSelected: false, hasTapAction: true),
      );
      final said = item.evaluate().single;
      expect('${said.label} ${said.value}', contains('PDF document'));
      t.semantics.tap(item);
      await t.pumpAndSettle();
      expect(a.lit, {'alpha.pdf'}, reason: view.name);
      expect(
        find.semantics.byLabel(RegExp('^alpha.pdf')).evaluate().single,
        isSemantics(isSelected: true, isFocused: true),
      );
    }
    final folder = find.semantics.byLabel(RegExp('^Photos'));
    expect(folder.evaluate().single, isSemantics(isExpanded: false));
    await a.show(ExplorerView.details);
    t.semantics.tap(find.semantics.byLabel(RegExp('^Photos')));
    await t.pumpAndSettle();
    t.semantics.tap(find.semantics.byLabel(RegExp('^Photos')));
    await t.pumpAndSettle();
    expect(a.state.path, 'Photos');
    expect(find.semantics.byLabel('Files in Photos'), findsOne);
    semantics.dispose();
  }, variant: _windows);

  testWidgets('hours follow the setting of the system', (t) async {
    t.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    addTearDown(t.platformDispatcher.clearAlwaysUse24HourTestValue);
    await _pump(t);
    expect(
      find.textContaining(RegExp(r'^\d+/\d+/2026 \d\d:\d\d$')),
      findsWidgets,
    );
    expect(find.textContaining('AM'), findsNothing);
  }, variant: _windows);

  test('a failed folder gets a reason only when it is known', () {
    String why(String e, {bool local = false, bool signIn = true}) =>
        explorerFailureReason(
          e,
          remote: 'work',
          isLocal: local,
          atTop: false,
          usesSignIn: signIn,
        );
    expect(why('oauth2: invalid_grant'), contains('sign-in'));
    expect(why('directory not found'), contains('not there any more'));
    expect(why('403 Forbidden'), contains('permission'));
    expect(why('dial tcp: no such host'), contains('did not answer'));
    expect(why('429 too many requests'), contains('too many requests'));
    expect(why('what?'), 'Something went wrong while opening it.');
  });

  group('dropping', () {
    final here = RcloneFile.fromJson(_entry('beta.txt'));
    PaneDragData own([RcloneFile? f]) => PaneDragData(_drive, '', [f ?? here]);
    ExplorerDropMonitorState monitor(WidgetTester t) =>
        t.state(find.byType(ExplorerDropMonitor));
    Offset over(WidgetTester t, _Area a, String name) =>
        a.at(name) - t.getTopLeft(find.byType(ExplorerDropMonitor));
    void letGo(WidgetTester t, PaneDragData files) => t
        .widget<NativePaneDropRegion>(find.byType(NativePaneDropRegion).first)
        .onDrop!(files);

    test('moves only on one remote that can, unless a key says so', () {
      bool moves(
        Remote to, {
        bool can = true,
        bool ctrl = false,
        bool shift = false,
      }) => explorerDropMoves(
        own(),
        to,
        movesItself: can,
        keys: (ctrl: ctrl, shift: shift),
      );
      expect(moves(_drive), isTrue);
      expect(moves(_drive, can: false), isFalse);
      expect(moves(_box), isFalse);
      expect(moves(_drive, ctrl: true), isFalse);
      expect(moves(_box, shift: true), isTrue);
    });

    testWidgets('a folder takes it, says so, and moves within the remote', (
      t,
    ) async {
      final a = await _pump(t);
      expect(a.container.read(remoteFeaturesProvider('work:')).hasValue, true);
      monitor(t).over(own(), over(t, a, 'Photos'));
      await t.pump();
      expect(find.text('Move to Photos'), findsOneWidget);
      letGo(t, own());
      await t.pumpAndSettle();
      final sent = a.client.sent('operations/movefile').single;
      expect(
        (sent['srcRemote'], sent['dstRemote']),
        ('beta.txt', 'Photos/beta.txt'),
      );
    }, variant: _windows);

    testWidgets('Ctrl copies; nothing happens where it already is', (t) async {
      final a = await _pump(t);
      monitor(t).over(own(), over(t, a, 'alpha.pdf'));
      await t.pump();
      expect(find.byType(ExplorerDropLabel), findsNothing);
      letGo(t, own());
      await t.pumpAndSettle();
      final folder = RcloneFile.fromJson(_entry('Photos', dir: true));
      monitor(t).over(own(folder), over(t, a, 'Photos'));
      await t.pump();
      expect(find.byType(ExplorerDropLabel), findsNothing);

      await t.sendKeyDownEvent(ctrl);
      monitor(t).over(own(), over(t, a, 'Photos'));
      await t.pump();
      expect(find.text('Copy to Photos'), findsOneWidget);
      await t.sendKeyUpEvent(ctrl);
      letGo(t, own());
      await t.pumpAndSettle();
      expect(a.client.sent('operations/movefile'), isEmpty);
      expect(a.client.sent('operations/copyfile'), hasLength(1));
    }, variant: _windows);

    testWidgets('from another remote it copies into the open folder', (
      t,
    ) async {
      final a = await _pump(t);
      final files = PaneDragData(_box, 'x', [
        RcloneFile.fromJson(_entry('x/new.txt')),
      ]);
      monitor(t).over(files, const Offset(800, 500));
      await t.pump();
      expect(find.text('Copy to work'), findsOneWidget);
      letGo(t, files);
      await t.pumpAndSettle();
      final sent = a.client.sent('operations/copyfile').single;
      expect((sent['srcFs'], sent['dstRemote']), ('box:', 'new.txt'));
    }, variant: _windows);
  });

  testWidgets('pictures', (t) async {
    await loadExplorerFonts();
    for (final b in Brightness.values) {
      final a = await _pump(t, brightness: b, size: const Size(760, 420));
      await a.click('alpha.pdf');
      await a.key(LogicalKeyboardKey.arrowDown, hold: shift);
      for (final v in ExplorerView.values.where((v) => v.isFlat)) {
        await a.show(v);
        await explorerShot(t, 'file_area_${v.name}_${b.name}');
      }
      await a.show(ExplorerView.details);
      await a.click('beta.txt');
      await a.key(LogicalKeyboardKey.f2);
      await explorerShot(t, 'file_area_rename_${b.name}');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      t
          .state<ExplorerDropMonitorState>(find.byType(ExplorerDropMonitor))
          .over(
            PaneDragData(_drive, '', [RcloneFile.fromJson(_entry('beta.txt'))]),
            const Offset(80, 50),
          );
      await t.pump();
      await explorerShot(t, 'file_area_drop_${b.name}');
      await t.pumpWidget(const SizedBox());
    }
  }, variant: _windows);
}

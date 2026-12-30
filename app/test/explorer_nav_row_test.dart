import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/skin.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_row.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_names.dart';
import 'support/explorer_shot.dart';

const _work = Remote(name: 'work', type: 'drive', fs: 'work:');
const _box = Remote(name: 'box', type: 'dropbox', fs: 'box:');
const _disk = Remote(
  name: 'Disk (C:)',
  type: 'local',
  fs: 'C:/',
  isLocal: true,
);
const _pics = Remote(
  name: 'Pictures',
  type: 'local',
  fs: 'C:/Users/me/Pictures/',
  isLocal: true,
);

/// Every folder holds the folders "A", "B " (a space at the end) and "Photos",
/// and one file. Asking for a folder in [hold] waits; one in [broken] fails.
class _Client implements RcloneClient {
  /// The folders listed, as `fs|path`.
  final asked = <String>[];
  final hold = <String, Completer<void>>{};
  final broken = <String>{};
  int stops = 0;

  /// Not there, and folders that show only when they are listed.
  final gone = <String>{};
  final unlisted = <String>{};
  final stats = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'job/stop') stops++;
    if (method == 'job/status') return const {'finished': false};
    if (method == 'operations/stat') {
      final path = params?['remote'] as String;
      stats.add(path);
      await hold[path]?.future;
      final name = path.split('/').last;
      return {
        'item': gone.contains(path)
            ? null
            : {'Name': name, 'Path': path, 'IsDir': !name.endsWith('.txt')},
      };
    }
    if (method != 'operations/list') return const {};
    final opt = params?['opt'];
    if (params?['_async'] == true && opt is Map && opt['recurse'] == true) {
      return const {'jobid': 7};
    }
    final path = params?['remote'] as String;
    asked.add('${params?['fs']}|$path');
    await hold[path]?.future;
    if (broken.contains(path)) throw Exception('token=secret');
    if (gone.contains(path) && !unlisted.contains(path)) {
      throw RcloneException(method, 'directory not found');
    }
    return {
      'list': [
        for (final n in ['Photos', 'B ', 'A'])
          {'Name': n, 'Path': n, 'IsDir': true, 'Size': -1},
        {'Name': 'a.txt', 'Path': 'a.txt', 'IsDir': false, 'Size': 1},
      ],
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

class _Locations extends UserLocations {
  @override
  List<LocalLocation> build() => const [
    LocalLocation(remote: _pics, kind: LocalKind.pictures),
  ];
}

class _Rig {
  _Rig(this.t, this.client, this.c);
  final WidgetTester t;
  final _Client client;
  final ProviderContainer c;
  final focused = <bool>[];

  BrowserController get pane => c.read(browserAProvider.notifier);
  BrowserState get state => c.read(browserAProvider);

  Future<void> type(String text) async {
    c.read(pathEditRequestProvider(0).notifier).state++;
    await t.pump();
    await t.enterText(_address, text);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
  }

  Future<void> openMenu(String tooltip) async {
    await t.tap(find.byTooltip(tooltip));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }
}

final _address = find.descendant(
  of: find.bySemanticsLabel('Address'),
  matching: find.byType(TextField),
);
final _search = find.byWidgetPredicate(
  (w) => w is TextField && w.focusNode?.debugLabel != 'explorer address',
);
Finder _row(String label) => find.widgetWithText(PopupMenuItem<_Place>, label);
typedef _Place = (Remote, String);

Future<_Rig> _pump(
  WidgetTester t, {
  double width = 1000,
  Brightness brightness = Brightness.light,
  Remote? open = _work,
  String path = '',
}) async {
  SharedPreferences.setMockInitialValues({});
  t.view
    ..physicalSize = Size(width, 400)
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final client = _Client();
  final c = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _Engine(client)),
      remotesProvider.overrideWith((ref) => const [_box, _work]),
      userLocationsProvider.overrideWith(_Locations.new),
      drivesProvider.overrideWithValue(const [
        LocalLocation(remote: _disk, kind: LocalKind.drive),
      ]),
    ],
  );
  addTearDown(c.dispose);
  c.read(remotesProvider);
  final rig = _Rig(t, client, c);
  if (open != null) await rig.pane.open(open, path: path);
  await t.pumpWidget(
    RepaintBoundary(
      child: UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(Skin.windows, brightness),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: ExplorerNavRow(
                onFocusFiles: ({required first}) => rig.focused.add(first),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  client.asked.clear();
  return rig;
}

void main() {
  group('reading an address', () {
    ExplorerTarget read(String typed, [Remote? current = _work]) =>
        readExplorerAddress(
          typed,
          current: current,
          places: const [_pics, _disk, _box, _work],
        );
    void leads(String typed, Remote to, String path, [Remote? from = _work]) {
      final (:remote, path: at, :problem) = read(typed, from);
      expect((remote, at, problem), (to, path, null), reason: typed);
    }

    test('finds the place and the path', () {
      leads('box:Work/Q1', _box, 'Work/Q1');
      leads('box:', _box, '');
      leads('Photos/2024', _work, 'Photos/2024');
      leads('/Photos//2024/', _work, 'Photos/2024');
      leads('work:a:b', _work, 'a:b');
      leads('box', _box, '', null);
      leads(r'c:\Windows\Temp', _disk, 'Windows/Temp');
      leads('C:', _disk, '');
      leads('C:/Users/me/Pictures/Cats', _pics, 'Cats');
      leads(
        'C:/Users/me/Pictures/Cats',
        _disk,
        'Users/me/Pictures/Cats',
        _disk,
      );
      leads(r'Windows\Temp', _disk, 'Windows/Temp', _disk);
    });

    test('never changes a name', () {
      leads('box: a / b ', _box, ' a / b ');
      leads(r'box:a\b', _box, r'a\b');
      leads(r'a\b ', _work, r'a\b ');
    });

    test('says what is wrong', () {
      expect(read('nosuch:x').problem, contains('"nosuch"'));
      expect(read(r'Z:\x').problem, contains('"Z:"'));
      expect(read('a/../b').problem, contains('..'));
      expect(read('  ').problem, isNotNull);
      expect(read('x', null).problem, isNotNull);
    });
  });

  testWidgets('going to a folder keeps its name as it is', (t) async {
    final r = await _pump(t, path: 'A/deep');
    for (final path in ['A/B ', 'B ', r'x\y/B ', 'A/deep/ C', 'plain/one']) {
      await r.pane.goTo(_work, path);
      expect(r.state.path, path);
      expect(r.client.asked.last, 'work:|$path');
    }
    await r.pane.goTo(_box, 'B ');
    expect((r.state.remote, r.state.path), (_box, 'B '));
    expect(r.client.asked.last, 'box:|B ');
  });

  testWidgets('back, forward, up and refresh', (t) async {
    final r = await _pump(t);
    Future<void> tap(String tooltip) async {
      await t.tap(find.byTooltip(tooltip));
      await t.pumpAndSettle();
    }

    await tap('Back');
    await tap('Forward');
    expect(r.client.asked, isEmpty, reason: 'nowhere to go yet');
    await r.pane.navigateTo('Photos/2024');
    await t.pumpAndSettle();
    await tap('Up to Photos');
    expect(r.state.path, 'Photos');
    await tap('Back to 2024');
    expect(r.state.path, 'Photos/2024');
    await tap('Forward to Photos');
    expect(r.state.path, 'Photos');
    r.client.asked.clear();
    await tap('Refresh Photos');
    expect(r.client.asked, ['work:|Photos']);

    // Above the top of a remote is This PC, from where Back returns.
    await tap('Up to work');
    await tap('Up to This PC');
    expect(r.state.remote, isNull);
    await tap('Up');
    await tap('Back to work');
    expect((r.state.remote, r.state.path), (_work, ''));
  });

  testWidgets('a slow folder can be stopped and asked again', (t) async {
    final r = await _pump(t);
    r.client.hold['Slow'] = Completer();
    unawaited(r.pane.navigateTo('Slow'));
    await t.pump();
    await t.tap(find.byTooltip('Stop loading Slow'));
    await t.pump();
    expect(r.state.error, kListingStopped);
    r.client.hold.remove('Slow')!.complete();
    await t.pumpAndSettle();
    expect(r.state.entries, isEmpty);
    await t.tap(find.byTooltip('Refresh Slow'));
    await t.pumpAndSettle();
    expect((r.state.error, r.state.entries.length), (null, 4));
  });

  testWidgets('right-click on back and forward lists the history', (t) async {
    final r = await _pump(t, path: 'Photos');
    r.pane.goHome();
    await r.pane.goTo(_box, 'A');
    await t.pumpAndSettle();
    r.client.asked.clear();
    Future<void> pick(String tooltip, String label) async {
      await t.tap(find.byTooltip(tooltip), buttons: kSecondaryMouseButton);
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(PopupMenuItem<PanePlace>, label));
      await t.pumpAndSettle();
    }

    await pick('Back to This PC', 'work');
    expect((r.state.remote, r.state.path), (_work, ''));
    expect(r.client.asked, ['work:|'], reason: 'one listing for the jump');
    await pick('Forward to Photos', 'This PC');
    expect(r.state.remote, isNull);
    await pick('Forward to A', 'A');
    expect((r.state.remote, r.state.path), (_box, 'A'));
  });

  testWidgets('crumbs go to their folder, and This PC is a step', (t) async {
    final r = await _pump(t, path: 'Photos/2024/May');
    await t.tap(find.byTooltip('work:Photos'));
    await t.pumpAndSettle();
    expect(r.state.path, 'Photos');
    await t.tap(find.byTooltip('This PC'));
    await t.pumpAndSettle();
    expect(r.state.remote, isNull);
    await r.pane.back();
    expect(r.state.path, 'Photos');
    await t.pumpAndSettle();
  });

  testWidgets('a folder menu asks only when opened, and only when needed', (
    t,
  ) async {
    final r = await _pump(t, path: 'Photos');
    expect(r.client.asked, isEmpty);

    // The folder on screen is known already.
    await r.openMenu('Folders in Photos');
    expect(_row('A'), findsOneWidget);
    expect(r.client.asked, isEmpty);
    await t.tap(_row('B '));
    await t.pumpAndSettle();
    expect(r.state.path, 'Photos/B ', reason: 'the space is part of the name');

    // It is remembered once left.
    r.client.asked.clear();
    await r.openMenu('Folders in Photos');
    expect(_row('A'), findsOneWidget);
    expect(r.client.asked, isEmpty);
    await t.tapAt(const Offset(5, 390));
    await t.pumpAndSettle();

    // The top level was never shown.
    r.client.hold[''] = Completer();
    await r.openMenu('Folders in work');
    expect(r.client.asked, ['work:|']);
    expect(find.text('Looking for folders...'), findsOneWidget);
    r.client.hold.remove('')!.complete();
    await t.pumpAndSettle();
    await t.tap(_row('A'));
    await t.pumpAndSettle();
    expect(r.state.path, 'A');
  });

  testWidgets('a folder menu that fails says so without the reason', (t) async {
    final r = await _pump(t, path: 'Photos');
    r.client.broken.add('');
    await r.openMenu('Folders in work');
    await t.pumpAndSettle();
    expect(find.text('This folder could not be listed.'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
  });

  testWidgets('the menu on This PC lists the places', (t) async {
    final r = await _pump(t);
    await r.openMenu('All places');
    for (final name in ['Pictures', 'Disk (C:)', 'work']) {
      expect(_row(name), findsOneWidget);
    }
    await t.tap(_row('box'));
    await t.pumpAndSettle();
    expect(r.state.remote, _box);
  });

  testWidgets('typing an address', (t) async {
    final r = await _pump(t, path: 'Photos');
    r.c.read(pathEditRequestProvider(0).notifier).state++;
    await t.pump();
    final text = t.widget<TextField>(_address).controller!;
    expect(text.text, 'work:Photos');
    expect(text.selection.end - text.selection.start, text.text.length);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(_address, findsNothing);
    expect(r.focused, [false]);

    await r.type('nosuch:x');
    expect(find.text('There is no remote called "nosuch".'), findsOneWidget);
    expect(r.state.path, 'Photos');
    await r.type('box:Work ');
    expect((r.state.remote, r.state.path), (_box, 'Work '));
    expect(_address, findsNothing);
  });

  testWidgets('a wrong address stays to be put right', (t) async {
    final r = await _pump(t, path: 'Photos');
    r.client.gone.addAll({'Nope/xx', 'Shared'});
    r.client.unlisted.add('Shared');
    await r.type('work:Nope/xx');
    expect(find.textContaining('There is no "xx" there'), findsOneWidget);
    expect((r.state.path, r.state.error), ('Photos', null));
    expect(t.widget<TextField>(_address).controller!.text, 'work:Nope/xx');
    // Its server names it only when asked for it.
    await r.type('work:Shared');
    expect(r.state.path, 'Shared');
    expect(_address, findsNothing);
  });

  testWidgets('nothing happens to an address that was left meanwhile', (
    t,
  ) async {
    final r = await _pump(t, path: 'Photos');
    final wait = r.client.hold['A'] = Completer();
    r.c.read(pathEditRequestProvider(0).notifier).state++;
    await t.pump();
    await t.enterText(_address, 'work:A');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump(const Duration(milliseconds: 50));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    wait.complete();
    await t.pumpAndSettle();
    expect(r.state.path, 'Photos');
  });

  testWidgets('the address of a file goes to it and opens it', (t) async {
    final r = await _pump(t);
    r.c.read(pathEditRequestProvider(0).notifier).state++;
    await t.pump();
    await t.enterText(_address, 'work:Photos/a.txt');
    await t.testTextInput.receiveAction(TextInputAction.done);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect((r.state.path, r.state.error), ('Photos', null));
    expect(r.state.selected, {'a.txt'});
    expect(find.text('a.txt'), findsWidgets, reason: 'the preview');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('search filters, reaches subfolders, and stops', (t) async {
    final r = await _pump(t, path: 'Photos');
    r.c.read(paneFilterFocusProvider(0)).requestFocus();
    await t.pump();
    await t.enterText(_search, 'a.t');
    expect(r.state.filter, 'a.t');

    await t.tap(find.byKey(const ValueKey('search-scope')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(PopupMenuItem<SearchScope>, 'Subfolders'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(r.state.search.inSubfolders, isTrue);
    expect(r.state.filter, 'a.t');
    await t.tap(find.byTooltip('Stop searching Photos'));
    await t.pump(const Duration(seconds: 1));
    expect(r.state.search.status, SearchScanStatus.cancelled);
    expect(r.client.stops, 1);
    expect(find.byTooltip('Refresh Photos'), findsOneWidget);

    expect(r.focused, [false], reason: 'a click elsewhere leaves the box');
    r.focused.clear();

    // Esc steps out one at a time: the scope, the text, the box.
    r.c.read(paneFilterFocusProvider(0)).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(r.state.search.inSubfolders, isFalse);
    expect(r.state.filter, 'a.t');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(r.state.filter, '');
    expect(r.focused, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(r.focused, [false]);
    await t.pumpAndSettle();
  });

  testWidgets('follows the active pane, and a folder clears the text', (
    t,
  ) async {
    final r = await _pump(t);
    await t.enterText(_search, 'pho');
    r.c.read(activePaneProvider.notifier).state = 1;
    await t.pumpAndSettle();
    expect(find.byTooltip('Refresh This PC'), findsOneWidget);
    expect(t.widget<TextField>(_search).controller!.text, '');
    r.c.read(activePaneProvider.notifier).state = 0;
    await t.pumpAndSettle();
    expect(t.widget<TextField>(_search).controller!.text, 'pho');
    await r.pane.navigateTo('Photos');
    await t.pumpAndSettle();
    expect(t.widget<TextField>(_search).controller!.text, '');
  });

  testWidgets('narrow: search is an icon until it has the keyboard', (t) async {
    final r = await _pump(t, width: 420, path: 'Photos/2024/May/Trip');
    expect(find.byTooltip('Show hidden folders of this path'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-scope')), findsNothing);
    r.c.read(paneFilterFocusProvider(0)).requestFocus();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-scope')), findsOneWidget);
    expect(find.byTooltip('Show hidden folders of this path'), findsNothing);
    expect(t.takeException(), isNull);
  });

  for (final b in Brightness.values) {
    testWidgets('pictures, ${b.name}', (t) async {
      await t.runAsync(loadExplorerFonts);
      final r = await _pump(t, width: 1280, brightness: b, path: 'Photos/2024');
      await t.enterText(_search, 'trip');
      await t.pumpAndSettle();
      await explorerShot(t, 'nav_row_${b.name}');
      await r.openMenu('Folders in Photos');
      await t.pumpAndSettle();
      await explorerShot(t, 'nav_row_menu_${b.name}');
      await t.tapAt(const Offset(5, 390));
      await t.pumpAndSettle();
      await r.type('nosuch:x');
      await explorerShot(t, 'nav_row_problem_${b.name}');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      r.client.hold['Slow'] = Completer();
      unawaited(r.pane.navigateTo('Slow'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await explorerShot(t, 'nav_row_loading_${b.name}');
      r.client.hold.remove('Slow')!.complete();
      await t.pumpAndSettle();
      t.view.physicalSize = const Size(420, 200);
      await t.pumpAndSettle();
      await explorerShot(t, 'nav_row_narrow_${b.name}');
    });
  }
}

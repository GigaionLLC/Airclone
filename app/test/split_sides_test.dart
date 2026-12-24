/// What is behind the Split button: which side stays, what a closed side keeps,
/// and how it comes back.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/console/console_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/split_sides.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

class _Client implements HttpRcloneClient {
  final asked = <String>[];

  /// The console commands that are still running.
  final running = <StreamController<String>>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/list') return const {};
    asked.add('${params?['fs']}|${params?['remote']}');
    return {
      'list': [
        for (final n in ['a.txt', 'b.txt'])
          {'Name': n, 'Path': n, 'IsDir': false, 'Size': 1},
      ],
    };
  }

  @override
  Future<String?> engineConfigPath() async => null;

  @override
  Future<Stream<String>> commandStream(
    String command,
    List<String> args,
  ) async {
    final c = StreamController<String>();
    running.add(c);
    return c.stream;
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

const _box = Remote(name: 'box', type: 'box', fs: 'box:');
const _photos = Remote(
  name: 'photos-cloud',
  type: 'drive',
  fs: 'photos-cloud:',
);
const _work = Remote(name: 'work', type: 'sftp', fs: 'work:');

class _Rig {
  _Rig({bool tabs = true}) {
    addTearDown(c.dispose);
    if (tabs) win.enter();
  }

  final client = _Client();
  final remotes = [_box, _photos, _work];
  late final c = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _Engine(client)),
      remotesProvider.overrideWith((ref) async => [...remotes]),
    ],
  );

  BrowserController ctrl(int i) => c.read(paneProvider(i).notifier);
  BrowserState pane(int i) => c.read(paneProvider(i));
  WindowTabs get win => c.read(windowTabsProvider.notifier);
  WindowTabsState get ui => c.read(windowTabsProvider);
  WindowTab get tab => ui.tabs[ui.current];
  SplitSides get sides => c.read(splitSidesProvider);
  bool get single => c.read(singlePaneProvider);
  int get active => c.read(activePaneProvider);
  set active(int v) => c.read(activePaneProvider.notifier).state = v;
  List<String> get names => [for (final s in tab.sides) s.label];

  /// `box:Letters` left and `photos-cloud:Trips` right, the right one active.
  Future<void> two() async {
    await ctrl(0).open(_box, path: 'Letters');
    sides.toggle();
    await ctrl(1).open(_photos, path: 'Trips');
  }

  /// Starts a command in the console of pane [i] that does not end.
  Future<String> runs(int i) async {
    if (pane(i).consolePanel == null) ctrl(i).toggleConsole();
    final id = pane(i).consolePanel!;
    final console = c.read(consoleControllerProvider(id).notifier);
    console.setDraft('lsd box:');
    unawaited(console.run());
    for (var n = 0; n < 20 && client.running.isEmpty; n++) {
      await pumpEventQueue();
    }
    expect(c.read(consoleControllerProvider(id)).running, isTrue);
    return id;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the new side is on Home and is the active one', () async {
    final r = _Rig();
    await r.ctrl(0).open(_box, path: 'Letters');
    r.client.asked.clear();
    r.sides.toggle();
    expect(r.names, ['Letters', 'This PC']);
    expect(r.tab.sides[1].isHome, isTrue);
    expect(r.active, 1);
    expect(r.single, isFalse);
    expect(r.client.asked, isEmpty);
  });

  test('pressing it twice changes nothing', () async {
    final r = _Rig();
    await r.ctrl(0).open(_box, path: 'Letters');
    r.ctrl(0).selectOnly('a.txt');
    final tab = r.ctrl(0).shownTab;
    r.sides
      ..toggle()
      ..toggle();
    expect(r.single, isTrue);
    expect(r.active, 0);
    expect(r.names, ['Letters']);
    expect(r.ctrl(0).shownTab, tab);
    expect(r.pane(0).selected, {'a.txt'});
  });

  test('on two sides that show folders it keeps the one in use', () async {
    for (final side in [0, 1]) {
      final r = _Rig();
      await r.two();
      r.active = side;
      r.sides.toggle();
      expect(r.names, [
        ['Letters', 'Trips'][side],
      ]);
    }
  });

  test('the x of a side keeps the other, whichever is in use', () async {
    for (final active in [0, 1]) {
      for (final closed in [0, 1]) {
        final r = _Rig();
        await r.two();
        r.active = active;
        r.sides.closeSide(closed);
        expect(r.names, [
          ['Letters', 'Trips'][1 - closed],
        ], reason: 'closed $closed with $active in use');
        expect(r.active, 0);
        expect(r.single, isTrue);
      }
    }
  });

  test(
    'a closed side comes back with its selection, history and console',
    () async {
      final r = _Rig();
      await r.two();
      await r.ctrl(1).navigateTo('Trips/2026');
      r.ctrl(1)
        ..selectOnly('b.txt')
        ..toggleConsole();
      final id = r.pane(1).consolePanel!;
      r.c.read(consoleControllerProvider(id).notifier).setDraft('size');
      r.sides.closeSide(1);
      expect(r.tab.aside, isNull, reason: 'there is no side it could go in');

      r.sides.toggle();
      expect(r.tab.aside?.label, '2026');
      r.sides.bringBack();
      expect(r.names, ['Letters', '2026']);
      expect(r.tab.aside, isNull);
      expect(r.active, 1);
      expect(r.pane(1).selected, {'b.txt'});
      expect(r.ctrl(1).canBack, isTrue);
      expect(r.pane(1).consolePanel, id);
      expect(r.c.read(consoleControllerProvider(id)).draft, 'size');
      // Much can have happened to the folder meanwhile.
      await pumpEventQueue();
      expect(r.client.asked.last, 'photos-cloud:|Trips/2026');
      expect(r.pane(1).loading, isFalse);
    },
  );

  test('it comes back on the left when that is the empty side', () async {
    final r = _Rig();
    await r.two();
    r.sides
      ..closeSide(0)
      ..toggle();
    r.ctrl(0).clear();
    r.active = 0;
    await r.ctrl(1).open(_work);
    r.sides.bringBack();
    expect(r.names, ['Letters', 'work']);
    expect(r.active, 0);
  });

  test('a running command goes on in a tab of its own, and says so', () async {
    final r = _Rig();
    await r.two();
    final id = await r.runs(1);
    expect(r.sides.closeSide(1), isTrue);
    expect(r.ui.tabs, hasLength(2));
    expect(r.ui.current, 0);
    expect(r.names, ['Letters']);
    expect(r.ui.tabs[1].consoleId, id);
    expect(r.c.read(consoleControllerProvider(id)).running, isTrue);
  });

  test('one that is not running stays with its side', () async {
    final r = _Rig();
    await r.two();
    r.ctrl(1).toggleConsole();
    expect(r.sides.closeSide(1), isFalse);
    expect(r.ui.tabs, hasLength(1));
  });

  test('the side put aside before becomes a closed tab', () async {
    final r = _Rig();
    await r.two();
    r.sides
      ..closeSide(1)
      ..toggle();
    await r.ctrl(1).open(_work, path: 'Plans');
    r.sides.closeSide(1);
    expect(r.ui.canReopen, isTrue);
    expect(r.win.reopenClosed().reopened, isTrue);
    expect([for (final t in r.ui.tabs) t.label], ['Letters', 'Trips']);
    r.win.select(r.ui.tabs.first.id);
    r.sides.toggle();
    expect(r.tab.aside?.label, 'Plans');
  });

  test('its console is not lost with it', () async {
    final r = _Rig();
    await r.two();
    r.sides.toggle();
    r.sides.toggle();
    r.ctrl(1).toggleConsole();
    final id = r.pane(1).consolePanel!;
    r.c.read(consoleControllerProvider(id).notifier).setDraft('size box:');
    r.sides
      ..closeSide(1)
      ..toggle();
    expect(r.tab.aside, isNotNull);
    await r.ctrl(1).open(_work);
    r.sides.closeSide(1);
    expect(r.ui.tabs, hasLength(2));
    expect(r.ui.current, 0);
    expect(r.ui.tabs[1].consoleId, id);
    expect(r.c.read(consoleControllerProvider(id)).draft, 'size box:');
  });

  test('closing a tab remembers the side that was put aside', () async {
    final r = _Rig();
    await r.two();
    r.sides.closeSide(1);
    r.win.close(r.tab.id);
    expect(r.ui.tabs.single.sides.single.isHome, isTrue);
    r.win.reopenClosed();
    expect(r.names, ['Letters']);
    r.sides.toggle();
    expect(r.tab.aside?.label, 'Trips');
  });

  test('closing a tab stops what the side put aside had', () async {
    final r = _Rig();
    await r.two();
    r.ctrl(1).toggleConsole();
    final p = consoleControllerProvider(r.pane(1).consolePanel!);
    r.c.read(p.notifier).setDraft('size');
    r.sides.closeSide(1);
    r.win.close(r.tab.id);
    expect(r.c.read(p).draft, isEmpty);
  });

  test('it is not offered when its remote is gone', () async {
    final r = _Rig();
    await r.c.read(remotesProvider.future);
    await r.two();
    r.sides.closeSide(1);
    r.remotes.remove(_photos);
    r.c.invalidate(remotesProvider);
    await r.c.read(remotesProvider.future);
    r.sides.toggle();
    expect(r.tab.aside, isNull);
    r.sides.bringBack();
    expect(r.names, ['Letters', 'This PC']);
  });

  test('only the tab that was split is, and each keeps its own', () async {
    final r = _Rig();
    await r.two();
    r.win.openNew(remote: _work);
    expect(r.single, isTrue);
    expect([for (final t in r.ui.tabs) t.split], [true, false]);
    r.sides.toggle();
    expect(r.tab.aside, isNull);
    r.sides.toggle();
    r.win.select(r.ui.tabs.first.id);
    expect(r.single, isFalse);
    expect(r.names, ['Letters', 'Trips']);
    r.sides.closeSide(0);
    expect([for (final t in r.ui.tabs) t.split], [false, false]);
  });

  test('without window tabs the pane that is hidden keeps its tabs', () async {
    final r = _Rig(tabs: false);
    await r.ctrl(0).open(_box, path: 'Letters');
    r.sides.toggle();
    expect(r.active, 1);
    expect(r.pane(1).remote, isNull);
    // Still empty: the folder stays.
    r.sides.toggle();
    expect(r.active, 0);
    r.sides.toggle();
    await r.ctrl(1).open(_photos, path: 'Trips');
    r.sides.closeSide(0);
    expect(r.single, isTrue);
    expect(r.active, 1);
    r.sides.toggle();
    expect(r.active, 0);
    expect(r.pane(0).path, 'Letters');
    await r.runs(0);
    expect(r.sides.closeSide(0), isTrue);
    expect(r.sides.toggle(), isFalse);
  });

  test(
    'leaving window tabs and coming back keeps what was put aside',
    () async {
      final r = _Rig();
      await r.two();
      r.sides.closeSide(1);
      r.win.openNew(remote: _work);
      for (final front in [0, 1]) {
        r.win.select(r.ui.tabs[front].id);
        r.win.leave();
        expect(r.pane(1).tabs.map((t) => t.label), contains('Trips'));
        expect(r.pane(1).remote, front == 0 ? _photos : null);
        r.win.enter();
        expect([for (final t in r.ui.tabs) t.label], ['Letters', 'work']);
        expect([for (final t in r.ui.tabs) t.split], [false, false]);
        expect(r.ui.current, front);
      }
      r.win.select(r.ui.tabs.first.id);
      r.sides
        ..toggle()
        ..bringBack();
      expect(r.names, ['Letters', 'Trips']);
    },
  );

  test('saved open tabs keep a split with an empty side', () async {
    final r = _Rig();
    await r.ctrl(0).open(_box, path: 'Letters');
    r.sides.toggle();
    final saved = r.win.openTabs;
    final next = _Rig();
    next.win.restore(saved);
    expect(next.names, ['Letters', 'This PC']);
    expect(next.active, 1);
    expect(next.single, isFalse);
  });
}

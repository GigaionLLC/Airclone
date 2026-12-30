import 'dart:async';
import 'dart:math';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/console/console_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// Holds every folder listing until the test answers it.
class _HeldClient implements RcloneClient {
  /// Every folder asked for, as `fs|path`, in order.
  final asked = <String>[];
  final waiting = <Completer<Map<String, dynamic>>>[];

  /// The subfolder searches that were stopped, by job id.
  final stopped = <Object?>[];

  void answer(int i, [List<String> names = const ['a.txt']]) =>
      waiting.removeAt(i).complete({
        'list': [
          for (final n in names)
            {'Name': n, 'Path': n, 'IsDir': false, 'Size': 1},
        ],
      });

  void fail(int i) => waiting.removeAt(i).completeError(Exception('went away'));

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    if (method == 'job/stop') stopped.add(params?['jobid']);
    if (method != 'operations/list') return Future.value(const {});
    final opt = params?['opt'];
    final scan = opt is Map && opt['recurse'] == true;
    if (params?['_async'] == true && scan) {
      return Future.value(const {'jobid': 7});
    }
    asked.add('${params?['fs']}|${params?['remote']}');
    final reply = Completer<Map<String, dynamic>>();
    waiting.add(reply);
    return reply.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

const _one = Remote(name: 'one', type: 'drive', fs: 'one:');
const _two = Remote(name: 'two', type: 'drive', fs: 'two:');
const _three = Remote(name: 'three', type: 'drive', fs: 'three:');
const _disk = Remote(name: 'Disk', type: 'local', fs: 'C:/', isLocal: true);

class _Rig {
  _Rig() {
    addTearDown(c.dispose);
  }

  final client = _HeldClient();
  final remotes = [_one, _two, _three];
  late final c = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _FakeEngine(client)),
      remotesProvider.overrideWith((ref) async => [...remotes]),
    ],
  );

  BrowserController ctrl(int i) => c.read(paneProvider(i).notifier);
  BrowserState pane(int i) => c.read(paneProvider(i));
  WindowTabs get win => c.read(windowTabsProvider.notifier);
  WindowTabsState get ui => c.read(windowTabsProvider);
  WindowTab get tab => ui.tabs[ui.current];
  List<String> get labels => [for (final t in ui.tabs) t.label];
  int id(String label) => ui.tabs.firstWhere((t) => t.label == label).id;

  bool get single => c.read(singlePaneProvider);
  set single(bool v) => c.read(singlePaneProvider.notifier).state = v;
  int get active => c.read(activePaneProvider);
  set active(int v) => c.read(activePaneProvider.notifier).state = v;

  /// Every open tab of both panes.
  List<PaneTab> get open => [...ctrl(0).openTabs, ...ctrl(1).openTabs];

  /// What must hold after anything at all while window tabs are in use.
  void check([String? why]) {
    final a = ctrl(0).openTabs;
    final b = ctrl(1).openTabs;
    expect(a.length, ui.tabs.length, reason: why);
    expect(b.length, a.length, reason: why);
    expect(pane(0).activeTab, ui.current, reason: why);
    expect(pane(1).activeTab, ui.current, reason: why);
    expect(pane(0).tabs.length, a.length, reason: why);
    expect(pane(1).tabs.length, a.length, reason: why);
    expect(single, !tab.split, reason: why);
    expect(active, tab.side, reason: why);
    expect({for (final t in ui.tabs) t.id}, hasLength(a.length), reason: why);
    for (var i = 0; i < a.length; i++) {
      final t = ui.tabs[i];
      expect(t.kind, a[i].kind, reason: why);
      expect(b[i].kind, PaneKind.browser, reason: why);
      // A folder opened in a console tab stays hidden behind the console.
      final console = t.kind == PaneKind.console;
      expect(t.sides[0].loading, !console && a[i].view.loading, reason: why);
      expect(t.sides[0].error, console ? null : a[i].view.error, reason: why);
      if (t.split) {
        expect(t.kind, PaneKind.browser, reason: why);
        expect(t.sides[1].loading, b[i].view.loading, reason: why);
        expect(t.sides[1].error, b[i].view.error, reason: why);
      } else {
        expect(t.side, 0, reason: why);
        expect(b[i].isHome, isTrue, reason: why);
      }
    }
  }
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('entering and leaving', () {
    test('two panes become splits and tabs, and nothing is listed again', () {
      final r = _Rig();
      unawaited(r.ctrl(0).open(_one));
      r.ctrl(0).newTab();
      unawaited(r.ctrl(0).open(_two));
      unawaited(r.ctrl(1).open(_three));
      r.ctrl(1).newTab();
      unawaited(r.ctrl(1).open(_one, path: 'x'));
      r.ctrl(0).switchTab(0);
      r.single = false;
      r.active = 1;
      final before = r.open.toSet();
      final asked = r.client.asked.length;

      r.win.enter();
      r.check();
      expect(r.labels, ['x', 'two', 'three']);
      expect(r.ui.current, 0);
      expect(r.tab.split, isTrue);
      expect(r.tab.side, 1);
      expect(r.tab.sides[0].label, 'one');

      r.win.leave();
      expect(r.ui.enabled, isFalse);
      expect(
        [for (final t in r.pane(0).tabs) t.label],
        ['one', 'two', 'three'],
      );
      expect([for (final t in r.pane(1).tabs) t.label], ['x']);
      expect(r.single, isFalse);
      expect(r.active, 1);
      expect(r.open.toSet(), before);
      expect(r.client.asked, hasLength(asked));
    });

    test('one pane: the unused empty pane leaves no trace', () {
      final r = _Rig();
      unawaited(r.ctrl(0).open(_one));
      r.win.enter();
      r.check();
      expect(r.labels, ['one']);
      r.win.leave();
      expect(r.pane(1).tabs, hasLength(1));
      expect(r.pane(1).remote, isNull);
    });

    test('one pane showing pane B keeps that tab in front', () {
      final r = _Rig();
      unawaited(r.ctrl(0).open(_one));
      unawaited(r.ctrl(1).open(_two));
      r.active = 1;
      r.win.enter();
      r.check();
      expect(r.labels, ['one', 'two']);
      expect(r.tab.label, 'two');
      expect(r.tab.split, isFalse);
    });

    test('a console in front is not split by pane B', () {
      final r = _Rig();
      r.ctrl(0).newConsoleTab();
      unawaited(r.ctrl(1).open(_two));
      r.single = false;
      r.win.enter();
      r.check();
      expect(r.tab.kind, PaneKind.console);
      expect(r.labels, ['This PC', 'Console', 'two']);
    });

    test(
      'a folder still loading arrives in the pane its tab moved to',
      () async {
        final r = _Rig();
        unawaited(r.ctrl(1).open(_two));
        r.active = 1;
        final held = r.ctrl(1).currentTab;
        r.win.enter();
        expect(r.tab.loading, isTrue);
        r.win.leave();
        r.client.answer(0, ['late.txt']);
        await _settle();
        expect(r.pane(0).loading, isFalse);
        expect(r.pane(0).entries.single.name, 'late.txt');

        // An operation that started in pane B still re-lists the right tab.
        unawaited(r.ctrl(1).refresh(tab: held));
        expect(r.pane(0).loading, isTrue);
        r.client.answer(0, ['new.txt']);
        await _settle();
        expect(r.pane(0).entries.single.name, 'new.txt');
      },
    );

    test('a tab never shown before leaving is listed when it is', () async {
      final r = _Rig();
      r.win
        ..enter()
        ..openNew(remote: _one, background: true)
        ..leave();
      expect(r.client.asked, isEmpty);
      r.ctrl(0).switchTab(1);
      expect(r.client.asked, ['one:|']);
      expect(r.pane(0).loading, isTrue);
      r.client.answer(0);
      await _settle();
      expect(r.pane(0).entries, hasLength(1));
    });

    test('a tab keeps its id, so a closed one comes back in its place', () {
      final r = _Rig();
      r.win
        ..enter()
        ..openNew(remote: _one)
        ..openNew(remote: _two)
        ..openNew(remote: _three);
      r.win.close(r.id('two'));
      final ids = [for (final t in r.ui.tabs) t.id];
      r.win
        ..leave()
        ..enter();
      r.check();
      expect([for (final t in r.ui.tabs) t.id], ids);
      r.win.reopenClosed();
      r.check();
      expect(r.labels, ['This PC', 'one', 'two', 'three']);
    });

    test('again and again changes nothing', () {
      final r = _Rig();
      unawaited(r.ctrl(0).open(_one));
      unawaited(r.ctrl(1).open(_two));
      r.ctrl(1).newConsoleTab();
      r.single = false;
      r.active = 1;
      r.win
        ..enter()
        ..leave();
      final a = r.ctrl(0).openTabs;
      final b = r.ctrl(1).openTabs.length;
      final asked = r.client.asked.length;
      for (var i = 0; i < 50; i++) {
        r.win.enter();
        r.check();
        r.win.leave();
      }
      expect(r.ctrl(0).openTabs, a);
      expect(r.ctrl(1).openTabs, hasLength(b));
      expect(r.client.asked, hasLength(asked));
    });

    test('while it is off nothing it offers does anything', () {
      final r = _Rig();
      unawaited(r.ctrl(0).open(_one));
      r.ctrl(0).newTab();
      final before = r.open;
      final shown = (r.pane(0), r.pane(1));
      r.win
        ..next()
        ..openNew(remote: _two)
        ..setSplit(true)
        ..setSide(1)
        ..reopenClosed()
        ..leave();
      r.ctrl(1).newTab();
      r.single = false;
      r.active = 1;
      expect(r.ui, const WindowTabsState());
      expect(r.ctrl(0).openTabs, before.sublist(0, 2));
      expect(identical(r.pane(0), shown.$1), isTrue);
      expect(r.pane(1).tabs, hasLength(2));
      expect((r.single, r.active), (false, 1));
    });
  });

  group('operations', () {
    test('a background tab is listed once, when it is first shown', () async {
      final r = _Rig();
      r.win.enter();
      r.win.openNew(remote: _one, path: '/deep/photos/', background: true);
      r.check();
      expect(r.labels, ['This PC', 'photos']);
      expect(r.ui.current, 0);
      expect(r.client.asked, isEmpty);

      r.win.next();
      r.check();
      expect(r.client.asked, ['one:|deep/photos']);
      expect(r.tab.loading, isTrue);
      expect(r.tab.location, 'one:deep/photos');
      r.win.previous();
      r.client.answer(0);
      await _settle();
      r.check('answered in the background');
      r.win.select(r.id('photos'));
      expect(r.client.asked, hasLength(1));
      expect(r.pane(0).entries, hasLength(1));
      expect(r.ctrl(0).canBack, isTrue);
    });

    test(
      'late replies reach the right side after moving and closing',
      () async {
        final r = _Rig();
        r.win
          ..enter()
          ..openNew(remote: _one, path: 'x') // reply 0
          ..setSplit(true);
        unawaited(r.ctrl(1).open(_one, path: 'x')); // reply 1, on side B
        r.win.duplicate(r.tab.id); // replies 2 and 3
        final copy = r.tab.id;
        r.win
          ..move(copy, 0)
          // B's tab goes to pane A, the one of reply 2 is put aside.
          ..setSplit(false);
        r.client.answer(3, ['copy B']);
        r.client.answer(2, ['copy A']);
        await _settle();
        r.check();
        expect(r.pane(0).entries.single.name, 'copy B');

        r.win.close(copy);
        r.client.answer(1, ['B']);
        r.client.answer(0, ['A']);
        await _settle();
        r.win.select(r.id('x'));
        r.check();
        expect(r.pane(0).entries.single.name, 'A');
        expect(r.pane(1).entries.single.name, 'B');
        expect(r.client.asked, hasLength(4));
      },
    );

    test('a failure in a background tab shows on that tab', () async {
      final r = _Rig();
      r.win.enter();
      r.win.openNew(remote: _one);
      r.win.previous();
      r.client.fail(0);
      await _settle();
      r.check();
      expect(r.ui.tabs[1].error, contains('went away'));
      expect(r.ui.tabs[1].loading, isFalse);
    });

    test('folders open beside their tab, Home at the end', () {
      final r = _Rig();
      r.win
        ..enter()
        ..openNew()
        ..previous()
        ..openNew(remote: _one, background: true)
        ..openNew(remote: _two, background: true)
        ..openNew();
      r.check();
      expect(r.labels, ['This PC', 'one', 'two', 'This PC', 'This PC']);
      expect(r.ui.current, 4);
      r.win.next();
      expect(r.ui.current, 0);
      r.win.previous();
      expect(r.ui.current, 4);
    });

    test('moving keeps the same tab in front', () {
      final r = _Rig();
      r.win
        ..enter()
        ..openNew(remote: _one)
        ..openNew(remote: _two);
      r.win.move(r.id('two'), 0);
      r.check();
      expect(r.labels, ['two', 'This PC', 'one']);
      expect(r.ui.current, 0);
      r.win.move(r.id('This PC'), 99);
      r.check();
      expect(r.labels, ['two', 'one', 'This PC']);
      expect(r.tab.label, 'two');
    });

    test('closing: the tab that slides into the gap comes to the front', () {
      final r = _Rig();
      r.win
        ..enter()
        ..openNew(remote: _one)
        ..openNew(remote: _two)
        ..openNew(remote: _three);
      r.win.select(r.id('one'));
      r.win.close(r.tab.id);
      r.check();
      expect(r.tab.label, 'two');
      r.win.next();
      r.win.close(r.tab.id);
      expect(r.tab.label, 'two');
      r.win.close(r.id('This PC'));
      r.win.close(r.id('two'));
      r.check();
      expect(r.labels, ['This PC']);
    });

    test('close others and to the right come back in their places', () {
      final r = _Rig();
      r.win
        ..enter()
        ..openNew(remote: _one)
        ..openNew(remote: _two)
        ..openNew(remote: _three);
      r.win.closeOthers(r.id('two'));
      r.check();
      expect(r.labels, ['two']);
      r.win.reopenClosed();
      r.win.reopenClosed();
      r.check();
      expect(r.labels, ['one', 'two', 'three']);
      expect(r.ui.canReopen, isFalse);

      r.win.closeToRight(r.id('one'));
      r.check();
      expect(r.labels, ['one']);
      expect(r.ui.current, 0);
    });

    test('a duplicate has the place, view, sort and history of both sides', () {
      final r = _Rig();
      r.win
        ..enter()
        ..openNew(remote: _one, path: 'a/b')
        ..setSplit(true);
      unawaited(r.ctrl(1).open(_two, path: 'c'));
      r.ctrl(0)
        ..setViewMode(ViewMode.grid)
        ..setSort(SortKey.size);
      r.active = 1;
      final id = r.tab.id;
      final asked = r.client.asked.length;
      r.win.duplicate(id);
      r.check();
      expect(r.labels, ['This PC', 'c', 'c']);
      expect(r.tab.id, isNot(id));
      expect(r.tab.side, 1);
      expect(r.pane(0).path, 'a/b');
      expect(r.pane(0).viewMode, ViewMode.grid);
      expect(r.pane(0).sortKey, SortKey.size);
      expect(r.ctrl(0).canBack, isTrue);
      expect(r.pane(1).remote, _two);
      expect(r.client.asked.skip(asked), ['one:|a/b', 'two:|c']);
    });

    test('split off keeps the active side, the other can come back', () {
      final r = _Rig();
      r.win
        ..enter()
        ..openNew(remote: _one)
        ..setSplit(true);
      r.check();
      expect([for (final s in r.tab.sides) s.label], ['one', 'This PC']);
      expect(r.active, 1);
      unawaited(r.ctrl(1).open(_two, path: 'x'));
      r.check();

      r.win.setSplit(false);
      r.check();
      expect(r.labels, ['This PC', 'x']);
      expect(r.pane(0).remote, _two);
      expect(r.pane(1).remote, isNull);

      r.win.setSplit(true);
      r.check();
      expect([for (final s in r.tab.sides) s.label], ['x', 'This PC']);
      expect(r.tab.side, 1);
      expect(r.tab.aside?.label, 'one');
      r.win.bringBack();
      r.check();
      expect([for (final s in r.tab.sides) s.label], ['x', 'one']);
      expect(r.tab.side, 1);
    });

    test('reopening a split brings both sides and the active one back', () {
      final r = _Rig();
      r.win
        ..enter()
        ..openNew(remote: _one, path: 'a')
        ..setSplit(true);
      unawaited(r.ctrl(1).open(_disk, path: 'b'));
      r.win.setSide(1);
      r.win.close(r.tab.id);
      expect(r.ui.canReopen, isTrue);
      expect(r.win.reopenClosed().reopened, isTrue);
      r.check();
      expect(r.tab.sides[0].location, 'one:a');
      expect(r.tab.sides[1].location, 'C:/b');
      expect(r.tab.side, 1);
      expect(r.win.reopenClosed().reopened, isFalse);
    });

    test('reopening passes over a remote that is gone', () async {
      final r = _Rig();
      await r.c.read(remotesProvider.future);
      r.win
        ..enter()
        ..openNew(remote: _three)
        ..openNew(remote: _one)
        ..setSplit(true);
      unawaited(r.ctrl(1).open(_two));
      r.win
        ..close(r.tab.id)
        ..openNew(remote: _one)
        ..close(r.tab.id);
      r.remotes.remove(_one);
      r.c.invalidate(remotesProvider);
      await r.c.read(remotesProvider.future);

      final got = r.win.reopenClosed();
      r.check();
      expect(got.reopened, isTrue);
      expect(got.missing, ['one']);
      expect(r.tab.label, 'two');
      expect(r.tab.split, isFalse);
    });

    test('the list of closed tabs is bounded', () {
      final r = _Rig();
      r.win.enter();
      for (var i = 0; i < kMaxClosedTabs + 5; i++) {
        r.win
          ..openNew(remote: _one, path: 'f$i')
          ..close(r.tab.id);
      }
      var back = 0;
      while (r.win.reopenClosed().reopened) {
        back++;
      }
      expect(back, kMaxClosedTabs);
      expect(r.labels, contains('f${kMaxClosedTabs + 4}'));
      expect(r.labels, isNot(contains('f4')));
    });
  });

  group('panes changed by other code', () {
    test('new and closed tabs in either pane are window tabs', () {
      final r = _Rig();
      unawaited(r.ctrl(0).open(_one));
      r.win
        ..enter()
        ..setSplit(true)
        ..setSide(1);
      r.ctrl(1).newTab();
      r.check();
      expect(r.labels, ['one', 'This PC']);
      expect(r.ui.current, 1);
      r.ctrl(0).switchTab(0);
      r.check();
      expect(r.active, 1);
      r.ctrl(1).closeTab(0);
      r.check();
      expect(r.labels, ['This PC']);
      r.win.reopenClosed();
      r.check();
      expect([for (final s in r.tab.sides) s.label], ['one', 'This PC']);
      expect(r.ui.tabs, hasLength(2));
    });

    test('closing one side stops what the other was doing', () async {
      final r = _Rig();
      unawaited(r.ctrl(0).open(_one));
      r.win
        ..enter()
        ..openNew()
        ..previous()
        ..setSplit(true);
      unawaited(r.ctrl(1).open(_two));
      r.ctrl(1).setSearchScope(SearchScope.subfolders);
      await _settle();
      r.ctrl(0).closeTab(0);
      r.check();
      await _settle();
      expect(r.client.stopped, [7]);
    });

    test('opening in the other pane splits the tab', () async {
      final r = _Rig();
      unawaited(r.ctrl(0).open(_one));
      r.win.enter();
      unawaited(r.ctrl(1).open(_two));
      r.active = 1;
      r.check();
      expect(r.tab.split, isTrue);
      expect(r.tab.label, 'two');

      // Its reply may come after another tab was selected.
      r.win.openNew();
      r.active = 1;
      r.check();
      expect(r.tab.split, isFalse);
    });

    test('a console from pane B is an ordinary tab and cannot be split', () {
      final r = _Rig();
      unawaited(r.ctrl(0).open(_one));
      r.win
        ..enter()
        ..setSplit(true)
        ..setSide(1);
      r.ctrl(1).newConsoleTab();
      r.check();
      expect(r.tab.kind, PaneKind.console);
      expect(r.tab.consoleId, r.pane(0).tabs[1].consoleId);
      r.single = false;
      r.check();
      r.active = 1;
      r.check();
      expect(r.tab.split, isFalse);

      // Opening beside it gives the folder a tab of its own, and the caller can
      // go on using the pane it opened it in.
      unawaited(r.ctrl(1).open(_two));
      unawaited(r.ctrl(1).navigateTo('deep'));
      r.check();
      expect(r.labels, ['one', 'Console', 'deep']);
      expect(r.ui.current, 2);
    });

    test('closing a console tab frees its console', () {
      final r = _Rig();
      r.win.enter();
      r.ctrl(0).newConsoleTab();
      final p = consoleControllerProvider(r.tab.consoleId);
      r.c.read(p.notifier).setDraft('ls');
      r.win.close(r.tab.id);
      r.check();
      expect(r.c.read(p).draft, isEmpty);
      expect(r.ui.canReopen, isFalse);
    });

    test(
      'the dual-pane switch splits, and clearing a pane keeps the split',
      () {
        final r = _Rig();
        unawaited(r.ctrl(0).open(_one));
        r.win.enter();
        r.single = false;
        r.check();
        expect(r.tab.split, isTrue);
        r.ctrl(0).clear();
        r.ctrl(1).clear();
        r.check();
        expect(r.labels, ['This PC']);
        expect(r.tab.split, isTrue);
        r.single = true;
        r.check();
        expect(r.tab.split, isFalse);
      },
    );

    test(
      'something that reacts to a pane by changing one is caught up with',
      () {
        final r = _Rig();
        r.win.enter();
        var once = true;
        r.c.listen(browserBProvider, (_, _) {
          if (!once) return;
          once = false;
          r.ctrl(0).newTab();
        });
        r.win.openNew(remote: _one);
        r.check();
        expect(r.labels, ['This PC', 'one', 'This PC']);
      },
    );
  });

  group('asked for by something that listens to a pane', () {
    /// Do [react] once, when [pane] next changes: both panes are then only
    /// half written.
    void once(_Rig r, int pane, void Function() react) {
      var done = false;
      r.c.listen(paneProvider(pane), (_, _) {
        if (done) return;
        done = true;
        react();
      });
    }

    test('a window action is done, not lost', () {
      final r = _Rig()..win.enter();
      once(r, 1, () => r.win.openNew(remote: _two));
      r.win.openNew(remote: _one);
      r.check();
      expect(r.labels, ['This PC', 'one', 'two']);
    });

    test('the dual-pane switch splits', () {
      final r = _Rig()..win.enter();
      once(r, 1, () => r.single = false);
      r.win.openNew(remote: _one);
      r.check();
      expect(r.tab.split, isTrue);
    });

    for (final pane in [0, 1]) {
      test('leaving waits until both panes are written (pane $pane)', () {
        final r = _Rig()..win.enter();
        once(r, pane, r.win.leave);
        r.win.openNew(remote: _one);
        expect(r.ui, const WindowTabsState());
        expect([for (final t in r.pane(0).tabs) t.label], ['New tab', 'one']);
        expect(r.pane(1).tabs, hasLength(1));
        expect(r.pane(1).remote, isNull);
      });
    }

    test('coming back waits until leaving is done', () {
      final r = _Rig();
      r.win
        ..enter()
        ..openNew(remote: _one)
        ..setSplit(true)
        ..openNew(remote: _two);
      final tabs = r.open.where((t) => !t.isHome).toSet();
      once(r, 1, r.win.enter);
      r.win.leave();
      expect(r.ui.enabled, isTrue);
      r.check();
      expect(r.open.toSet().containsAll(tabs), isTrue);
    });

    test('closing the last tabs crosswise leaves one on Home', () {
      final r = _Rig()..win.enter();
      once(r, 1, () {
        r.ctrl(0).closeTab(0);
        r.ctrl(1).closeTab(1);
      });
      r.win.openNew(remote: _one);
      r.check();
      expect(r.labels, ['This PC']);
    });

    test('one that never gives in does not freeze the app', () {
      final r = _Rig()..win.enter();
      r.ctrl(0).newConsoleTab();
      r.c.listen(singlePaneProvider, (_, single) {
        if (single) r.single = false;
      });
      r.single = false;
      expect(r.ui.tabs, hasLength(2));
    });
  });

  test('clicks in a folder do not redraw the tab row', () async {
    final r = _Rig();
    unawaited(r.ctrl(0).open(_one));
    r.client.answer(0);
    await _settle();
    r.win.enter();
    var emits = 0;
    r.c.listen(windowTabsProvider, (_, _) => emits++);
    r.ctrl(0).selectOnly('a.txt');
    r.ctrl(0).setFilter('a');
    expect(emits, 0);
  });

  test(
    'after thousands of random actions the panes are still in step',
    // Slow where other tests run beside it.
    timeout: const Timeout(Duration(minutes: 3)),
    () async {
      const seeds = 24;
      const steps = 400;
      for (var seed = 0; seed < seeds; seed++) {
        final r = _Rig();
        await r.c.read(remotesProvider.future);
        final rnd = Random(seed);
        T pick<T>(List<T> from) => from[rnd.nextInt(from.length)];
        Remote remote() => pick([_one, _two, _three, _disk]);
        String path() => pick(['', 'a', 'a/b', 'c d/e']);

        // The sides that were closed: in no pane, but not gone.
        final aside = <PaneTab>{};
        for (var step = 0; step < steps; step++) {
          final on = r.ui.enabled;
          final sessions = r.open;
          final waiting = {
            for (final t in sessions)
              if (t.isWaiting) t,
          };
          final used = {
            for (final t in sessions)
              if (!t.isHome) t,
          };
          final asked = r.client.asked.length;
          // The tabs this action is meant to close, and the listings it asks a
          // pane for itself.
          final closing = <PaneTab>{};
          var direct = 0;
          Iterable<PaneTab> both(int i) => [
            r.ctrl(0).openTabs[i],
            r.ctrl(1).openTabs[i],
          ];
          final p = rnd.nextInt(2);
          final pane = r.ctrl(p);
          final n = r.pane(p).tabs.length;
          final i = rnd.nextInt(n);
          // Only while on: a window tab, and what putting a split away closes.
          final id = on ? r.ui.tabs[i].id : -1;
          void closes(int side) {
            if (!r.tab.split) return;
            closing.add(r.ctrl(side).shownTab);
            aside.add(r.ctrl(side).shownTab);
          }

          void unsplits() {
            final side = r.tab.side;
            final empty =
                r.ctrl(side).shownTab.isHome &&
                !r.ctrl(1 - side).shownTab.isHome;
            closes(empty ? side : 1 - side);
          }

          final actions = <String, void Function()>{
            // Straight at the panes, as the classic shell and dialogs do.
            'pane.newTab': pane.newTab,
            'pane.newConsoleTab': pane.newConsoleTab,
            'pane.switchTab': () => pane.switchTab(i),
            'pane.closeTab': () {
              if (n > 1) closing.addAll(on ? both(i) : [pane.openTabs[i]]);
              pane.closeTab(i);
            },
            'pane.open': () {
              direct = 1;
              unawaited(pane.open(remote(), path: path()));
            },
            'pane.navigateTo': () {
              if (r.pane(p).remote != null) direct = 1;
              unawaited(pane.navigateTo(path()));
            },
            'pane.refresh': () {
              if (r.pane(p).remote != null) direct = 1;
              unawaited(pane.refresh());
            },
            'pane.clear': pane.clear,
            'activePane': () => r.active = p,
            'singlePane': () {
              if (on && !r.single) unsplits();
              r.single = !r.single;
            },
            if (!on) 'enter': r.win.enter,
            if (on) ...{
              // Rare, or most of the run would be spent switched off.
              if (rnd.nextInt(8) == 0) 'leave': r.win.leave,
              'select': () => r.win.select(id),
              'next': r.win.next,
              'previous': r.win.previous,
              'openNew': () => r.win.openNew(background: rnd.nextBool()),
              'openNew at': () => r.win.openNew(
                remote: remote(),
                path: path(),
                background: rnd.nextBool(),
              ),
              'close': () {
                closing.addAll(both(i));
                r.win.close(id);
              },
              if (rnd.nextInt(6) == 0)
                'closeOthers': () {
                  for (var j = 0; j < n; j++) {
                    if (j != i) closing.addAll(both(j));
                  }
                  r.win.closeOthers(id);
                },
              if (rnd.nextInt(4) == 0)
                'closeToRight': () {
                  for (var j = i + 1; j < n; j++) {
                    closing.addAll(both(j));
                  }
                  r.win.closeToRight(id);
                },
              'move': () => r.win.move(id, rnd.nextInt(n + 2) - 1),
              'duplicate': () => r.win.duplicate(id),
              'reopenClosed': r.win.reopenClosed,
              'split on': () => r.win.setSplit(true),
              'split off': () {
                unsplits();
                r.win.setSplit(false);
              },
              'closeSide': () {
                closes(p);
                r.win.closeSide(p);
              },
              'bringBack': r.win.bringBack,
              'setSide': () => r.win.setSide(p),
            },
          };
          final name = pick(actions.keys.toList());
          // Those are tabs of pane B while window tabs are off.
          if (name == 'enter') closing.addAll(aside);
          actions[name]!();

          final why = 'seed $seed, step $step: $name on pane $p, tab $i';
          final now = r.open;
          // One of a tab that was reopened is new.
          if (name == 'leave') {
            aside.addAll(now.where((t) => !sessions.contains(t)));
          }
          expect(now.toSet(), hasLength(now.length), reason: '$why: twice');
          expect(
            now.toSet().containsAll(used.difference(closing)),
            isTrue,
            reason: '$why: a tab was lost',
          );
          if (name != 'enter') {
            expect(
              now.toSet().intersection(closing),
              isEmpty,
              reason: '$why: not closed',
            );
          }
          // Each tab is listed when first shown and never again by itself.
          final firstShown = now.where(
            (t) =>
                t.view.remote != null &&
                !t.isWaiting &&
                (waiting.contains(t) || !sessions.contains(t)),
          );
          expect(
            r.client.asked.length - asked,
            direct + firstShown.length,
            reason: '$why: listings',
          );
          for (final side in [0, 1]) {
            expect(r.ctrl(side).shownTab.isWaiting, isFalse, reason: why);
          }
          if (r.ui.enabled) {
            r.check(why);
          } else {
            expect(r.ui, const WindowTabsState(), reason: why);
          }

          // Replies land late, out of order, and sometimes as failures.
          if (r.client.waiting.isNotEmpty && rnd.nextInt(3) == 0) {
            final reply = rnd.nextInt(r.client.waiting.length);
            rnd.nextInt(4) == 0 ? r.client.fail(reply) : r.client.answer(reply);
            await _settle();
            if (r.ui.enabled) r.check('$why, then a reply');
          }
        }

        // Nothing is left spinning once every reply is in.
        while (r.client.waiting.isNotEmpty) {
          r.client.answer(0);
        }
        await _settle();
        expect(r.open.where((t) => t.view.loading), isEmpty, reason: '$seed');
      }
    },
  );
}

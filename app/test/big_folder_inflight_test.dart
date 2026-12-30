// Leaving a folder or collapsing it while its listing is still in flight must
// never leave the folder looking empty when it is opened again.
import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/column_lister.dart';
import 'package:airclone/src/state/column_view.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

class _HoldClient implements RcloneClient {
  final calls = <({String path, Completer<Map<String, dynamic>> reply})>[];
  int stops = 0;

  void answer(int i, List<String> names) => calls[i].reply.complete({
    'list': [
      for (final n in names)
        {
          'Name': n.endsWith('/') ? n.substring(0, n.length - 1) : n,
          'Path': n.endsWith('/') ? n.substring(0, n.length - 1) : n,
          'IsDir': n.endsWith('/'),
          'Size': 1,
        },
    ],
  });
  void fail(int i) =>
      calls[i].reply.completeError(RcloneException('operations/list', 'gone'));

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    if (method == 'operations/list') {
      final c = Completer<Map<String, dynamic>>();
      calls.add((path: params?['remote'] as String? ?? '', reply: c));
      return c.future;
    }
    if (method == 'job/stop') {
      stops++;
      return Future.value(const {});
    }
    return Future.value(const {});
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

const _remote = Remote(name: 'r', type: 'drive', fs: 'r:');

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 300 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 3));
  }
  expect(done(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'main pane: leave a folder and come back while its listing is in flight',
    () async {
      final client = _HoldClient();
      final container = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Engine(client)),
        ],
      );
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_remote, path: 'A'));
      await _until(() => client.calls.isNotEmpty);
      unawaited(ctrl.navigateTo('B'));
      await _until(() => client.calls.length == 2);
      unawaited(ctrl.navigateTo('A'));
      await _until(() => client.calls.length == 3);
      // The first answer lands late; the newest one must win and show rows.
      client.answer(0, ['old.txt']);
      await _settle();
      client.answer(1, ['b.txt']);
      client.answer(2, ['a.txt']);
      await _until(() => container.read(browserAProvider).entries.isNotEmpty);
      expect(container.read(browserAProvider).path, 'A');
      expect(container.read(browserAProvider).entries.map((e) => e.name), [
        'a.txt',
      ]);
      expect(container.read(browserAProvider).loading, isFalse);
    },
  );

  test('main pane: refresh during loading shows the newer answer', () async {
    final client = _HoldClient();
    final container = ProviderContainer(
      overrides: [engineControllerProvider.overrideWith(() => _Engine(client))],
    );
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_remote, path: 'A'));
    await _until(() => client.calls.length == 1);
    final r = ctrl.refresh();
    await _until(() => client.calls.length == 2);
    client.answer(1, ['new.txt']);
    await r;
    client.answer(0, ['old.txt']);
    await _settle();
    final s = container.read(browserAProvider);
    expect(s.entries.map((e) => e.name), ['new.txt']);
    expect(s.loading, isFalse);
  });

  test('two panes on the same folder each get their listing', () async {
    final client = _HoldClient();
    final container = ProviderContainer(
      overrides: [engineControllerProvider.overrideWith(() => _Engine(client))],
    );
    addTearDown(container.dispose);
    final a = container.read(browserAProvider.notifier);
    final b = container.read(browserBProvider.notifier);
    unawaited(a.open(_remote, path: 'A'));
    unawaited(b.open(_remote, path: 'A'));
    await _until(() => client.calls.length == 2);
    client.answer(0, ['left.txt']);
    client.answer(1, ['right.txt']);
    await _until(
      () =>
          container.read(browserAProvider).entries.isNotEmpty &&
          container.read(browserBProvider).entries.isNotEmpty,
    );
    expect(container.read(browserAProvider).entries.single.name, 'left.txt');
    expect(container.read(browserBProvider).entries.single.name, 'right.txt');
  });

  test(
    'main pane: a tab closed during loading and a new tab opened on the folder',
    () async {
      final client = _HoldClient();
      final container = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Engine(client)),
        ],
      );
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_remote, path: 'A'));
      await _until(() => client.calls.length == 1);
      ctrl.newTab();
      final closed = ctrl.currentTab;
      unawaited(ctrl.open(_remote, path: 'A'));
      await _until(() => client.calls.length == 2);
      ctrl.closeTab(1);
      ctrl.newTab();
      unawaited(ctrl.open(_remote, path: 'A'));
      await _until(() => client.calls.length == 3);
      // Old answer is dropped; the new tab's own answer renders.
      client.answer(1, ['closed.txt']);
      client.answer(2, ['fresh.txt']);
      await _until(() => container.read(browserAProvider).entries.isNotEmpty);
      expect(container.read(browserAProvider).entries.single.name, 'fresh.txt');
      expect(ctrl.state.loading, isFalse);
      expect(closed, isNotNull);
    },
  );

  test(
    'column view: leave and re-enter a folder while it is loading',
    () async {
      final client = _HoldClient();
      final lister = ColumnLister(client: () => client);
      final view = ColumnView(lister, remote: _remote);
      addTearDown(() {
        view.dispose();
        lister.dispose();
      });
      view.openAt('A');
      await _until(() => client.calls.isNotEmpty);
      // Drop column A and open it again immediately, before the first answer.
      view.showColumn('');
      await _until(() => client.calls.any((c) => c.path == ''));
      view.openAt('A');
      // The root column answers, freeing a place for A to be asked again.
      client.answer(client.calls.indexWhere((c) => c.path == ''), ['root.txt']);
      await _until(() => client.calls.where((c) => c.path == 'A').length == 2);
      final aCalls = [
        for (var i = 0; i < client.calls.length; i++)
          if (client.calls[i].path == 'A') i,
      ];
      client.answer(aCalls[0], ['old.txt']);
      client.answer(aCalls[1], ['new.txt']);
      await _until(() => view.state.rowsIn('A')?.isNotEmpty ?? false);
      expect(view.state.rowsIn('A')!.map((f) => f.name), ['new.txt']);
      expect(view.state.loading, isEmpty);
    },
  );

  test(
    'tree: rapid expand / collapse / expand reuses the in-flight listing',
    () async {
      final client = _HoldClient();
      final container = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Engine(client)),
        ],
      );
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_remote, path: ''));
      await _until(() => client.calls.length == 1);
      client.answer(0, ['A/']);
      await _until(() => container.read(browserAProvider).entries.isNotEmpty);
      ctrl.setViewMode(ViewMode.tree);
      final first = ctrl.expandNode('A');
      ctrl.collapseNode('A');
      final again = ctrl.expandNode('A');
      await _until(() => client.calls.length == 2);
      expect(client.calls.where((c) => c.path == 'A'), hasLength(1));
      client.answer(1, ['B/', 'x.txt']);
      await first;
      await again;
      expect(
        container.read(browserAProvider).tree.children['A']!.map((e) => e.name),
        ['B', 'x.txt'],
      );
      expect(container.read(browserAProvider).tree.loading, isEmpty);
      expect(container.read(browserAProvider).tree.expanded, {'A'});
    },
  );
}

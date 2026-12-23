import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/ui/column_header.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// Holds every folder listing until the test answers it, so replies can land
/// late and out of order.
class _HeldClient implements RcloneClient {
  final asked = <({String path, Completer<Map<String, dynamic>> reply})>[];

  void answer(int call, List<String> names) => asked[call].reply.complete({
    'list': [
      for (final n in names) {'Name': n, 'Path': n, 'IsDir': false, 'Size': 1},
    ],
  });

  void fail(int call) =>
      asked[call].reply.completeError(Exception('remote went away'));

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    if (method != 'operations/list') return Future.value(const {});
    final reply = Completer<Map<String, dynamic>>();
    asked.add((path: params?['remote'] as String? ?? '', reply: reply));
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

(ProviderContainer, BrowserController, _HeldClient) _setUp() {
  final client = _HeldClient();
  final container = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _FakeEngine(client)),
    ],
  );
  addTearDown(container.dispose);
  return (container, container.read(browserAProvider.notifier), client);
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a listing that lands after a tab switch fills its own tab', () async {
    final (container, ctrl, client) = _setUp();
    BrowserState pane() => container.read(browserAProvider);

    unawaited(ctrl.open(_one));
    ctrl.newTab();
    unawaited(ctrl.open(_two));
    client.answer(0, ['from-one.txt']);
    await _settle();

    // The open tab is still waiting for its own reply.
    expect(pane().remote, _two);
    expect(pane().loading, isTrue);
    expect(pane().entries, isEmpty);

    ctrl.switchTab(0);
    expect(pane().loading, isFalse);
    expect(pane().entries.single.name, 'from-one.txt');

    client.answer(1, ['from-two.txt']);
    await _settle();
    expect(pane().entries.single.name, 'from-one.txt');
    ctrl.switchTab(1);
    expect(pane().loading, isFalse);
    expect(pane().entries.single.name, 'from-two.txt');
  });

  test('two tabs on the same folder each get their own listing', () async {
    final (container, ctrl, client) = _setUp();
    unawaited(ctrl.open(_one));
    ctrl.newTab();
    unawaited(ctrl.open(_one));
    client.answer(0, ['first.txt']);
    await _settle();
    expect(container.read(browserAProvider).loading, isTrue);
    client.answer(1, ['second.txt']);
    await _settle();
    expect(container.read(browserAProvider).entries.single.name, 'second.txt');
    ctrl.switchTab(0);
    expect(container.read(browserAProvider).entries.single.name, 'first.txt');
  });

  test(
    'a listing that fails in the background shows its error there',
    () async {
      final (container, ctrl, client) = _setUp();
      unawaited(ctrl.open(_one));
      ctrl.newTab();
      client.fail(0);
      await _settle();
      expect(container.read(browserAProvider).error, isNull);
      ctrl.switchTab(0);
      expect(container.read(browserAProvider).loading, isFalse);
      expect(container.read(browserAProvider).error, contains('went away'));
    },
  );

  test('a failed folder says so until it is loaded again', () async {
    final (container, ctrl, client) = _setUp();
    BrowserState pane() => container.read(browserAProvider);
    unawaited(ctrl.open(_one));
    client.fail(0);
    await _settle();
    expect(pane().error, contains('went away'));

    // Unrelated changes must not turn the failure into "Empty folder".
    ctrl.setViewMode(ViewMode.grid);
    ctrl.setSort(SortKey.size);
    ctrl.clearSelection();
    expect(pane().error, contains('went away'));

    unawaited(ctrl.refresh());
    expect(pane().error, isNull);
    client.answer(1, ['back.txt']);
    await _settle();
    expect(pane().error, isNull);
    expect(pane().entries.single.name, 'back.txt');
  });

  test('going somewhere else clears the old folder\'s error', () async {
    final (container, ctrl, client) = _setUp();
    unawaited(ctrl.open(_one));
    client.fail(0);
    await _settle();
    unawaited(ctrl.navigateTo('sub'));
    expect(container.read(browserAProvider).error, isNull);
    expect(container.read(browserAProvider).loading, isTrue);
  });

  test('closing a tab mid-load leaves the remaining tab alone', () async {
    final (container, ctrl, client) = _setUp();
    unawaited(ctrl.open(_one));
    ctrl.newTab();
    ctrl.closeTab(0);
    client.answer(0, ['late.txt']);
    await _settle();
    final pane = container.read(browserAProvider);
    expect(pane.remote, isNull);
    expect(pane.entries, isEmpty);
    expect(pane.tabs, hasLength(1));
  });

  test('of two refreshes, an older reply cannot replace a newer one', () async {
    final (container, ctrl, client) = _setUp();
    final opening = ctrl.open(_one);
    client.answer(0, ['start.txt']);
    await opening;
    unawaited(ctrl.refresh());
    unawaited(ctrl.refresh());
    client.answer(2, ['newest.txt']);
    await _settle();
    client.answer(1, ['stale.txt']);
    await _settle();
    expect(container.read(browserAProvider).entries.single.name, 'newest.txt');
  });

  test('leaving a folder and coming back ignores the first reply', () async {
    final (container, ctrl, client) = _setUp();
    unawaited(ctrl.open(_one));
    unawaited(ctrl.navigateTo('sub'));
    unawaited(ctrl.navigateTo(''));
    client.answer(0, ['old.txt']);
    await _settle();
    expect(container.read(browserAProvider).loading, isTrue);
    client.answer(2, ['new.txt']);
    await _settle();
    expect(container.read(browserAProvider).entries.single.name, 'new.txt');
  });

  test('closing the remote drops its late listing', () async {
    final (container, ctrl, client) = _setUp();
    unawaited(ctrl.open(_one));
    ctrl.clear();
    client.answer(0, ['late.txt']);
    await _settle();
    expect(container.read(browserAProvider).remote, isNull);
    expect(container.read(browserAProvider).entries, isEmpty);
  });
}

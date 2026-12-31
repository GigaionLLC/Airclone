import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/reconnect.dart';
import 'package:airclone/src/ui/add_remote_dialog.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_this_pc.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/linux_rig.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

/// Holds every folder listing until the test answers it.
class _HeldClient implements RcloneClient {
  final asked =
      <({String fs, String path, Completer<Map<String, dynamic>> reply})>[];

  void answer(int call, List<String> names) => asked[call].reply.complete({
    'list': [
      for (final n in names) {'Name': n, 'Path': n, 'IsDir': false, 'Size': 1},
    ],
  });

  void fail(int call, [String why = 'remote went away']) =>
      asked[call].reply.completeError(Exception(why));

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    if (method != 'operations/list') return Future.value(const {});
    final reply = Completer<Map<String, dynamic>>();
    asked.add((
      fs: params?['fs'] as String? ?? '',
      path: params?['remote'] as String? ?? '',
      reply: reply,
    ));
    return reply.future;
  }

  @override
  Future<void> quit() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this._start);
  final EngineUi _start;
  @override
  EngineUi build() => _start;

  void down([EnginePhase phase = EnginePhase.starting]) =>
      state = EngineUi(phase: phase);
  void up(RcloneClient client) =>
      state = EngineUi(phase: EnginePhase.ready, client: client);
}

class _FailClient extends ShellClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/list') {
      throw RcloneException('operations/list', 'token expired');
    }
    return super.rpc(method, params);
  }
}

class _FakeBookmarks extends BookmarksController {
  @override
  List<Bookmark> build() => const [
    Bookmark(name: 'one', type: 'drive', fs: 'one:', path: 'deep/photos'),
  ];
}

const _one = Remote(name: 'one', type: 'drive', fs: 'one:');
const _two = Remote(name: 'two', type: 'drive', fs: 'two:');

(ProviderContainer, BrowserController, _FakeEngine) _setUp([
  RcloneClient? client,
]) {
  final engine = _FakeEngine(
    client == null
        ? const EngineUi(phase: EnginePhase.needsPassword)
        : EngineUi(phase: EnginePhase.ready, client: client),
  );
  final container = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => engine),
      bookmarksProvider.overrideWith(_FakeBookmarks.new),
      remoteUsesSignInProvider.overrideWith((ref, type) => true),
    ],
  );
  addTearDown(container.dispose);
  container.read(engineControllerProvider);
  return (container, container.read(browserAProvider.notifier), engine);
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Widget _app(ProviderContainer container) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp(
    theme: AppTheme.light(),
    home: const Scaffold(
      body: ExplorerFileArea(
        pane: 0,
        onItemMenu: _noItemMenu,
        onFolderMenu: _noFolderMenu,
      ),
    ),
  ),
);

void _noItemMenu(EntryLoc _, Offset _) {}
void _noFolderMenu(Offset _) {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the engine comes back', () {
    test(
      'a folder opened before the engine was ready loads by itself',
      () async {
        final (container, ctrl, engine) = _setUp();
        BrowserState pane() => container.read(browserAProvider);
        await ctrl.open(_one);
        expect(pane().error, 'Engine not ready');

        final client = _HeldClient();
        engine.down();
        engine.up(client);
        await _settle();
        expect(pane().error, isNull);
        expect(client.asked, hasLength(1));
        client.answer(0, ['here.txt']);
        await _settle();
        expect(pane().entries.single.name, 'here.txt');
        expect(pane().loading, isFalse);
      },
    );

    test(
      'waiting tabs are listed again, and the one in front over its rows',
      () async {
        final old = _HeldClient();
        final (container, ctrl, engine) = _setUp(old);
        BrowserState pane() => container.read(browserAProvider);
        unawaited(ctrl.open(_one)); // never answered by the old engine
        ctrl.newTab();
        unawaited(ctrl.open(_two));
        old.answer(1, ['good.txt']);
        await _settle();

        engine.down();
        final client = _HeldClient();
        engine.up(client);
        await _settle();
        // The engine before may have ended in the middle of a transfer.
        expect([for (final a in client.asked) a.fs], ['one:', 'two:']);
        expect(pane().entries.single.name, 'good.txt');
        client.answer(1, ['good.txt']);
        await _settle();
        expect(pane().entries.single.name, 'good.txt');
        expect(pane().loading, isFalse);

        // The dead engine's own ending must not reach the pane.
        old.fail(0, 'connection closed');
        await _settle();
        ctrl.switchTab(0);
        expect(pane().loading, isTrue);
        expect(pane().error, isNull);

        client.answer(0, ['back.txt']);
        await _settle();
        expect(pane().entries.single.name, 'back.txt');
      },
    );

    test(
      'a folder that still fails is asked for once, not over and over',
      () async {
        final (container, ctrl, engine) = _setUp();
        await ctrl.open(_one);
        final client = _HeldClient();
        engine.up(client);
        await _settle();
        client.fail(0);
        await _settle();
        await _settle();
        expect(client.asked, hasLength(1));
        expect(container.read(browserAProvider).error, contains('went away'));
        expect(container.read(browserAProvider).loading, isFalse);
      },
    );

    test('tree folders left without a listing are asked for again', () async {
      final old = _HeldClient();
      final (container, ctrl, engine) = _setUp(old);
      BrowserState pane() => container.read(browserAProvider);
      ctrl.setViewMode(ViewMode.tree);
      unawaited(ctrl.open(_one));
      old.asked[0].reply.complete({
        'list': [
          {'Name': 'sub', 'Path': 'sub', 'IsDir': true, 'Size': -1},
        ],
      });
      await _settle();
      unawaited(ctrl.expandNode('sub'));
      old.fail(1, 'connection closed');
      await _settle();
      expect(pane().tree.errors, contains('sub'));

      final client = _HeldClient();
      engine.down();
      engine.up(client);
      await _settle();
      expect(client.asked.map((a) => a.path), unorderedEquals(['', 'sub']));
      expect(pane().tree.errors, isEmpty);
    });
  });

  group('refreshing faster than the remote answers', () {
    test('an earlier reply for the same folder still ends the wait', () async {
      final client = _HeldClient();
      final (container, ctrl, _) = _setUp(client);
      BrowserState pane() => container.read(browserAProvider);
      unawaited(ctrl.open(_one));
      // Two transfers finish before the first listing is back.
      unawaited(ctrl.refresh());
      unawaited(ctrl.refresh());
      client.answer(0, ['first.txt']);
      await _settle();
      expect(pane().loading, isFalse);
      expect(pane().entries.single.name, 'first.txt');
      client.answer(2, ['last.txt']);
      await _settle();
      client.answer(1, ['middle.txt']);
      await _settle();
      expect(pane().entries.single.name, 'last.txt');
    });

    test('an earlier failure shows instead of an endless spinner', () async {
      final client = _HeldClient();
      final (container, ctrl, _) = _setUp(client);
      BrowserState pane() => container.read(browserAProvider);
      unawaited(ctrl.open(_one));
      unawaited(ctrl.refresh());
      client.fail(0);
      await _settle();
      expect(pane().loading, isFalse);
      expect(pane().error, contains('went away'));
      client.answer(1, ['ok.txt']);
      await _settle();
      expect(pane().error, isNull);
      expect(pane().entries.single.name, 'ok.txt');
    });

    test(
      'an earlier failure does not blank a list that is on screen',
      () async {
        final client = _HeldClient();
        final (container, ctrl, _) = _setUp(client);
        BrowserState pane() => container.read(browserAProvider);
        unawaited(ctrl.open(_one));
        client.answer(0, ['kept.txt']);
        await _settle();
        unawaited(ctrl.refresh());
        unawaited(ctrl.refresh());
        client.fail(1);
        await _settle();
        expect(pane().entries.single.name, 'kept.txt');
        expect(pane().error, isNull);
        client.fail(2);
        await _settle();
        expect(pane().error, contains('went away'));
        expect(pane().loading, isFalse);
      },
    );
  });

  test('a folder that is gone has nothing left selected', () async {
    final client = _HeldClient();
    final (container, ctrl, _) = _setUp(client);
    unawaited(ctrl.open(_one));
    client.answer(0, ['a.txt']);
    await _settle();
    ctrl.toggleSelect('a.txt');
    unawaited(ctrl.refresh());
    client.fail(1, 'directory not found');
    await _settle();
    expect(container.read(browserAProvider).error, isNotNull);
    expect(container.read(browserAProvider).selected, isEmpty);
  });

  test('rows kept by a failed refresh select only what is on screen', () async {
    final client = _HeldClient();
    final (container, ctrl, _) = _setUp(client);
    BrowserState pane() => container.read(browserAProvider);
    unawaited(ctrl.open(_one));
    client.answer(0, ['a.txt', 'b.txt']);
    await _settle();
    ctrl.selectAll();
    unawaited(ctrl.refresh());
    ctrl.setFilter('b');
    client.fail(1);
    await _settle();
    expect(pane().isStale, isTrue);
    expect([for (final f in pane().selectedEntries) f.name], ['b.txt']);
    ctrl.setFilter('');
    expect(pane().selected, {'b.txt'});
  });

  test('out-of-date rows are listed again once the engine is back', () async {
    final (container, ctrl, engine) = _setUp(_HeldClient());
    BrowserState pane() => container.read(browserAProvider);
    unawaited(ctrl.open(_one));
    (container.read(engineControllerProvider).client! as _HeldClient).answer(
      0,
      ['a.txt'],
    );
    await _settle();
    engine.down();
    await ctrl.refresh();
    expect(pane().isStale, isTrue);
    expect(pane().entries.single.name, 'a.txt');

    final client = _HeldClient();
    engine.up(client);
    await _settle();
    expect(client.asked, hasLength(1));
    client.answer(0, ['b.txt']);
    await _settle();
    expect(pane().isStale, isFalse);
    expect(pane().entries.single.name, 'b.txt');
  });

  test('a tab on Home cannot be sent to a folder', () async {
    final client = _HeldClient();
    final (container, ctrl, _) = _setUp(client);
    await ctrl.navigateTo('some/folder');
    final pane = container.read(browserAProvider);
    expect(pane.path, isEmpty);
    expect(pane.error, isNull);
    expect(ctrl.canBack, isFalse);
    expect(client.asked, isEmpty);
  });

  testWidgets('a favorite opens in its own tab after a tab switch', (
    tester,
  ) async {
    final client = _HeldClient();
    final (container, ctrl, _) = _setUp(client);
    BrowserState pane() => container.read(browserAProvider);
    unawaited(ctrl.open(_two));
    client.answer(0, ['two.txt']);
    ctrl.newTab();
    tester.view
      ..physicalSize = const Size(1000, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: ExplorerThisPc(pane: 0)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Two clicks on the pinned folder open it in the tab in front.
    await tester.tap(find.text('one'));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.text('one'));
    await tester.pump();
    ctrl.switchTab(0);
    client.answer(1, ['photo.jpg']);
    await tester.pump();
    await tester.pump();

    expect(pane().remote, _two);
    expect(pane().path, isEmpty);
    expect(pane().entries.single.name, 'two.txt');
    ctrl.switchTab(1);
    expect(pane().path, 'deep/photos');
    expect(pane().entries.single.name, 'photo.jpg');
    final tab = ctrl.currentTab;
    final asked = client.asked.length;
    // Back from a favorite opened on This PC leads to This PC, not the top of
    // the remote: no listing is asked for.
    unawaited(ctrl.back());
    await tester.pump();
    expect(ctrl.currentTab, tab);
    expect(pane().remote, isNull);
    expect(pane().path, isEmpty);
    expect(pane().entries, isEmpty);
    expect(client.asked, hasLength(asked));
    expect(ctrl.canForward, isTrue);
    // Forward returns to the favorite's deep folder.
    unawaited(ctrl.forward());
    await tester.pump();
    expect(pane().remote, _one);
    expect(pane().path, 'deep/photos');
    expect(client.asked, hasLength(asked + 1));
    client.answer(asked, ['photo.jpg']);
    await tester.pump();
    expect(pane().entries.single.name, 'photo.jpg');
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 61));
  });

  testWidgets('signing in again from the out-of-date bar re-lists too', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = _HeldClient();
    final (container, ctrl, _) = _setUp(client);
    await tester.pumpWidget(_app(container));
    unawaited(ctrl.open(_one));
    client.answer(0, ['a.txt']);
    await tester.pump();
    unawaited(ctrl.refresh());
    client.fail(1, 'token expired');
    await tester.pump();
    expect(find.text('a.txt'), findsOneWidget);

    await tester.tap(find.text('Sign in again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    Navigator.of(tester.element(find.byType(AddRemoteDialog))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(client.asked, hasLength(3));
    client.answer(2, ['a.txt']);
    await tester.pump();
    expect(find.textContaining('may be out of date'), findsNothing);
  });

  testWidgets('the error shows in every view, and signing in again re-lists', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = _HeldClient();
    final (container, ctrl, _) = _setUp(client);
    await tester.pumpWidget(_app(container));
    unawaited(ctrl.open(_one));
    client.fail(0, 'token expired');
    await tester.pump();
    for (final view in ExplorerView.values) {
      container.read(explorerViewProvider.notifier).choose(0, view);
      await tester.pump();
      expect(
        find.text('The sign-in for one no longer works.'),
        findsOneWidget,
        reason: view.name,
      );
      expect(find.text('Sign in again'), findsOneWidget, reason: view.name);
      expect(
        find.textContaining('This folder is empty'),
        findsNothing,
        reason: view.name,
      );
      expect(find.text('Empty folder'), findsNothing, reason: view.name);
      expect(
        find.textContaining('token expired'),
        findsNothing,
        reason: view.name,
      );
      // The raw engine text stays reachable under Details.
      await tester.tap(find.text('Details'));
      await tester.pump();
      expect(
        find.textContaining('token expired'),
        findsOneWidget,
        reason: view.name,
      );
      await tester.tap(find.text('Details'));
      await tester.pump();
    }

    await tester.tap(find.text('Sign in again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(AddRemoteDialog), findsOneWidget);
    expect(client.asked, hasLength(1));
    Navigator.of(tester.element(find.byType(AddRemoteDialog))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(client.asked, hasLength(2));
    client.answer(1, ['back.txt']);
    await tester.pump();
    expect(container.read(browserAProvider).error, isNull);
    expect(container.read(browserAProvider).entries.single.name, 'back.txt');
  });

  for (final style in ['macOS Style', 'Linux Style']) {
    testWidgets('the readable error in $style keeps the raw text', (
      tester,
    ) async {
      final client = _FailClient();
      final overrides = [
        remoteUsesSignInProvider.overrideWith((ref, type) => true),
      ];
      if (style == 'macOS Style') {
        await pumpMac(tester, client: client, overrides: overrides);
      } else {
        await pumpLinux(tester, client: client, overrides: overrides);
      }
      expect(
        find.text('The sign-in for work no longer works.'),
        findsOneWidget,
      );
      expect(find.text('Sign in again'), findsOneWidget);
      expect(find.textContaining('This folder is empty'), findsNothing);
      expect(find.text('Empty folder'), findsNothing);
      expect(find.text('Folder is empty'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is Tooltip && (w.message ?? '').contains('token expired'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }, variant: shellPlatform);
  }
}

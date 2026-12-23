import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/delete_action.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:airclone/src/ui/quick_look.dart';
import 'package:airclone/src/ui/selection_actions.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// A small remote. Folders end in `/`; everything else is a file.
class _Client implements RcloneClient {
  _Client(Iterable<String> paths) : paths = [...paths];

  final List<String> paths;
  final deleted = <String>[];
  Object? refuseWith;

  /// Held deletes wait here until the test completes it.
  Completer<void>? hold;

  /// Answers `_async` purges with a job, finished after this many polls.
  int? jobPolls;
  String jobError = '';

  Map<String, dynamic> _list(String folder, {bool recurse = false}) => {
    'list': [
      for (final p in paths)
        if (recurse || _parent(p) == folder)
          {
            'Name': _leaf(p),
            'Path': _bare(p),
            'IsDir': p.endsWith('/'),
            'Size': 1,
          },
    ],
  };

  static String _bare(String p) =>
      p.endsWith('/') ? p.substring(0, p.length - 1) : p;
  static String _leaf(String p) => _bare(p).split('/').last;
  static String _parent(String p) {
    final b = _bare(p);
    final i = b.lastIndexOf('/');
    return i < 0 ? '' : b.substring(0, i);
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final fs = params?['fs'];
    final remote = params?['remote'] as String? ?? '';
    switch (method) {
      case 'operations/list':
        return _list(
          remote,
          recurse: (params!['opt'] as Map)['recurse'] == true,
        );
      case 'operations/purge':
        if (jobPolls != null) {
          // What a transport timeout looks like from here: the engine is still
          // deleting, but nobody is waiting for it any more.
          if (params!['_async'] != true) {
            throw TimeoutException(null, const Duration(seconds: 30));
          }
          deleted.add('$fs$remote/');
          return {'jobid': 7};
        }
        await _remove('$remote/', '$fs$remote/');
      case 'operations/deletefile':
        await _remove(remote, '$fs$remote');
      case 'job/status':
        expect(params!['jobid'], 7);
        jobPolls = jobPolls! - 1;
        final done = jobPolls! <= 0;
        return {
          'finished': done,
          'success': done && jobError.isEmpty,
          'error': jobError,
        };
    }
    return const {};
  }

  Future<void> _remove(String path, String full) async {
    if (hold != null) await hold!.future;
    if (refuseWith != null) throw refuseWith!;
    paths.removeWhere(
      (p) => p == path || path.endsWith('/') && p.startsWith(path),
    );
    deleted.add(full);
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      const ObjectRef('http://127.0.0.1:1/x', {});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
  void stop() => state = const EngineUi(phase: EnginePhase.starting);
}

const _one = Remote(name: 'one', type: 'drive', fs: 'one:');
const _two = Remote(name: 'two', type: 'drive', fs: 'two:');

ProviderContainer _container(_Client client) {
  final container = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _FakeEngine(client)),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pump(
  WidgetTester t,
  ProviderContainer container,
  Widget body, {
  TargetPlatform platform = TargetPlatform.windows,
}) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light().copyWith(platform: platform),
        home: Scaffold(body: body),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<(ProviderContainer, BrowserController)> _pane(
  WidgetTester t,
  _Client client,
) async {
  final container = _container(client);
  final ctrl = container.read(browserAProvider.notifier);
  await ctrl.open(_one);
  await _pump(t, container, const BrowserPane(index: 0));
  return (container, ctrl);
}

Future<void> _confirm(WidgetTester t) async {
  await t.tap(find.widgetWithText(FilledButton, 'Delete'));
  await t.pumpAndSettle();
}

/// Quick Look over [names], opened on [start]. Counts folder changes.
Future<List<int>> _quickLook(
  WidgetTester t,
  _Client client,
  List<String> names, {
  TargetPlatform platform = TargetPlatform.windows,
}) async {
  final changes = <int>[];
  final container = _container(client);
  await _pump(
    t,
    container,
    Builder(
      builder: (context) => TextButton(
        onPressed: () => showQuickLook(
          context,
          _one,
          '',
          [for (final n in names) RcloneFile(name: n, path: n, isDir: false)],
          0,
          onChanged: () => changes.add(1),
        ),
        child: const Text('open'),
      ),
    ),
    platform: platform,
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  return changes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('deleteEntry', () {
    RcloneFile dir(String name) =>
        RcloneFile(name: name, path: name, isDir: true);

    test('says so when the engine is not running', () async {
      final container = _container(_Client(['a.txt']));
      (container.read(engineControllerProvider.notifier) as _FakeEngine).stop();
      await expectLater(
        container.read(fileOpsProvider).deleteEntry(_one, dir('a'), ''),
        throwsA(isA<RcloneException>()),
      );
    });

    test('emptying the trash says so too', () async {
      final container = _container(_Client([]));
      (container.read(engineControllerProvider.notifier) as _FakeEngine).stop();
      await expectLater(
        container.read(fileOpsProvider).cleanup(_one),
        throwsA(isA<RcloneException>()),
      );
    });

    test('never turns a nameless entry into its parent folder', () async {
      final client = _Client(['Photos/']);
      final ops = _container(client).read(fileOpsProvider);
      for (final name in ['', '.', '..']) {
        await expectLater(
          ops.deleteEntry(_one, dir(name), 'Photos'),
          throwsA(isA<RcloneException>()),
          reason: 'name "$name"',
        );
      }
      expect(client.deleted, isEmpty);
    });

    test('a folder that takes longer than one request is waited for', () async {
      final client = _Client(['Photos/'])..jobPolls = 3;
      final ops = _container(client).read(fileOpsProvider);
      await ops.deleteEntry(_one, dir('Photos'), '');
      expect(client.jobPolls, 0);
      expect(client.deleted, ['one:Photos/']);
    });

    test('a folder delete that fails in the background is a failure', () async {
      final client = _Client(['Photos/'])
        ..jobPolls = 1
        ..jobError = 'permission denied';
      final ops = _container(client).read(fileOpsProvider);
      await expectLater(
        ops.deleteEntry(_one, dir('Photos'), ''),
        throwsA(
          isA<RcloneException>().having(
            (e) => e.message,
            'message',
            'permission denied',
          ),
        ),
      );
    });
  });

  test('a failure message carries no credentials', () {
    final text = deleteFailureText(
      ['a.txt'],
      1,
      RcloneException(
        'operations/deletefile',
        'Delete "https://jo:hunter2@host/a?X-Amz-Signature=abc123": EOF',
      ),
    );
    expect(text, isNot(contains('hunter2')));
    expect(text, isNot(contains('abc123')));
    expect(text, contains('EOF'));
  });

  group('only what is on screen is selected', () {
    test('a filter drops the rows it hides', () async {
      final client = _Client(['a.txt', 'b.txt', 'Photos/']);
      final ctrl = _container(client).read(browserAProvider.notifier);
      await ctrl.open(_one);
      ctrl
        ..selectAll()
        ..setFilter('a.t');
      expect([for (final f in ctrl.state.selectedEntries) f.name], ['a.txt']);
      expect(ctrl.state.selectionCount, 1);
      ctrl.setFilter('');
      expect(ctrl.state.selectionCount, 1);
    });

    test('a filter drops hidden tree rows', () async {
      final client = _Client(['A/', 'A/x.txt', 'A/y.txt', 'b.txt']);
      final ctrl = _container(client).read(browserAProvider.notifier);
      await ctrl.open(_one);
      ctrl.setViewMode(ViewMode.tree);
      await ctrl.expandNode('A');
      ctrl
        ..toggleTreeSelect('A/x.txt')
        ..toggleTreeSelect('A/y.txt')
        ..toggleTreeSelect('b.txt')
        ..setFilter('x.t');
      expect(
        [for (final r in ctrl.state.selectedTreeRows) r.path],
        ['A/x.txt'],
      );
    });

    test('the gallery drops the folders and files it hides', () async {
      final client = _Client(['Photos/', 'a.txt', 'p.jpg']);
      final ctrl = _container(client).read(browserAProvider.notifier);
      await ctrl.open(_one);
      ctrl
        ..selectAll()
        ..setViewMode(ViewMode.media);
      expect([for (final f in ctrl.state.selectedEntries) f.name], ['p.jpg']);
    });

    test('a deleted name that comes back is not still selected', () async {
      final client = _Client(['a.txt', 'b.txt']);
      final ctrl = _container(client).read(browserAProvider.notifier);
      await ctrl.open(_one);
      ctrl.toggleSelect('a.txt');
      client.paths.remove('a.txt');
      await ctrl.refresh();
      expect(ctrl.state.selectionCount, 0);
      client.paths.add('a.txt');
      await ctrl.refresh();
      expect(ctrl.state.selectedEntries, isEmpty);
    });

    test('nor is what was inside a deleted tree folder', () async {
      final client = _Client(['A/', 'A/x.txt', 'b.txt']);
      final ctrl = _container(client).read(browserAProvider.notifier);
      await ctrl.open(_one);
      ctrl.setViewMode(ViewMode.tree);
      await ctrl.expandNode('A');
      ctrl
        ..toggleTreeSelect('A/x.txt')
        ..toggleTreeSelect('b.txt');
      client.paths.removeWhere((p) => p.startsWith('A/'));
      await ctrl.refresh();
      expect([for (final r in ctrl.state.selectedTreeRows) r.path], ['b.txt']);
      expect(ctrl.state.selectionCount, 1);
    });

    test('a file and a folder with one name are both reported', () async {
      final client = _Client(['A/', 'A/same/', 'A/same']);
      final ctrl = _container(client).read(browserAProvider.notifier);
      await ctrl.open(_one);
      ctrl.setViewMode(ViewMode.tree);
      await ctrl.expandNode('A');
      ctrl.selectTreeOnly('A/same');
      expect(
        {for (final r in ctrl.state.selectedTreeRows) r.isDir},
        {true, false},
      );
    });
  });

  testWidgets('the delete stays with the folder and remote it was asked for', (
    t,
  ) async {
    final client = _Client(['A/', 'A/a.txt', 'a.txt', 'b.txt']);
    final (_, ctrl) = await _pane(t, client);
    ctrl.toggleSelect('a.txt');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    // The pane moves on underneath the question.
    await ctrl.navigateTo('A');
    ctrl.toggleSelect('a.txt');
    await ctrl.open(_two);
    ctrl.toggleSelect('b.txt');
    await _confirm(t);
    expect(client.deleted, ['one:a.txt']);
  });

  for (final tree in [false, true]) {
    testWidgets(
      'the tab that was deleted from is the one re-listed (tree: $tree)',
      (t) async {
        final client = _Client(['a.txt', 'b.txt'])..hold = Completer<void>();
        final (_, ctrl) = await _pane(t, client);
        if (tree) ctrl.setViewMode(ViewMode.tree);
        ctrl.toggleSelect('a.txt');
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Delete'));
        await t.pumpAndSettle();
        await _confirm(t);
        ctrl.newTab();
        await t.pumpAndSettle();
        client.hold!.complete();
        await t.pumpAndSettle();
        ctrl.switchTab(0);
        await t.pumpAndSettle();
        expect([for (final f in ctrl.state.entries) f.name], ['b.txt']);
      },
    );
  }

  testWidgets('the shared selection delete re-lists its own tab too', (
    t,
  ) async {
    final client = _Client(['a.txt', 'b.txt'])..hold = Completer<void>();
    final container = _container(client);
    final ctrl = container.read(browserAProvider.notifier);
    await ctrl.open(_one);
    ctrl.toggleSelect('a.txt');
    await _pump(
      t,
      container,
      Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () => selectionDelete(context, ref, 0),
          child: const Text('go'),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await _confirm(t);
    ctrl.newTab();
    client.hold!.complete();
    await t.pumpAndSettle();
    ctrl.switchTab(0);
    expect([for (final f in ctrl.state.entries) f.name], ['b.txt']);
  });

  testWidgets('an engine that stopped is reported, not taken as done', (
    t,
  ) async {
    final client = _Client(['a.txt']);
    final (container, ctrl) = await _pane(t, client);
    ctrl.toggleSelect('a.txt');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    (container.read(engineControllerProvider.notifier) as _FakeEngine).stop();
    await _confirm(t);
    expect(client.deleted, isEmpty);
    expect(find.textContaining("Couldn't delete a.txt"), findsOneWidget);
  });

  testWidgets('deleting from the inspector preview re-lists the pane', (
    t,
  ) async {
    final client = _Client(['a.bin', 'b.bin']);
    final container = _container(client);
    final ctrl = container.read(browserAProvider.notifier);
    await ctrl.open(_one);
    ctrl.toggleSelect('a.bin');
    await _pump(
      t,
      container,
      const SizedBox(width: 300, child: InspectorPanel()),
    );
    await t.tap(find.text('Preview'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.delete_outline));
    await t.pumpAndSettle();
    await _confirm(t);
    expect(client.deleted, ['one:a.bin']);
    expect([for (final f in ctrl.state.entries) f.name], ['b.bin']);
    expect(find.byType(Dialog), findsNothing);
  });

  Future<void> menu(WidgetTester t, Finder row, String item) async {
    await t.tapAt(t.getCenter(row), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text(item));
    await t.pumpAndSettle();
  }

  testWidgets('deleting from a menu preview re-lists the pane', (t) async {
    final client = _Client(['a.bin', 'b.bin']);
    final (_, ctrl) = await _pane(t, client);
    await menu(t, find.text('a.bin'), 'Preview');
    await t.tap(find.byTooltip('Delete').last);
    await t.pumpAndSettle();
    await _confirm(t);
    expect(client.deleted, ['one:a.bin']);
    expect([for (final f in ctrl.state.entries) f.name], ['b.bin']);
  });

  testWidgets('a found folder is deleted as that folder, not as a file of the '
      'same name', (t) async {
    final client = _Client(['A/', 'A/same', 'A/same/']);
    final (container, ctrl) = await _pane(t, client);
    ctrl
      ..setFilter('same')
      ..setSearchScope(SearchScope.subfolders);
    await t.pumpAndSettle();
    final hits = ctrl.state.search.hits;
    expect(hits, hasLength(2));

    await menu(t, find.byIcon(Icons.folder_rounded), 'Delete');
    expect(find.textContaining('the folder and everything'), findsOneWidget);
    await _confirm(t);
    expect(client.deleted, ['one:A/same/']);
    // The delete of a folder is a job, and those are polled.
    await t.pumpWidget(const SizedBox());
    container.dispose();
  });

  group('Quick Look', () {
    testWidgets('moving on while a delete runs removes the right file', (
      t,
    ) async {
      final client = _Client(['a.bin', 'b.bin', 'c.bin'])
        ..hold = Completer<void>();
      await _quickLook(t, client, ['a.bin', 'b.bin', 'c.bin']);
      await t.tap(find.byTooltip('Delete'));
      await t.pumpAndSettle();
      await _confirm(t);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      client.hold!.complete();
      await t.pumpAndSettle();
      expect(client.deleted, ['one:a.bin']);
      // Still on b, now the first of the two that are left.
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('b.bin'), findsWidgets);
      expect(t.takeException(), isNull);
    });

    testWidgets('deleting the only file closes it cleanly', (t) async {
      final client = _Client(['a.bin']);
      final changes = await _quickLook(t, client, ['a.bin']);
      await t.tap(find.byTooltip('Delete'));
      await t.pumpAndSettle();
      await _confirm(t);
      expect(t.takeException(), isNull);
      expect(find.byTooltip('Close'), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(changes, hasLength(1));
    });

    testWidgets('closing it while a delete runs still re-lists the folder, and '
        'closes nothing else', (t) async {
      final client = _Client(['a.bin'])..hold = Completer<void>();
      final changes = await _quickLook(t, client, ['a.bin']);
      await t.tap(find.byTooltip('Delete'));
      await t.pumpAndSettle();
      await _confirm(t);
      await t.tap(find.byTooltip('Close'));
      await t.pump();
      client.hold!.complete();
      await t.pumpAndSettle();
      expect(changes, hasLength(1));
      expect(find.text('open'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('on a phone a failed delete is on top of it too', (t) async {
      final client = _Client(['a.bin', 'b.bin'])
        ..refuseWith = RcloneException('operations/deletefile', 'read only');
      await _quickLook(t, client, [
        'a.bin',
        'b.bin',
      ], platform: TargetPlatform.android);
      await t.tap(find.byIcon(Icons.more_vert).hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      await _confirm(t);
      expect(
        find.textContaining('can only be read, not changed').hitTestable(),
        findsOneWidget,
      );
    });

    testWidgets('a failed delete is explained on top of the preview', (
      t,
    ) async {
      final client = _Client(['a.bin', 'b.bin'])
        ..refuseWith = RcloneException('operations/deletefile', 'read only');
      final changes = await _quickLook(t, client, ['a.bin', 'b.bin']);
      await t.tap(find.byTooltip('Delete'));
      await t.pumpAndSettle();
      await _confirm(t);
      expect(
        find.textContaining('can only be read, not changed').hitTestable(),
        findsOneWidget,
      );
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      expect(changes, isEmpty);
    });
  });
}

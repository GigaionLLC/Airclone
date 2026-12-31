import 'dart:async';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/quick_look.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_s3.dart';

class _RealHttpOverrides extends HttpOverrides {}

/// One folder whose contents can change behind the app's back. Like the real
/// engine, its movefile overwrites whatever has the new name.
class _Client implements RcloneClient {
  _Client(Iterable<String> names) : names = [...names];

  final List<String> names;
  final moves = <String>[];

  /// The backend's own answer about letter case; null when it gives none.
  bool? ignoresCase;
  Object? listError;
  bool noListing = false;

  /// The options of the last listing.
  Object? listOpt;
  int listCalls = 0;
  int statCalls = 0;

  /// Held renames wait here until the test completes it.
  Completer<void>? hold;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    switch (method) {
      case 'operations/list':
        listCalls++;
        listOpt = params!['opt'];
        if (listError != null) throw listError!;
        if (noListing) return const {};
        return {
          'list': [
            for (final n in names)
              {'Name': n, 'Path': n, 'IsDir': false, 'Size': 1},
          ],
        };
      case 'operations/stat':
        statCalls++;
        final at = (params?['remote'] ?? '') as String;
        return {
          'item': names.contains(at)
              ? {'Name': at, 'Path': at, 'IsDir': false, 'Size': 1}
              : null,
        };
      case 'operations/fsinfo':
        return {
          if (ignoresCase != null) 'Features': {'CaseInsensitive': ignoresCase},
        };
      case 'operations/movefile':
        final (from, to) = (params!['srcRemote'], params['dstRemote']);
        if (hold != null) await hold!.future;
        moves.add('$from -> $to');
        names
          ..remove(from)
          ..remove(to)
          ..add('$to');
    }
    return const {};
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
  @override
  Future<void> bootstrap() async {}
  void stop() => state = const EngineUi(phase: EnginePhase.starting);
}

class _PartialClient implements RcloneClient {
  _PartialClient(this.fake, {this.brokenConfig = false});
  final FakeS3 fake;
  final bool brokenConfig;
  int listCalls = 0;
  final statOpts = <Object?>[];
  final moves = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    switch (method) {
      case 'config/get':
        if (brokenConfig) throw RcloneException(method, 'nope');
        return {
          'type': 's3',
          'provider': 'Other',
          'endpoint': fake.endpoint,
          'access_key_id': 'AKIAIOSFODNN7EXAMPLE',
          'secret_access_key': 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY',
          'region': 'us-east-1',
          'force_path_style': 'true',
          'list_version': '2',
        };
      case 'operations/list':
        listCalls++;
        return {'list': const []};
      case 'operations/stat':
        statOpts.add(p['opt']);
        final remote = '${p['remote']}';
        if (!remote.startsWith('b/')) return {'item': null};
        final key = remote.substring(2);
        final obj = fake.object('b', key);
        if (obj == null) return {'item': null};
        return {
          'item': {
            'Name': key.split('/').last,
            'Path': remote,
            'IsDir': false,
            'Size': obj.bytes.length,
            'ModTime': '2020-01-01T00:00:00.000Z',
          },
        };
      case 'operations/fsinfo':
        return {
          'Features': {'CaseInsensitive': false},
        };
      case 'operations/movefile':
        final from = '${p['srcRemote']}';
        final to = '${p['dstRemote']}';
        moves.add('$from -> $to');
        if (from.startsWith('b/') && to.startsWith('b/')) {
          final old = fake.buckets['b']?.remove(from.substring(2));
          if (old != null) {
            fake.put(
              'b',
              to.substring(2),
              old.bytes,
              serverDate: old.serverDate,
              metadata: {...old.metadata},
              contentType: old.contentType,
            );
          }
        }
        return const {};
    }
    return const {};
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      const ObjectRef('http://127.0.0.1:1/x', {});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _remote = Remote(name: 'gd', type: 'drive', fs: 'gd:');

ProviderContainer _container(RcloneClient client) {
  final container = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _FakeEngine(client)),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pump(WidgetTester t, ProviderContainer c, Widget home) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
        home: home,
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _enterName(WidgetTester t, String name) async {
  await t.enterText(find.byType(TextField).last, name);
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the remote is asked right before renaming', () {
    Matcher refuses(String why) => throwsA(
      isA<RcloneException>().having((e) => e.message, 'message', contains(why)),
    );
    Future<void> rename(_Client client, String from, String to) =>
        _container(client).read(fileOpsProvider).rename(_remote, from, to);

    test('a name that is taken is refused', () async {
      final client = _Client(['a.txt', 'b.txt']);
      await expectLater(
        rename(client, 'a.txt', 'b.txt'),
        refuses('already exists'),
      );
      expect(client.moves, isEmpty);
    });

    test('the check asks for names only', () async {
      // Times and types cost one request per file on some backends, which is
      // thousands of them for renaming one file in a big folder.
      final client = _Client(['a.txt', 'b.txt']);
      await rename(client, 'a.txt', 'c.txt');
      expect(client.listOpt, {
        'noModTime': true,
        'noMimeType': true,
        'showHash': false,
      });
    });

    test('and so does every other check on which names are taken', () {
      // Those checks use listOrNull, because no answer is not an empty folder.
      final withTimes = RegExp(r'listOrNull\([^;]*Remote\.listOpt');
      expect([
        for (final f in Directory('lib').listSync(recursive: true))
          if (f is File &&
              f.path.endsWith('.dart') &&
              // It lists folders to show them, and shows the times.
              !f.path.endsWith('column_lister.dart'))
            if (withTimes.hasMatch(f.readAsStringSync())) f.path,
      ], isEmpty);
    });

    test('a free name goes through', () async {
      final client = _Client(['a.txt', 'b.txt']);
      await rename(client, 'a.txt', 'c.txt');
      expect(client.moves, ['a.txt -> c.txt']);
    });

    test('changing only the case of a name works', () async {
      for (final ignoresCase in [true, false, null]) {
        final client = _Client(['a.txt', 'b.txt'])..ignoresCase = ignoresCase;
        await rename(client, 'a.txt', 'A.txt');
        expect(client.moves, ['a.txt -> A.txt']);
      }
    });

    test('another file in other letters is the same name, unless the remote '
        'says it is not', () async {
      for (final ignoresCase in [true, null]) {
        final client = _Client(['a.txt', 'b.txt'])..ignoresCase = ignoresCase;
        await expectLater(
          rename(client, 'a.txt', 'B.TXT'),
          refuses('"b.txt" already exists'),
        );
        expect(client.moves, isEmpty);
      }
      final client = _Client(['a.txt', 'b.txt'])..ignoresCase = false;
      await rename(client, 'a.txt', 'B.TXT');
      expect(client.moves, ['a.txt -> B.TXT']);
    });

    test('no answer means no rename', () async {
      final offline = _Client(['a.txt'])
        ..listError = RcloneException('operations/list', 'no such host');
      await expectLater(
        rename(offline, 'a.txt', 'c.txt'),
        refuses('no such host'),
      );
      expect(offline.moves, isEmpty);

      final empty = _Client(['a.txt'])..noListing = true;
      await expectLater(rename(empty, 'a.txt', 'c.txt'), refuses('check'));
      expect(empty.moves, isEmpty);
    });

    test('a name cannot lead into another folder', () async {
      for (final name in ['sub/b.txt', '..', '.', '']) {
        final client = _Client(['a.txt']);
        await expectLater(
          rename(client, 'a.txt', name),
          throwsA(isA<RcloneException>()),
          reason: 'name "$name"',
        );
        expect(client.moves, isEmpty);
      }
    });

    test('a stopped engine is an error', () async {
      final container = _container(_Client(['a.txt']));
      (container.read(engineControllerProvider.notifier) as _FakeEngine).stop();
      await expectLater(
        container.read(fileOpsProvider).rename(_remote, 'a.txt', 'b.txt'),
        refuses('Engine not ready'),
      );
    });
  });

  testWidgets('the menu says why, and shows the file that was in the way', (
    t,
  ) async {
    final client = _Client(['a.txt']);
    final container = _container(client);
    await container.read(browserAProvider.notifier).open(_remote);
    await _pump(t, container, const Scaffold(body: BrowserPane(index: 0)));
    client.names.add('b.txt'); // from another device
    await t.tapAt(t.getCenter(find.text('a.txt')), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Rename'));
    await t.pumpAndSettle();
    await _enterName(t, 'b.txt');
    expect(client.moves, isEmpty);
    expect(find.textContaining("Couldn't rename a.txt"), findsOneWidget);
    expect(find.text('b.txt'), findsOneWidget);
  });

  testWidgets('F2 says why too', (t) async {
    final client = _Client(['a.txt']);
    final container = _container(client);
    await _pump(t, container, const HomeScreen());
    final ctrl = container.read(browserAProvider.notifier);
    await ctrl.open(_remote);
    ctrl.toggleSelect('a.txt');
    await t.pumpAndSettle();
    client.names.add('b.txt');
    await t.sendKeyEvent(LogicalKeyboardKey.f2);
    await t.pumpAndSettle();
    await _enterName(t, 'b.txt');
    expect(client.moves, isEmpty);
    expect(find.textContaining("Couldn't rename a.txt"), findsOneWidget);
    // The whole page starts pollers, which must stop before the test ends.
    await t.pumpWidget(const SizedBox());
    container.dispose();
  });

  group('Quick Look', () {
    Future<_Client> open(WidgetTester t) async {
      final client = _Client(['a.bin', 'b.bin', 'c.bin']);
      await _pump(
        t,
        _container(client),
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showQuickLook(context, _remote, '', [
                for (final n in client.names)
                  RcloneFile(name: n, path: n, isDir: false),
              ], 0),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return client;
    }

    testWidgets('a refused rename is explained on top of the preview', (
      t,
    ) async {
      final client = await open(t);
      client.names.add('new.bin');
      await t.tap(find.byTooltip('Rename'));
      await t.pumpAndSettle();
      await _enterName(t, 'new.bin');
      expect(client.moves, isEmpty);
      expect(
        find.textContaining("Couldn't rename a.bin").hitTestable(),
        findsOneWidget,
      );
    });

    testWidgets('moving on while a rename runs keeps every file under its own '
        'name', (t) async {
      final client = await open(t);
      client.hold = Completer<void>();
      await t.tap(find.byTooltip('Rename'));
      await t.pumpAndSettle();
      await _enterName(t, 'new.bin');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      client.hold!.complete();
      await t.pumpAndSettle();
      expect(client.moves, ['a.bin -> new.bin']);
      // Still b, so a delete here takes b.
      expect(find.text('b.bin'), findsWidgets);
      expect(find.text('new.bin'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pumpAndSettle();
      expect(find.text('new.bin'), findsWidgets);
    });
  });

  test('a partial folder rename checks only the old and new names', () async {
    final saved = HttpOverrides.current;
    HttpOverrides.global = _RealHttpOverrides();
    addTearDown(() => HttpOverrides.global = saved);
    final fake = FakeS3();
    await fake.start();
    addTearDown(fake.close);
    fake.put('b', 'big/a.txt', [1]);
    fake.put('b', 'big/b.txt', [2]);
    const remote = Remote(name: 's3test', type: 's3', fs: 's3test:');
    final client = _PartialClient(fake);
    final container = _container(client);
    await container
        .read(fileOpsProvider)
        .rename(
          remote,
          'b/big/a.txt',
          'c.txt',
          isDir: false,
          folderPartial: true,
        );
    expect(client.listCalls, 0);
    expect(client.statOpts, isNotEmpty);
    expect(
      client.statOpts.every((o) => o is Map && o['filesOnly'] == true),
      isTrue,
    );
    expect(client.moves, ['b/big/a.txt -> b/big/c.txt']);
    expect(fake.object('b', 'big/c.txt'), isNotNull);
    expect(fake.queries, isNotEmpty);
    for (final q in fake.queries) {
      expect(q.queryParameters['max-keys'], '1');
      expect(
        q.queryParameters['prefix'] == 'big/a.txt' ||
            q.queryParameters['prefix'] == 'big/a.txt/' ||
            q.queryParameters['prefix'] == 'big/c.txt' ||
            q.queryParameters['prefix'] == 'big/c.txt/',
        isTrue,
        reason: '${q.queryParameters['prefix']}',
      );
    }
    await expectLater(
      container
          .read(fileOpsProvider)
          .rename(
            remote,
            'b/big/a.txt',
            'b.txt',
            isDir: false,
            folderPartial: true,
          ),
      throwsA(
        isA<RcloneException>().having(
          (e) => e.message,
          'message',
          contains('already exists'),
        ),
      ),
    );
    expect(client.listCalls, 0);
    final broken = _PartialClient(fake, brokenConfig: true);
    final c2 = _container(broken);
    await expectLater(
      c2
          .read(fileOpsProvider)
          .rename(
            remote,
            'b/big/a.txt',
            'd.txt',
            isDir: false,
            folderPartial: true,
          ),
      throwsA(
        isA<RcloneException>().having(
          (e) => e.message,
          'message',
          contains('Could not check whether the name is free'),
        ),
      ),
    );
    expect(broken.moves, isEmpty);
    expect(broken.listCalls, 0);
  });
}

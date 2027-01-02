import 'dart:async';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/big_folder_paging.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/console/console_controller.dart';
import 'package:airclone/src/state/diagnostics.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_flags.dart';
import 'package:airclone/src/state/s3_pager.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_s3.dart';

const _access = 'AKIAIOSFODNN7EXAMPLE';
const _secret = 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY';
const _s3 = Remote(name: 'F', type: 's3', fs: 'F:');

Map<String, dynamic> _cfg(
  FakeS3 fake, {
  String provider = 'Minio',
  Map<String, dynamic> extra = const {},
}) => {
  'type': 's3',
  'provider': provider,
  'endpoint': fake.endpoint,
  'access_key_id': _access,
  'secret_access_key': _secret,
  'region': 'us-east-1',
  'force_path_style': 'true',
  'list_version': '2',
  ...extra,
};

class _Cfg implements RcloneClient {
  _Cfg(this.values);
  final Map<String, dynamic> values;
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => method == 'config/get' ? values : const {};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PagingClient implements RcloneClient {
  _PagingClient(
    this.config, {
    this.inlineEntries,
    this.inlineAfterFirst,
    this.failConfig = false,
    this.inlineOnlyFirst = false,
  });

  final Map<String, dynamic> config;
  final List<Map<String, dynamic>>? inlineEntries;
  final List<Map<String, dynamic>>? inlineAfterFirst;
  final bool inlineOnlyFirst;
  final bool failConfig;
  Duration configDelay = Duration.zero;
  int configGets = 0;
  int listCalls = 0;
  int _jobs = 0;
  final calls = <(String, Map<String, dynamic>)>[];
  final stops = <Object?>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    calls.add((method, p));
    switch (method) {
      case 'config/get':
        configGets++;
        final delay = configDelay;
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        if (failConfig) throw RcloneException(method, 'locked');
        return Map<String, dynamic>.from(config);
      case 'operations/list':
        listCalls++;
        if (inlineEntries != null && (!inlineOnlyFirst || listCalls == 1)) {
          return {'list': inlineEntries};
        }
        if (listCalls > 1 && inlineAfterFirst != null) {
          return {'list': inlineAfterFirst};
        }
        _jobs++;
        return {'jobid': _jobs};
      case 'job/status':
        return const {'finished': false};
      case 'job/stop':
        stops.add(p['jobid']);
        return const {};
      case 'core/stats':
      case 'core/stats-delete':
        return const {};
    }
    return const {};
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

class _Flags extends EngineFlags {
  _Flags(this.value);
  final String value;
  @override
  String build() => value;
}

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 500 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(done(), isTrue, reason: 'condition did not become true');
}

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

ProviderContainer _container(RcloneClient client, {String flags = ''}) =>
    ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _Engine(client)),
        engineFlagsProvider.overrideWith(() => _Flags(flags)),
      ],
    );

void _putMany(FakeS3 fake, String bucket, int count, {String prefix = 'f'}) {
  for (var i = 0; i < count; i++) {
    fake.put(
      bucket,
      '$prefix${i.toString().padLeft(5, '0')}',
      List.filled(i % 3 + 1, 1),
    );
  }
}

List<RcloneFile> _rows(int n) => [
  for (var i = 0; i < n; i++)
    RcloneFile(
      name: 'f${i.toString().padLeft(4, '0')}.txt',
      path: 'b/f${i.toString().padLeft(4, '0')}.txt',
      isDir: false,
      size: i % 7,
    ),
];

void main() {
  late FakeS3 fake;
  late Duration savedFallthrough;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    savedFallthrough = bigFolderFallthrough;
    bigFolderFallthrough = const Duration(milliseconds: 15);
    fake = FakeS3();
    await fake.start();
  });

  tearDown(() async {
    bigFolderFallthrough = savedFallthrough;
    await fake.close();
  });

  test(
    'plain S3 static key folder falls through only after the wait',
    () async {
      _putMany(fake, 'b', 6000);
      final client = _PagingClient(_cfg(fake));
      final container = _container(client);
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      BrowserState pane() => container.read(browserAProvider);
      unawaited(ctrl.open(_s3, path: 'b'));
      await _until(() => client.listCalls == 1);
      // Before the wait nothing was read from the config or S3.
      expect(client.configGets, 0);
      expect(fake.requests, isEmpty);
      expect(pane().loading, isTrue);
      expect(pane().entries, isEmpty);
      await _until(() => pane().entries.length == kBigFolderFirstChunk);
      expect(client.configGets, 1);
      expect(client.stops, isNotEmpty);
      expect(pane().bigFolder?.incomplete, isTrue);
      expect(pane().bigFolder?.more, isTrue);
      expect(pane().bigFolder?.startsWith, '');
      expect(pane().loading, isFalse);
      expect(pane().error, isNull);
      expect(pane().entries.first.name, 'f00000');
      expect(pane().entries.last.name, 'f04999');
      expect(pane().knownNamesIn('b'), isNull);
      expect(pane().entries.first.size, 1);
      expect(
        fake.queries.any(
          (q) =>
              q.queryParameters['list-type'] == '2' &&
              q.queryParameters['encoding-type'] == 'url' &&
              !q.queryParameters.containsKey('prefix') &&
              q.queryParameters['delimiter'] == '/',
        ),
        isTrue,
      );
      // Nothing secret is in the state, the requests, or the log.
      final state = pane().toString();
      expect(state, isNot(contains(_secret)));
      expect(state, isNot(contains(_access)));
      expect(pane().error, isNull);
      for (final e in pane().entries) {
        expect(e.name, isNot(contains(_secret)));
        expect(e.path, isNot(contains(_secret)));
      }
      for (final (method, params) in client.calls) {
        expect(method, isNot(contains(_secret)));
        expect('$params', isNot(contains(_secret)));
        expect('$params', isNot(contains(_access)));
      }
      ctrl.stop();
      await _settle();
    },
  );

  test(
    'a folder that answers before the wait never reads a key or pages',
    () async {
      bigFolderFallthrough = const Duration(milliseconds: 120);
      final client = _PagingClient(
        _cfg(fake),
        inlineEntries: [
          {'Name': 'fast.txt', 'Path': 'b/fast.txt', 'IsDir': false, 'Size': 4},
        ],
      );
      final container = _container(client);
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_s3, path: 'b'));
      await _until(() => container.read(browserAProvider).entries.length == 1);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(client.configGets, 0);
      expect(fake.requests, isEmpty);
      expect(client.stops, isEmpty);
      expect(container.read(browserAProvider).bigFolder, isNull);
      expect(container.read(browserAProvider).error, isNull);
    },
  );

  for (final c in <(String, Remote, Map<String, dynamic>, String, int)>[
    ('env_auth', _s3, {'env_auth': 'true'}, '', 1),
    ('role_arn', _s3, {'role_arn': 'arn:aws:iam::1:role/x'}, '', 1),
    ('no secret key', _s3, {'secret_access_key': ''}, '', 1),
    (
      'crypt remote',
      const Remote(name: 'C', type: 'crypt', fs: 'C:'),
      {},
      '',
      0,
    ),
    (
      'alias remote',
      const Remote(name: 'A', type: 'alias', fs: 'A:'),
      {},
      '',
      0,
    ),
    (
      'temporary remote',
      const Remote(name: 'T', type: 's3', fs: 'T:', temporary: true),
      {},
      '',
      0,
    ),
    ('engine CA flag', _s3, {}, '--ca-cert /tmp/ca.pem', 0),
    ('engine proxy flag', _s3, {}, '--http-proxy http://p:1', 0),
  ]) {
    test('${c.$1} stays on step 1', () async {
      _putMany(fake, 'b', 10);
      final client = _PagingClient(_cfg(fake, extra: c.$3));
      final container = _container(client, flags: c.$4);
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(c.$2, path: 'b'));
      await _until(() => client.listCalls == 1);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(client.configGets, c.$5);
      expect(fake.requests, isEmpty);
      expect(client.stops, isEmpty);
      expect(container.read(browserAProvider).bigFolder, isNull);
      expect(container.read(browserAProvider).loading, isTrue);
      expect(container.read(browserAProvider).entries, isEmpty);
      ctrl.stop();
      await _settle();
    });
  }

  test('config/get refusal keeps step 1 and never pages', () async {
    final client = _PagingClient(_cfg(fake), failConfig: true);
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b'));
    await _until(() => client.listCalls == 1);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(client.configGets, 1);
    expect(fake.requests, isEmpty);
    expect(container.read(browserAProvider).bigFolder, isNull);
    expect(container.read(browserAProvider).loading, isTrue);
    ctrl.stop();
    await _settle();
  });

  test('a paging error returns to step 1 silently with its answer', () async {
    fake.put('b', 'x.txt', [1]);
    fake.intercept = (r, bucket, key) async {
      r.response
        ..statusCode = 403
        ..headers.contentType = ContentType('application', 'xml')
        ..write('<Error><Code>AccessDenied</Code></Error>');
      return true;
    };
    final client = _PagingClient(
      _cfg(fake),
      inlineAfterFirst: [
        {
          'Name': 'fallback.txt',
          'Path': 'b/fallback.txt',
          'IsDir': false,
          'Size': 4,
        },
      ],
    );
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b'));
    await _until(
      () => container
          .read(browserAProvider)
          .entries
          .any((e) => e.name == 'fallback.txt'),
    );
    final s = container.read(browserAProvider);
    expect(s.error, isNull);
    expect(s.loading, isFalse);
    expect(s.bigFolder, isNull);
    expect(client.configGets, 1);
    expect(client.listCalls, greaterThanOrEqualTo(2));
    expect(client.stops, isNotEmpty);
    expect(fake.requests, hasLength(1));
  });

  Future<void> expectSilentFallback({
    required _PagingClient client,
    required String path,
  }) async {
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: path));
    await _until(
      () => container
          .read(browserAProvider)
          .entries
          .any((e) => e.name == 'fallback.txt'),
    );
    final s = container.read(browserAProvider);
    expect(s.error, isNull);
    expect(s.loading, isFalse);
    expect(s.bigFolder, isNull);
    expect(client.configGets, 1);
    expect(client.listCalls, greaterThanOrEqualTo(2));
    expect(client.stops, isNotEmpty);
  }

  test('a direct listing 301 falls back to the normal listing', () async {
    fake.put('b', 'x.txt', [1]);
    fake.intercept = (r, bucket, key) async {
      r.response
        ..statusCode = 301
        ..headers.set('location', 'http://other.invalid/b');
      return true;
    };
    final client = _PagingClient(
      _cfg(fake),
      inlineAfterFirst: [
        {
          'Name': 'fallback.txt',
          'Path': 'b/fallback.txt',
          'IsDir': false,
          'Size': 4,
        },
      ],
    );
    await expectSilentFallback(client: client, path: 'b');
    expect(fake.requests, hasLength(1));
  });

  test('a wrong host style falls back to the normal listing', () async {
    fake.put('bigb', 'x.txt', [1]);
    var sawVirtualHost = false;
    fake.intercept = (r, bucket, key) async {
      // This server only accepts path style; the pager sends virtual host
      // (bigb.localhost) for this AWS config, so refuse it.
      if (r.headers.host?.startsWith('bigb.') ?? false) {
        sawVirtualHost = true;
        r.response
          ..statusCode = 400
          ..headers.contentType = ContentType('application', 'xml')
          ..write('<Error><Code>InvalidHostStyle</Code></Error>');
        return true;
      }
      return false;
    };
    final client = _PagingClient(
      _cfg(
        fake,
        provider: 'AWS',
        extra: {'endpoint': 'http://localhost:${fake.port}'},
      ),
      inlineAfterFirst: [
        {
          'Name': 'fallback.txt',
          'Path': 'bigb/fallback.txt',
          'IsDir': false,
          'Size': 4,
        },
      ],
    );
    await expectSilentFallback(client: client, path: 'bigb');
    expect(
      sawVirtualHost,
      isTrue,
      reason: 'the direct pager tried its virtual-host URL',
    );
  });

  test('a direct listing TLS error falls back to the normal listing', () async {
    fake.put('b', 'x.txt', [1]);
    final client = _PagingClient(
      _cfg(fake, extra: {'endpoint': 'https://127.0.0.1:${fake.port}'}),
      inlineAfterFirst: [
        {
          'Name': 'fallback.txt',
          'Path': 'b/fallback.txt',
          'IsDir': false,
          'Size': 4,
        },
      ],
    );
    await expectSilentFallback(client: client, path: 'b');
  });

  test('a direct listing timeout falls back to the normal listing', () async {
    final saved = s3PageRequestTimeout;
    s3PageRequestTimeout = const Duration(milliseconds: 30);
    addTearDown(() => s3PageRequestTimeout = saved);
    fake.put('b', 'x.txt', [1]);
    fake.intercept = (r, bucket, key) async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return true;
    };
    final client = _PagingClient(
      _cfg(fake),
      inlineAfterFirst: [
        {
          'Name': 'fallback.txt',
          'Path': 'b/fallback.txt',
          'IsDir': false,
          'Size': 4,
        },
      ],
    );
    await expectSilentFallback(client: client, path: 'b');
  });

  test(
    'scrolling more completes the folder and clears the partial state',
    () async {
      _putMany(fake, 'b', 6000);
      final client = _PagingClient(_cfg(fake));
      final container = _container(client);
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_s3, path: 'b'));
      await _until(
        () => container.read(browserAProvider).entries.length == 5000,
      );
      expect(container.read(browserAProvider).bigFolder, isNotNull);
      await ctrl.loadMoreBigFolder();
      await _until(
        () => container.read(browserAProvider).entries.length == 6000,
      );
      final s = container.read(browserAProvider);
      expect(s.bigFolder, isNull);
      expect(s.loading, isFalse);
      expect(s.knownNamesIn('b'), isNotNull);
      expect(s.knownNamesIn('b')!.length, 6000);
      expect(s.entries.last.name, 'f05999');
    },
  );

  test(
    'Name starts with asks S3 directly and stays marked as partial',
    () async {
      _putMany(fake, 'b', 6000);
      final client = _PagingClient(_cfg(fake));
      final container = _container(client);
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_s3, path: 'b'));
      await _until(
        () => container.read(browserAProvider).entries.length == 5000,
      );
      await ctrl.setBigFolderStartsWith('f059');
      await _until(
        () => container.read(browserAProvider).entries.length == 100,
      );
      final s = container.read(browserAProvider);
      expect(s.bigFolder?.startsWith, 'f059');
      expect(s.bigFolder?.incomplete, isTrue);
      expect(s.knownNamesIn('b'), isNull);
      expect(s.entries.every((e) => e.name.startsWith('f059')), isTrue);
      expect(s.entries.first.name, 'f05900');
      expect(client.configGets, 2);
      expect(
        fake.queries.any((q) => q.queryParameters['prefix'] == 'f059'),
        isTrue,
      );
      // Clearing the field reloads the partial first chunk.
      await ctrl.setBigFolderStartsWith('');
      await _until(
        () => container.read(browserAProvider).entries.length == 5000,
      );
      expect(container.read(browserAProvider).bigFolder?.startsWith, '');
    },
  );

  test('a refresh with no rows matching Name starts with keeps it and pages '
      'directly', () async {
    _putMany(fake, 'b', 6000);
    final client = _PagingClient(_cfg(fake));
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b'));
    await _until(() => container.read(browserAProvider).entries.length == 5000);
    await ctrl.setBigFolderStartsWith('zz');
    await _until(
      () => container.read(browserAProvider).bigFolder?.startsWith == 'zz',
    );
    var s = container.read(browserAProvider);
    expect(s.entries, isEmpty);
    expect(s.bigFolder?.incomplete, isTrue);
    final lists = client.listCalls;
    final queries = fake.queries.length;
    await ctrl.refresh();
    s = container.read(browserAProvider);
    expect(s.entries, isEmpty);
    expect(s.bigFolder?.startsWith, 'zz');
    expect(s.bigFolder?.incomplete, isTrue);
    expect(s.loading, isFalse);
    expect(client.listCalls, lists, reason: 'no step 1 listing starts');
    final after = fake.queries.skip(queries).toList();
    expect(after, isNotEmpty);
    expect(
      after.every((q) => q.queryParameters['prefix'] == 'zz'),
      isTrue,
      reason: 'only the filter prefix is listed',
    );
  });

  test('Stop keeps loaded rows and marks the listing incomplete', () async {
    _putMany(fake, 'b', 6000);
    final client = _PagingClient(_cfg(fake));
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b'));
    await _until(() => container.read(browserAProvider).entries.length == 5000);
    final before = fake.requests.length;
    ctrl.stop();
    await _settle();
    final s = container.read(browserAProvider);
    expect(s.entries, hasLength(5000));
    expect(s.bigFolder?.stopped, isTrue);
    expect(s.bigFolder?.incomplete, isTrue);
    expect(s.loading, isFalse);
    await ctrl.loadMoreBigFolder();
    await _settle();
    expect(fake.requests.length, before);
    // Leaving clears the partial state and starts the new folder normally.
    unawaited(ctrl.navigateTo('other'));
    await _settle();
    expect(container.read(browserAProvider).path, 'other');
    expect(container.read(browserAProvider).bigFolder, isNull);
    expect(container.read(browserAProvider).entries, isEmpty);
  });

  test(
    'partial state says sorted only loaded, select all says not whole folder',
    () async {
      final rows = _rows(5000);
      final partial = BrowserState(
        remote: _s3,
        path: 'b',
        entries: rows,
        bigFolder: const BigFolderState(more: true),
      );
      expect(partial.isBigFolderIncomplete, isTrue);
      expect(partial.knownNames, isNull);
      final byName = partial.ordered('b', rows);
      expect(byName.first.name, 'f0000.txt');
      final bySize = partial.copyWith(sortKey: SortKey.size).ordered('b', rows);
      expect(bySize, isNot(equals(byName)));
      final all = partial.copyWith(selected: {for (final r in rows) r.name});
      expect(all.allOnScreenSelected, isTrue);
      expect(all.selectionCount, 5000);
      // Another folder is not cleared by this partial listing's warning.
      expect(partial.copyWith(path: 'other').isBigFolderIncomplete, isTrue);
    },
  );

  test('the notice is on every file area style', () {
    for (final path in [
      'lib/src/ui/explorer/explorer_file_area.dart',
      'lib/src/ui/linux/linux_file_area_views.dart',
      'lib/src/ui/media_view.dart',
      'lib/src/ui/mac/mac_file_area_views.dart',
      'lib/src/ui/layout_kit/kit_tv_files.dart',
    ]) {
      final text = File(path).readAsStringSync();
      expect(text, contains('BigFolderNotice'), reason: path);
    }
    for (final path in [
      'lib/src/ui/explorer/explorer_file_area.dart',
      'lib/src/ui/linux/linux_file_area.dart',
      'lib/src/ui/mac/mac_file_area.dart',
      'lib/src/ui/layout_kit/kit_tv_files.dart',
    ]) {
      final text = File(path).readAsStringSync();
      expect(text, contains('BigFolderScroll'), reason: path);
    }
  });

  test(
    'refresh of a partial folder pages at once and keeps the mark',
    () async {
      _putMany(fake, 'b', 6000);
      final client = _PagingClient(_cfg(fake));
      final container = _container(client);
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_s3, path: 'b'));
      await _until(
        () => container.read(browserAProvider).entries.length == 5000,
      );
      ctrl.selectOnly('f00000');
      bigFolderFallthrough = const Duration(seconds: 30);
      fake.listDelay = const Duration(milliseconds: 80);
      final listsBefore = client.listCalls;
      final refresh = ctrl.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 25));
      // While the fresh chunk is on its way the old rows and partial mark stay.
      expect(container.read(browserAProvider).entries, hasLength(5000));
      expect(container.read(browserAProvider).bigFolder?.incomplete, isTrue);
      expect(container.read(browserAProvider).knownNamesIn('b'), isNull);
      await refresh.timeout(const Duration(seconds: 3));
      final s = container.read(browserAProvider);
      expect(s.entries, hasLength(5000));
      expect(s.bigFolder?.incomplete, isTrue);
      expect(s.bigFolder?.loading, isFalse);
      expect(s.knownNamesIn('b'), isNull);
      expect(client.listCalls, listsBefore, reason: 'no step 1 job on refresh');
      expect(s.selected, contains('f00000'));
    },
  );

  test(
    'a load-more error keeps rows and selection, then Try again continues',
    () async {
      _putMany(fake, 'b', 8000);
      final client = _PagingClient(_cfg(fake));
      final container = _container(client);
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_s3, path: 'b'));
      await _until(
        () => container.read(browserAProvider).entries.length == 5000,
      );
      ctrl.selectOnly('f00000');
      expect(fake.requests, hasLength(5));
      fake.intercept = (r, bucket, key) async {
        if (fake.requests.length == 7) {
          r.response
            ..statusCode = 403
            ..headers.contentType = ContentType('application', 'xml')
            ..write('<Error><Code>AccessDenied</Code></Error>');
          return true;
        }
        return false;
      };
      await ctrl.loadMoreBigFolder();
      var s = container.read(browserAProvider);
      expect(s.entries, hasLength(6000));
      expect(s.bigFolder?.loadError, isTrue);
      expect(s.bigFolder?.loading, isFalse);
      expect(s.selected, contains('f00000'));
      expect(s.error, isNull);
      fake.intercept = null;
      await ctrl.loadMoreBigFolder();
      s = container.read(browserAProvider);
      expect(s.entries, hasLength(8000));
      expect(s.bigFolder, isNull);
      expect(s.selected, contains('f00000'));
      expect(s.knownNamesIn('b'), isNotNull);
    },
  );

  test('an empty first paging result goes back to step 1', () async {
    final client = _PagingClient(_cfg(fake), inlineAfterFirst: const []);
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b'));
    await _until(
      () => client.listCalls >= 2 && !container.read(browserAProvider).loading,
    );
    final s = container.read(browserAProvider);
    expect(s.entries, isEmpty);
    expect(s.bigFolder, isNull);
    expect(s.error, isNull);
    expect(client.configGets, 1);
    expect(fake.requests, isNotEmpty);
  });

  test('an unsafe folder path or key stays on step 1', () async {
    final client = _PagingClient(_cfg(fake), failConfig: true);
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b/..'));
    await _until(() => client.listCalls == 1);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(client.configGets, 0);
    expect(fake.requests, isEmpty);
    expect(container.read(browserAProvider).bigFolder, isNull);
    ctrl.stop();
    await _settle();

    final client2 = _PagingClient(
      _cfg(fake),
      inlineAfterFirst: [
        {'Name': 'safe.txt', 'Path': 'b/safe.txt', 'IsDir': false, 'Size': 4},
      ],
    );
    final c2 = _container(client2);
    addTearDown(c2.dispose);
    final ctrl2 = c2.read(browserAProvider.notifier);
    fake.put('b', '..', [1]);
    unawaited(ctrl2.open(_s3, path: 'b'));
    await _until(
      () => c2.read(browserAProvider).entries.any((e) => e.name == 'safe.txt'),
    );
    expect(c2.read(browserAProvider).bigFolder, isNull);
    expect(client2.configGets, 1);
    expect(client2.listCalls, greaterThanOrEqualTo(2));
  });

  test('an invalid Name starts with shows a message and asks nobody', () async {
    _putMany(fake, 'b', 6000);
    final client = _PagingClient(_cfg(fake));
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b'));
    await _until(() => container.read(browserAProvider).entries.length == 5000);
    final gets = client.configGets;
    final requests = fake.requests.length;
    await ctrl.setBigFolderStartsWith('../x');
    final s = container.read(browserAProvider);
    expect(s.bigFolder?.nameError, isNotNull);
    expect(s.bigFolder?.startsWith, '');
    expect(s.entries, hasLength(5000));
    expect(client.configGets, gets);
    expect(fake.requests.length, requests);
    await ctrl.setBigFolderStartsWith('f059');
    expect(container.read(browserAProvider).bigFolder?.nameError, isNull);
  });

  test('a slow refresh of complete rows never falls through', () async {
    final client = _PagingClient(
      _cfg(fake),
      inlineOnlyFirst: true,
      inlineEntries: [
        {'Name': 'fast.txt', 'Path': 'b/fast.txt', 'IsDir': false, 'Size': 4},
      ],
    );
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b'));
    await _until(() => container.read(browserAProvider).entries.length == 1);
    final gets = client.configGets;
    final requests = fake.requests.length;
    final refresh = ctrl.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final s = container.read(browserAProvider);
    expect(s.entries.single.name, 'fast.txt');
    expect(s.loading, isTrue);
    expect(s.bigFolder, isNull);
    expect(client.configGets, gets);
    expect(fake.requests.length, requests);
    ctrl.stop();
    await _settle();
    await refresh.timeout(
      const Duration(seconds: 2),
      onTimeout: () => const <void>[],
    );
  });

  test(
    'an unsupported name in a later chunk keeps rows and selection and stops',
    () async {
      _putMany(fake, 'b', 6000);
      final client = _PagingClient(_cfg(fake));
      final container = _container(client);
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_s3, path: 'b'));
      await _until(
        () => container.read(browserAProvider).entries.length == 5000,
      );
      ctrl.selectOnly('f00000');
      final lists = client.listCalls;
      fake.put('b', 'z\u201Bbad', [1]);
      await ctrl.loadMoreBigFolder();
      final s = container.read(browserAProvider);
      expect(s.entries, hasLength(6000));
      expect(s.entries.last.name, 'f05999');
      expect(s.selected, contains('f00000'));
      expect(s.loading, isFalse);
      expect(s.error, isNull);
      expect(s.bigFolder?.unsupportedName, isTrue);
      expect(s.bigFolder?.incomplete, isTrue);
      expect(s.bigFolder?.loadError, isFalse);
      expect(s.bigFolder?.more, isFalse);
      expect(client.listCalls, lists, reason: 'no step 1 listing starts');
      // No Try again: another load-more call does nothing.
      final requests = fake.requests.length;
      await ctrl.loadMoreBigFolder();
      await _settle();
      expect(container.read(browserAProvider).entries, hasLength(6000));
      expect(fake.requests.length, requests);
    },
  );

  test(
    'a failed refresh keeps rows and mark, shows error, then retries directly',
    () async {
      _putMany(fake, 'b', 6000);
      final client = _PagingClient(_cfg(fake));
      final container = _container(client);
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_s3, path: 'b'));
      await _until(
        () => container.read(browserAProvider).entries.length == 5000,
      );
      ctrl.selectOnly('f00000');
      final lists = client.listCalls;
      fake.intercept = (r, bucket, key) async {
        r.response
          ..statusCode = 403
          ..headers.contentType = ContentType('application', 'xml')
          ..write('<Error><Code>AccessDenied</Code></Error>');
        return true;
      };
      await ctrl.refresh();
      await _settle();
      var s = container.read(browserAProvider);
      expect(s.entries, hasLength(5000));
      expect(s.selected, contains('f00000'));
      expect(s.loading, isFalse);
      expect(s.error, isNull);
      expect(s.bigFolder?.refreshError, isTrue);
      expect(s.bigFolder?.incomplete, isTrue);
      expect(s.knownNamesIn('b'), isNull);
      expect(client.listCalls, lists, reason: 'no step 1 listing starts');
      // Try again succeeds through S3 directly.
      fake.intercept = null;
      await ctrl.refresh();
      s = container.read(browserAProvider);
      expect(s.entries, hasLength(5000));
      expect(s.loading, isFalse);
      expect(s.bigFolder?.refreshError, isFalse);
      expect(s.bigFolder?.incomplete, isTrue);
      expect(s.selected, contains('f00000'));
      expect(client.listCalls, lists);
    },
  );

  test(
    'a failed Name starts with keeps rows and text, shows error, then retries',
    () async {
      _putMany(fake, 'b', 6000);
      final client = _PagingClient(_cfg(fake));
      final container = _container(client);
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_s3, path: 'b'));
      await _until(
        () => container.read(browserAProvider).entries.length == 5000,
      );
      ctrl.selectOnly('f00000');
      final lists = client.listCalls;
      fake.intercept = (r, bucket, key) async {
        r.response
          ..statusCode = 403
          ..headers.contentType = ContentType('application', 'xml')
          ..write('<Error><Code>AccessDenied</Code></Error>');
        return true;
      };
      await ctrl.setBigFolderStartsWith('f059');
      var s = container.read(browserAProvider);
      expect(s.entries, hasLength(5000));
      expect(s.selected, contains('f00000'));
      expect(s.loading, isFalse);
      expect(s.error, isNull);
      expect(s.bigFolder?.startsWith, '');
      expect(s.bigFolder?.filterError, isTrue);
      expect(s.bigFolder?.filterText, 'f059');
      expect(s.bigFolder?.incomplete, isTrue);
      expect(client.listCalls, lists, reason: 'no step 1 listing starts');
      fake.intercept = null;
      await ctrl.setBigFolderStartsWith(s.bigFolder!.filterText);
      s = container.read(browserAProvider);
      expect(s.entries, hasLength(100));
      expect(s.bigFolder?.startsWith, 'f059');
      expect(s.bigFolder?.filterError, isFalse);
      expect(s.bigFolder?.incomplete, isTrue);
      expect(client.listCalls, lists);
    },
  );

  test('a refresh overtaken while config is read starts no listing', () async {
    _putMany(fake, 'b', 6000);
    final client = _PagingClient(_cfg(fake));
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b'));
    await _until(() => container.read(browserAProvider).entries.length == 5000);
    final lists = client.listCalls;
    final gets = client.configGets;
    client.configDelay = const Duration(milliseconds: 80);
    final first = ctrl.refresh();
    await _until(() => client.configGets == gets + 1);
    client.configDelay = Duration.zero;
    final second = ctrl.refresh();
    await second.timeout(const Duration(seconds: 2));
    await first.timeout(const Duration(seconds: 2));
    final s = container.read(browserAProvider);
    expect(s.entries, hasLength(5000));
    expect(s.loading, isFalse);
    expect(s.error, isNull);
    expect(client.listCalls, lists, reason: 'overtaken refresh starts nothing');
  });

  test('a refresh overtaken while loading starts no listing', () async {
    _putMany(fake, 'b', 6000);
    final client = _PagingClient(_cfg(fake));
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b'));
    await _until(() => container.read(browserAProvider).entries.length == 5000);
    final lists = client.listCalls;
    fake.listDelay = const Duration(milliseconds: 80);
    final before = fake.requests.length;
    final first = ctrl.refresh();
    await _until(() => fake.requests.length > before);
    fake.listDelay = Duration.zero;
    final second = ctrl.refresh();
    await second.timeout(const Duration(seconds: 3));
    await first.timeout(const Duration(seconds: 3));
    final s = container.read(browserAProvider);
    expect(s.entries, hasLength(5000));
    expect(s.loading, isFalse);
    expect(s.error, isNull);
    expect(client.listCalls, lists, reason: 'overtaken refresh starts nothing');
  });

  test('one new chunk merges fast at 5,000, 50,000 and 100,000 rows', () {
    for (final n in [5000, 50000, 100000]) {
      final existing = [
        for (var i = 0; i < n; i++)
          RcloneFile(
            name: 'f${i.toString().padLeft(7, '0')}',
            path: 'b/f${i.toString().padLeft(7, '0')}',
            isDir: false,
          ),
      ];
      final chunk = [
        for (var i = n; i < n + 5000; i++)
          RcloneFile(
            name: 'f${i.toString().padLeft(7, '0')}',
            path: 'b/f${i.toString().padLeft(7, '0')}',
            isDir: false,
          ),
      ];
      if (n == 5000) mergeS3Ordered(existing, chunk);
      final sw = Stopwatch()..start();
      final out = mergeS3Ordered(existing, chunk);
      sw.stop();
      expect(out.length, n + 5000);
      // ignore: avoid_print
      print('merge ${n + 5000} rows: ${sw.elapsedMilliseconds} ms');
      expect(sw.elapsedMilliseconds, lessThan(50), reason: '$n rows');
    }
  });

  test('the fake key is not in state, errors, report or console log', () async {
    _putMany(fake, 'b', 6000);
    final printed = <String>[];
    final oldPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) printed.add(message);
    };
    addTearDown(() => debugPrint = oldPrint);
    final client = _PagingClient(_cfg(fake));
    final container = _container(client);
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    unawaited(ctrl.open(_s3, path: 'b'));
    await _until(() => container.read(browserAProvider).entries.length == 5000);
    final s = container.read(browserAProvider);
    expect('${s.remote}', isNot(contains(_secret)));
    expect(s.error, isNull);
    expect(s.path, 'b');
    expect(s.bigFolder.toString(), isNot(contains(_secret)));
    // A paging error message and an attached diagnostic stay clean too.
    fake.intercept = (r, bucket, key) async {
      r.response
        ..statusCode = 403
        ..headers.contentType = ContentType('application', 'xml')
        ..write('<Error><Code>AccessDenied</Code></Error>');
      return true;
    };
    final pager = (await S3Pager.forRemote(_Cfg(_cfg(fake)), _s3))!;
    Object? error;
    try {
      await pager.fetchPage(bucket: 'b', prefix: '');
    } catch (e) {
      error = e;
    }
    pager.dispose();
    expect('$error', isA<String>());
    expect('$error', isNot(contains(_secret)));
    expect('$error', isNot(contains(_access)));
    container
        .read(diagnosticsProvider.notifier)
        .error('s3', '$error', detail: '$error');
    final console = container.read(consoleControllerProvider('probe').notifier);
    console.refuse('Nothing was sent: $error');
    final report = buildDiagnosticsReport(
      const DiagnosticsEnvironment(
        appVersion: '1.5.0',
        platform: 'test',
        osVersion: 'test',
        installChannel: 'test',
        buildKind: 'test',
      ),
      container.read(diagnosticsProvider),
    );
    final consoleLog = container
        .read(consoleControllerProvider('probe'))
        .log
        .map((l) => l.text)
        .join('\n');
    for (final text in [
      report.text,
      consoleLog,
      printed.join('\n'),
      '$error',
    ]) {
      expect(text, isNot(contains(_secret)), reason: text);
      expect(text, isNot(contains(_access)), reason: text);
    }
    ctrl.stop();
    await _settle();
  });

  test('forRemote refuses web even before reading config', () {
    final source = File('lib/src/state/s3_pager.dart').readAsStringSync();
    expect(source, contains('if (kIsWeb) return null;'));
  });
}

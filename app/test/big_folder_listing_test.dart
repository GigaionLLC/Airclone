import 'dart:async';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browse_listing.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/column_lister.dart';
import 'package:airclone/src/state/column_view.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/mime_types.dart';
import 'package:airclone/src/ui/big_folder_notice.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

const _s3 = Remote(name: 'cloud', type: 's3', fs: 'cloud:');
const _drive = Remote(name: 'drive', type: 'drive', fs: 'drive:');

Map<String, dynamic> _entry(String name, {String? mod, bool dir = false}) => {
  'Name': name,
  'Path': name,
  'IsDir': dir,
  'Size': dir ? -1 : 7,
  'ModTime': ?mod,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('listing strings and options', () {
    test('browseListFs keeps path and appends parameters before the colon', () {
      expect(browseListFs(_drive, fs: 'drive:Folder'), 'drive:Folder');
      expect(
        browseListFs(_s3, fs: 'cloud:bucket/dir'),
        'cloud,override.use_server_modtime=true,no_head_object=true:bucket/dir',
      );
      // Already there: unchanged.
      expect(
        browseListFs(
          _s3,
          fs: 'cloud,override.use_server_modtime=true,no_head_object=true:',
        ),
        'cloud,override.use_server_modtime=true,no_head_object=true:',
      );
    });

    test('only browse_listing.dart names the server-modtime option', () {
      final offenders = <String>[];
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final text = f.readAsStringSync();
        if (text.contains('use_server_modtime') &&
            !f.path.endsWith('state/browse_listing.dart')) {
          offenders.add(f.path);
        }
      }
      expect(offenders, isEmpty);
    });

    test('S3 browse Fs has server dates and its own cache entry', () {
      final fs = browseListFs(_s3);
      expect(fs, contains('override.use_server_modtime=true'));
      expect(fs, contains('no_head_object=true'));
      expect(fs, endsWith(':'));
      // Other backends unchanged; drive's listing already has real dates.
      expect(browseListFs(_drive), 'drive:');
      final swift = browseListFs(
        const Remote(name: 'sw', type: 'swift', fs: 'sw:'),
      );
      expect(swift, contains('override.use_server_modtime=true'));
      expect(swift, contains('no_chunk=true'));
      final oracle = browseListFs(
        const Remote(name: 'oc', type: 'oracleobjectstorage', fs: 'oc:'),
      );
      expect(oracle, contains('override.use_server_modtime=true'));
      expect(oracle, contains('disable_checksum=false'));
    });

    test('browse options ask for no MIME type, keeping server dates', () {
      expect(browseListOpt(), {
        'noModTime': false,
        'noMimeType': true,
        'showHash': false,
      });
      expect(browseListOpt(recurse: true)['recurse'], true);
    });

    test('type comes from the name ending', () {
      expect(
        mimeTypeOf(
          const RcloneFile(name: 'a.jpg', path: 'a.jpg', isDir: false),
        ),
        'image/jpeg',
      );
      expect(
        mimeTypeOf(
          const RcloneFile(
            name: 'a.txt',
            path: 'a.txt',
            isDir: false,
            mimeType: 'text/plain',
          ),
        ),
        'text/plain',
      );
      expect(
        mimeTypeOf(
          const RcloneFile(
            name: 'noext',
            path: 'noext',
            isDir: false,
            mimeType: 'application/pdf',
          ),
        ),
        'application/pdf',
      );
      expect(
        mimeTypeOf(const RcloneFile(name: 'd', path: 'd', isDir: true)),
        '',
      );
    });
  });

  group('FolderListJob', () {
    test('an inline list needs no job poll', () async {
      final c = _InlineClient([_entry('a')]);
      final out = await FolderListJob(client: c, remote: _s3, folder: '').run();
      expect(out.single.name, 'a');
      expect(c.calls.where((x) => x.$1 == 'job/status'), isEmpty);
      expect(c.calls.where((x) => x.$1 == 'core/stats'), isEmpty);
    });

    test(
      'progress is the honest count, never the doubled final number',
      () async {
        final n = 12000;
        final files = [for (var i = 0; i < n; i++) _entry('f$i')];
        final c = _JobClient(files, listedValues: [n, n * 2]);
        final seen = <int>[];
        final out = await FolderListJob(
          client: c,
          remote: _s3,
          folder: '',
          group: 'g1',
          onProgress: seen.add,
          firstPoll: const Duration(milliseconds: 5),
          maxPoll: const Duration(milliseconds: 10),
          progressEvery: Duration.zero,
        ).run();
        expect(out, hasLength(n));
        expect(seen.last, n);
        expect(seen, isNot(contains(n * 2)));
      },
    );

    test('stop asks the engine and cancels at once', () async {
      final c = _JobClient([_entry('a')], neverFinish: true);
      final job = FolderListJob(
        client: c,
        remote: _s3,
        folder: '',
        firstPoll: const Duration(milliseconds: 5),
      );
      final running = job.run();
      await Future<void>.delayed(const Duration(milliseconds: 2));
      job.stop();
      await expectLater(running, throwsA(isA<FolderListCancelled>()));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        c.calls.where((x) => x.$1 == 'job/stop').map((x) => x.$2['jobid']),
        contains(1),
      );
    });
  });

  test('applyRealDates keeps fields and replaces dates', () {
    final rows = [
      const RcloneFile(
        name: 'a',
        path: 'a',
        isDir: false,
        size: 3,
        modTime: null,
      ),
    ];
    final real = DateTime.utc(2026, 1, 2, 3, 4, 5);
    final got = applyRealDates(rows, {'a': real});
    expect(got.single.modTime, real);
    expect(got.single.size, 3);
  });

  group('browser background dates', () {
    test(
      'small S3 folder: server dates first, real dates replace them',
      () async {
        final client = _DatesClient(
          entries: [
            _entry('b.txt', mod: '2020-01-01T00:00:00Z'),
            _entry('a.txt', mod: '2020-01-01T00:00:00Z'),
          ],
          real: {
            'a.txt': '2025-05-01T00:00:00.000000000Z',
            'b.txt': '2025-06-01T00:00:00.000000000Z',
          },
        );
        final container = ProviderContainer(
          overrides: [
            engineControllerProvider.overrideWith(() => _Engine(client)),
          ],
        );
        addTearDown(container.dispose);
        final ctrl = container.read(browserAProvider.notifier);
        unawaited(ctrl.open(_s3, path: 'bucket'));
        await _until(
          () => container.read(browserAProvider).entries.length == 2,
        );
        final pane = container.read(browserAProvider);
        expect(
          pane.entries.every((e) => e.modTime == DateTime.utc(2020, 1, 1)),
          isTrue,
        );
        expect(client.dateJobsStarted, 1);
        client.finishDates();
        await _until(
          () =>
              container.read(browserAProvider).entries.first.modTime!.year ==
              2025,
        );
        final dates = {
          for (final e in container.read(browserAProvider).entries)
            e.name: e.modTime,
        };
        expect(dates['a.txt'], DateTime.utc(2025, 5, 1));
        expect(dates['b.txt'], DateTime.utc(2025, 6, 1));
        // Sort order on screen was updated to the real dates if modified sort.
        expect(container.read(browserAProvider).entries.first.name, 'a.txt');
      },
    );

    test(
      'leaving the folder stops the date job and drops its answer',
      () async {
        final client = _DatesClient(
          entries: [_entry('a.txt', mod: '2020-01-01T00:00:00Z')],
          real: {'a.txt': '2025-05-01T00:00:00.000000000Z'},
          other: [_entry('other.txt', mod: '2020-01-01T00:00:00Z')],
        );
        final container = ProviderContainer(
          overrides: [
            engineControllerProvider.overrideWith(() => _Engine(client)),
          ],
        );
        addTearDown(container.dispose);
        final ctrl = container.read(browserAProvider.notifier);
        unawaited(ctrl.open(_s3, path: 'bucket'));
        await _until(
          () => container.read(browserAProvider).entries.length == 1,
        );
        expect(client.dateJobsStarted, 1);
        unawaited(ctrl.navigateTo('bucket/other'));
        await _until(
          () => container.read(browserAProvider).path == 'bucket/other',
        );
        expect(client.dateStops, isNotEmpty);
        client.finishDates(); // late answer for the old folder
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(
          container.read(browserAProvider).entries.single.name,
          'other.txt',
        );
      },
    );

    test('tree view: two open subfolders both get real dates', () async {
      final client = _DatesClient(
        folders: {
          'bucket': [
            _entry('a', dir: true, mod: '2020-01-01T00:00:00Z'),
            _entry('b', dir: true, mod: '2020-01-01T00:00:00Z'),
          ],
          'bucket/a': [_entry('a.txt', mod: '2020-01-01T00:00:00Z')],
          'bucket/b': [_entry('b.txt', mod: '2020-01-01T00:00:00Z')],
        },
        realByFolder: {
          'bucket/a': {'a.txt': '2025-05-01T00:00:00.000000000Z'},
          'bucket/b': {'b.txt': '2025-06-01T00:00:00.000000000Z'},
        },
      );
      final container = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Engine(client)),
        ],
      );
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_s3, path: 'bucket'));
      await _until(() => container.read(browserAProvider).entries.length == 2);
      ctrl.setViewMode(ViewMode.tree);
      unawaited(ctrl.expandNode('bucket/a'));
      await _until(
        () =>
            container
                .read(browserAProvider)
                .tree
                .children['bucket/a']
                ?.length ==
            1,
      );
      unawaited(ctrl.expandNode('bucket/b'));
      await _until(
        () =>
            container
                .read(browserAProvider)
                .tree
                .children['bucket/b']
                ?.length ==
            1,
      );
      client.finishDates();
      await _until(
        () =>
            container
                    .read(browserAProvider)
                    .tree
                    .children['bucket/a']
                    ?.first
                    .modTime
                    ?.year ==
                2025 &&
            container
                    .read(browserAProvider)
                    .tree
                    .children['bucket/b']
                    ?.first
                    .modTime
                    ?.year ==
                2025,
      );
      final t = container.read(browserAProvider).tree;
      expect(t.children['bucket/a']!.single.modTime, DateTime.utc(2025, 5, 1));
      expect(t.children['bucket/b']!.single.modTime, DateTime.utc(2025, 6, 1));
    });

    test(
      'column view: real dates replace server dates up to 1000 rows',
      () async {
        final client = _DatesClient(
          entries: [
            _entry('a.txt', mod: '2020-01-01T00:00:00Z'),
            _entry('b.txt', mod: '2020-01-01T00:00:00Z'),
          ],
          real: {
            'a.txt': '2025-05-01T00:00:00.000000000Z',
            'b.txt': '2025-06-01T00:00:00.000000000Z',
          },
        );
        final lister = ColumnLister(client: () => client);
        final view = ColumnView(lister, remote: _s3);
        addTearDown(() {
          view.dispose();
          lister.dispose();
        });
        view.openAt('bucket');
        await _until(() => view.state.rowsIn('bucket')?.length == 2);
        client.finishDates();
        await _until(
          () =>
              view.state.rowsIn('bucket')?.first.modTime?.year == 2025 &&
              view.state.rowsIn('bucket')?.last.modTime?.year == 2025,
        );
        final rows = view.state.rowsIn('bucket')!;
        expect(rows.first.name, 'a.txt');
        expect(rows.first.modTime, DateTime.utc(2025, 5, 1));
        expect(rows.last.modTime, DateTime.utc(2025, 6, 1));
      },
    );

    test('more than 1000 rows starts no date job', () async {
      final client = _DatesClient(
        entries: [
          for (var i = 0; i < 1001; i++)
            _entry('f$i.txt', mod: '2020-01-01T00:00:00Z'),
        ],
        real: const {},
      );
      final container = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Engine(client)),
        ],
      );
      addTearDown(container.dispose);
      final ctrl = container.read(browserAProvider.notifier);
      unawaited(ctrl.open(_s3, path: 'bucket'));
      await _until(
        () => container.read(browserAProvider).entries.length == 1001,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(client.dateJobsStarted, 0);
    });
  });

  testWidgets('notice: upload dates over 1000 rows, loading count and Stop', (
    tester,
  ) async {
    final entries = [
      for (var i = 0; i < 1001; i++)
        RcloneFile(name: 'f$i', path: 'f$i', isDir: false),
    ];
    final fake = _StaticBrowser(BrowserState(remote: _s3, entries: entries));
    final container = ProviderContainer(
      overrides: [browserAProvider.overrideWith(() => fake)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: BigFolderNotice(pane: 0)),
        ),
      ),
    );
    expect(
      find.text(
        'All 1,001 items are loaded. Showing upload dates: exact file dates '
        'are not loaded in folders with more than 1,000 items.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('more than 1,000 items'), findsOneWidget);

    fake.set(BrowserState(remote: _s3, loading: true, listingCount: 42));
    await tester.pump();
    expect(find.textContaining('at least 42 items listed'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pump();
  });
}

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(done(), isTrue, reason: 'condition did not become true');
}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

class _InlineClient implements RcloneClient {
  _InlineClient(this.files);
  final List<Map<String, dynamic>> files;
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    calls.add((method, params ?? const {}));
    if (method == 'operations/list') return {'list': files};
    return const {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _JobClient implements RcloneClient {
  _JobClient(
    this.files, {
    this.listedValues = const [],
    this.neverFinish = false,
  });
  final List<Map<String, dynamic>> files;
  final List<int> listedValues;
  final bool neverFinish;
  final calls = <(String, Map<String, dynamic>)>[];
  int _polls = 0;
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const {};
    calls.add((method, p));
    switch (method) {
      case 'operations/list':
        return {'jobid': 1};
      case 'job/status':
        if (neverFinish) return {'finished': false};
        _polls++;
        if (_polls < 3) return {'finished': false};
        return {
          'finished': true,
          'success': true,
          'output': {'list': files},
        };
      case 'core/stats':
        if (p['group'] == 'g1') {
          final i = (_polls - 1).clamp(0, listedValues.length - 1);
          return {'listed': listedValues.isEmpty ? 0 : listedValues[i]};
        }
        return const {};
      case 'job/stop':
        return const {};
      case 'core/stats-delete':
        return const {};
    }
    return const {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fast listing answers inline; the plain real-date listing is a held job.
class _DatesClient implements RcloneClient {
  _DatesClient({
    this.entries = const [],
    this.real = const {},
    this.other = const [],
    this.folders,
    this.realByFolder,
  });
  final List<Map<String, dynamic>> entries;
  final Map<String, String> real;
  final List<Map<String, dynamic>> other;
  final Map<String, List<Map<String, dynamic>>>? folders;
  final Map<String, Map<String, String>>? realByFolder;
  int dateJobsStarted = 0;
  final dateStops = <int>[];
  final Completer<void> _dates = Completer<void>();
  int _nextJob = 10;
  final _dateFolder = <int, String>{};

  void finishDates() {
    if (!_dates.isCompleted) _dates.complete();
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const {};
    if (method == 'operations/list') {
      final fs = p['fs'] as String? ?? '';
      final remote = p['remote'] as String? ?? '';
      final fast = fs.contains('override.use_server_modtime=true');
      if (fast) {
        final rows = folders != null
            ? (folders![remote] ?? const <Map<String, dynamic>>[])
            : (remote == 'bucket' ? entries : other);
        return {'list': rows};
      }
      // Real-date job, held until finishDates().
      dateJobsStarted++;
      final id = _nextJob++;
      _dateFolder[id] = remote;
      unawaited(_dates.future.then((_) {}));
      return {'jobid': id};
    }
    if (method == 'job/status') {
      final id = p['jobid'] as int;
      if (_dateFolder.containsKey(id) && _dates.isCompleted) {
        final folder = _dateFolder[id]!;
        final rows = folders != null
            ? (folders![folder] ?? const <Map<String, dynamic>>[])
            : (folder == 'bucket' ? entries : other);
        final dates = realByFolder?[folder] ?? real;
        return {
          'finished': true,
          'success': true,
          'output': {
            'list': [
              for (final e in rows) {...e, 'ModTime': ?dates[e['Name']]},
            ],
          },
        };
      }
      // Other (fast) listings can answer inline; any other job waits.
      return {'finished': false};
    }
    if (method == 'job/stop') {
      dateStops.add(p['jobid'] as int);
      return const {};
    }
    if (method == 'core/stats-delete') return const {};
    return const {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StaticBrowser extends BrowserController {
  _StaticBrowser(this._initial);
  final BrowserState _initial;

  @override
  BrowserState build() => _initial;

  void set(BrowserState s) => state = s;
}

/// What a move replaces, a rename lands on, a delete leaves and an archive is
/// written over: none of it may be lost, or be left behind, without a word.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/archive_command.dart';
import 'package:airclone/src/state/archive_service.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/delete_service.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/name_conflict.dart';
import 'package:airclone/src/state/settings_controller.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone/src/ui/commands/archive_actions.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/delete_action.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// A small disk in memory, `path: contents`. Its moves go wrong as the engine's
/// do: what is in the way is deleted first, and only then may the move fail.
class _Disk implements RcloneClient {
  _Disk(Map<String, String> files) : files = {...files};

  final Map<String, String> files;

  /// Files that cannot be moved or deleted.
  final locked = <String>{};
  bool moves = true;
  bool ignoresCase = false;

  /// No room for a copy; what it was to replace goes with it.
  bool full = false;

  /// The engine's own names for remotes, by fs.
  final names = <String, String>{};

  /// Runs right before a call is carried out, by method.
  final before = <String, void Function()>{};
  final calls = <(String, Map<String, dynamic>)>[];
  final _errors = <int, String?>{};

  /// Jobs that go on until they are stopped.
  bool holdJobs = false;

  /// What a held job does to the disk when it is stopped.
  void Function()? onStop;

  Iterable<Map<String, dynamic>> sent(String method) => [
    for (final (m, p) in calls)
      if (m == method) p,
  ];

  static String _at(Object? fs, [Object? remote]) {
    final path = '${'$fs'.replaceFirst(RegExp('^.*:'), '')}${remote ?? ''}';
    return path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  }

  bool _isDir(String path) =>
      path.isEmpty || files.keys.any((f) => f.startsWith('$path/'));

  String? _moveFile(String from, String to, Map<String, dynamic> config) {
    if (!files.containsKey(from)) return 'object not found';
    if (files.containsKey(to)) {
      if (config['IgnoreExisting'] == true) return null;
      // Equal to the engine where there are no times.
      if (config['IgnoreTimes'] != true &&
          files[from]!.length == files[to]!.length) {
        files.remove(from);
        return null;
      }
      if (config['Suffix'] case final String s) files['$to$s'] = files[to]!;
      if (config['BackupDir'] case final String dir) {
        files['${_at(dir)}/${to.split('/').last}'] = files[to]!;
      }
      files.remove(to);
    }
    if (locked.contains(from)) return 'in use';
    files[to] = files.remove(from)!;
    return null;
  }

  String? _run(String method, Map<String, dynamic> p) {
    final config = {...?p['_config'] as Map?}.cast<String, dynamic>();
    switch (method) {
      case 'operations/copyfile':
        if (!full) return null;
        files.remove(_at(p['dstFs'], p['dstRemote']));
        return 'Insufficient Storage';
      case 'operations/movefile':
        return _moveFile(
          _at(p['srcFs'], p['srcRemote']),
          _at(p['dstFs'], p['dstRemote']),
          config,
        );
      case 'sync/move':
        final (from, to) = (_at(p['srcFs']), _at(p['dstFs']));
        String? error;
        for (final f in [...files.keys]) {
          if (!f.startsWith('$from/')) continue;
          error =
              _moveFile(f, '$to${f.substring(from.length)}', config) ?? error;
        }
        return error;
      case 'operations/deletefile':
        final path = _at(p['fs'], p['remote']);
        if (locked.contains(path)) return 'in use';
        return files.remove(path) == null ? 'object not found' : null;
      case 'operations/purge':
        final path = _at(p['fs'], p['remote']);
        if (locked.contains(path)) return 'in use';
        files.removeWhere((f, _) => f.startsWith('$path/'));
      case 'operations/rmdir':
        if (_isDir(_at(p['fs'], p['remote']))) return 'directory not empty';
    }
    return null;
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    calls.add((method, p));
    before.remove(method)?.call();
    switch (method) {
      case 'operations/fsinfo':
        return {
          'Name': names['${p['fs']}'],
          'Features': {'Move': moves, 'CaseInsensitive': ignoresCase},
        };
      case 'operations/stat':
        final path = _at(p['fs'], p['remote']);
        final dir = _isDir(path);
        final name = path.split('/').last;
        return {
          'item': files[path] == null && !dir
              ? null
              : {
                  'Name': name,
                  'Path': name,
                  'IsDir': files[path] == null,
                  'Size': files[path]?.length ?? -1,
                },
        };
      case 'operations/list':
        final folder = _at(p['fs'], p['remote']);
        if (!_isDir(folder)) {
          throw RcloneException(method, 'directory not found');
        }
        final names = <String, bool>{};
        for (final f in files.keys) {
          if (folder.isNotEmpty && !f.startsWith('$folder/')) continue;
          final rest = f
              .substring(folder.isEmpty ? 0 : folder.length + 1)
              .split('/');
          names[rest.first] = rest.length > 1;
        }
        return {
          'list': [
            for (final MapEntry(key: n, value: dir) in names.entries)
              {'Name': n, 'Path': n, 'IsDir': dir, 'Size': 1},
          ],
        };
      case 'job/status':
        final id = p['jobid'] as int;
        if (!_errors.containsKey(id)) return {'finished': false};
        return {
          'finished': true,
          'success': _errors[id] == null,
          'error': _errors[id] ?? '',
        };
      case 'job/stop':
        onStop?.call();
        _errors[p['jobid'] as int] = 'context canceled';
        return {};
    }
    if (p['_async'] == true) {
      if (!holdJobs) _errors[calls.length] = _run(method, p);
      return {'jobid': calls.length};
    }
    final error = _run(method, p);
    if (error != null) throw RcloneException(method, error);
    return {};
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

const _gd = Remote(name: 'gd', type: 'drive', fs: 'gd:');
const _box = Remote(name: 'box', type: 'box', fs: 'box:');

ProviderContainer _container(
  RcloneClient client, [
  List<Override> overrides = const [],
]) {
  final c = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _Engine(client)),
      ...overrides,
    ],
  );
  addTearDown(c.dispose);
  return c;
}

/// Waits for the last job to be over, and returns it.
Future<Job> _over(ProviderContainer c) async {
  for (var i = 0; i < 200; i++) {
    final job = c.read(jobsControllerProvider).last;
    if (job.isFinished) return job;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  fail('The job did not end.');
}

Future<Job> _move(
  ProviderContainer c,
  String from,
  String to, {
  Remote src = _gd,
  Remote dst = _gd,
  bool replaces = true,
  JobType type = JobType.move,
}) async {
  await c
      .read(transferServiceProvider)
      .transfer(
        srcRemote: src,
        srcPath: from,
        dstRemote: dst,
        dstPath: to,
        type: type,
        replaces: replaces,
      );
  return _over(c);
}

RcloneFile _file(String name, {bool dir = false}) =>
    RcloneFile(name: name, path: name, isDir: dir, size: 1);

/// An archive command that only takes notes.
class _Archives extends ArchiveService {
  _Archives(super.ref);
  final ran = <(String, bool)>[];
  @override
  Future<int> runJob(ArchiveCommand cmd, {bool replaces = false}) async {
    ran.add((cmd.destLabel, replaces));
    return 0;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('a move that replaces, inside one remote', () {
    test('a file: the old one is back when the new one stays away', () async {
      final disk = _Disk({'a/f': 'new', 'b/f': 'old one'})..locked.add('a/f');
      final job = await _move(_container(disk), 'a/f', 'b/f');
      expect(job.status, JobStatus.failed);
      expect(job.error, 'in use');
      expect(disk.files, {'a/f': 'new', 'b/f': 'old one'});
    });

    test('a file: nothing is left over when it works', () async {
      final disk = _Disk({'a/f': 'new', 'b/f': 'old one'});
      final job = await _move(_container(disk), 'a/f', 'b/f');
      expect(job.status, JobStatus.success, reason: job.error);
      expect(disk.files, {'b/f': 'new'});
    });

    test('a folder: each old file whose new one stays away is back', () async {
      final disk = _Disk({
        'a/d/1': 'new',
        'a/d/2': 'new',
        'b/d/1': 'old 1',
        'b/d/2': 'old 2',
        'b/d/3': 'other',
      })..locked.add('a/d/1');
      final job = await _move(_container(disk), 'a/d', 'b/d');
      expect(job.status, JobStatus.failed);
      expect(disk.files, {
        'a/d/1': 'new',
        'b/d/1': 'old 1',
        'b/d/2': 'new',
        'b/d/3': 'other',
      });
    });

    test('Stop puts the old one back too', () async {
      final disk = _Disk({'a/f': 'new', 'b/f': 'old one'})..holdJobs = true;
      disk.onStop = () {
        final suffix =
            (disk.sent('operations/movefile').first['_config']
                as Map)['Suffix'];
        disk.files['b/f$suffix'] = disk.files.remove('b/f')!;
      };
      final c = _container(disk);
      await c
          .read(transferServiceProvider)
          .transfer(
            srcRemote: _gd,
            srcPath: 'a/f',
            dstRemote: _gd,
            dstPath: 'b/f',
            type: JobType.move,
            replaces: true,
          );
      while (disk.sent('operations/movefile').isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await c.read(jobsControllerProvider.notifier).stop(0);
      expect((await _over(c)).status, JobStatus.canceled);
      expect(disk.files, {'a/f': 'new', 'b/f': 'old one'});
    });

    test('one of the same size arrives as well, also in a folder', () async {
      final disk = _Disk({
        'a/f': 'new',
        'b/f': 'old',
        'a/d/1': 'new',
        'b/d/1': 'old',
      });
      final c = _container(disk);
      for (final path in ['f', 'd']) {
        final job = await _move(c, 'a/$path', 'b/$path');
        expect(job.status, JobStatus.success, reason: job.error);
      }
      expect(disk.files, {'b/f': 'new', 'b/d/1': 'new'});
    });

    test('is sent whatever it looks like, also as a copy', () async {
      final disk = _Disk({
        'a/f': 'new',
        'b/f': 'old',
        'a/d/1': '',
        'b/d/1': '',
      });
      final c = _container(disk);
      await _move(c, 'a/f', 'b/f', type: JobType.copy);
      expect(disk.sent('operations/copyfile').single['_config'], {
        'IgnoreTimes': true,
      });
      // The fake has no times.
      await _move(c, 'a/d', 'b/d', type: JobType.copy);
      expect(disk.sent('sync/copy').single['_config'], {'IgnoreTimes': true});
    });

    test('an alias counts as the remote it leads to', () async {
      final disk = _Disk({'a/f': 'new', 'b/f': 'old one'})
        ..locked.add('a/f')
        ..names.addAll({'gd:': 'gd', 'al:': 'gd'});
      const alias = Remote(name: 'al', type: 'alias', fs: 'al:');
      final job = await _move(_container(disk), 'a/f', 'b/f', dst: alias);
      expect(job.status, JobStatus.failed);
      expect(disk.files, {'a/f': 'new', 'b/f': 'old one'});
    });

    test('another attempt does not go over what was set aside', () async {
      final disk = _Disk({'a/f': 'new', 'b/f': 'old one'})..locked.add('a/f');
      disk.before['job/status'] = () => disk.locked.addAll(disk.files.keys);
      final c = _container(disk);
      await _move(c, 'a/f', 'b/f');
      final aside = disk.files.keys.singleWhere((f) => f.startsWith('b/'));
      disk.locked.clear();
      disk.files['b/f'] = 'someone else';
      await c.read(transferServiceProvider).retry(0);
      expect((await _over(c)).error, contains(aside.substring(2)));
      expect(disk.files, {
        'a/f': 'new',
        'b/f': 'someone else',
        aside: 'old one',
      });
    });

    test('a failed copy says when the old file went with it', () async {
      final disk = _Disk({'a/f': 'new', 'b/f': 'old one'})..full = true;
      final job = await _move(
        _container(disk),
        'a/f',
        'b/f',
        type: JobType.copy,
      );
      expect(job.error, contains('no longer there either'));
    });

    test('pressing Stop twice does not cut the first short', () async {
      final c = _container(_Disk({}));
      final jobs = c.read(jobsControllerProvider.notifier);
      final job = jobs.add(
        type: JobType.move,
        source: 'a',
        dest: 'b',
        status: JobStatus.running,
      );
      final putBack = Completer<void>();
      jobs.registerCancel(job.id, () async {
        await putBack.future;
        jobs.markDone(job.id, JobStatus.failed, error: 'where it is');
      });
      final first = jobs.stop(job.id);
      await jobs.stop(job.id);
      expect(jobs.jobOf(job.id)!.isRunning, isTrue);
      putBack.complete();
      await first;
      expect(jobs.jobOf(job.id)!.error, 'where it is');
    });

    test('an old file that cannot be put back is named', () async {
      final disk = _Disk({'a/f': 'new', 'b/f': 'old one'})..locked.add('a/f');
      disk.before['job/status'] = () => disk.locked.addAll(disk.files.keys);
      final job = await _move(_container(disk), 'a/f', 'b/f');
      final left = disk.files.keys.singleWhere((f) => f.startsWith('b/'));
      expect(job.error, contains('is now called "${left.substring(2)}"'));
    });

    test('costs nothing where the engine writes over it, or copies', () async {
      Object? config(_Disk d, String method) =>
          d.sent(method).single['_config'];
      const only = {'IgnoreTimes': true};
      final bucket = _Disk({'a/f': 'n', 'b/f': 'o'})..moves = false;
      await _move(_container(bucket), 'a/f', 'b/f');
      expect(config(bucket, 'operations/movefile'), only);
      final other = _Disk({'a/f': 'n', 'b/f': 'o'});
      await _move(_container(other), 'a/f', 'b/f', dst: _box);
      expect(config(other, 'operations/movefile'), only);
      final copy = _Disk({'a/f': 'n', 'b/f': 'o'});
      await _move(_container(copy), 'a/f', 'b/f', type: JobType.copy);
      expect(config(copy, 'operations/copyfile'), only);
    });

    test('a folder that is not empty afterwards is not "done"', () async {
      final disk = _Disk({'a/d/1': 'new', 'b/d/1': 'old'});
      disk.before['operations/rmdir'] = () => disk.files['a/d/late'] = 'x';
      final job = await _move(_container(disk), 'a/d', 'b/d');
      expect(job.status, JobStatus.failed);
      expect(job.error, startsWith('Not everything was moved.'));
      expect(disk.files, {'b/d/1': 'new', 'a/d/late': 'x'});
    });
  });

  group('a rename', () {
    Future<void> rename(_Disk disk, String path, String name) =>
        _container(disk).read(fileOpsProvider).rename(_gd, path, name);
    Matcher refuses(String why) => throwsA(
      isA<RcloneException>().having((e) => e.message, 'message', contains(why)),
    );

    test('does not land on a file that has just come', () async {
      final disk = _Disk({'d/a': 'mine'});
      disk.before['operations/movefile'] = () => disk.files['d/b'] = 'theirs';
      await expectLater(rename(disk, 'd/a', 'b'), refuses('was not renamed'));
      expect(disk.files, {'d/a': 'mine', 'd/b': 'theirs'});
    });

    test('nor does a folder among the files of one', () async {
      final disk = _Disk({'old/1': 'mine'});
      disk.before['sync/move'] = () => disk.files['new/1'] = 'theirs';
      await expectLater(rename(disk, 'old', 'new'), refuses('Not everything'));
      expect(disk.files, {'old/1': 'mine', 'new/1': 'theirs'});
    });

    test('of the case only is checked in the listing', () async {
      final disk = _Disk({'d/a': 'mine'})..ignoresCase = true;
      await rename(disk, 'd/a', 'A');
      expect(disk.files, {'d/A': 'mine'});
      expect(disk.sent('operations/list'), hasLength(2));
    });
  });

  group('deleting several things', () {
    Future<DeleteReport> delete(ProviderContainer c, List<DeleteItem> items) =>
        c
            .read(deleteServiceProvider)
            .deleteAll(_gd, items, explain: deleteOutcomeText);
    List<DeleteItem> files(List<String> names) => [
      for (final n in names) (parentPath: 'd', file: _file(n)),
    ];

    test('is one job, which counts them', () async {
      final disk = _Disk({'d/1': '', 'd/2': '', 'd/3': ''})..locked.add('d/2');
      final c = _container(disk);
      final counts = <int>[];
      c.listen(
        jobsControllerProvider,
        (_, jobs) => counts.add(jobs.last.bytes),
      );
      final report = await delete(c, files(['1', '2', '3']));
      final job = c.read(jobsControllerProvider).single;
      expect(
        (job.type, job.total, job.source),
        (JobType.delete, 3, 'gd:d/3 items'),
      );
      expect(counts, containsAllInOrder([0, 1, 2, 3]));
      expect(job.status, JobStatus.failed);
      expect(job.error, "Couldn't delete 2 (1 of 3): in use");
      expect((report.deleted, report.left), (2, 1));
      expect(disk.files.keys, ['d/2']);
    });

    test('Stop leaves the rest alone, and says what that is', () async {
      final disk = _Disk({'d/1': '', 'd/2': '', 'd/3': '', 'd/4': ''});
      final c = _container(disk);
      disk.before['operations/deletefile'] = () =>
          unawaited(c.read(jobsControllerProvider.notifier).stop(0));
      final report = await delete(c, files(['1', '2', '3', '4']));
      expect(disk.files.keys, ['d/2', 'd/3', 'd/4']);
      expect(report.untouched, ['2', '3', '4']);
      final job = c.read(jobsControllerProvider).single;
      expect(job.status, JobStatus.canceled);
      expect(job.error, 'Stopped: 1 of 4 deleted. Not touched: 2, 3, 4.');
    });

    test('Stop reaches the folder that is being deleted', () async {
      final disk = _Disk({'d/x/1': '', 'd/x/2': '', 'd/9': ''})
        ..holdJobs = true;
      disk.onStop = () => disk.files.remove('d/x/1');
      final c = _container(disk);
      disk.before['job/status'] = () =>
          unawaited(c.read(jobsControllerProvider.notifier).stop(0));
      final report = await delete(c, [
        (parentPath: 'd', file: _file('x', dir: true)),
        ...files(['9']),
      ]);
      expect(report.partly, 'x');
      expect(report.untouched, ['9']);
      expect(
        deleteOutcomeText(report),
        'Stopped: 0 of 2 deleted. "x" may have lost some of its contents. '
        'Not touched: 9.',
      );
    });

    test('one file is no job', () async {
      final c = _container(_Disk({'d/1': ''}));
      await delete(c, files(['1']));
      expect(c.read(jobsControllerProvider), isEmpty);
    });
  });

  group('archives', () {
    late _Archives archives;

    Future<void> pump(
      WidgetTester t,
      _Disk disk,
      Future<void> Function(BuildContext, WidgetRef) action,
    ) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            engineControllerProvider.overrideWith(() => _Engine(disk)),
            archiveServiceProvider.overrideWith((r) => archives = _Archives(r)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Consumer(
                builder: (c, ref, _) => TextButton(
                  onPressed: () => action(c, ref),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      // Reads it when nothing else has.
      ProviderScope.containerOf(
        t.element(find.text('go')),
      ).read(archiveServiceProvider);
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    }

    final zip = EntryLoc(
      parentPath: 'd',
      file: _file('pics.zip'),
      siblings: const [],
      visibleSiblings: const [],
    );
    const state = BrowserState(remote: _gd, path: 'd');
    Future<void> here(BuildContext c, WidgetRef ref) =>
        extractArchiveHere(c, ref, state, zip);
    Future<void> Function(BuildContext, WidgetRef) compress(String name) =>
        (c, ref) =>
            compressGroup(c, ref, state, EntryGroup('d', [_file(name)]));
    final asks = find.text('It already exists in the destination');

    testWidgets('extracting here asks about a folder of that name', (t) async {
      await pump(t, _Disk({'d/pics.zip': '', 'd/pics/1': 'mine'}), here);
      expect(asks, findsOneWidget);
      expect(archives.ran, isEmpty);
      await t.tap(find.text('Keep both'));
      await t.pumpAndSettle();
      expect(archives.ran, [('gd:d/pics (2)', false)]);
      await close(t);
    });

    testWidgets('and merges only when told to', (t) async {
      await pump(t, _Disk({'d/pics.zip': '', 'd/pics/1': 'mine'}), here);
      await t.tap(find.text('Merge'));
      await t.pumpAndSettle();
      expect(archives.ran, [('gd:d/pics', true)]);
      await close(t);
    });

    testWidgets('a free name, or a file in the way, is no question', (t) async {
      await pump(t, _Disk({'d/pics.zip': ''}), here);
      expect(archives.ran, [('gd:d/pics', false)]);
      await close(t);
      await pump(t, _Disk({'d/pics.zip': '', 'd/pics': 'a file'}), here);
      expect(archives.ran, [('gd:d/pics (2)', false)]);
      await close(t);
    });

    testWidgets('extracting to the top of a remote asks as well', (t) async {
      await pump(t, _Disk({'d/pics.zip': '', 'x': 'mine'}), (c, ref) {
        return extractArchiveTo(c, ref, state, zip);
      });
      await t.enterText(find.byType(TextField), 'gd:');
      await t.tap(find.text('Extract'));
      await t.pumpAndSettle();
      expect(asks, findsOneWidget);
      await t.tap(find.text('Keep both'));
      await t.pumpAndSettle();
      expect(archives.ran, [('gd:pics', false)]);
      await close(t);
    });

    testWidgets('".." in the destination goes nowhere', (t) async {
      await pump(t, _Disk({'d/pics.zip': ''}), (c, ref) {
        return extractArchive(c, ref, state, zip, dest: 'gd:d/../x');
      });
      expect(archives.ran, isEmpty);
      await close(t);
    });

    testWidgets('compressing asks about an archive of that name', (t) async {
      final disk = _Disk({'d/a.txt': '', 'd/a.zip': 'old'});
      await pump(t, disk, compress('a.txt'));
      await t.tap(find.widgetWithText(FilledButton, 'Compress'));
      await t.pumpAndSettle();
      expect(asks, findsOneWidget);
      await t.tap(find.text('Replace'));
      await t.pumpAndSettle();
      expect(archives.ran, [('gd:d/a.zip', true)]);
      await close(t);
    });

    testWidgets('what is compressed is never written over', (t) async {
      await pump(t, _Disk({'d/a.zip': 'source'}), compress('a.zip'));
      await t.tap(find.widgetWithText(FilledButton, 'Compress'));
      await t.pumpAndSettle();
      expect(asks, findsNothing);
      expect(archives.ran, [('gd:d/a (2).zip', false)]);
      await close(t);
    });

    test('members that get one name are told', () {
      final names = ExtractedNames();
      for (final n in [
        '/x/a.zip, format zip to gd:x',
        'A.txt',
        'a.txt',
        'b',
        'b',
      ]) {
        names.read('2026/12/22 10:00:00 DEBUG : Extract $n');
      }
      expect(names.outcome(ignoresCase: false), contains('kept: b.'));
      expect(names.outcome(ignoresCase: true), contains('kept: b, a.txt.'));
      expect(ExtractedNames().outcome(ignoresCase: true), isNull);
    });

    test('places are split at their last name', () {
      expect(splitPlace('gd:a/b.zip'), (folder: 'gd:a/', name: 'b.zip'));
      expect(splitPlace('gd:b.zip'), (folder: 'gd:', name: 'b.zip'));
      expect(splitPlace('gd:'), (folder: 'gd:', name: ''));
      expect(splitPlace(r'C:\x\y\'), (folder: 'C:/x/', name: 'y'));
      expect(splitPlace('C:/'), (folder: 'C:/', name: ''));
    });
  });

  _realEngine();
}

/// A real engine of its own, for the opt-in tests.
class _Rcd implements RcloneClient {
  _Rcd(this.port);
  final int port;
  final _http = HttpClient();

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final req = await _http.post('127.0.0.1', port, method);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(params ?? const {}));
    final res = await req.close();
    final body = jsonDecode(await utf8.decodeStream(res)) as Map;
    if (res.statusCode != 200) {
      throw RcloneException(
        method,
        '${body['error']}',
        statusCode: res.statusCode,
      );
    }
    return body.cast();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends SettingsController {
  _Settings(this._exe, this._config);
  final String _exe;
  final String _config;
  @override
  SettingsState build() =>
      SettingsState(rclonePathOverride: _exe, configPathOverride: _config);
}

/// Opt-in: set AIRCLONE_RCLONE to an rclone executable. Runs it with an empty
/// config of its own, in a temp folder.
void _realEngine() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group('the real engine', skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory home;
    late String root;
    late Process engine;
    late ProviderContainer c;
    late Remote disk;

    setUp(() async {
      home = Directory.systemTemp.createTempSync('airclone-safety');
      root = home.path.replaceAll(r'\', '/');
      final config = File('$root/empty.conf')..writeAsStringSync('');
      final socket = await ServerSocket.bind('127.0.0.1', 0);
      final port = socket.port;
      await socket.close();
      engine = await Process.start(exe, [
        ...['rcd', '--rc-no-auth', '--rc-addr', '127.0.0.1:$port'],
        ...['--config', config.path],
      ]);
      unawaited(engine.stdout.drain<void>());
      unawaited(engine.stderr.drain<void>());
      // The test binding answers every request itself otherwise.
      final client = HttpOverrides.runWithHttpOverrides(
        () => _Rcd(port),
        _RealHttp(),
      );
      for (var i = 0; ; i++) {
        try {
          await client.rpc('core/version');
          break;
        } catch (_) {
          if (i > 100) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      disk = Remote(name: 'd', type: 'local', fs: '$root/w/', isLocal: true);
      Directory('$root/w').createSync();
      c = _container(client, [
        settingsControllerProvider.overrideWith(
          () => _Settings(exe, config.path),
        ),
      ]);
    });
    tearDown(() async {
      c.dispose();
      engine.kill();
      await engine.exitCode;
      home.deleteSync(recursive: true);
    });

    void write(Map<String, String> files) {
      for (final MapEntry(key: p, value: text) in files.entries) {
        File('$root/w/$p')
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
      }
    }

    Map<String, String> read() => {
      for (final e in Directory('$root/w').listSync(recursive: true))
        if (e is File)
          e.path.replaceAll(r'\', '/').substring(root.length + 3): e
              .readAsStringSync(),
    };

    RandomAccessFile lock(String path) =>
        File('$root/w/$path').openSync(mode: FileMode.append)
          ..lockSync(FileLock.exclusive);

    test(
      'a file and a folder that cannot be moved replace nothing',
      () async {
        final before = {
          'a/f': 'new',
          'b/f': 'old one',
          'a/d/1': 'new',
          'b/d/1': 'old 1',
          'b/d/2': 'other',
        };
        for (final fs in [disk.fs, ":alias,remote='$root/w':"]) {
          final r = Remote(name: 'd', type: 'x', fs: fs);
          write(before);
          for (final (path, held) in [('f', 'a/f'), ('d', 'a/d/1')]) {
            final l = lock(held);
            final job = await _move(c, 'a/$path', 'b/$path', src: r, dst: r);
            l.closeSync();
            expect(job.status, JobStatus.failed);
            expect(read(), before);
          }
          // With one more file, which the folder in the way has as well.
          write({'a/d/2': 'newer 2'});
          for (final path in ['f', 'd']) {
            final job = await _move(c, 'a/$path', 'b/$path', src: r, dst: r);
            expect(job.status, JobStatus.success, reason: job.error);
          }
          expect(read(), {'b/f': 'new', 'b/d/1': 'new', 'b/d/2': 'newer 2'});
          Directory('$root/w').deleteSync(recursive: true);
        }
      },
      skip: exe.isEmpty || !Platform.isWindows,
      timeout: const Timeout.factor(3),
    );

    test('files alike in size and time are moved all the same', () async {
      final alias = Remote(
        name: 'al',
        type: 'alias',
        fs: ":alias,remote='$root/w':",
      );
      final time = DateTime(2024);
      for (final dst in [disk, alias]) {
        write({'a/f': 'new', 'b/f': 'old', 'a/d/1': 'new', 'b/d/1': 'old'});
        for (final p in read().keys) {
          File('$root/w/$p').setLastModifiedSync(time);
        }
        for (final path in ['f', 'd']) {
          final job = await _move(c, 'a/$path', 'b/$path', src: disk, dst: dst);
          expect(job.status, JobStatus.success, reason: job.error);
        }
        expect(read(), {'b/f': 'new', 'b/d/1': 'new'});
        if (!Platform.isWindows) continue;
        write({'a/f': 'newer'});
        final l = lock('a/f');
        final job = await _move(c, 'a/f', 'b/f', src: disk, dst: dst);
        l.closeSync();
        expect(job.status, JobStatus.failed);
        expect(read(), {'a/f': 'newer', 'b/f': 'new', 'b/d/1': 'new'});
      }
    });

    test('Stop at any moment of a move loses neither old nor new', () async {
      final jobs = c.read(jobsControllerProvider.notifier);
      const files = 150;
      for (var round = 0; round < 8; round++) {
        write({
          for (var i = 0; i < files; i++) ...{
            'r$round/a/d/$i': 'new $i',
            'r$round/b/d/$i': 'old $i',
          },
        });
        await c
            .read(transferServiceProvider)
            .transfer(
              srcRemote: disk,
              srcPath: 'r$round/a/d',
              dstRemote: disk,
              dstPath: 'r$round/b/d',
              type: JobType.move,
              replaces: true,
            );
        await Future<void>.delayed(Duration(milliseconds: round * 300));
        await jobs.stop(c.read(jobsControllerProvider).last.id);
        await _over(c);
        final now = read()..removeWhere((p, _) => !p.startsWith('r$round/'));
        for (var i = 0; i < files; i++) {
          final there = now.remove('r$round/b/d/$i');
          if (now.remove('r$round/a/d/$i') case final from?) {
            expect((from, there), ('new $i', 'old $i'));
          } else {
            expect(there, 'new $i');
          }
        }
        expect(now, isEmpty);
      }
    }, timeout: const Timeout.factor(4));

    test('files are renamed, by case only too, also in a crypt', () async {
      final ops = c.read(fileOpsProvider);
      write({'a.txt': 'a'});
      await ops.rename(disk, 'a.txt', 'A.txt');
      await ops.rename(disk, 'A.txt', 'b.txt');
      expect(read(), {'b.txt': 'a'});
      final pass = await Process.run(exe, ['obscure', 'test']);
      final crypt = Remote(
        name: 'c',
        type: 'crypt',
        fs: ":crypt,remote='$root/c',password='${'${pass.stdout}'.trim()}':",
      );
      await _move(c, 'b.txt', 'x/b.txt', src: disk, dst: crypt);
      write({'n.txt': 'newer'});
      await _move(c, 'n.txt', 'n.txt', src: disk, dst: crypt);
      await ops.rename(crypt, 'x/b.txt', 'B.txt');
      final job = await _move(c, 'n.txt', 'x/B.txt', src: crypt, dst: crypt);
      expect(job.status, JobStatus.success, reason: job.error);
      final api = RcApi(c.read(engineControllerProvider).client!).operations;
      final there = await api.list(crypt.fs, 'x');
      expect([for (final f in there) (f.name, f.size)], [('B.txt', 5)]);
    });

    test('several things are deleted, folders with them', () async {
      write({'d/1': '', 'd/2': '', 'd/x/3': '', 'keep': ''});
      final report = await c.read(deleteServiceProvider).deleteAll(disk, [
        (parentPath: 'd', file: _file('1')),
        (parentPath: 'd', file: _file('x', dir: true)),
        (parentPath: 'd', file: _file('gone')),
      ], explain: deleteOutcomeText);
      expect(report.deleted, 2);
      expect(report.failed, ['gone']);
      expect(read().keys, unorderedEquals(['d/2', 'keep']));
    });

    test('an archive is written over only when told to', () async {
      final archives = c.read(archiveServiceProvider);
      ArchiveCommand create() => buildArchiveCommand(
        op: ArchiveOp.create,
        source: '${disk.fs}src',
        dest: '${disk.fs}a.zip',
        format: ArchiveFormat.zip,
      );
      write({'src/1': 'one', 'a.zip': 'old'});
      await archives.runJob(create());
      expect((await _over(c)).error, contains('It was not replaced'));
      expect(File('$root/w/a.zip').readAsStringSync(), 'old');
      await archives.runJob(create(), replaces: true);
      expect((await _over(c)).status, JobStatus.success);
      final names = [for (final f in Directory('$root/w').listSync()) f.path];
      expect(names, hasLength(2), reason: '$names');

      ArchiveCommand extract(String to) => buildArchiveCommand(
        op: ArchiveOp.extract,
        source: '${disk.fs}a.zip',
        dest: '${disk.fs}$to',
      );
      write({'out/1': 'mine'});
      await archives.runJob(extract('out'));
      expect((await _over(c)).error, contains('It was not replaced'));
      expect(File('$root/w/out/1').readAsStringSync(), 'mine');
      await archives.runJob(extract('new'));
      expect((await _over(c)).status, JobStatus.success);
      expect(File('$root/w/new/1').readAsStringSync(), 'one');
    });

    test('an old archive survives a Stop', () async {
      final archives = c.read(archiveServiceProvider);
      File('$root/w/big').writeAsBytesSync(List.filled(200 << 20, 7));
      write({'big.tar': 'old'});
      await archives.runJob(
        buildArchiveCommand(
          op: ArchiveOp.create,
          source: '${disk.fs}big',
          dest: '${disk.fs}big.tar',
          format: ArchiveFormat.tar,
          extraFlags: ['--bwlimit', '5M'],
        ),
        replaces: true,
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(File('$root/w/big.tar').lengthSync(), isNot(3));
      await c.read(jobsControllerProvider.notifier).stop(0);
      expect((await _over(c)).status, JobStatus.canceled);
      expect(File('$root/w/big.tar').readAsStringSync(), 'old');
      expect(Directory('$root/w').listSync(), hasLength(2));

      File('$root/w/big.tar').deleteSync();
      await archives.runJob(
        buildArchiveCommand(
          op: ArchiveOp.create,
          source: '${disk.fs}big',
          dest: '${disk.fs}big.tar',
          format: ArchiveFormat.tar,
          extraFlags: ['--bwlimit', '5M'],
        ),
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      await c.read(jobsControllerProvider.notifier).stop(1);
      expect((await _over(c)).error, contains('not complete'));
    }, timeout: const Timeout.factor(3));
  });
}

class _RealHttp extends HttpOverrides {}

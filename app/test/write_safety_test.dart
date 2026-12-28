/// What a move replaces, a rename lands on, a delete leaves and an archive is
/// written over: none of it may be lost, or be left behind, without a word.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/replacement_check.dart';
import 'package:airclone/src/state/archive_command.dart';
import 'package:airclone/src/state/archive_service.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/delete_service.dart';
import 'package:airclone/src/state/disk_identity.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/in_browser.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/leftovers.dart';
import 'package:airclone/src/state/name_conflict.dart';
import 'package:airclone/src/state/places_apart.dart';
import 'package:airclone/src/state/scheduler_controller.dart';
import 'package:airclone/src/state/settings_controller.dart';
import 'package:airclone/src/state/set_aside.dart';
import 'package:airclone/src/state/task_run_gate.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone/src/ui/commands/archive_actions.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/delete_action.dart';
import 'package:airclone/src/ui/leftovers_dialog.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// A small disk in memory, `path: contents`. Its moves go wrong as the engine's
/// do: what is in the way is deleted first, and only then may the move fail.
///
/// All remotes are this one disk under several names, except those that have a
/// folder of their own on it (see [roots]).
class _Disk implements RcloneClient {
  _Disk(Map<String, String> files) : files = {...files};

  final Map<String, String> files;

  /// Files that cannot be moved or deleted.
  final locked = <String>{};
  bool moves = true;
  bool ignoresCase = false;

  /// The remotes, by fs, that take upper and lower case for the same.
  final caseless = <String>{};
  final roots = <String, String>{};

  /// The fs of one that shows nothing, because it has not looked again.
  String? stale;

  /// Empty folders that were made and not removed again.
  final dirs = <String>{};
  final _failed = <(String, String)>[];

  /// No room for a copy; what it was to replace goes with it.
  bool full = false;

  /// The engine's own names for remotes, by fs.
  final names = <String, String>{};

  /// What is set for a remote, by its name.
  final configs = <String, Map<String, String>>{};

  /// Which disk has the letter now. Null when that cannot be told.
  String? volume = 'one';

  /// What this engine has mounted, `drive: remote`.
  final mounts = <String, String>{};

  /// Runs right before a call is carried out, by method.
  final before = <String, void Function()>{};
  final calls = <(String, Map<String, dynamic>)>[];
  final _errors = <int, String?>{};
  final _outputs = <int, Map<String, dynamic>>{};

  /// Jobs that go on until they are stopped.
  bool holdJobs = false;

  /// What a held job does to the disk when it is stopped.
  void Function()? onStop;

  /// What the engine says about the files it has worked on.
  List<Map<String, Object?>>? worked;

  Iterable<Map<String, dynamic>> sent(String method) => [
    for (final (m, p) in calls)
      if (m == method) p,
  ];

  String _at(Object? fs, [Object? remote]) => [
    roots['$fs'.split(':').first] ?? '',
    '$fs'.replaceFirst(RegExp('^.*:'), ''),
    '${remote ?? ''}',
  ].join('/').split('/').where((p) => p.isNotEmpty).join('/');

  bool _isDir(String path) =>
      path.isEmpty ||
      dirs.contains(path) ||
      files.keys.any((f) => f.startsWith('$path/'));

  String? _moveFile(String from, String to, Map<String, dynamic> config) {
    if (!files.containsKey(from)) return 'object not found';
    // Sent over itself, and then deleted as the source.
    if (from == to) {
      files.remove(from);
      return null;
    }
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
      case 'sync/copy':
        final (from, to) = (_at(p['srcFs']), _at(p['dstFs']));
        for (final f in [...files.keys]) {
          if (!f.startsWith('$from/')) continue;
          final name = f.substring(from.length + 1);
          if (full) {
            files.remove('$to/$name');
            _failed.add((name, 'Insufficient Storage'));
          } else {
            files['$to/$name'] = files[f]!;
          }
        }
        return full ? 'Insufficient Storage' : null;
      case 'operations/mkdir':
        dirs.add(_at(p['fs'], p['remote']));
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
          if (config['BackupDir'] case final String dir) {
            if (f.startsWith('${_at(dir)}/')) continue;
          }
          error =
              _moveFile(f, _at(to, f.substring(from.length)), config) ?? error;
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
        if (dirs.remove(_at(p['fs'], p['remote']))) return null;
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
    if (p['_async'] == true &&
        const {'operations/list', 'operations/size'}.contains(method)) {
      final id = calls.length;
      _outputs[id] = await rpc(method, {...p}..remove('_async'));
      return {'jobid': id};
    }
    switch (method) {
      case 'operations/fsinfo':
        return {
          'Name': names['${p['fs']}'],
          'Features': {
            'Move': moves,
            'CaseInsensitive': ignoresCase || caseless.contains('${p['fs']}'),
          },
        };
      case 'config/listremotes':
        return {
          'remotes': [...configs.keys],
        };
      case 'config/get':
        return configs[p['name']] ?? {};
      case 'mount/listmounts':
        return {
          'mountPoints': [
            for (final MapEntry(key: at, value: fs) in mounts.entries)
              {'Fs': fs, 'MountPoint': at},
          ],
        };
      case 'core/transferred':
        return {
          'transferred': [
            ...?worked,
            for (final (name, why) in _failed) {'name': name, 'error': why},
          ],
        };
      case 'operations/stat':
        final path = _at(p['fs'], p['remote']);
        if (p['fs'] == stale) return {'item': null};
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
        if (p['fs'] == stale || !_isDir(folder)) {
          throw RcloneException(method, 'directory not found');
        }
        if ((p['opt'] as Map?)?['recurse'] == true) {
          return {
            'list': [
              for (final f in files.keys)
                if (f.startsWith('$folder/'))
                  {
                    'Name': f.split('/').last,
                    'Path': '${p['remote']}' == ''
                        ? f.substring(folder.length + 1)
                        : f,
                    'IsDir': false,
                    'Size': 1,
                  },
            ],
          };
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
        if (_outputs[id] case final Map<String, dynamic> out) {
          return {'finished': true, 'success': true, 'output': out};
        }
        if (!_errors.containsKey(id)) return {'finished': false};
        return {
          'finished': true,
          'success': _errors[id] == null,
          'error': _errors[id] ?? '',
        };
      case 'operations/size':
        final folder = _at(p['fs']);
        final inside = files.keys.where((f) => f.startsWith('$folder/'));
        return {'count': inside.length};
      case 'job/stop':
        onStop?.call();
        _errors.putIfAbsent(p['jobid'] as int, () => 'context canceled');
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
  void goAway() => state = const EngineUi(phase: EnginePhase.error);
}

const _gd = Remote(name: 'gd', type: 'drive', fs: 'gd:');
const _pc = Remote(name: 'pc', type: 'local', fs: 'C:/', isLocal: true);
const _box = Remote(name: 'box', type: 'box', fs: 'box:');

ProviderContainer _container(
  RcloneClient client, [
  List<Override> overrides = const [],
]) {
  final c = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _Engine(client)),
      if (client is _Disk)
        diskIdentityProvider.overrideWithValue(
          (path) async =>
              client.volume == null ? null : '${client.volume} $path',
        ),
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

/// One run of the app, for what it writes down about its transfers.
class _Run {
  _Run(Directory own) : _locks = _Locks(own) {
    store = LeftoverStore(baseDir: () async => own, locks: _locks);
    all.add(this);
  }
  static final all = <_Run>[];
  final _Locks _locks;
  late final LeftoverStore store;

  /// The system lets go of its locks then.
  Future<void> dies() async {
    for (final id in _locks.held) {
      await _locks.release(id);
    }
    _locks.held.clear();
  }
}

class _Found extends Leftovers {
  _Found(super.ref, this.all);
  final List<Leftover> all;
  @override
  Future<List<Leftover>> find() async => all;
}

class _NoNotes extends LeftoverStore {
  @override
  Future<void> end(String id) async {}
}

class _Locks extends TaskRunLocks {
  _Locks(Directory own) : super(baseDir: () async => own);
  final held = <String>[];
  @override
  Future<bool> tryAcquire(String taskId) async {
    final mine = await super.tryAcquire(taskId);
    if (mine) held.add(taskId);
    return mine;
  }
}

RcloneFile _file(String name, {bool dir = false}) =>
    RcloneFile(name: name, path: name, isDir: dir, size: 1);

/// An archive command that only takes notes.
class _Archives extends ArchiveService {
  _Archives(super.ref);
  final ran = <(String, bool)>[];
  @override
  Future<int> runJob(
    ArchiveCommand cmd, {
    bool replaces = false,
    ReplacementCheck? approval,
  }) async {
    ran.add((cmd.destLabel, replaces));
    return 0;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // A browser has no process number, and a move that replaces makes the list
  // before it starts: asking for the number there stopped the move.
  test('making the list of what was set aside asks for no process number', () {
    expect(
      () => LeftoverStore(processId: () => throw UnsupportedError('pid')),
      returnsNormally,
    );
  });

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

    group('Stop', () {
      Future<(ProviderContainer, JobsController)> started(
        _Disk disk, {
        JobType type = JobType.copy,
        bool replaces = false,
      }) async {
        disk.holdJobs = true;
        final c = _container(disk);
        await c
            .read(transferServiceProvider)
            .transfer(
              srcRemote: _box,
              srcPath: 'a/f',
              dstRemote: _gd,
              dstPath: 'b/f',
              type: type,
              replaces: replaces,
            );
        for (
          var i = 0;
          c.read(jobsControllerProvider).last.jobid == null;
          i++
        ) {
          if (i > 100) fail('The job did not start.');
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        return (c, c.read(jobsControllerProvider.notifier));
      }

      Map<String, Object?> part(int bytes) => {
        'name': 'a/f',
        'bytes': bytes,
        'size': 8,
        'what': 'transferring',
        'error': 'context canceled',
      };

      for (final type in [JobType.copy, JobType.move]) {
        test(
          '${type.name}: what the engine had done by then is done',
          () async {
            final disk = _Disk({'a/f': 'new text'});
            final (c, jobs) = await started(disk, type: type);
            // The app has not heard of it yet.
            disk.files['b/f'] = 'new text';
            if (type == JobType.move) disk.files.remove('a/f');
            disk._errors[c.read(jobsControllerProvider).last.jobid!] = null;
            await jobs.stop(c.read(jobsControllerProvider).last.id);
            await Future<void>.delayed(const Duration(milliseconds: 100));
            final job = c.read(jobsControllerProvider).last;
            expect(job.status, JobStatus.success, reason: job.error);
          },
        );
      }

      test('removes the part of a file that is left', () async {
        final disk = _Disk({'a/f': 'new text'});
        final (c, jobs) = await started(disk);
        disk
          ..onStop = (() => disk
            ..holdJobs = false
            ..files['b/f'] = 'new')
          ..worked = [part(4)];
        await jobs.stop(c.read(jobsControllerProvider).last.id);
        expect((await _over(c)).status, JobStatus.canceled);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(disk.files, {'a/f': 'new text'});
        expect((await _over(c)).status, JobStatus.canceled);
      });

      test('says so when that part cannot be removed', () async {
        final disk = _Disk({'a/f': 'new text'})..locked.add('b/f');
        final (c, jobs) = await started(disk);
        disk
          ..onStop = (() => disk
            ..holdJobs = false
            ..files['b/f'] = 'new')
          ..worked = [part(4)];
        await jobs.stop(c.read(jobsControllerProvider).last.id);
        await Future<void>.delayed(const Duration(seconds: 17));
        final job = c.read(jobsControllerProvider).last;
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('Only a part of f'));
      });

      test('and goes on trying while the server is busy with it', () async {
        final disk = _Disk({'a/f': 'new text'});
        final (c, jobs) = await started(disk);
        disk
          ..onStop = (() => disk
            ..holdJobs = false
            ..files['b/f'] = 'new')
          ..worked = [part(4)]
          ..before['operations/deletefile'] = () {
            throw RcloneException('operations/deletefile', '423 Locked');
          };
        await jobs.stop(c.read(jobsControllerProvider).last.id);
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(disk.files, {'a/f': 'new text'});
        expect((await _over(c)).status, JobStatus.canceled);
      });

      test('leaves alone what it has not written', () async {
        for (final (there, sent) in [
          ('other', 4), // More than was sent.
          ('new text', 8), // All of it.
          ('old', 0), // Nothing was sent.
        ]) {
          final disk = _Disk({'a/f': 'new text'});
          final (c, jobs) = await started(disk);
          disk
            ..onStop = (() => disk.files['b/f'] = there)
            ..worked = [part(sent)];
          await jobs.stop(c.read(jobsControllerProvider).last.id);
          await Future<void>.delayed(const Duration(milliseconds: 100));
          expect(disk.files['b/f'], there);
        }
        // The old file, which is there as before.
        final disk = _Disk({'a/f': 'new text', 'b/f': 'old'});
        final (c, jobs) = await started(disk, replaces: true);
        disk.worked = [part(4)];
        await jobs.stop(c.read(jobsControllerProvider).last.id);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(disk.files['b/f'], 'old');
        expect((await _over(c)).status, JobStatus.canceled);
      });

      test('another one waits until the part is gone', () async {
        final disk = _Disk({'a/f': 'new text'});
        final (c, jobs) = await started(disk);
        disk
          ..onStop = (() => disk
            ..holdJobs = false
            ..files['b/f'] = 'new')
          ..worked = [part(4)];
        final id = c.read(jobsControllerProvider).last.id;
        await jobs.stop(id);
        disk.holdJobs = false;
        final before = disk.sent('operations/copyfile').length;
        await c.read(transferServiceProvider).retry(id);
        while (disk.sent('operations/copyfile').length == before) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(disk.files, {'a/f': 'new text'});
      });
    });

    test('a move whose originals stay says that there are copies', () async {
      final disk = _Disk({'a/f': 'new text'})
        ..locked.add('a/f')
        ..worked = [
          {'name': 'a/f', 'bytes': 8, 'what': 'transferring', 'error': ''},
          {
            'name': 'a/f',
            'bytes': 0,
            'what': 'deleting',
            'error': '405 Method Not Allowed',
          },
        ];
      final job = await _move(
        _container(disk),
        'a/f',
        'b/f',
        src: _box,
        replaces: false,
      );
      expect(job.status, JobStatus.failed);
      expect(job.error, startsWith('405 Method Not Allowed'));
      expect(job.error, contains('now in both places'));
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

    test('when the engine goes away, it says where the old ones are', () async {
      final disk = _Disk({'a/d/1': 'new', 'b/d/1': 'old'})..holdJobs = true;
      final c = _container(disk);
      final service = c.read(transferServiceProvider);
      await service.transfer(
        srcRemote: _gd,
        srcPath: 'a/d',
        dstRemote: _gd,
        dstPath: 'b/d',
        type: JobType.move,
        replaces: true,
      );
      await service.transferAdvancedRaw(
        srcFs: 'gd:a/d',
        dstFs: 'gd:b',
        srcLabel: '',
        dstLabel: '',
        options: const TransferOptions(mode: TransferMode.move),
      );
      Iterable<Map<String, dynamic>> sent() => disk.sent('sync/move');
      while (sent().length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      (c.read(engineControllerProvider.notifier) as _Engine).goAway();
      await Future<void>.delayed(Duration.zero);
      final jobs = c.read(jobsControllerProvider);
      expect(jobs, hasLength(2));
      for (final job in jobs) {
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('it is in "'));
        expect(job.error, contains('airclone-old-'));
      }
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

  group('in a browser', () {
    ProviderContainer browser(_Disk disk) =>
        _container(disk, [inBrowserProvider.overrideWithValue(true)]);
    const changes = [
      'operations/movefile',
      'operations/copyfile',
      'operations/mkdir',
      'operations/deletefile',
      'sync/move',
      'sync/copy',
    ];

    test('a move that would replace a file or folder is refused', () async {
      for (final (from, to) in [('a/f', 'b/f'), ('a/d', 'b/d')]) {
        final files = {'a/f': 'new', 'b/f': 'old', 'a/d/x': '1', 'b/d/x': '2'};
        final disk = _Disk(files);
        final job = await _move(browser(disk), from, to);
        expect(job.status, JobStatus.failed, reason: from);
        expect(job.error, contains('the Web UI cannot replace files'));
        expect(disk.files, files, reason: from);
        expect(changes.expand(disk.sent), isEmpty, reason: from);
      }
    });

    test('and so is a move with options into a folder with files', () async {
      final files = {'a/d/x': '1', 'b/d/x': '2'};
      final disk = _Disk(files);
      final c = browser(disk);
      await c
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: 'gd:a/d',
            dstFs: 'gd:b/d',
            srcLabel: '',
            dstLabel: '',
            options: const TransferOptions(mode: TransferMode.move),
          );
      final job = await _over(c);
      expect(job.error, contains('the Web UI cannot replace files'));
      expect(disk.files, files);
      expect(changes.expand(disk.sent), isEmpty);
    });

    test('a move to a free name and a replacing copy still work', () async {
      final disk = _Disk({'a/f': 'new', 'a/g': 'moved', 'b/f': 'old'});
      final c = browser(disk);
      final moved = await _move(c, 'a/g', 'b/g', replaces: false);
      expect(moved.status, JobStatus.success, reason: moved.error);
      final copied = await _move(c, 'a/f', 'b/f', type: JobType.copy);
      expect(copied.status, JobStatus.success, reason: copied.error);
      expect(disk.files, {'a/f': 'new', 'b/f': 'old', 'b/g': 'moved'});
      // This fake writes nothing for a copy: the call is what was asked.
      expect(disk.sent('operations/copyfile').single['dstRemote'], 'b/f');
    });

    test('elsewhere the same move replaces', () async {
      final disk = _Disk({'a/f': 'new', 'b/f': 'old'});
      final job = await _move(_container(disk), 'a/f', 'b/f');
      expect(job.status, JobStatus.success, reason: job.error);
      expect(disk.files, {'b/f': 'new'});
    });
  });

  group('a move with options', () {
    Future<Job> run(
      ProviderContainer c,
      String from,
      String to, {
      TransferOptions options = const TransferOptions(mode: TransferMode.move),
    }) async {
      await c
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: from,
            dstFs: to,
            srcLabel: from,
            dstLabel: to,
            options: options,
          );
      return _over(c);
    }

    test('what it replaces is back when the new one stays away', () async {
      final before = {'a/1': 'new', 'a/2': 'new', '1': 'old 1', '2': 'old 2'};
      final disk = _Disk(before)..locked.add('a/1');
      // The destination is the whole remote.
      final job = await run(_container(disk), 'gd:a', 'gd:');
      expect(job.error, 'in use');
      expect(disk.files, {'a/1': 'new', '1': 'old 1', '2': 'new'});
      final call = disk.sent('sync/move').first;
      final kept = '${(call['_config'] as Map)['BackupDir']}';
      expect(kept, startsWith('gd:airclone-old-'));
      expect(call['_filter'], {
        'FilterRule': ['- /${kept.substring(3)}**'],
      });
    });

    test('nothing is left over when it works, alike or not', () async {
      final disk = _Disk({'a/1': 'new', 'b/1': 'old', 'b/2': 'other'});
      final job = await run(_container(disk), 'gd:a', 'gd:b');
      expect(job.status, JobStatus.success, reason: job.error);
      expect(disk.files, {'b/1': 'new', 'b/2': 'other'});
    });

    test('costs nothing where nothing is there yet', () async {
      final disk = _Disk({'a/1': 'new'});
      await run(_container(disk), 'gd:a', 'gd:b');
      final call = disk.sent('sync/move').single;
      expect(call['_config'], {'IgnoreTimes': true});
      expect(call['_filter'], isNull);
    });

    test('a run is recorded when the old file is back, not before', () async {
      final disk = _Disk({'a/1': 'new', 'b/1': 'old 1'})..locked.add('a/1');
      final c = _container(disk);
      final tasks = c.read(tasksProvider.notifier);
      final id = await c
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: 'gd:a',
            dstFs: 'gd:b',
            srcLabel: 'a',
            dstLabel: 'b',
            options: const TransferOptions(mode: TransferMode.move),
          );
      await recordRunOutcome(
        readClient: () => disk,
        tasks: tasks,
        readJobs: () => c.read(jobsControllerProvider),
        taskId: 't',
        jobId: id,
        over: c.read(jobsControllerProvider.notifier).endOf(id),
        pollInterval: const Duration(milliseconds: 5),
      );
      expect(disk.files, {'a/1': 'new', 'b/1': 'old 1'});
    });

    test('Stop puts it back too', () async {
      final disk = _Disk({'a/1': 'new', 'b/1': 'old 1'})..holdJobs = true;
      disk.onStop = () {
        final dir =
            (disk.sent('sync/move').first['_config'] as Map)['BackupDir'];
        disk.files['${'$dir'.substring(3)}1'] = disk.files.remove('b/1')!;
        disk.holdJobs = false;
      };
      final c = _container(disk);
      final over = run(c, 'gd:a', 'gd:b');
      addTearDown(() {
        final config = disk.sent('sync/move').first['_config'] as Map;
        expect('${config['BackupDir']}', startsWith('gd:b/airclone-old-'));
      });
      while (disk.sent('sync/move').isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(Duration.zero);
      await c.read(jobsControllerProvider.notifier).stop(0);
      expect((await over).status, JobStatus.canceled);
      expect(disk.files, {'a/1': 'new', 'b/1': 'old 1'});
    });

    test(
      'with "Skip newer files", what is there stays, on both sides',
      () async {
        final disk = _Disk({'a/1': 'older', 'a/2': 'x', 'b/1': 'newer'});
        const options = TransferOptions(
          mode: TransferMode.move,
          skipNewer: true,
        );
        final job = await run(
          _container(disk),
          'gd:a',
          'gd:b',
          options: options,
        );
        expect(job.error, contains('still in the source (1)'));
        expect(disk.files, {'a/1': 'older', 'b/1': 'newer', 'b/2': 'x'});
      },
    );

    test('its rules come after the one for what is kept', () {
      Map<String, dynamic>? rules({
        List<String> inc = const [],
        List<String> exc = const [],
        List<String> all = const [],
      }) => filterLeavingOut(
        filterBlock(
          TransferOptions(includes: inc, excludes: exc, filters: all),
        ),
        'k',
      );
      expect(rules(), {
        'FilterRule': ['- /k/**'],
      });
      expect(rules(inc: ['*.a'], exc: ['b'], all: ['+ c']), {
        'FilterRule': ['- /k/**', '+ *.a', '- b', '+ c', '- /**'],
      });
      expect(rules(exc: ['b'], all: ['- c', '!', '+ d']), {
        'FilterRule': ['- /k/**', '+ d'],
      });
    });
  });

  group('one thing under two names', () {
    test('a file is not moved or copied onto itself', () async {
      for (final type in [JobType.move, JobType.copy]) {
        final disk = _Disk({'a/f': 'mine'});
        final job = await _move(
          _container(disk),
          'a/f',
          'a/f',
          dst: _box,
          type: type,
        );
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('the same file under two names'));
        expect(disk.files, {'a/f': 'mine'});
        expect(disk.dirs, isEmpty);
        expect(disk.sent('operations/${type.name}file'), isEmpty);
      }
    });

    test('nor a folder, also as a task', () async {
      final disk = _Disk({'a/d/f': 'mine'});
      final c = _container(disk);
      expect(
        (await _move(c, 'a/d', 'a/d', dst: _box)).error,
        contains('the same folder under two names'),
      );
      await c
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: 'gd:a/d',
            dstFs: 'box:a/d',
            srcLabel: '',
            dstLabel: '',
            options: const TransferOptions(mode: TransferMode.move),
          );
      expect((await _over(c)).error, contains('the same folder'));
      expect(disk.files, {'a/d/f': 'mine'});
    });

    test('nor a folder into itself', () async {
      final disk = _Disk({'a/d/f': 'mine', 'a/d/e/g': 'mine'})
        // It starts further down.
        ..roots['sub'] = 'a/';
      const sub = Remote(name: 'sub', type: 'x', fs: 'sub:');
      for (final (dst, path) in [
        (_box, 'a/d/d'),
        (_box, 'a/d/e/d'),
        (sub, 'd/e/d'),
      ]) {
        final job = await _move(
          _container(disk),
          'a/d',
          path,
          dst: dst,
          replaces: false,
        );
        expect(job.error, contains('inside the folder itself'), reason: path);
        expect(disk.sent('sync/move'), isEmpty);
      }
    });

    test('two that only look alike are two', () async {
      final disk = _Disk({'a/f': 'new', 'far/a/f': 'old'})
        ..roots['box'] = 'far/';
      final c = _container(disk);
      final job = await _move(c, 'a/f', 'a/f', dst: _box);
      expect(job.status, JobStatus.success, reason: job.error);
      expect(disk.files, {'far/a/f': 'new'});
      expect(disk.dirs, isEmpty);
    });

    test('most are not asked about', () async {
      final disk = _Disk({'a/f': 'new', 'far/b/f': 'older', 'far/x': ''})
        ..roots['box'] = 'far/';
      final c = _container(disk);
      await _move(c, 'a/f', 'b/f', dst: _box, type: JobType.copy);
      await _move(c, 'a/f', 'c/f', dst: _box, replaces: false);
      expect(disk.sent('operations/mkdir'), isEmpty);
    });

    test('a server that does not show it yet is not believed', () async {
      for (final type in [JobType.move, JobType.copy]) {
        for (final path in ['a/f', 'a/d']) {
          final disk = _Disk({'a/f': 'mine', 'a/d/1': 'mine'})..stale = 'box:';
          final job = await _move(
            _container(disk),
            path,
            path,
            dst: _box,
            type: type,
            replaces: false,
          );
          expect(job.error, contains('under two names'));
          expect(disk.files, {'a/f': 'mine', 'a/d/1': 'mine'});
        }
      }
    });

    test('every kind of task looks, but not every night', () async {
      Future<Job> run(
        ProviderContainer c,
        TransferMode mode, [
        String to = 'box:a',
      ]) async {
        await c
            .read(transferServiceProvider)
            .transferAdvancedRaw(
              srcFs: 'gd:a',
              dstFs: to,
              srcLabel: '',
              dstLabel: '',
              options: TransferOptions(mode: mode),
            );
        return _over(c);
      }

      for (final mode in TransferMode.values) {
        final disk = _Disk({'a/f': 'mine'});
        final job = await run(_container(disk), mode);
        expect(job.error, contains('the same folder'), reason: mode.name);
        expect(disk.files, {'a/f': 'mine'});
        final into = await run(_container(disk), mode, 'box:a/b');
        expect(into.error, contains('inside the folder itself'));
      }
      for (final (mode, times) in [
        (TransferMode.copy, 1),
        (TransferMode.move, 1),
      ]) {
        SharedPreferences.setMockInitialValues({});
        final disk = _Disk({'a/f': 'mine', 'far/a/f': 'same'})
          ..roots['box'] = 'far/';
        var asked = 0;
        for (var night = 1; night <= 2; night++) {
          disk.files.addAll({'a/f': 'mine'});
          final before = disk.sent('operations/mkdir').length;
          // Another run of the app each time.
          final job = await run(_container(disk), mode);
          expect(job.status, JobStatus.success, reason: job.error);
          if (disk.sent('operations/mkdir').length > before) asked++;
        }
        expect(asked, times, reason: mode.name);
        expect(disk.dirs, isEmpty);
      }
    });

    /// A file from [src] to the same name on [_box], where there is another one.
    /// Returns where folders were made to find out whether the two are one.
    Future<List<Object?>> marks(
      _Disk disk, {
      Remote src = _pc,
      JobType type = JobType.copy,
    }) async {
      final before = disk.sent('operations/mkdir').length;
      // Another run of the app each time.
      final job = await _move(
        _container(disk),
        'Documents/f',
        'Documents/f',
        src: src,
        dst: _box,
        type: type,
      );
      expect(job.status, JobStatus.success, reason: job.error);
      expect(disk.dirs, isEmpty);
      return [
        for (final p in disk.sent('operations/mkdir').skip(before))
          '${p['fs']}'.split(':').first,
      ];
    }

    _Disk alike() =>
        _Disk({'pc/Documents/f': 'mine', 'far/Documents/f': 'mine'})
          ..roots.addAll({'C': 'pc/', 'gd': 'pc/', 'box': 'far/'});

    test(
      'nothing is made in a cloud when a disk is on the other side',
      () async {
        for (final type in [JobType.copy, JobType.move]) {
          final disk = alike()..configs['box'] = {'type': 'onedrive'};
          expect(await marks(disk, type: type), ['C']);
        }
        // A disk that is one with it is still found out.
        final one = _Disk({'Documents/f': 'mine'})
          ..configs['box'] = {'type': 'onedrive'};
        final job = await _move(
          _container(one),
          'Documents/f',
          'Documents/f',
          src: _pc,
          dst: _box,
        );
        expect(job.error, contains('under two names'));
        expect(one.files, {'Documents/f': 'mine'});
      },
    );

    test('a server is asked after the disk, until it is edited', () async {
      final disk = alike()..configs['box'] = {'type': 'sftp', 'host': 'one'};
      expect(await marks(disk), ['C', 'box']);
      // It is always asked: that leaves no trace online.
      expect(await marks(disk), ['C']);
      for (final another in ['two', null, null]) {
        disk.volume = another;
        expect(await marks(disk), ['C', 'box'], reason: 'disk $another');
      }
      disk.volume = 'one';
      expect(await marks(disk), ['C']);
      disk.configs['box'] = {'type': 'sftp', 'host': 'two'};
      expect(await marks(disk), ['C', 'box']);
    });

    test('between clouds one is asked once, two kinds never', () async {
      final disk = alike()
        ..configs.addAll({
          'gd': {'type': 'drive', 'token': 'a'},
          'box': {'type': 'onedrive'},
        });
      expect(await marks(disk, src: _gd), isEmpty);
      disk.configs['box'] = {'type': 'drive'};
      expect(await marks(disk, src: _gd), ['box']);
      disk.configs['gd']!['token'] = 'the next hour';
      expect(await marks(disk, src: _gd), isEmpty);
    });

    test('what a remote leads to is part of what is kept', () async {
      // A move between them would send the files over themselves.
      for (final wrap in [
        {'type': 'chunker', 'remote': 'nas:Documents'},
        {'type': 'union', 'upstreams': 'other:x "nas:My Documents:ro"'},
        {'type': 'combine', 'upstreams': 'x=other: y=nas:'},
        {'type': 'alias', 'remote': 'inner:'},
      ]) {
        final disk = alike()
          ..configs.addAll({
            'gd': wrap,
            'inner': {'type': 'union', 'upstreams': 'nas:a other:b'},
            'nas': {'type': 'sftp', 'host': 'one'},
            'box': {'type': 'sftp', 'host': 'two'},
          });
        expect(await marks(disk, src: _gd), isNotEmpty);
        expect(await marks(disk, src: _gd), isEmpty, reason: 'kept');
        disk.configs['nas']!['host'] = 'two';
        expect(await marks(disk, src: _gd), isNotEmpty, reason: '$wrap');
      }
    });

    test('for a folder one mark online is enough', () async {
      final disk = alike()
        ..configs['box'] = {'type': 'webdav', 'vendor': 'nextcloud'};
      final job = await _move(
        _container(disk),
        'Documents',
        'Documents',
        src: _pc,
        dst: _box,
        type: JobType.copy,
      );
      expect(job.status, JobStatus.success, reason: job.error);
      expect(
        [for (final p in disk.sent('operations/mkdir')) '${p['fs']}'],
        ['C:/', 'box:'],
      );
    });

    test('signing in to another account asks again', () async {
      String token(String lasting, String hour) =>
          jsonEncode({'access_token': hour, 'refresh_token': lasting});
      final disk = alike()
        ..configs.addAll({
          'gd': {'type': 'drive', 'token': token('one', '1 pm')},
          'box': {'type': 'drive', 'token': token('two', '1 pm')},
        });
      expect(await marks(disk, src: _gd), ['box']);
      disk.configs['gd']!['token'] = token('one', '2 pm');
      expect(await marks(disk, src: _gd), isEmpty);
      disk.configs['gd']!['token'] = token('two', '3 pm');
      expect(await marks(disk, src: _gd), ['box']);
      // With some services the token does not tell.
      expect(await marks(disk, src: _gd), isEmpty);
      await PlacesApart.forget();
      expect(await marks(disk, src: _gd), ['box']);
    });

    test('an edit counts at once, also within the same minute', () async {
      final disk = alike()
        ..configs.addAll({
          'gd': {'type': 'sftp', 'host': 'one'},
          'box': {'type': 'sftp', 'host': 'two'},
        });
      final c = _container(disk);
      Future<Job> copy() =>
          _move(c, 'Documents/f', 'Documents/f', dst: _box, type: JobType.copy);
      expect((await copy()).status, JobStatus.success);
      disk.configs['box']!['host'] = 'one';
      disk.roots['box'] = 'pc/';
      expect((await copy()).error, contains('under two names'));
    });

    test('a drive that is mounted here is what it was mounted from', () async {
      final disk = alike()
        ..configs.addAll({
          'box': {'type': 'onedrive'},
          'gd': {'type': 'drive'},
        })
        ..mounts['C:'] = 'gd:';
      expect(await marks(disk), isEmpty);
      final one = _Disk({'Documents/f': 'mine'})..mounts['C:'] = 'box:';
      final job = await _move(
        _container(one),
        'Documents/f',
        'Documents/f',
        src: _pc,
        dst: _box,
      );
      expect(job.error, contains('under two names'));
      expect(one.sent('operations/mkdir'), isEmpty);
    });
  });

  group('what a run that was cut off has left', () {
    late Directory own;
    setUp(() => own = Directory.systemTemp.createTempSync('airclone-left'));
    tearDown(() async {
      for (final run in _Run.all) {
        await run.dies();
      }
      _Run.all.clear();
      own.deleteSync(recursive: true);
    });

    (ProviderContainer, _Run) start(_Disk disk) {
      final run = _Run(own);
      return (
        _container(disk, [leftoverStoreProvider.overrideWithValue(run.store)]),
        run,
      );
    }

    /// Moves `a/d` over `b/d`, and ends the app when the engine has set one old
    /// file aside and moved another one.
    Future<_Run> cutOff(_Disk disk, {bool asTask = false}) async {
      final (c, run) = start(disk..holdJobs = true);
      final service = c.read(transferServiceProvider);
      if (asTask) {
        await service.transferAdvancedRaw(
          srcFs: 'gd:a/d',
          dstFs: 'gd:b/d',
          srcLabel: '',
          dstLabel: '',
          options: const TransferOptions(mode: TransferMode.move),
        );
      } else {
        await service.transfer(
          srcRemote: _gd,
          srcPath: 'a/d',
          dstRemote: _gd,
          dstPath: 'b/d',
          type: JobType.move,
          replaces: true,
        );
      }
      for (var i = 0; i < 100 && disk.sent('sync/move').isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final dir = disk._at(
        (disk.sent('sync/move').single['_config'] as Map)['BackupDir'],
      );
      disk.files
        ..['$dir/1'] = disk.files.remove('b/d/1')!
        ..['$dir/2'] = disk.files.remove('b/d/2')!
        ..['b/d/2'] = disk.files.remove('a/d/2')!;
      disk.holdJobs = false;
      return run;
    }

    const files = {
      'a/d/1': 'new 1',
      'a/d/2': 'new 2',
      'b/d/1': 'old 1',
      'b/d/2': 'old 2',
    };

    test('is offered when that run is over, and not before', () async {
      for (final asTask in [false, true]) {
        final disk = _Disk(files);
        final run = await cutOff(disk, asTask: asTask);
        final before = {...disk.files};
        final (c, _) = start(disk);
        final left = c.read(leftoversProvider);
        expect(await left.find(), isEmpty, reason: 'it may still be at work');
        await run.dies();
        final found = await left.find();
        expect(found.single.place, 'gd:b/d');
        expect(leftoverLabel(found.single.old!), 'Old files kept by Airclone');
        expect(disk.files, before, reason: 'nothing happens by itself');
        // A third one does not offer the same.
        expect(await start(disk).$1.read(leftoversProvider).find(), isEmpty);

        final rest = await left.putBack(found.single);
        expect(disk.files, {
          'a/d/1': 'new 1',
          'b/d/1': 'old 1',
          'b/d/2': 'new 2',
          // It was replaced, and is not deleted without a word.
          '${disk._at(rest!.fs, rest.old)}/2': 'old 2',
        });
        expect(await left.remove(rest), isNull);
        expect(disk.files, {
          'a/d/1': 'new 1',
          'b/d/1': 'old 1',
          'b/d/2': 'new 2',
        });
        expect(Directory('${own.path}/leftovers').listSync(), isEmpty);
      }
    });

    test('a file, and an archive that is not complete', () async {
      for (final (kind, there, after) in [
        (LeftoverKind.file, null, {'b/f': 'old'}),
        (LeftoverKind.file, 'new', {'b/f': 'new', 'b/f.x': 'old'}),
        (LeftoverKind.archive, 'par', {'b/f': 'old'}),
      ]) {
        final old = SetAside(_Disk({}), 'gd:', 'b/f', SetAside.tagFor(1)).aside;
        final disk = _Disk({old: 'old', 'b/f': ?there});
        final run = _Run(own);
        await run.store.begin(
          't1',
          kind: kind,
          fs: 'gd:',
          path: 'b/f',
          old: old,
        );
        await run.dies();
        final left = start(disk).$1.read(leftoversProvider);
        final rest = await left.putBack((await left.find()).single);
        expect(
          disk.files.map((k, v) => MapEntry(k == old ? 'b/f.x' : k, v)),
          after,
        );
        if (rest != null) await left.remove(rest);
        expect(disk.files.keys, ['b/f']);
      }
    });

    test(
      'nothing is written down when it is over, or could be secret',
      () async {
        final disk = _Disk(files);
        final (c, run) = start(disk);
        expect((await _move(c, 'a/d', 'b/d')).status, JobStatus.success);
        expect(Directory('${own.path}/leftovers').listSync(), isEmpty);
        await run.store.begin(
          't2',
          kind: LeftoverKind.folder,
          fs: ":sftp,pass='secret':",
          path: 'b',
          old: 'airclone-old-abcdefgh1',
        );
        expect(Directory('${own.path}/leftovers').listSync(), isEmpty);
      },
    );

    test('what cannot be reached now is asked about another time', () async {
      final disk = _Disk(files);
      final run = await cutOff(disk);
      await run.dies();
      disk.stale = 'gd:';
      final (c, later) = start(disk);
      expect(await c.read(leftoversProvider).find(), isEmpty);
      await later.dies();
      disk.stale = null;
      final again = start(disk).$1.read(leftoversProvider);
      expect(await again.find(), hasLength(1));
    });

    test('a list that names other files is not followed', () async {
      final run = _Run(own);
      await run.store.begin(
        't3',
        kind: LeftoverKind.folder,
        fs: 'gd:',
        path: 'b',
        old: 'a/d',
      );
      await run.dies();
      final left = start(_Disk(files)).$1.read(leftoversProvider);
      expect(await left.find(), isEmpty);
    });

    testWidgets('the question says what each button does', (tester) async {
      const old = 'b/airclone-old-abcdefgh1';
      final disk = _Disk({'$old/1': 'old', 'b/d/2': 'new'});
      final l = Leftover(
        id: 'x',
        session: 's',
        at: DateTime(2026, 12, 22, 9),
        kind: LeftoverKind.folder,
        fs: 'gd:',
        path: 'b/d',
        old: old,
      );
      final c = _container(disk, [
        leftoverStoreProvider.overrideWithValue(_NoNotes()),
      ]);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: LeftoversDialog([l]),
          ),
        ),
      );
      expect(find.text('gd:b/d'), findsOneWidget);
      expect(find.textContaining('deletes the old files for good'), findsOne);
      expect(find.text('Remove the leftovers'), findsOne);
      expect(disk.files, hasLength(2));
      await tester.tap(find.text('Put the old files back'));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Done. The old files are back.'), findsOne);
      expect(find.text('Close'), findsOne);
      expect(disk.files, {'b/d/1': 'old', 'b/d/2': 'new'});
    });
  });

  testWidgets('the question comes once, when the engine runs', (tester) async {
    final l = Leftover(
      id: 'x',
      session: 's',
      at: DateTime(2026, 12, 22, 9),
      kind: LeftoverKind.extract,
      fs: 'gd:b',
      path: '',
      unpacked: 'airclone-extract-abcdefgh1',
    );
    final c = _container(_Disk({}), [
      leftoversProvider.overrideWith((ref) => _Found(ref, [l])),
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const LeftoversGate(child: Scaffold()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A transfer was cut off'), findsOne);
    expect(find.text('Put the old files back'), findsNothing);
    await tester.tap(find.text('Ask again at the next start'));
    await tester.pumpAndSettle();
    expect(find.text('A transfer was cut off'), findsNothing);
  });

  test('renames on one Windows drive are done one at a time', () async {
    Future<Map<dynamic, dynamic>> config(
      String to, [
      TransferOptions options = const TransferOptions(mode: TransferMode.move),
    ]) async {
      final disk = _Disk({'a/f': 'new', 'b/f': 'old'});
      final c = _container(disk);
      await c
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: 'C:/a',
            dstFs: to,
            srcLabel: '',
            dstLabel: '',
            options: options,
          );
      expect((await _over(c)).status, JobStatus.success);
      return disk.sent('sync/move').first['_config'] as Map;
    }

    expect(await config('C:/b'), containsPair('Transfers', 1));
    expect(await config('C:/b'), containsPair('Checkers', 1));
    expect(await config('D:/b'), isNot(contains('Transfers')));
    const own = TransferOptions(mode: TransferMode.move, transfers: 7);
    expect(await config('C:/b', own), containsPair('Transfers', 7));
  });

  group('two transfers to one name', () {
    Future<void> second(
      _Disk disk, {
      required Remote to,
      required bool waits,
      String path = 'b/f',
    }) async {
      disk.holdJobs = true;
      final c = _container(disk);
      final service = c.read(transferServiceProvider);
      Future<void> send(String from, Remote dst, String path) =>
          service.transfer(
            srcRemote: _gd,
            srcPath: from,
            dstRemote: dst,
            dstPath: path,
            type: JobType.move,
          );
      await send('a/f', _gd, 'b/f');
      await send('c/f', to, path);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(disk.sent('operations/movefile'), hasLength(waits ? 1 : 2));
      if (!waits) return;
      disk.holdJobs = false;
      c.read(jobsControllerProvider.notifier).markDone(0, JobStatus.success);
      disk.files['b/f'] = disk.files.remove('a/f')!;
      expect((await _over(c)).error, contains('It was not replaced'));
      expect(disk.files['b/f'], 'one');
      expect(disk.files['c/f'], 'two');
    }

    _Disk disk() => _Disk({'a/f': 'one', 'c/f': 'two', 'b/x': '', 'e/y': ''});

    test('the second waits, and does not go over the first', () async {
      await second(disk(), to: _gd, waits: true);
    });
    test('also under another name of the remote', () async {
      await second(disk(), to: _box, waits: true);
    });
    test('others do not wait', () async {
      await second(disk(), to: _gd, waits: false, path: 'b/g');
      await second(disk(), to: _box, waits: false, path: 'e/f');
    });
  });

  group('a full destination', () {
    test(
      'a file: says that both are missing, and where the new one is',
      () async {
        final disk = _Disk({'a/f': 'new', 'b/f': 'old one'})..full = true;
        final job = await _move(
          _container(disk),
          'a/f',
          'b/f',
          type: JobType.copy,
        );
        expect(job.error, endsWith('The new one is still at gd:a/f.'));
      },
    );

    test('a folder, and one with options', () async {
      final disk = _Disk({
        for (var i = 0; i < 5; i++) ...{'a/d/$i': 'new', 'b/d/$i': 'old'},
      })..full = true;
      final c = _container(disk);
      const says =
          'neither a new nor an old file of this name: 0, 1, 2 and 2 more. The '
          'new ones are still in gd:a/d.';
      final job = await _move(c, 'a/d', 'b/d', type: JobType.copy);
      expect(job.error, contains(says));
      await c
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: 'gd:a/d',
            dstFs: 'gd:b/d',
            srcLabel: 'gd:a/d',
            dstLabel: 'gd:b/d',
            options: const TransferOptions(),
          );
      expect((await _over(c)).error, contains(says));
      // The new ones went as well.
      disk.before['core/transferred'] = disk.files.clear;
      final gone = await _move(c, 'a/d', 'b/d', type: JobType.copy);
      expect(gone.error, contains('neither a new nor an old file'));
      expect(gone.error, isNot(contains('still in')));
    });
  });

  test('names that differ in case only are told', () async {
    final disk = _Disk({'a/d/A.txt': '1', 'a/d/a.txt': '2', 'a/d/b': '3'})
      ..roots['box'] = 'far/'
      ..caseless.add('box:');
    final c = _container(disk);
    final job = await _move(
      c,
      'a/d',
      'd',
      dst: _box,
      type: JobType.copy,
      replaces: false,
    );
    expect(job.error, contains('only one of these arrived: A.txt, a.txt.'));
    // Nobody looks where it cannot happen.
    disk.calls.clear();
    await _move(c, 'a/d', 'e/d', type: JobType.copy, replaces: false);
    expect(
      disk.sent('operations/list').where((p) => p['_async'] == true),
      isEmpty,
    );
    expect(namesAlike(['d/X', 'd/X/1', 'd/x', 'd/x/1', 'd/y'], below: 'd'), [
      'X',
      'x',
    ]);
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
      expect(names.last, 'b');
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
class _Rcd implements RcloneClient, ObjectUploader {
  _Rcd(this.port);
  final int port;
  int? freeSpaceForTest;
  final _http = HttpClient();

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/about' && freeSpaceForTest != null) {
      return {'free': freeSpaceForTest};
    }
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
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    final (:folder, :name) = splitPlace(remote);
    final query = Uri(queryParameters: {'fs': fs, 'remote': folder}).query;
    final req = await _http.post(
      '127.0.0.1',
      port,
      'operations/uploadfile?$query',
    );
    req.headers.set('content-type', 'multipart/form-data; boundary=x');
    req.write(
      '--x\r\nContent-Disposition: form-data; name="file"; '
      'filename="$name"\r\n\r\n',
    );
    await req.addStream(bytes);
    req.write('\r\n--x--\r\n');
    final res = await req.close();
    await res.drain<void>();
    if (res.statusCode != 200) {
      throw RcloneException('operations/uploadfile', '${res.statusCode}');
    }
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

  // These are the saved ones.
  @override
  Future<void> ensureLoaded() async {}
}

/// A WebDAV server with no room: it drops the old file with the new one.
Future<HttpServer> _fullServer(Map<String, String> files) async {
  final server = await HttpServer.bind('127.0.0.1', 0);
  String entry(String path, {int? size}) =>
      '<D:response><D:href>/$path</D:href><D:propstat><D:prop>'
      '${size == null ? '<D:resourcetype><D:collection/></D:resourcetype>' : '<D:resourcetype/><D:getcontentlength>$size</D:getcontentlength>'}'
      '<D:getlastmodified>Mon, 01 Jan 2024 00:00:00 GMT</D:getlastmodified>'
      '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>';
  server.listen((req) async {
    final path = req.uri.pathSegments.where((p) => p.isNotEmpty).join('/');
    final res = req.response;
    await req.drain<void>();
    final inside = files.keys.where(
      (f) => path.isEmpty || f.startsWith('$path/'),
    );
    if (req.method == 'PUT') {
      files.remove(path);
      res.statusCode = 507;
    } else if (req.method == 'DELETE') {
      res.statusCode = files.remove(path) == null ? 404 : 204;
    } else if (req.method == 'MKCOL') {
      res.statusCode = 405;
    } else if (files[path] == null && inside.isEmpty && path.isNotEmpty) {
      res.statusCode = 404;
    } else {
      final cut = path.isEmpty ? 0 : path.length + 1;
      final names = {for (final f in inside) f.substring(cut).split('/').first};
      final below = [
        if (files[path] == null)
          for (final n in names)
            entry(
              path.isEmpty ? n : '$path/$n',
              size: files[path.isEmpty ? n : '$path/$n']?.length,
            ),
      ];
      res.statusCode = 207;
      res.headers.contentType = ContentType('application', 'xml');
      res.write(
        '<?xml version="1.0"?><D:multistatus xmlns:D="DAV:">'
        '${entry(path, size: files[path]?.length)}'
        '${req.headers.value('depth') == '0' ? '' : below.join()}'
        '</D:multistatus>',
      );
    }
    await res.close();
  });
  return server;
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
    late ArchiveCheckLimits limits;

    Future<_Rcd> launch(File config) async {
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
      return client;
    }

    setUp(() async {
      limits = (listedBytes: 1 << 30, time: const Duration(seconds: 20));
      home = Directory.systemTemp.createTempSync('airclone-safety');
      root = home.path.replaceAll(r'\', '/');
      final config = File('$root/empty.conf')..writeAsStringSync('');
      final client = await launch(config);
      disk = Remote(name: 'd', type: 'local', fs: '$root/w/', isLocal: true);
      Directory('$root/w').createSync();
      c = _container(client, [
        settingsControllerProvider.overrideWith(
          () => _Settings(exe, config.path),
        ),
        archiveCheckLimitsProvider.overrideWith((_) => limits),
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

    test('seeded small-tree operations preserve every unapproved file', () async {
      final seedText = Platform.environment['AIRCLONE_SAFETY_SEED'];
      final seed = seedText == null ? 13103 : int.parse(seedText);
      final random = Random(seed);
      // ignore: avoid_print
      print('AIRCLONE_SAFETY_SEED=$seed');
      final scratch = Directory('$root/w/seeded')..createSync();

      // A link is a directory entry of its own. Never read its target while
      // checking the final tree, as that would hide link changes.
      Map<String, String> snapshot(Directory folder) => {
        for (final e in folder.listSync(recursive: true, followLinks: false))
          if (e is File || e is Link)
            e.path
                .substring(folder.path.length + 1)
                .replaceAll(r'\', '/'): e is Link
                ? 'link:${e.targetSync()}'
                : (e as File).readAsStringSync(),
      };

      const names = [
        'a.txt',
        'A.txt',
        'b.txt',
        'a (2).txt',
        'hidden\u200B.txt',
      ];
      int interruptions = 0;
      for (var n = 0; n < 100; n++) {
        final box = Directory('${scratch.path}/$n')..createSync();
        final a = Directory('${box.path}/from')..createSync();
        final b = Directory('${box.path}/to')..createSync();
        final r = Remote(
          name: 'test',
          type: 'local',
          fs: '${box.path}/',
          isLocal: true,
        );
        var serial = 0;
        void put(String path, {int size = 0}) {
          final f = File('${box.path}/$path');
          // Case twins are separate on some volumes and the same on others.
          if (!f.existsSync()) {
            f.createSync(recursive: true);
            f.writeAsStringSync('case $n file ${serial++} ${'x' * size}');
          }
        }

        for (final name in names.take(4)) {
          put('from/noise/$name');
          if (random.nextBool()) put('to/noise/nested/$name');
        }
        put('kept');
        if (!Platform.isWindows) {
          Link('${a.path}/link').createSync('../kept');
          Link('${a.path}/dead').createSync('../absent');
        }
        final interrupt = n % 28 == 10;
        final action = interrupt ? 0 : random.nextInt(5);
        final isFolder = !interrupt && action != 4 && random.nextInt(3) == 0;
        final name = isFolder ? 'folder' : names[random.nextInt(names.length)];
        if (isFolder) {
          put('from/$name/shared');
          put('from/$name/sub/source');
        } else {
          put('from/$name', size: interrupt ? 1 << 19 : 0);
        }
        final hasCollision = !interrupt && action < 2 && random.nextBool();
        if (hasCollision) {
          put(isFolder ? 'to/$name/shared' : 'to/$name');
          if (isFolder) put('to/$name/sub/destination');
        }
        final picked =
            !isFolder &&
                !interrupt &&
                !Platform.isWindows &&
                random.nextInt(5) == 0
            ? (random.nextBool() ? 'link' : 'dead')
            : name;
        final before = snapshot(box);
        final mayDelete = <String>{};
        final maySend = <String, String>{};
        final approved = <String>{};
        String description = '$action $picked';
        switch (action) {
          case 0 || 1:
            final captured = b
                .listSync()
                .map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last)
                .toSet();
            final choice = ConflictChoice
                .values[random.nextInt(ConflictChoice.values.length)];
            final copies = collidingNames([picked], captured).isEmpty
                ? ConflictChoice.skip
                : choice;
            final plan = planPaste(
              [picked],
              captured,
              copies,
              folders: {if (isFolder) picked},
            );
            if (plan.isEmpty) break;
            final target = plan.single.dst;
            final replaces =
                copies == ConflictChoice.overwrite && captured.contains(target);
            description = '$description → $target ($copies)';
            for (final path in before.keys.where(
              (p) => p == 'from/$picked' || p.startsWith('from/$picked/'),
            )) {
              final dest = 'to/$target${path.substring('from/$picked'.length)}';
              maySend[path] = dest;
              if (replaces) approved.add(dest);
            }
            final svc = c.read(transferServiceProvider);
            if (interrupt) {
              await c.read(engineControllerProvider).client!.rpc(
                'core/bwlimit',
                {'rate': '64k'},
              );
            }
            await svc.transfer(
              srcRemote: r,
              srcPath: 'from/$picked',
              dstRemote: r,
              dstPath: 'to/$target',
              type: action == 0 ? JobType.copy : JobType.move,
              replaces: replaces,
            );
            if (interrupt) {
              final clock = Stopwatch()..start();
              while (b.listSync().whereType<File>().every(
                (f) => f.lengthSync() == 0,
              )) {
                expect(
                  clock.elapsed,
                  lessThan(const Duration(seconds: 5)),
                  reason: 'seed $seed case $n did not begin writing',
                );
                await Future<void>.delayed(const Duration(milliseconds: 10));
              }
              if (interruptions++ % 2 == 0) {
                await c
                    .read(jobsControllerProvider.notifier)
                    .stop(c.read(jobsControllerProvider).last.id);
                expect((await _over(c)).status, JobStatus.canceled);
                await c.read(engineControllerProvider).client!.rpc(
                  'core/bwlimit',
                  {'rate': 'off'},
                );
              } else {
                expect(engine.kill(), isTrue);
                await engine.exitCode;
                c.dispose();
                c = _container(await launch(File('$root/empty.conf')));
              }
            } else {
              await _over(c);
            }
          case 2:
            final target = random.nextBool()
                ? picked.toUpperCase()
                : 'renamed-$picked';
            description = '$description → $target';
            for (final path in before.keys.where(
              (p) => p == 'from/$picked' || p.startsWith('from/$picked/'),
            )) {
              maySend[path] =
                  'from/$target${path.substring('from/$picked'.length)}';
            }
            try {
              await c
                  .read(fileOpsProvider)
                  .rename(r, 'from/$picked', target, isDir: isFolder);
            } on RcloneException {
              // A filesystem can refuse a rename, but none of the bytes may go.
            }
          case 3:
            mayDelete.addAll(
              before.keys.where(
                (p) => p == 'from/$picked' || p.startsWith('from/$picked/'),
              ),
            );
            await c.read(deleteServiceProvider).deleteAll(r, [
              (parentPath: 'from', file: _file(picked, dir: isFolder)),
            ], explain: deleteOutcomeText);
          case 4:
            await c.read(fileOpsProvider).newFolder(r, 'to', 'new-$picked');
            expect(Directory('${b.path}/new-$picked').existsSync(), isTrue);
        }

        final after = snapshot(box);
        final reason = 'seed $seed, case $n, $description';
        for (final MapEntry(key: old, value: bytes) in before.entries) {
          final sent = maySend[old];
          final copiedLink = action == 0 && bytes == 'link:../kept';
          final arrived =
              sent != null &&
              after[sent] == (copiedLink ? before['kept'] : bytes);
          final replaced =
              approved.contains(old) &&
              maySend.entries.any(
                (e) => e.value == old && after[old] == before[e.key],
              );
          final aside = after.entries.any(
            (e) =>
                e.value == bytes &&
                e.key.split('/').any((leaf) => leftoverLabel(leaf) != null),
          );
          expect(
            after[old] == bytes ||
                arrived ||
                replaced ||
                aside ||
                mayDelete.contains(old),
            isTrue,
            reason: '$reason lost $old',
          );
        }
        for (final MapEntry(key: path, value: bytes) in after.entries) {
          final moved = maySend.entries.any((e) {
            if (e.value != path) return false;
            final old = before[e.key];
            return bytes == old ||
                action == 0 && old == 'link:../kept' && bytes == before['kept'];
          });
          final aside =
              path.split('/').any((leaf) => leftoverLabel(leaf) != null) &&
              before.containsValue(bytes);
          final unfinished =
              interrupt &&
              path.endsWith('.partial') &&
              maySend.keys.any(
                (source) =>
                    before[source]!.startsWith(bytes) &&
                    after[source] == before[source],
              );
          expect(
            before[path] == bytes || moved || aside || unfinished,
            isTrue,
            reason: '$reason changed or misplaced $path',
          );
        }
        box.deleteSync(recursive: true);
      }
      expect(interruptions, greaterThanOrEqualTo(3));
      // A hundred cases with a real engine: about half a minute, more on a
      // busy machine, which is over the usual limit for one test.
    }, timeout: const Timeout(Duration(minutes: 3)));

    test(
      'replace refuses a different disk file with the same size and time',
      () async {
        write({'from/item': 'new', 'to/item': 'old', 'to/other': 'alt'});
        final client = c.read(engineControllerProvider).client!;
        final approval = await ReplacementCheck.capture(client, (
          fs: disk.fs,
          path: 'to/item',
        ));
        expect(await approval.stillApproved(client), isTrue);
        final original = File('$root/w/to/item');
        final stamp = original.lastModifiedSync();
        original.renameSync('$root/w/to/kept');
        File(
          '$root/w/to/other',
        ).renameSync(original.path).setLastModifiedSync(stamp);
        await c
            .read(transferServiceProvider)
            .transfer(
              srcRemote: disk,
              srcPath: 'from/item',
              dstRemote: disk,
              dstPath: 'to/item',
              type: JobType.copy,
              replaces: true,
              approval: approval,
            );
        expect((await _over(c)).error, replacementChanged);
        expect(read(), {
          'from/item': 'new',
          'to/item': 'alt',
          'to/kept': 'old',
        });
      },
      skip: exe.isEmpty || !(Platform.isLinux || Platform.isMacOS),
    );

    test(
      'canonical equivalents on the macOS test volume keep both files',
      () async {
        const composed = 'caf\u00E9.txt';
        const decomposed = 'cafe\u0301.txt';
        write({'source/$decomposed': 'new', 'dest/$composed': 'old'});
        final alias = File('$root/w/dest/$decomposed');
        expect(
          alias.existsSync(),
          isTrue,
          reason: 'requires a normalizing macOS test volume',
        );
        final ops = c.read(fileOpsProvider);
        write({'dest/rename.txt': 'unchanged'});
        await expectLater(
          ops.rename(disk, 'dest/rename.txt', decomposed),
          throwsA(isA<RcloneException>()),
        );
        expect(alias.readAsStringSync(), 'old');
        expect(File('$root/w/dest/rename.txt').readAsStringSync(), 'unchanged');

        for (final kind in [JobType.copy, JobType.move]) {
          final existing = kind == JobType.copy
              ? {composed}
              : {composed, 'caf\u00E9 (2).txt'};
          final plan = planPaste(
            [decomposed],
            existing,
            ConflictChoice.keepBoth,
          ).single;
          final job = await _move(
            c,
            'source/${plan.src}',
            'dest/${plan.dst}',
            src: disk,
            dst: disk,
            type: kind,
            replaces: false,
          );
          expect(job.status, JobStatus.success, reason: job.error);
          expect(alias.readAsStringSync(), 'old');
          expect(File('$root/w/dest/${plan.dst}').readAsStringSync(), 'new');
        }
      },
      skip: exe.isEmpty || !Platform.isMacOS,
    );

    test('a folder replaces one that spells a name the other way', () async {
      const composed = 'caf\u00E9.txt';
      const decomposed = 'cafe\u0301.txt';
      write({'from/F/$decomposed': 'new content', 'to/F/$composed': 'old'});
      final client = c.read(engineControllerProvider).client!;
      final approval = await ReplacementCheck.capture(client, (
        fs: disk.fs,
        path: 'to/F',
      ));
      await c
          .read(transferServiceProvider)
          .transfer(
            srcRemote: disk,
            srcPath: 'from/F',
            dstRemote: disk,
            dstPath: 'to/F',
            type: JobType.copy,
            replaces: true,
            approval: approval,
          );
      final job = await _over(c);
      expect(job.status, JobStatus.success, reason: job.error);
      expect(
        [
          for (final e in read().entries)
            if (e.key.startsWith('to/')) e.value,
        ],
        ['new content'],
      );
    });

    // What `tar -r` makes: the newer file at the end, under the same name. The
    // same size, so nothing but the order tells them apart.
    for (final replaces in [false, true]) {
      test('a tar with a name twice leaves the last one ($replaces)', () async {
        if (replaces) write({'out/a.txt': 'here', 'out/other.txt': 'keep'});
        final tar = File('$root/appended.tar')
          ..writeAsBytesSync(
            TarEncoder().encode(
              Archive()
                ..addFile(ArchiveFile.string('a.txt', 'old!'))
                ..addFile(ArchiveFile.string('b.txt', 'other')),
            ),
          );
        // An Archive keeps one file of a name, so the second is joined on.
        final later = TarEncoder().encode(
          Archive()..addFile(ArchiveFile.string('a.txt', 'new!')),
        );
        // A tar ends in two empty blocks of 512 bytes; the next entry goes there.
        final first = tar.readAsBytesSync();
        var end = first.length;
        while (end >= 512 &&
            first.sublist(end - 512, end).every((b) => b == 0)) {
          end -= 512;
        }
        tar.writeAsBytesSync([...first.sublist(0, end), ...later]);
        await c
            .read(archiveServiceProvider)
            .runJob(
              buildArchiveCommand(
                op: ArchiveOp.extract,
                source: tar.path,
                dest: '${disk.fs}out',
              ),
              replaces: replaces,
            );
        final job = await _over(c);
        // Unpacked, and said as 1.3.0 said it: only the last was kept.
        expect(job.error, contains('only the last of each was kept: a.txt'));
        expect(read(), {
          'out/a.txt': 'new!',
          'out/b.txt': 'other',
          if (replaces) 'out/other.txt': 'keep',
        });
      });
    }

    test('a zip with a name twice is refused', () async {
      // Written under two names, then one is renamed in the bytes: the encoder
      // itself keeps only one file of a name.
      final bytes = ZipEncoder().encode(
        Archive()
          ..addFile(ArchiveFile.string('a.txt', 'one'))
          ..addFile(ArchiveFile.string('b.txt', 'two')),
      );
      for (var i = 0; i + 5 <= bytes.length; i++) {
        if (String.fromCharCodes(bytes, i, i + 5) == 'b.txt') bytes[i] = 0x61;
      }
      final zip = File('$root/twice.zip')..writeAsBytesSync(bytes);
      await c
          .read(archiveServiceProvider)
          .runJob(
            buildArchiveCommand(
              op: ArchiveOp.extract,
              source: zip.path,
              dest: '${disk.fs}out',
            ),
          );
      expect((await _over(c)).error, contains('more than once'));
      expect(Directory('${disk.fs}out').existsSync(), isFalse);
    });

    // A zip made on a Mac, unpacked over a folder whose file has the other
    // spelling. The engine takes the two for one file: the present one is
    // replaced, and its name becomes the archive's spelling.
    test('unpacking over a file that spells its name the other way', () async {
      const composed = 'caf\u00E9.txt';
      const decomposed = 'cafe\u0301.txt';
      write({'out/$composed': 'old', 'out/other.txt': 'keep'});
      final zipped = File('$root/mac.zip')
        ..writeAsBytesSync(
          ZipEncoder().encode(
            Archive()..addFile(ArchiveFile.string(decomposed, 'new content')),
          ),
        );
      await c
          .read(archiveServiceProvider)
          .runJob(
            buildArchiveCommand(
              op: ArchiveOp.extract,
              source: zipped.path,
              dest: '${disk.fs}out',
            ),
            replaces: true,
          );
      final job = await _over(c);
      expect(job.status, JobStatus.success, reason: job.error);
      expect(read(), {
        'out/$decomposed': 'new content',
        'out/other.txt': 'keep',
      });
    });

    test('archive extraction refuses two spellings of the same name', () async {
      final archive = Archive()
        ..addFile(ArchiveFile.string('caf\u00E9/a.txt', 'one'))
        ..addFile(ArchiveFile.string('cafe\u0301/b.txt', 'two'));
      final zipped = File('$root/notes.zip')
        ..writeAsBytesSync(ZipEncoder().encode(archive));
      final svc = c.read(archiveServiceProvider);
      await svc.runJob(
        buildArchiveCommand(
          op: ArchiveOp.extract,
          source: zipped.path,
          dest: '${disk.fs}out',
        ),
      );
      expect(
        (await _over(c)).error,
        contains('Two names would land in the same place'),
      );
      expect(Directory('${disk.fs}out').existsSync(), isFalse);
      expect(zipped.existsSync(), isTrue);
    });

    test('archive keeps case twins where the disk can store them', () async {
      final zip = Archive()
        ..addFile(ArchiveFile.string('A.txt', 'upper'))
        ..addFile(ArchiveFile.string('a.txt', 'lower'))
        ..addFile(ArchiveFile.string('note\u202E.txt', 'marked'));
      final file = File('$root/names.zip')
        ..writeAsBytesSync(ZipEncoder().encode(zip));
      write({'probe/A.txt': 'probe', 'neighbor.txt': 'keep'});
      final foldsCase = File('$root/w/probe/a.txt').existsSync();
      final out = '${disk.fs}out';
      await c
          .read(archiveServiceProvider)
          .runJob(
            buildArchiveCommand(
              op: ArchiveOp.extract,
              source: file.path,
              dest: out,
            ),
          );
      final job = await _over(c);
      if (foldsCase) {
        expect(job.error, contains('Two names would land in the same place'));
        expect(Directory(out).existsSync(), isFalse);
      } else {
        expect(job.status, JobStatus.success, reason: job.error);
        expect(read(), containsPair('out/A.txt', 'upper'));
        expect(read(), containsPair('out/a.txt', 'lower'));
        expect(read(), containsPair('out/note\u202E.txt', 'marked'));
      }
      expect(read()['neighbor.txt'], 'keep');
      expect(file.existsSync(), isTrue);
    });

    test(
      'archive stops before writing when the reported destination is full',
      () async {
        final zip = Archive()
          ..addFile(ArchiveFile.string('letter.txt', 'normal file'));
        final file = File('$root/letter.zip')
          ..writeAsBytesSync(ZipEncoder().encode(zip));
        final client = c.read(engineControllerProvider).client! as _Rcd;
        client.freeSpaceForTest = 1;
        write({'out/letter.txt': 'keep', 'neighbor.txt': 'also keep'});
        await c
            .read(archiveServiceProvider)
            .runJob(
              buildArchiveCommand(
                op: ArchiveOp.extract,
                source: file.path,
                dest: '${disk.fs}out',
              ),
              replaces: true,
            );
        final job = await _over(c);
        expect(job.status, JobStatus.failed);
        expect(
          job.error,
          'There is not enough free space. Nothing was extracted.',
        );
        expect(read(), {'out/letter.txt': 'keep', 'neighbor.txt': 'also keep'});
        expect(file.existsSync(), isTrue);
      },
    );

    // Unpacks [archive] next to a neighbour that must not change, and says how
    // the job ended. Everything that can be written lies under [root].
    Future<Job> unpack(Archive archive, {bool tar = false}) async {
      final file = File('$root/hostile.${tar ? 'tar' : 'zip'}')
        ..writeAsBytesSync(
          tar ? TarEncoder().encode(archive) : ZipEncoder().encode(archive),
        );
      write({'neighbor.txt': 'keep'});
      await c
          .read(archiveServiceProvider)
          .runJob(
            buildArchiveCommand(
              op: ArchiveOp.extract,
              source: file.path,
              dest: '${disk.fs}out',
            ),
          );
      return _over(c);
    }

    // Every file under [root] that the test did not put there itself.
    List<String> written() => [
      for (final e in Directory(root).listSync(recursive: true))
        if (e is! Directory)
          e.path.replaceAll(r'\', '/').substring(root.length + 1),
    ].where((p) => p != 'empty.conf' && !p.startsWith('hostile.')).toList();

    for (final name in [
      '../outside.txt',
      r'..\outside.txt',
      'sub/../../outside.txt',
      '/absolute.txt',
    ]) {
      test('a hostile archive entry "$name" writes nothing', () async {
        final job = await unpack(
          Archive()
            ..addFile(ArchiveFile.string('first.txt', 'fine'))
            ..addFile(ArchiveFile.string(name, 'hostile')),
          tar: true,
        );
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('Nothing was extracted.'));
        expect(written(), ['w/neighbor.txt']);
      });
    }

    // Without the list: rclone itself keeps what it writes inside the folder.
    for (final (why, unlisted) in [
      ('too big to list', (listedBytes: 0, time: const Duration(seconds: 20))),
      ('too slow to list', (listedBytes: 1 << 30, time: Duration.zero)),
    ]) {
      test('a tar $why is unpacked without the list', () async {
        limits = unlisted;
        final job = await unpack(
          Archive()
            ..addFile(ArchiveFile.string('one.txt', 'first'))
            ..addFile(ArchiveFile.string('sub/two.txt', 'second')),
          tar: true,
        );
        expect(job.status, JobStatus.success, reason: job.error);
        expect(read()['out/one.txt'], 'first');
        expect(read()['out/sub/two.txt'], 'second');
      });

      for (final name in [
        '../outside.txt',
        r'..\outside.txt',
        'sub/../../outside.txt',
        '/absolute.txt',
        'door/outside.txt',
      ]) {
        test('a tar $why with "$name" writes nothing outside', () async {
          limits = unlisted;
          Directory('$root/elsewhere').createSync();
          await unpack(
            Archive()
              ..addFile(ArchiveFile.symlink('door', '$root/elsewhere'))
              ..addFile(ArchiveFile.string(name, 'hostile')),
            tar: true,
          );
          expect(
            written(),
            everyElement(anyOf('w/neighbor.txt', startsWith('w/out/'))),
          );
          expect(read()['neighbor.txt'], 'keep');
        });
      }
    }

    test('a link followed by a file through it writes nothing', () async {
      Directory('$root/elsewhere').createSync();
      final job = await unpack(
        Archive()
          ..addFile(ArchiveFile.symlink('door', '$root/elsewhere'))
          ..addFile(ArchiveFile.string('door/outside.txt', 'hostile')),
        tar: true,
      );
      expect(job.status, JobStatus.failed);
      expect(job.error, contains('Nothing was extracted.'));
      expect(written(), ['w/neighbor.txt']);
    });

    test('an ordinary tarball of a folder is unpacked', () async {
      final job = await unpack(
        Archive()..addFile(ArchiveFile.string('./letter.txt', 'normal')),
        tar: true,
      );
      expect(job.status, JobStatus.success, reason: job.error);
      expect(read()['out/letter.txt'], 'normal');
    });

    test('an entry that lies about its size cannot grow past it', () async {
      const real = 1 << 20;
      final zip = ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('big.bin', real, List.filled(real, 0))),
      );
      // The size is written twice: before the data and in the directory.
      final data = ByteData.sublistView(zip as Uint8List);
      var patched = 0;
      for (var i = 0; i + 28 < zip.length; i++) {
        final mark = data.getUint32(i, Endian.little);
        final at = mark == 0x04034b50 ? 22 : (mark == 0x02014b50 ? 24 : null);
        if (at == null) continue;
        data.setUint32(i + at, 8, Endian.little);
        patched++;
      }
      expect(patched, 2);
      final file = File('$root/hostile.zip')..writeAsBytesSync(zip);
      write({'neighbor.txt': 'keep'});
      await c
          .read(archiveServiceProvider)
          .runJob(
            buildArchiveCommand(
              op: ArchiveOp.extract,
              source: file.path,
              dest: '${disk.fs}out',
            ),
          );
      final job = await _over(c);
      expect(job.status, JobStatus.failed, reason: job.error);
      expect(job.error, startsWith('Unpacking stopped.'));
      for (final path in written()) {
        expect(path, anyOf('w/neighbor.txt', startsWith('w/out/')));
        expect(File('$root/$path').lengthSync(), lessThanOrEqualTo(8));
      }
      expect(read()['neighbor.txt'], 'keep');
    });

    test('a huge file from a tiny archive needs the room first', () async {
      const real = 1 << 22;
      final client = c.read(engineControllerProvider).client! as _Rcd;
      client.freeSpaceForTest = real - 1;
      final job = await unpack(
        Archive()..addFile(ArchiveFile('big.bin', real, List.filled(real, 0))),
      );
      expect(File('$root/hostile.zip').lengthSync(), lessThan(real ~/ 100));
      expect(
        job.error,
        'There is not enough free space. Nothing was extracted.',
      );
      expect(written(), ['w/neighbor.txt']);
    });

    test(
      'a benign archive link leaves an ordinary file inside the folder',
      () async {
        final tar = Archive()
          ..addFile(ArchiveFile.symlink('alias', 'letter.txt'))
          ..addFile(ArchiveFile.string('letter.txt', 'inside'));
        final file = File('$root/letter.tar')
          ..writeAsBytesSync(TarEncoder().encode(tar));
        write({'neighbor.txt': 'keep'});
        await c
            .read(archiveServiceProvider)
            .runJob(
              buildArchiveCommand(
                op: ArchiveOp.extract,
                source: file.path,
                dest: '${disk.fs}out',
              ),
            );
        final job = await _over(c);
        expect(job.status, JobStatus.success, reason: job.error);
        expect(read()['out/letter.txt'], 'inside');
        expect(read()['neighbor.txt'], 'keep');
        expect(
          FileSystemEntity.typeSync('${disk.fs}out/alias', followLinks: false),
          isNot(FileSystemEntityType.link),
        );
      },
    );

    test('a search below the top finds the file itself, not one of the same '
        'name a folder deeper', () async {
      final sub = Directory('$root/r/Holiday/Holiday')
        ..createSync(recursive: true);
      File('$root/r/Holiday/a.jpg').writeAsStringSync('the one that is meant');
      File('${sub.path}/a.jpg').writeAsStringSync('another');
      final client = c.read(engineControllerProvider).client!;
      final fs = '$root/r';
      final files = await scanRecursive(
        client,
        fs,
        'Holiday',
        job: SearchJob(),
      );
      final (all, missing) = hitsFromListing(files!, 'Holiday');
      expect(missing, isFalse);
      expect(all.map((h) => h.absPath).toSet(), {
        'Holiday/Holiday',
        'Holiday/a.jpg',
        'Holiday/Holiday/a.jpg',
      });
      final meant = all.singleWhere(
        (h) => h.relParent.isEmpty && !h.entry.isDir,
      );
      await RcApi(client).operations.deleteFile(fs, meant.absPath);
      expect(File('$root/r/Holiday/a.jpg').existsSync(), isFalse);
      expect(File('${sub.path}/a.jpg').readAsStringSync(), 'another');
    });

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

    test('between two places on one disk a move is a rename', () async {
      Remote place(String fs) =>
          Remote(name: fs, type: 'local', fs: fs, isLocal: true);
      final (from, to) = (place('$root/w/home/'), place('$root/w/home/docs/'));
      Future<String?> which(String path) async => Platform.isWindows
          ? diskIdentity('$root/w/$path')
          : '${(await Process.run('stat', ['-c', '%d:%i', '$root/w/$path'])).stdout}';
      write({'home/f': 'file', 'home/d/in/1': 'one', 'home/docs/other': 'x'});
      final before = [
        for (final p in ['f', 'd', 'd/in/1']) await which('home/$p'),
      ];
      expect(before, everyElement(isNotNull));
      expect(before.toSet(), hasLength(3));
      for (final path in ['f', 'd']) {
        final job = await _move(c, path, path, src: from, dst: to);
        expect(job.status, JobStatus.success, reason: job.error);
      }
      expect(read(), {
        'home/docs/f': 'file',
        'home/docs/d/in/1': 'one',
        'home/docs/other': 'x',
      });
      // A copy would be another one.
      expect([
        for (final p in ['f', 'd', 'd/in/1']) await which('home/docs/$p'),
      ], before);
      // Into itself by way of the other place: nothing may be lost.
      await _move(c, 'docs', 'd/docs', src: from, dst: to);
      expect(read(), hasLength(3));
    });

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
        final service = c.read(transferServiceProvider);
        if (round.isEven) {
          await service.transfer(
            srcRemote: disk,
            srcPath: 'r$round/a/d',
            dstRemote: disk,
            dstPath: 'r$round/b/d',
            type: JobType.move,
            replaces: true,
          );
        } else {
          await service.transferAdvanced(
            srcRemote: disk,
            srcPath: 'r$round/a/d',
            dstRemote: disk,
            dstPath: 'r$round/b/d',
            options: const TransferOptions(mode: TransferMode.move),
          );
        }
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

    Future<Job> task(
      String from,
      String to, [
      TransferOptions options = const TransferOptions(mode: TransferMode.move),
    ]) async {
      await c
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: from,
            dstFs: to,
            srcLabel: from,
            dstLabel: to,
            options: options,
          );
      return _over(c);
    }

    Future<Remote> webdav([List<String> flags = const []]) async {
      final socket = await ServerSocket.bind('127.0.0.1', 0);
      final port = socket.port;
      await socket.close();
      final server = await Process.start(exe, [
        ...['serve', 'webdav', '$root/w', '--addr', '127.0.0.1:$port'],
        ...['--config', '$root/empty.conf', ...flags],
      ]);
      unawaited(server.stdout.drain<void>());
      unawaited(server.stderr.drain<void>());
      addTearDown(() async {
        server.kill();
        await server.exitCode;
      });
      final fs = ":webdav,url='http://127.0.0.1:$port':";
      final ops = RcApi(c.read(engineControllerProvider).client!).operations;
      for (var i = 0; i < 100; i++) {
        try {
          await ops.list(fs, '');
          break;
        } catch (_) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      return Remote(name: 'dav', type: 'webdav', fs: fs);
    }

    test('a stopped upload leaves no part behind', () async {
      final dav = await webdav();
      final client = c.read(engineControllerProvider).client!;
      final big = 'x' * 20000000;
      Directory('$root/x/d').createSync(recursive: true);
      File('$root/x/d/big').writeAsStringSync(big);
      final from = Remote(name: 'x', type: 'local', fs: '$root/x/');
      final parts = Directory('$root/w');
      Iterable<File> there() =>
          parts.listSync(recursive: true).whereType<File>();
      await client.rpc('core/bwlimit', {'rate': '2M'});
      for (final (path, type) in [
        ('d/big', JobType.copy),
        ('d', JobType.copy),
        ('d', JobType.move),
      ]) {
        await c
            .read(transferServiceProvider)
            .transfer(
              srcRemote: from,
              srcPath: path,
              dstRemote: dav,
              dstPath: path.replaceAll('/', '-'),
              type: type,
            );
        for (var i = 0; there().every((f) => f.lengthSync() == 0); i++) {
          if (i > 100) fail('Nothing arrives.');
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        await c
            .read(jobsControllerProvider.notifier)
            .stop(c.read(jobsControllerProvider).last.id);
        for (var i = 0; there().isNotEmpty; i++) {
          if (i > 100) fail('A part is left: ${there()}');
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        final job = c.read(jobsControllerProvider).last;
        expect(job.status, JobStatus.canceled, reason: job.error);
        expect(File('$root/x/d/big').lengthSync(), big.length);
      }
    }, timeout: const Timeout.factor(2));

    test('a move out of a place that can only be read', () async {
      write({'a/1': 'one', 'a/2': 'two', 'b/x': ''});
      final dav = await webdav(['--read-only']);
      for (final (path, count) in [
        ('a/1', '1 file is'),
        ('a', '2 files are'),
      ]) {
        final job = await _move(
          c,
          path,
          'b/$count',
          src: dav,
          dst: disk,
          replaces: false,
        );
        expect(job.status, JobStatus.failed);
        expect(job.error, startsWith('Method Not Allowed'));
        expect(job.error, contains('$count now in both places'));
      }
    });

    test('a task that moves keeps, replaces and filters', () async {
      const before = {
        'a/1': 'new',
        'a/2.tmp': 'new',
        'a/s/3': 'new',
        '1': 'old',
        's/3': 'old',
        's/4': 'other',
      };
      const options = TransferOptions(
        mode: TransferMode.move,
        includes: ['*'],
        filters: ['- *.nothing'],
      );
      // The engine moves nothing into a folder around it, so `a` is elsewhere.
      Directory('$root/x').createSync();
      void put() {
        write(before);
        Directory('$root/w/a').renameSync('$root/x/a');
      }

      Map<String, String> left() => {
        for (final f in Directory('$root/x/a').listSync(recursive: true))
          if (f is File) f.uri.pathSegments.last: f.readAsStringSync(),
      };
      if (Platform.isWindows) {
        put();
        final l = lock('../x/a/1');
        // To the top of a remote.
        final job = await task('$root/x/a', disk.fs, options);
        l.closeSync();
        expect(job.status, JobStatus.failed);
        expect(left(), {'1': 'new'});
        expect(read(), {
          '1': 'old',
          '2.tmp': 'new',
          's/3': 'new',
          's/4': 'other',
        });
        Directory('$root/w').deleteSync(recursive: true);
        Directory('$root/x/a').deleteSync(recursive: true);
      }
      put();
      final time = DateTime(2024);
      for (final p in read().keys) {
        File('$root/w/$p').setLastModifiedSync(time);
      }
      for (final p in left().keys.where((p) => p != '3')) {
        File('$root/x/a/$p').setLastModifiedSync(time);
      }
      File('$root/x/a/s/3').setLastModifiedSync(time);
      final job = await task(
        '$root/x/a',
        disk.fs,
        const TransferOptions(mode: TransferMode.move, excludes: ['*.tmp']),
      );
      expect(job.status, JobStatus.success, reason: job.error);
      expect(left(), {'2.tmp': 'new'});
      expect(read(), {'1': 'new', 's/3': 'new', 's/4': 'other'});
    }, timeout: const Timeout.factor(3));

    test('a disk and a server on it are one', () async {
      final dav = await webdav();
      final before = {'a/f': 'mine', 'a/d/1': 'mine', 'a/d/x/2': 'mine'};
      write(before);
      for (final (src, dst) in [(disk, dav), (dav, disk)]) {
        for (final type in [JobType.move, JobType.copy]) {
          for (final path in ['a/f', 'a/d']) {
            final job = await _move(
              c,
              path,
              path,
              src: src,
              dst: dst,
              type: type,
            );
            expect(job.error, contains('under two names'));
            expect(read(), before);
          }
        }
        final into = await _move(
          c,
          'a/d',
          'a/d/x/d',
          src: src,
          dst: dst,
          replaces: false,
        );
        expect(into.error, contains('inside the folder itself'));
        final job = await task('${src.fs}a', '${dst.fs}a');
        expect(job.error, contains('under two names'));
        expect(read(), before);
        expect(
          Directory('$root/w').listSync(recursive: true),
          hasLength(6),
          reason: 'no folder is left over',
        );
      }
      // Another folder with the same in it is another one.
      write({'b/f': 'mine'});
      final job = await _move(c, 'a/f', 'b/f', src: disk, dst: dav);
      expect(job.status, JobStatus.success, reason: job.error);
    }, timeout: const Timeout.factor(3));

    test('nothing is sent over itself while the server is behind', () async {
      const all = ['file', 'folder', 'copy', 'sync', 'back'];
      write({for (final d in all) '$d/x': 'x'});
      final dav = await webdav();
      final ops = RcApi(c.read(engineControllerProvider).client!).operations;
      for (final d in all) {
        await ops.list(dav.fs, d);
      }
      const size = 30 << 20;
      for (final d in all) {
        final big = File('$root/w/$d/big')
          ..writeAsBytesSync(List.filled(size, 65));
        final path = d == 'file' ? 'file/big' : d;
        final job = switch (d) {
          'copy' => await task(
            '${disk.fs}$d',
            '${dav.fs}$d',
            const TransferOptions(),
          ),
          'sync' => await task(
            '${disk.fs}$d',
            '${dav.fs}$d',
            const TransferOptions(mode: TransferMode.sync),
          ),
          'back' => await task(
            '${dav.fs}$d',
            '${disk.fs}$d',
            const TransferOptions(mode: TransferMode.sync),
          ),
          _ => await _move(
            c,
            path,
            path,
            src: disk,
            dst: dav,
            type: JobType.copy,
            replaces: false,
          ),
        };
        expect(big.existsSync() ? big.lengthSync() : 'gone', size, reason: d);
        expect(job.error, contains('under two names'));
      }
    }, timeout: const Timeout.factor(3));

    test(
      'after the engine and the app were ended, all can be put back',
      () async {
        const n = 400;
        final before = {
          for (var i = 0; i < n; i++) ...{'a/$i': 'new $i', 'b/$i': 'old $i'},
        };
        final own = Directory('$root/own')..createSync();
        _Run? last;
        Future<ProviderContainer> start(RcloneClient client) async =>
            _container(client, [
              leftoverStoreProvider.overrideWithValue((last = _Run(own)).store),
            ]);
        final old = Directory('$root/w/a');
        // When so many are left, not after a time: how many a second moves
        // depends on the computer.
        for (final left in [n * 9 ~/ 10, n ~/ 2]) {
          write(before);
          final first = await start(c.read(engineControllerProvider).client!);
          await first
              .read(transferServiceProvider)
              .transferAdvancedRaw(
                srcFs: '${disk.fs}a',
                dstFs: '${disk.fs}b',
                srcLabel: '',
                dstLabel: '',
                options: const TransferOptions(mode: TransferMode.move),
              );
          final waiting = Stopwatch()..start();
          while (old.listSync().length > left) {
            expect(waiting.elapsed, lessThan(const Duration(seconds: 30)));
            await Future<void>.delayed(const Duration(milliseconds: 1));
          }
          engine.kill();
          await engine.exitCode;
          await last!.dies();
          c.dispose();
          final client = await launch(File('$root/empty.conf'));
          c = _container(client);
          final kept = (await start(client)).read(leftoversProvider);
          final found = await kept.find();
          if (found.isNotEmpty) {
            final rest = await kept.putBack(found.single);
            if (rest != null) expect(await kept.remove(rest), isNull);
          }
          final now = read();
          expect(
            now,
            hasLength(greaterThan(n)),
            reason: 'cut off in the middle',
          );
          for (var i = 0; i < n; i++) {
            final (from, to) = (now.remove('a/$i'), now.remove('b/$i'));
            expect((
              from,
              to,
            ), from == null ? (null, 'new $i') : ('new $i', 'old $i'));
          }
          expect(now, isEmpty);
          Directory('$root/w').deleteSync(recursive: true);
          Directory('$root/w').createSync();
        }
        for (final run in _Run.all) {
          await run.dies();
        }
      },
      timeout: const Timeout.factor(3),
    );

    test('a task that starts while old files are put back waits', () async {
      const n = 800;
      final own = Directory('$root/own')..createSync();
      final run = _Run(own);
      const kept = 'airclone-old-abcdefgh1';
      write({
        for (var i = 0; i < n; i++) ...{
          'b/$kept/$i': 'old $i',
          'a/$i': 'new $i',
        },
      });
      await run.store.begin(
        't1',
        kind: LeftoverKind.folder,
        fs: '${disk.fs}b',
        path: '',
        old: kept,
      );
      await run.dies();
      final client = c.read(engineControllerProvider).client!;
      c.dispose();
      final later = _Run(own);
      c = _container(client, [
        leftoverStoreProvider.overrideWithValue(later.store),
      ]);
      final left = c.read(leftoversProvider);
      final found = (await left.find()).single;
      final back = left.putBack(found);
      while (!File('$root/w/b/0').existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final job = await task('${disk.fs}a', '${disk.fs}b');
      expect(job.status, JobStatus.success, reason: job.error);
      final rest = await back;
      expect(rest, isNull);
      // Put back first, and then replaced as the task says.
      final now = read()..removeWhere((p, _) => p.contains('own/'));
      expect(now, {for (var i = 0; i < n; i++) 'b/$i': 'new $i'});
      await later.dies();
    }, timeout: const Timeout.factor(3));

    test('old files that a server does not show yet are kept', () async {
      const n = 300;
      write({
        for (final d in ['stop', 'free'])
          for (var i = 0; i < n; i++) '$d/a/$i': 'new $i',
      });
      final dav = await webdav();
      final ops = RcApi(c.read(engineControllerProvider).client!).operations;
      Map<String, String> old(String d) => {
        for (var i = 0; i < n; i++) '$d/b/$i': 'old $i',
      };
      for (final d in ['stop', 'free']) {
        await ops.list(dav.fs, d);
        write(old(d));
      }
      await c
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: '${dav.fs}stop/a',
            dstFs: '${dav.fs}stop/b',
            srcLabel: '',
            dstLabel: '',
            options: const TransferOptions(mode: TransferMode.move),
          );
      while (c.read(jobsControllerProvider).last.jobid == null) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await c
          .read(jobsControllerProvider.notifier)
          .stop(c.read(jobsControllerProvider).last.id);
      await _over(c);
      // The server went on by itself for some seconds.
      await Future<void>.delayed(const Duration(seconds: 3));
      final now = read()..removeWhere((p, _) => !p.startsWith('stop/'));
      expect(now, hasLength(2 * n), reason: 'Stop has stopped it');
      // Without Replace.
      final job = await _move(
        c,
        'free/a',
        'free/b',
        src: dav,
        dst: dav,
        replaces: false,
      );
      expect(job.status, JobStatus.failed);
      expect(
        read()..removeWhere((p, _) => !p.startsWith('free/b/')),
        old('free'),
      );
      // One that is really not there is still moved in one go.
      final free = await _move(c, 'free/a', 'free/c', src: dav, dst: dav);
      expect(free.status, JobStatus.success, reason: free.error);
      expect(Directory('$root/w/free/c').listSync(), hasLength(n));
      expect(Directory('$root/w/free/a').existsSync(), isFalse);
    }, timeout: const Timeout.factor(3));

    test('what was two places can be one later', () async {
      Future<void> lead(String to) async {
        final link = Directory('$root/disk');
        if (link.existsSync()) link.deleteSync();
        final made = Platform.isWindows
            ? await Process.run('cmd', [
                ...['/c', 'mklink', '/J'],
                ...[
                  '$root/disk',
                  '$root/$to',
                ].map((p) => p.replaceAll('/', r'\')),
              ])
            : await Process.run('ln', ['-s', '$root/$to', '$root/disk']);
        expect(made.exitCode, 0, reason: '${made.stderr}');
      }

      for (final d in ['file', 'folder']) {
        write({'$d/x': 'x'});
        File('$root/far/$d/x')
          ..createSync(recursive: true)
          ..writeAsStringSync('x');
      }
      final dav = await webdav();
      final ops = RcApi(c.read(engineControllerProvider).client!).operations;
      final link = Remote(
        name: 'l',
        type: 'local',
        fs: '$root/disk/',
        isLocal: true,
      );
      await lead('far');
      const copies = TransferOptions();
      for (final d in ['file', 'folder']) {
        final job = d == 'file'
            ? await _move(
                c,
                'file/x',
                'file/x',
                src: link,
                dst: dav,
                type: JobType.copy,
              )
            : await task('${link.fs}$d', '${dav.fs}$d', copies);
        expect(job.status, JobStatus.success, reason: job.error);
      }
      // Another disk under the same letter, or a link that leads elsewhere.
      await lead('w');
      final client = c.read(engineControllerProvider).client!;
      c.dispose();
      c = _container(client);
      const size = 30 << 20;
      for (final d in ['file', 'folder']) {
        await ops.list(dav.fs, d);
        final big = File('$root/w/$d/big')
          ..writeAsBytesSync(List.filled(size, 65));
        final job = d == 'file'
            ? await _move(
                c,
                'file/big',
                'file/big',
                src: link,
                dst: dav,
                replaces: false,
              )
            : await task('${link.fs}$d', '${dav.fs}$d', copies);
        expect(big.existsSync() ? big.lengthSync() : 'gone', size, reason: d);
        expect(job.error, contains('under two names'));
      }
      Directory('$root/disk').deleteSync();
    }, timeout: const Timeout.factor(3));

    test('so are two names of one bucket, and an open crypt', () async {
      const one = Remote(name: 'm', type: 'memory', fs: ':memory:');
      const two = Remote(
        name: 'n',
        type: 'memory',
        fs: ':memory,description=x:',
      );
      final ops = RcApi(c.read(engineControllerProvider).client!).operations;
      write({'f': 'mine'});
      await _move(c, 'f', 'b/f', src: disk, dst: one, type: JobType.copy);
      final job = await _move(c, 'b/f', 'b/f', src: one, dst: two);
      expect(job.error, contains('under two names'));
      expect([for (final f in await ops.list(one.fs, 'b')) f.name], ['f']);

      final pass = await Process.run(exe, ['obscure', 'test']);
      final crypt = Remote(
        name: 'c',
        type: 'crypt',
        fs:
            ":crypt,remote='$root/w',filename_encryption=off,suffix=none,"
            "directory_name_encryption=false,"
            "password='${'${pass.stdout}'.trim()}':",
      );
      await _move(c, 'f', 'e/f', src: disk, dst: crypt, type: JobType.copy);
      final stored = File('$root/w/e/f').readAsBytesSync();
      final onto = await _move(c, 'e/f', 'e/f', src: crypt, dst: disk);
      expect(onto.error, contains('under two names'));
      expect(File('$root/w/e/f').readAsBytesSync(), stored);
    });

    test('the second of two to one name comes after the first', () async {
      final dav = await webdav();
      write({'a/f': 'one', 'c/f': 'three', 'b/x': ''});
      final service = c.read(transferServiceProvider);
      await Future.wait([
        for (final (from, dst) in [('a/f', disk), ('c/f', dav)])
          service.transfer(
            srcRemote: disk,
            srcPath: from,
            dstRemote: dst,
            dstPath: 'b/f',
            type: JobType.move,
          ),
      ]);
      expect((await _over(c)).error, contains('It was not replaced'));
      expect(read(), {'b/f': 'one', 'c/f': 'three', 'b/x': ''});
    });

    test('a full server: every kind says what is gone', () async {
      final files = <String, String>{};
      final server = await HttpOverrides.runWithHttpOverrides(
        () => _fullServer(files),
        _RealHttp(),
      );
      addTearDown(() => server.close(force: true));
      final fs = ":webdav,url='http://127.0.0.1:${server.port}':";
      final dav = Remote(name: 'full', type: 'webdav', fs: fs);
      write({'a/f': 'new', 'a/d/1': 'new', 'a/d/2': 'new'});
      final before = read();
      for (final type in [JobType.copy, JobType.move]) {
        files.addAll({
          'b/f': 'old one',
          'b/d/1': 'old one',
          'b/d/2': 'old one',
        });
        final file = await _move(
          c,
          'a/f',
          'b/f',
          src: disk,
          dst: dav,
          type: type,
        );
        expect(file.error, contains('no longer there either. The new one is'));
        final folder = await _move(
          c,
          'a/d',
          'b/d',
          src: disk,
          dst: dav,
          type: type,
        );
        expect(folder.error, contains('neither a new nor an old file'));
        files['b/d/1'] = 'old one';
        final job = await task(
          '${disk.fs}a/d',
          '${fs}b/d',
          TransferOptions(
            mode: type == JobType.copy ? TransferMode.copy : TransferMode.move,
          ),
        );
        expect(job.error, contains('neither a new nor an old file'));
        expect(read(), before);
      }
    }, timeout: const Timeout.factor(4));

    test('names that differ in case only are told', () async {
      const from = Remote(name: 'm', type: 'memory', fs: ':memory:');
      write({'1': 'one', '2': 'two!'});
      await _move(c, '1', 'k/d/A.txt', src: disk, dst: from);
      await _move(c, '2', 'k/d/a.txt', src: disk, dst: from);
      for (final type in [JobType.copy, JobType.move]) {
        final job = await _move(
          c,
          'k/d',
          type.name,
          src: from,
          dst: disk,
          type: type,
        );
        expect(
          job.error,
          contains(
            type == JobType.copy
                ? 'only one of these arrived: A.txt, a.txt.'
                : 'still in the source: ',
          ),
        );
      }
      expect(read(), hasLength(2));
    }, skip: exe.isEmpty || !Platform.isWindows);

    test('extracting over a folder is all or nothing', () async {
      final archives = c.read(archiveServiceProvider);
      File('$root/w/src/big')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(60 << 20, 7));
      write({'src/1': 'new'});
      await archives.runJob(
        buildArchiveCommand(
          op: ArchiveOp.create,
          source: '${disk.fs}src',
          dest: '${disk.fs}a.tar',
          format: ArchiveFormat.tar,
        ),
      );
      expect((await _over(c)).status, JobStatus.success);
      Directory('$root/w/src').deleteSync(recursive: true);
      Directory('$root/x').createSync();
      File('$root/w/a.tar').renameSync('$root/x/a.tar');
      ArchiveCommand extract([List<String> flags = const []]) =>
          buildArchiveCommand(
            op: ArchiveOp.extract,
            source: '$root/x/a.tar',
            dest: '${disk.fs}out',
            extraFlags: flags,
          );
      // Into a new folder it goes directly, and the file is named.
      await archives.runJob(extract(['--bwlimit', '5M']));
      await Future<void>.delayed(const Duration(seconds: 2));
      await c
          .read(jobsControllerProvider.notifier)
          .stop(c.read(jobsControllerProvider).last.id);
      expect((await _over(c)).error, contains('"big" may be cut off.'));
      Directory('$root/w/out').deleteSync(recursive: true);
      const before = {'out/1': 'old', 'out/big': 'old', 'out/2': 'other'};
      write(before);
      await archives.runJob(extract(['--bwlimit', '5M']), replaces: true);
      await Future<void>.delayed(const Duration(seconds: 2));
      await c
          .read(jobsControllerProvider.notifier)
          .stop(c.read(jobsControllerProvider).last.id);
      final job = await _over(c);
      expect(job.status, JobStatus.canceled);
      expect(job.error, contains('No file in the folder was changed'));
      expect(read(), before);
      expect(Directory('$root/w/out').listSync(), hasLength(3));

      if (Platform.isWindows) {
        // One that is in use can be neither replaced nor lost.
        final l = lock('out/big');
        await archives.runJob(extract(), replaces: true);
        final job = await _over(c);
        l.closeSync();
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('either the new one or the old one'));
        expect(File('$root/w/out/big').readAsStringSync(), 'old');
        expect(Directory('$root/w/out').listSync(), hasLength(3));
      }
      await archives.runJob(extract(), replaces: true);
      final done = await _over(c);
      expect(done.status, JobStatus.success, reason: done.error);
      expect(File('$root/w/out/1').readAsStringSync(), 'new');
      expect(File('$root/w/out/2').readAsStringSync(), 'other');
      expect(File('$root/w/out/big').lengthSync(), 60 << 20);
      expect(Directory('$root/w/out').listSync(), hasLength(3));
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

/// "Copy / Move / Sync selection…" with a selected file, against the real
/// engine. Opt-in: set AIRCLONE_RCLONE to an rclone 1.76.1 executable.
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

class _Ready extends EngineController {
  _Ready(this.client);
  final RcloneClient client;

  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: client);
}

/// Names that mean something to a glob, a regexp or a shell.
const _names = [
  'a.txt',
  'b [1] {x} *?.txt',
  'c}} (d) | e+ ^\$.txt',
  ' spaced .txt ',
];

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

  group('a selected file', skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory root;
    late ProviderContainer c;
    late Remote here;
    late Remote there;

    File file(String path) => File('${root.path}/$path');
    void write(String path, [String contents = 'new']) => file(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(contents);
    String? read(String path) =>
        file(path).existsSync() ? file(path).readAsStringSync() : null;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({});
      root = Directory.systemTemp.createTempSync('airclone-onefile');
      Directory('${root.path}/here').createSync();
      Directory('${root.path}/there').createSync();
      final cfg = file('rclone.conf')
        ..writeAsStringSync('[far]\ntype = local\n');
      final client = HttpRcloneClient(
        instanceTag: 'onefiletest',
        rclonePath: exe,
        configPath: cfg.path,
      );
      addTearDown(() async {
        await client.quit();
        root.deleteSync(recursive: true);
      });
      await client.start();
      c = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Ready(client)),
        ],
      );
      addTearDown(c.dispose);
      here = Remote(
        name: 'Here',
        fs: '${root.path}/here/',
        type: 'local',
        isLocal: true,
      );
      there = Remote(name: 'far', fs: 'far:${root.path}/there/', type: 'local');
    });

    Future<Job> send(
      String path,
      TransferOptions options, {
      Remote? to,
      String toPath = '',
    }) async {
      final name = path.split('/').last;
      final before = c.read(jobsControllerProvider).length;
      await c
          .read(transferServiceProvider)
          .transferAdvanced(
            srcRemote: here,
            srcPath: path,
            dstRemote: to ?? there,
            dstPath: toPath.isEmpty ? name : '$toPath/$name',
            options: options,
            isFile: true,
          );
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (DateTime.now().isBefore(deadline)) {
        final jobs = c.read(jobsControllerProvider);
        expect(jobs.length, before + 1);
        final job = jobs.reduce((a, b) => a.id > b.id ? a : b);
        if (job.status == JobStatus.success || job.status == JobStatus.failed) {
          return job;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      fail('the job did not end');
    }

    for (final mode in [
      TransferMode.copy,
      TransferMode.move,
      TransferMode.sync,
    ]) {
      test('${mode.name} takes that file and touches nothing else', () async {
        for (final name in _names) {
          write('here/dir/$name');
        }
        write('here/dir/other.txt');
        write('here/dir/sub/deep.txt');
        write('there/keep.txt', 'keep');
        write('there/sub/keep.txt', 'keep');
        for (final name in _names) {
          final job = await send('dir/$name', TransferOptions(mode: mode));
          expect(job.status, JobStatus.success, reason: '$name: ${job.error}');
          expect(read('there/$name'), 'new', reason: name);
          expect(
            file('here/dir/$name').existsSync(),
            mode != TransferMode.move,
          );
        }
        expect(read('there/keep.txt'), 'keep');
        expect(read('there/sub/keep.txt'), 'keep');
        expect(read('there/other.txt'), isNull);
        expect(read('there/sub/deep.txt'), isNull);
        expect(read('here/dir/other.txt'), 'new');
        expect(read('here/dir/sub/deep.txt'), 'new');
      });

      test('${mode.name} replaces a file of the same size and time', () async {
        write('here/a.txt', 'NEW');
        write('there/a.txt', 'old');
        final at = DateTime(2024, 5, 5);
        file('here/a.txt').setLastModifiedSync(at);
        file('there/a.txt').setLastModifiedSync(at);
        final job = await send(
          'a.txt',
          TransferOptions(mode: mode, compare: CompareMode.checksum),
        );
        expect(job.status, JobStatus.success, reason: job.error);
        expect(read('there/a.txt'), 'NEW');
      });
    }

    test('into a folder inside its own, and out of it', () async {
      write('here/a.txt');
      var job = await send(
        'a.txt',
        const TransferOptions(),
        to: here,
        toPath: 'sub',
      );
      expect(job.status, JobStatus.success, reason: job.error);
      expect(read('here/sub/a.txt'), 'new');
      file('here/a.txt').deleteSync();
      job = await send(
        'sub/a.txt',
        const TransferOptions(mode: TransferMode.move),
        to: here,
      );
      expect(job.status, JobStatus.success, reason: job.error);
      expect(read('here/a.txt'), 'new');
      expect(read('here/sub/a.txt'), isNull);
    });

    test('a move onto its own folder loses nothing', () async {
      write('here/a.txt');
      final job = await send(
        'a.txt',
        const TransferOptions(mode: TransferMode.move),
        to: here,
      );
      expect(job.status, JobStatus.failed);
      expect(read('here/a.txt'), 'new');
    });

    test('a source that is gone fails and deletes nothing', () async {
      write('there/a.txt', 'keep');
      for (final mode in [TransferMode.sync, TransferMode.move]) {
        final job = await send('a.txt', TransferOptions(mode: mode));
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('not found'));
        expect(read('there/a.txt'), 'keep');
      }
    });

    test('the filters of the dialog still count', () async {
      write('here/a.txt');
      var job = await send(
        'a.txt',
        const TransferOptions(mode: TransferMode.move, excludes: ['*.txt']),
      );
      expect(job.status, JobStatus.failed);
      expect(job.error, contains('filters'));
      expect(read('here/a.txt'), 'new');
      expect(read('there/a.txt'), isNull);
      job = await send('a.txt', const TransferOptions(includes: ['*.txt']));
      expect(job.status, JobStatus.success, reason: job.error);
      expect(read('there/a.txt'), 'new');
    });

    test('a dry run changes nothing', () async {
      write('here/a.txt');
      write('there/a.txt', 'older');
      final job = await send(
        'a.txt',
        const TransferOptions(mode: TransferMode.move, dryRun: true),
      );
      expect(job.status, JobStatus.success, reason: job.error);
      expect(read('here/a.txt'), 'new');
      expect(read('there/a.txt'), 'older');
    });

    test('keep replaced files keeps the old one', () async {
      write('here/a.txt', 'newer');
      write('there/a.txt', 'old');
      final job = await send(
        'a.txt',
        const TransferOptions(mode: TransferMode.sync, keepReplaced: true),
      );
      expect(job.status, JobStatus.success, reason: job.error);
      expect(read('there/a.txt'), 'newer');
      // The replaced version is kept under the time it was replaced.
      final kept = Directory('${root.path}/there')
          .listSync()
          .whereType<File>()
          .where(
            (f) => RegExp(
              r'^a\.replaced-\d{8}-\d{9}\.txt$',
            ).hasMatch(f.uri.pathSegments.last),
          );
      expect(kept.map((f) => f.readAsStringSync()), ['old']);
    });

    test('the command on the tab does the same', () async {
      for (final name in _names) {
        write('here/dir/$name');
        final options = oneFileOnly(const TransferOptions(), name);
        final cmd = rcloneCmdPreview(
          options,
          '${here.fs}dir',
          '${root.path}/there/',
        );
        final done = await Process.run('sh', [
          '-c',
          '"$exe" ${cmd.substring('rclone '.length)} --config /dev/null',
        ]);
        expect(done.exitCode, 0, reason: '$cmd\n${done.stderr}');
        expect(read('there/$name'), 'new', reason: cmd);
      }
    });
  });
}

/// "Keep replaced files" against the real engine: every replaced version
/// stays. Opt-in: set AIRCLONE_RCLONE to an rclone 1.76.1 executable.
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/backup_prune.dart';
import 'package:airclone/src/state/backup_retention.dart';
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

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

  group('replaced files', skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory root;
    late ProviderContainer c;

    File file(String path) => File('${root.path}/$path');
    void write(String path, String contents) => file(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(contents);
    List<String> names(String dir) => [
      for (final e in Directory('${root.path}/$dir').listSync())
        if (e is File) e.path.split('/').last,
    ]..sort();

    /// The kept files of [live] in `there`, by what is in them.
    Map<String, String> kept() => {
      for (final n in names('there'))
        if (isReplacedVersion(n)) file('there/$n').readAsStringSync(): n,
    };

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({});
      root = Directory.systemTemp.createTempSync('airclone-kept');
      Directory('${root.path}/here').createSync();
      Directory('${root.path}/there').createSync();
      final cfg = file('rclone.conf')..writeAsStringSync('');
      final client = HttpRcloneClient(
        instanceTag: 'kepttest',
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
    });

    Future<Job> ended(int id) async {
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (DateTime.now().isBefore(deadline)) {
        final job = c
            .read(jobsControllerProvider)
            .firstWhere((j) => j.id == id);
        if (job.status == JobStatus.success || job.status == JobStatus.failed) {
          return job;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      fail('the job did not end');
    }

    Future<Job> run(TransferOptions options) async => ended(
      await c
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: '${root.path}/here',
            dstFs: '${root.path}/there',
            srcLabel: 'here',
            dstLabel: 'there',
            options: options,
          ),
    );

    /// Restoring is copying a kept file out of the folder under its own name.
    Future<String> restored(String name) async {
      final client = c.read(engineControllerProvider).client!;
      await client.rpc('operations/copyfile', {
        'srcFs': '${root.path}/there',
        'srcRemote': name,
        'dstFs': '${root.path}/back',
        'dstRemote': liveNameFor(name),
      });
      final back = file('back/${liveNameFor(name)}');
      final contents = back.readAsStringSync();
      back.deleteSync();
      return contents;
    }

    for (final mode in [
      TransferMode.copy,
      TransferMode.sync,
      TransferMode.move,
    ]) {
      test('${mode.name}: four replacements, each can be restored', () async {
        final options = TransferOptions(mode: mode, keepReplaced: true);
        for (var v = 0; v <= 4; v++) {
          write('here/report.pdf', 'version ${'x' * v}');
          final job = await run(options);
          expect(job.status, JobStatus.success, reason: '${job.error}');
        }
        expect(file('there/report.pdf').readAsStringSync(), 'version xxxx');
        expect(kept(), hasLength(4));
        expect(names('there'), hasLength(5));
        for (var v = 0; v < 4; v++) {
          final name = kept()['version ${'x' * v}']!;
          expect(replacedAt(name), isNotNull, reason: name);
          expect(liveNameFor(name), 'report.pdf');
          expect(await restored(name), 'version ${'x' * v}');
        }
      });
    }

    test('sync leaves kept files as they are, with filters too', () async {
      const options = TransferOptions(
        mode: TransferMode.sync,
        keepReplaced: true,
        includes: ['*.txt', '*.tar.gz', '.env', 'Makefile'],
      );
      const all = ['a.txt', 'b.tar.gz', '.env', 'Makefile'];
      for (final v in ['one', 'three']) {
        for (final n in all) {
          write('here/$n', v);
        }
        expect((await run(options)).status, JobStatus.success);
      }
      for (final n in all) {
        file('here/$n').deleteSync();
      }
      expect((await run(options)).status, JobStatus.success);
      final before = names('there');
      expect(before, hasLength(all.length * 2));
      write('here/new.txt', 'new');
      expect((await run(options)).status, JobStatus.success);
      expect(names('there'), [...before, 'new.txt']..sort());
    });

    test('a file kept under the name of before is renamed once, '
        'not lost', () async {
      const options = TransferOptions(
        mode: TransferMode.sync,
        keepReplaced: true,
      );
      write('there/a.replaced.txt', 'old');
      write('here/b.txt', 'b');
      expect((await run(options)).status, JobStatus.success);
      final first = names('there');
      write('here/c.txt', 'c');
      expect((await run(options)).status, JobStatus.success);
      expect(names('there'), [...first, 'c.txt']..sort());
      expect(kept().keys, ['old']);
    });

    test('cleanup counts from the replacement, not from the file', () async {
      const options = TransferOptions(keepReplaced: true);
      write('here/a.txt', 'one');
      await run(options);
      // Last changed long before it is replaced.
      file('there/a.txt').setLastModifiedSync(DateTime(2001));
      write('here/a.txt', 'three');
      await run(options);
      Future<int> prunable(DateTime at) async =>
          (await c
                  .read(backupPrunerProvider)
                  .prune(fs: '${root.path}/there', retentionDays: 30, now: at))
              .candidates
              .length;
      expect(await prunable(DateTime.now()), 0);
      expect(await prunable(DateTime.now().add(const Duration(days: 31))), 1);
    });

    test('a name too long for the storage is not overwritten', () async {
      final name = '${'n' * 240}.txt';
      write('there/$name', 'old');
      write('here/$name', 'newer');
      final job = await run(const TransferOptions(keepReplaced: true));
      expect(job.status, JobStatus.failed);
      expect(file('there/$name').readAsStringSync(), 'old');
    });
  });
}

import 'dart:async';
import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/file_undo.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

/// Counts what is asked about or done to files; not the watching of jobs.
class _Counting extends HttpRcloneClient {
  _Counting({
    required super.instanceTag,
    required super.rclonePath,
    required super.configPath,
  });

  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? args,
  ]) {
    if (method.startsWith('operations/') || method.startsWith('sync/')) {
      calls.add(method);
    }
    return super.rpc(method, args);
  }
}

class _Ready extends EngineController {
  _Ready(this.client);
  final RcloneClient client;

  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: client);
}

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

  group('undo with rclone', skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory root;
    late ProviderContainer c;
    late FileOps ops;
    late TransferService transfers;
    late Remote here;
    late Remote there;
    late _Counting engine;

    File file(String path) => File('${root.path}/$path');

    void write(String path, [String contents = 'original']) {
      file(path)
        ..createSync(recursive: true)
        ..writeAsStringSync(contents);
    }

    List<UndoAction> history() => c.read(undoHistoryProvider);
    UndoItem last() {
      expect(
        history(),
        isNotEmpty,
        reason: 'A completed operation was recorded',
      );
      return c.read(undoHistoryProvider.notifier).take()!.items.single;
    }

    setUp(() async {
      root = Directory.systemTemp.createTempSync('airclone-undo');
      Directory('${root.path}/here').createSync();
      Directory('${root.path}/there').createSync();
      final cfg = file('rclone.conf')
        ..writeAsStringSync('[backups]\ntype = local\n');
      final client = engine = _Counting(
        instanceTag: 'undo-test',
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
      ops = c.read(fileOpsProvider);
      transfers = c.read(transferServiceProvider);
      here = Remote(
        name: 'Here',
        fs: '${root.path}/here/',
        type: 'local',
        isLocal: true,
      );
      there = Remote(
        name: 'Backups',
        fs: 'backups:${root.path}/there/',
        type: 'local',
      );
    });

    test('two undos, including a case-only rename', () async {
      write('here/old.txt');
      await ops.rename(here, 'old.txt', 'notes.txt', recordUndo: true);
      await ops.rename(here, 'notes.txt', 'Notes.txt', recordUndo: true);
      expect(history(), hasLength(2));
      expect(history().first.label, 'Undo rename of "Notes.txt"');
      expect(await ops.undoRename(last(), valid: () => true), isNull);
      expect(await ops.undoRename(last(), valid: () => true), isNull);
      expect(file('here/old.txt').readAsStringSync(), 'original');
      expect(history(), isEmpty);
    });

    test('a remote that is removed takes the history with it', () async {
      write('here/old.txt');
      await ops.rename(here, 'old.txt', 'new.txt', recordUndo: true);
      expect(history(), hasLength(1));
      await c.read(remotesProvider.future);
      await engine.rpc('config/delete', {'name': 'backups'});
      c.invalidate(remotesProvider);
      await c.read(remotesProvider.future);
      expect(history(), isEmpty);
    });

    test('a folder that changed after rename moves back as it is', () async {
      write('here/old/a.txt');
      await ops.rename(here, 'old', 'new', isDir: true, recordUndo: true);
      final item = last();
      write('here/new/b.txt');
      expect(await ops.undoRename(item, valid: () => true), isNull);
      expect(file('here/old/a.txt').readAsStringSync(), 'original');
      expect(file('here/old/b.txt').readAsStringSync(), 'original');
    });

    test('a file that changed after rename is left in place', () async {
      write('here/old.txt');
      await ops.rename(here, 'old.txt', 'new.txt', recordUndo: true);
      final item = last();
      write('here/new.txt', 'something else entirely');
      expect(
        await ops.undoRename(item, valid: () => true),
        contains('changed'),
      );
      expect(file('here/old.txt').existsSync(), isFalse);
    });

    test('a folder with its empty children moves back', () async {
      write('here/old/deep/a.txt');
      Directory('${root.path}/here/old/empty').createSync();
      await ops.rename(here, 'old', 'new', isDir: true, recordUndo: true);
      expect(await ops.undoRename(last(), valid: () => true), isNull);
      expect(file('here/old/deep/a.txt').readAsStringSync(), 'original');
      expect(Directory('${root.path}/here/old/empty').existsSync(), isTrue);
    });

    test('the old name is taken by a broken link', () async {
      write('here/old');
      await ops.rename(here, 'old', 'new', recordUndo: true);
      final link = Link('${root.path}/here/old')..createSync('nowhere');
      expect(
        await ops.undoRename(last(), valid: () => true),
        contains('taken'),
      );
      expect(link.targetSync(), 'nowhere');
      expect(file('here/new').readAsStringSync(), 'original');
    }, skip: Platform.isWindows ? 'Requires fixture symlink privilege' : false);

    test('undo renames the link itself', () async {
      write('here/target');
      Link('${root.path}/here/old').createSync('target');
      await ops.rename(here, 'old', 'new', recordUndo: true);
      expect(await ops.undoRename(last(), valid: () => true), isNull);
      expect(Link('${root.path}/here/old').targetSync(), 'target');
      expect(file('here/target').readAsStringSync(), 'original');
    }, skip: Platform.isWindows ? 'Requires fixture symlink privilege' : false);

    test('cross-remote undo uses a tracked job', () async {
      write('here/old/move.txt');
      final arrived = Completer<UndoItem?>();
      await transfers.transfer(
        srcRemote: here,
        srcPath: 'old/move.txt',
        dstRemote: there,
        dstPath: 'move.txt',
        type: JobType.move,
        onArrival: arrived.complete,
      );
      final item = await arrived.future;
      expect(item, isNotNull);
      expect(await transfers.undoMove(item!, valid: () => true), isNull);
      expect(file('here/old/move.txt').readAsStringSync(), 'original');
      expect(file('there/move.txt').existsSync(), isFalse);
      expect(c.read(jobsControllerProvider).map((j) => j.status), [
        JobStatus.success,
        JobStatus.success,
      ]);
    });

    test('recording a move costs one call for each file', () async {
      Future<int> move(String from, {required bool record}) async {
        for (var i = 0; i < 100; i++) {
          write('here/$from/f$i');
        }
        engine.calls.clear();
        final done = <Future<void>>[];
        for (var i = 0; i < 100; i++) {
          final ended = Completer<void>();
          done.add(ended.future);
          await transfers.transfer(
            srcRemote: here,
            srcPath: '$from/f$i',
            dstRemote: there,
            dstPath: '$from-f$i',
            type: JobType.move,
            onArrival: record
                ? (item) {
                    expect(item, isNotNull);
                    ended.complete();
                  }
                : null,
            finished: record ? null : (_) => ended.complete(),
          );
        }
        await Future.wait(done);
        return engine.calls.length;
      }

      final plain = await move('plain', record: false);
      final recorded = await move('recorded', record: true);
      expect(recorded - plain, lessThanOrEqualTo(100));
    });

    test('recording a folder rename costs no more for what is in it', () async {
      Future<int> rename(String name, int files, {required bool record}) async {
        for (var i = 0; i < files; i++) {
          write('here/$name/deep/f$i');
        }
        engine.calls.clear();
        await ops.rename(
          here,
          name,
          '$name-renamed',
          isDir: true,
          recordUndo: record,
        );
        return engine.calls.length;
      }

      final plain = await rename('plain', 3, record: false);
      final recorded = await rename('recorded', 300, record: true);
      expect(history(), hasLength(1));
      expect(recorded - plain, lessThanOrEqualTo(2));
    });

    test('a queued move stopped before dispatch is never recorded', () async {
      write('here/keep.txt');
      c.read(queuePausedProvider.notifier).toggle();
      final arrived = Completer<UndoItem?>();
      await transfers.transfer(
        srcRemote: here,
        srcPath: 'keep.txt',
        dstRemote: there,
        dstPath: 'keep.txt',
        type: JobType.move,
        onArrival: arrived.complete,
      );
      final id = c.read(jobsControllerProvider).single.id;
      await c.read(jobsControllerProvider.notifier).stop(id);
      expect(await arrived.future, isNull);
      expect(file('here/keep.txt').readAsStringSync(), 'original');
    });
  });
}

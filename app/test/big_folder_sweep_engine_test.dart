/// Sweep the user actions in a partial (big) S3 folder against the real engine
/// and FakeS3, counting every top-level listing page each action asks for.
/// Opt-in: set AIRCLONE_RCLONE.
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/big_folder_paging.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/delete_service.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_flags.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/file_undo.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/linux/linux_facts.dart';
import 'package:airclone/src/ui/paste_action.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/undo_action.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_s3.dart';

const _s3 = Remote(name: 'fx', type: 's3', fs: 'fx:');

class _RealHttpOverrides extends HttpOverrides {}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
  @override
  Future<void> bootstrap() async {}
  void stop() => state = const EngineUi(phase: EnginePhase.starting);
}

class _Flags extends EngineFlags {
  @override
  String build() => '';
}

RcloneFile _folder(String name) =>
    RcloneFile(name: name, path: name, size: -1, isDir: true);

RcloneFile _file(String name) =>
    RcloneFile(name: name, path: name, isDir: false, size: 2);

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group(
    'partial folder action sweep (real engine)',
    skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false,
    () {
      late FakeS3 fake;
      late Directory temp;
      late HttpRcloneClient raw;
      late ProviderContainer c;
      late FileOps ops;
      var closed = false;

      setUp(() async {
        HttpOverrides.global = _RealHttpOverrides();
        SharedPreferences.setMockInitialValues({});
        fake = FakeS3();
        await fake.start();
        temp = Directory.systemTemp.createTempSync('airclone-sweep-');
        final config = File('${temp.path}/r.conf')
          ..writeAsStringSync('''
[fx]
type = s3
provider = Other
endpoint = ${fake.endpoint}
access_key_id = x
secret_access_key = y
force_path_style = true
list_version = 2
''');
        raw = HttpRcloneClient(
          instanceTag: 'sweep',
          rclonePath: exe,
          configPath: config.path,
        );
        await raw.start();
        c = ProviderContainer(
          overrides: [
            engineControllerProvider.overrideWith(() => _Engine(raw)),
            engineFlagsProvider.overrideWith(_Flags.new),
          ],
        );
        ops = c.read(fileOpsProvider);
      });

      tearDown(() async {
        if (!closed) {
          c.dispose();
          await raw.quit();
        }
        closed = false;
        await fake.close();
        temp.deleteSync(recursive: true);
      });

      testWidgets('every listed action counts its top-level pages', (
        tester,
      ) async {
        for (var i = 0; i < 50000; i++) {
          fake.put('b', 'big/f${i.toString().padLeft(5, '0')}', [1]);
        }
        fake.put('b', 'big/a-file.txt', [1, 2]);
        fake.put('b', 'big/b-dup.txt', [9]);
        fake.put('b', 'big/keep-folder/inside.txt', [3]);
        fake.put('b', 'big/del-folder/inside.txt', [4]);
        fake.put('b', 'big/del-folder2/inside.txt', [4]);
        fake.put('b', 'src/paste.txt', [4]);
        fake.put('b', 'src/move.txt', [5]);
        fake.put('b', 'src/p-folder/inside.txt', [6]);
        fake.put('b', 'src/m-folder/inside.txt', [7]);

        late BuildContext wctx;
        late WidgetRef wref;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Consumer(
                builder: (ctx, ref, _) {
                  wctx = ctx;
                  wref = ref;
                  return const Scaffold(body: SizedBox());
                },
              ),
            ),
          ),
        );
        await tester.pump();

        final ctrl = c.read(browserAProvider.notifier);
        final savedFallthrough = bigFolderFallthrough;
        bigFolderFallthrough = const Duration(milliseconds: 40);
        addTearDown(() => bigFolderFallthrough = savedFallthrough);
        unawaited(ctrl.open(_s3, path: 'b/big'));
        Future<void> wait(bool Function() done) async {
          final sw = Stopwatch()..start();
          while (!done() && sw.elapsed < const Duration(seconds: 30)) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 2)),
            );
            await tester.pump(const Duration(milliseconds: 10));
          }
          expect(done(), isTrue);
        }

        await wait(() => c.read(browserAProvider).entries.length == 5000);
        expect(c.read(browserAProvider).bigFolder?.incomplete, isTrue);

        Future<void> waitJobs() async {
          final sw = Stopwatch()..start();
          while (sw.elapsed < const Duration(seconds: 20)) {
            final jobs = c.read(jobsControllerProvider);
            if (jobs.isNotEmpty && jobs.every((j) => j.isFinished)) return;
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }
          fail('jobs did not finish');
        }

        final counts = <String, String>{};
        Future<void> measure(String label, Future<void> Function() act) async {
          fake.queries.clear();
          await act();
          await tester.pump();
          final top = [
            for (final q in fake.queries)
              if ((q.queryParameters['prefix'] ?? '') == 'big/' &&
                  (q.queryParameters['max-keys'] ?? '') == '1000' &&
                  (q.queryParameters['delimiter'] ?? '') == '/')
                q,
          ];
          final bigPages = [
            for (final q in fake.queries)
              if ((q.queryParameters['prefix'] ?? '') == 'big/' &&
                  (q.queryParameters['max-keys'] ?? '') == '1000')
                q,
          ];
          final folderPages = [
            for (final q in fake.queries)
              if ((q.queryParameters['prefix'] ?? '').startsWith('big/') &&
                  (q.queryParameters['prefix'] ?? '') != 'big/' &&
                  (q.queryParameters['max-keys'] ?? '') == '1000')
                q,
          ];
          final otherPages = [
            for (final q in fake.queries)
              if (!(q.queryParameters['prefix'] ?? '').startsWith('big/') &&
                  (q.queryParameters['max-keys'] ?? '') == '1000')
                q,
          ];
          final small = [
            for (final q in fake.queries)
              if ((q.queryParameters['max-keys'] ?? '') == '1') q,
          ];
          counts[label] =
              '${top.length} top, ${bigPages.length} all-big, '
              '${folderPages.length} inside-big, ${otherPages.length} elsewhere, '
              '${small.length} small';
        }

        Future<bool> send({
          required String parent,
          required String name,
          required JobType type,
        }) async {
          var ran = false;
          unawaited(
            transferNamesIntoFolder(
              wctx,
              wref,
              srcRemote: _s3,
              srcParentPath: parent,
              names: [name],
              destRemote: _s3,
              destPath: 'b/big',
              type: type,
              refreshPaneIndex: 0,
              destinationPartial: true,
            ).then((v) => ran = v),
          );
          await wait(() => ran);
          await waitJobs();
          return ran;
        }

        await measure('new folder', () async {
          await tester.runAsync(() async {
            await ops.newFolder(_s3, 'b/big', 'fresh', parentPartial: true);
            await ctrl.refresh();
          });
        });

        await measure('copy file in', () async {
          expect(
            await send(parent: 'b/src', name: 'paste.txt', type: JobType.copy),
            isTrue,
          );
        });
        await measure('move file in', () async {
          expect(
            await send(parent: 'b/src', name: 'move.txt', type: JobType.move),
            isTrue,
          );
        });
        await measure('copy folder in', () async {
          expect(
            await send(parent: 'b/src', name: 'p-folder', type: JobType.copy),
            isTrue,
          );
        });
        await measure('move folder in', () async {
          expect(
            await send(parent: 'b/src', name: 'm-folder', type: JobType.move),
            isTrue,
          );
        });

        Future<void> undoNamed(String part) async {
          final action = c
              .read(undoHistoryProvider)
              .firstWhere(
                (a) =>
                    a.label.contains(part) ||
                    a.items.any((i) => i.name.contains(part)),
              );
          final done = undoFileAction(wctx, wref, expected: action);
          await wait(() => !c.read(undoRunningProvider));
          await done;
        }

        await measure('undo move file', () async {
          await undoNamed('move.txt');
        });
        if (c
            .read(undoHistoryProvider)
            .any(
              (a) =>
                  a.label.contains('move') &&
                  a.items.any((i) => i.name.contains('m-folder')),
            )) {
          await measure('undo move folder', () async {
            await undoNamed('m-folder');
          });
        }

        await measure('details file', () async {
          await tester.runAsync(() async {
            await linuxReported(
              raw,
              _s3,
              EntryLoc(
                parentPath: 'b/big',
                file: _file('a-file.txt'),
                siblings: const [],
                visibleSiblings: const [],
              ),
              date: (_) => '',
            );
          });
        });
        await measure('details folder', () async {
          await tester.runAsync(() async {
            await linuxReported(
              raw,
              _s3,
              EntryLoc(
                parentPath: 'b/big',
                file: _folder('keep-folder'),
                siblings: const [],
                visibleSiblings: const [],
              ),
              date: (_) => '',
              partialFolder: true,
            );
          });
        });
        await measure('size selected folder', () async {
          await tester.runAsync(() async {
            await ops.folderSize('fx:b/big/keep-folder');
          });
        });
        await measure('share file', () async {
          await tester.runAsync(() async {
            await RcApi(raw).operations.publicLink(_s3.fs, 'b/big/a-file.txt');
          });
        });
        await measure('share folder', () async {
          await tester.runAsync(() async {
            try {
              await RcApi(
                raw,
              ).operations.publicLink(_s3.fs, 'b/big/keep-folder');
            } on RcloneException {
              // S3 folders have no share link; still no listing.
            }
          });
        });

        await measure('rename file + reload', () async {
          await tester.runAsync(() async {
            await ops.rename(
              _s3,
              'b/big/a-file.txt',
              'renamed.txt',
              isDir: false,
              recordUndo: true,
              folderPartial: true,
            );
            await ctrl.reloadFolders(['b/big']);
          });
        });
        await measure('undo rename file', () async {
          await undoNamed('renamed.txt');
        });
        await measure('rename folder + reload', () async {
          await tester.runAsync(() async {
            await ops.rename(
              _s3,
              'b/big/keep-folder',
              'keep-folder2',
              isDir: true,
              recordUndo: true,
              folderPartial: true,
            );
            await ctrl.reloadFolders(['b/big']);
          });
        });
        await measure('undo rename folder', () async {
          await undoNamed('keep-folder2');
        });

        await measure('delete several', () async {
          await tester.runAsync(() async {
            await c.read(deleteServiceProvider).deleteAll(_s3, [
              (parentPath: 'b/big', file: _folder('del-folder')),
              (parentPath: 'b/big', file: _folder('del-folder2')),
              (parentPath: 'b/big', file: _file('b-dup.txt')),
            ], explain: (_) => null);
            await ctrl.reloadFolders(['b/big']);
          });
        });

        await measure('size open big folder', () async {
          await tester.runAsync(() async {
            await ops.folderSize('fx:b/big');
          });
        });

        // ignore: avoid_print
        print('SWEEP counts: $counts');
        for (final e in counts.entries) {
          if (e.key == 'size open big folder') continue;
          final top = int.parse(e.value.split(' top,').first);
          expect(top, lessThanOrEqualTo(6), reason: '${e.key}: ${e.value}');
        }
        c.dispose();
        closed = true;
        await tester.runAsync(() => raw.quit());
        await tester.pump(const Duration(seconds: 20));
      });
    },
  );
}

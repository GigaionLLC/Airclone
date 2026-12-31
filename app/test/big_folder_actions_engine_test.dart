/// End-to-end actions in a partial S3 folder with the real engine and a fake
/// S3 that counts ListObjects requests. Opt-in: set AIRCLONE_RCLONE.
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/big_folder_paging.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_flags.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/file_undo.dart';
import 'package:airclone/src/state/jobs_controller.dart';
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

/// Records every rc call and forwards to the real client.
class _Log implements RcloneClient, ObjectUploader {
  _Log(this.inner);
  final RcloneClient inner;
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    calls.add((method, Map<String, dynamic>.from(params ?? const {})));
    return params == null ? inner.rpc(method) : inner.rpc(method, params);
  }

  @override
  ObjectRef objectRef(String fs, String remote) => inner.objectRef(fs, remote);

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) => (inner as ObjectUploader).putObject(fs, remote, bytes, length: length);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group(
    'partial folder actions (real engine)',
    skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false,
    () {
      late FakeS3 fake;
      late Directory temp;
      late HttpRcloneClient raw;
      late _Log client;
      late ProviderContainer c;
      var closed = false;

      setUp(() async {
        HttpOverrides.global = _RealHttpOverrides();
        SharedPreferences.setMockInitialValues({});
        fake = FakeS3();
        await fake.start();
        temp = Directory.systemTemp.createTempSync('airclone-bigactions-');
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
          instanceTag: 'bigactions',
          rclonePath: exe,
          configPath: config.path,
        );
        await raw.start();
        client = _Log(raw);
        c = ProviderContainer(
          overrides: [
            engineControllerProvider.overrideWith(() => _Engine(client)),
            engineFlagsProvider.overrideWith(_Flags.new),
          ],
        );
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

      testWidgets(
        'paste, move, rename file and folder, new folder, duplicate, keep-both and undo never list the folder',
        (tester) async {
          for (var i = 0; i < 50000; i++) {
            fake.put('b', 'big/f${i.toString().padLeft(5, '0')}', [1]);
          }
          fake.put('b', 'big/a-file.txt', [1, 2]);
          fake.put('b', 'big/b-dup.txt', [9]);
          fake.put('b', 'big/c-folder/inside.txt', [3]);
          fake.put('b', 'src/paste.txt', [4]);
          fake.put('b', 'src/move.txt', [5]);
          fake.put('b', 'src/b-dup.txt', [6]);
          fake.put('b', 'src/c-folder/in.txt', [7]);
          Directory('${temp.path}/big').createSync();
          File('${temp.path}/big/local.txt').writeAsStringSync('local');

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

          // Open the partial folder through the controller, then reset counters.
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

          void reset() {
            client.calls.clear();
            fake.queries.clear();
            fake.requests.clear();
          }

          String rcPath(Map<String, dynamic> p) {
            final fs = '${p['fs'] ?? ''}';
            final remote = '${p['remote'] ?? ''}';
            final full = fs.endsWith(':') || fs.endsWith('/')
                ? '$fs$remote'
                : remote.isEmpty
                ? fs
                : '$fs/$remote';
            return full.replaceAll(RegExp(r'/+$'), '');
          }

          /// Asserts one action never issues a full listing of `b/big`, never
          /// stats its root, never runs a size job, and stays within the small
          /// max-keys=1 name checks and bounded partial-refresh pages.
          final measured = <String, String>{};
          void verify(
            String what, {
            required int maxSmall,
            required int maxRootPages,
          }) {
            final small = <String>[];
            final rootPages = <String>[];
            for (final q in fake.queries) {
              final prefix = q.queryParameters['prefix'] ?? '';
              final maxKeys = q.queryParameters['max-keys'] ?? '';
              final token = q.queryParameters['continuation-token'];
              if (maxKeys == '1') {
                small.add(prefix);
              } else if (prefix == 'big/' && maxKeys == '1000') {
                rootPages.add(token ?? 'start');
                if (token != null) {
                  final at = int.tryParse(token);
                  expect(at, isNotNull, reason: '$what token $token');
                  expect(at!, lessThanOrEqualTo(6000), reason: '$what $token');
                }
              } else {
                // Only named subfolders (source or the moved/copied folder)
                // may be listed, never the bucket root or the partial folder.
                expect(
                  prefix,
                  isNot(anyOf('', 'big', 'big/')),
                  reason: '$what listed $prefix max=$maxKeys',
                );
              }
            }
            expect(
              small.length,
              lessThanOrEqualTo(maxSmall),
              reason: '$what small=$small',
            );
            expect(
              rootPages.length,
              lessThanOrEqualTo(maxRootPages),
              reason: '$what root pages=$rootPages',
            );
            measured[what] =
                '${small.length} small, '
                '${rootPages.length} refresh pages';
            for (final (method, params) in client.calls) {
              expect(method, isNot('operations/size'), reason: what);
              final path = rcPath(params);
              if (method == 'operations/list') {
                expect(path, isNot('fx:b/big'), reason: '$what listed root');
              }
              if (method == 'operations/stat') {
                expect(path, isNot('fx:b/big'), reason: '$what stat root');
                if (path.startsWith('fx:b/big/')) {
                  final opt = params['opt'];
                  expect(
                    opt is Map && opt['filesOnly'] == true,
                    isTrue,
                    reason: '$what stat $path opt=$opt',
                  );
                }
              }
            }
          }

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

          Future<bool> send({
            required String parent,
            required List<String> names,
            required JobType type,
            Remote? src,
            bool keepBothDialog = false,
          }) async {
            var ran = false;
            unawaited(
              transferNamesIntoFolder(
                wctx,
                wref,
                srcRemote: src ?? _s3,
                srcParentPath: parent,
                names: names,
                destRemote: _s3,
                destPath: 'b/big',
                type: type,
                refreshPaneIndex: 0,
                destinationPartial: true,
              ).then((v) => ran = v),
            );
            if (keepBothDialog) {
              await wait(() => find.text('Keep both').evaluate().isNotEmpty);
              await tester.tap(find.text('Keep both'));
              await tester.pump();
            }
            await wait(() => ran);
            await waitJobs();
            return ran;
          }

          // Paste a file from another folder.
          reset();
          expect(
            await send(
              parent: 'b/src',
              names: const ['paste.txt'],
              type: JobType.copy,
            ),
            isTrue,
          );
          verify('paste', maxSmall: 2, maxRootPages: 6);
          expect(fake.object('b', 'big/paste.txt'), isNotNull);
          // Move a file into the partial folder, then undo it later.
          reset();
          expect(
            await send(
              parent: 'b/src',
              names: const ['move.txt'],
              type: JobType.move,
            ),
            isTrue,
          );
          verify('move', maxSmall: 4, maxRootPages: 6);
          expect(fake.object('b', 'big/move.txt'), isNotNull);
          // Duplicate a file inside the partial folder.
          reset();
          expect(
            await send(
              parent: 'b/big',
              names: const ['a-file.txt'],
              type: JobType.copy,
            ),
            isTrue,
          );
          verify('duplicate', maxSmall: 6, maxRootPages: 6);
          expect(fake.object('b', 'big/a-file (2).txt'), isNotNull);
          // Keep both for a file collision.
          reset();
          expect(
            await send(
              parent: 'b/src',
              names: const ['b-dup.txt'],
              type: JobType.copy,
              keepBothDialog: true,
            ),
            isTrue,
          );
          verify('keep-both', maxSmall: 6, maxRootPages: 6);
          expect(fake.object('b', 'big/b-dup (2).txt'), isNotNull);
          // Keep both for a folder collision (includes its replacement look).
          reset();
          expect(
            await send(
              parent: 'b/src',
              names: const ['c-folder'],
              type: JobType.copy,
              keepBothDialog: true,
            ),
            isTrue,
          );
          verify('keep-both folder', maxSmall: 12, maxRootPages: 6);
          expect(fake.object('b', 'big/c-folder (2)/in.txt'), isNotNull);
          // Paste a local file whose source folder has the same name as the
          // destination folder (SamePlace must not list the partial folder).
          reset();
          final local = Remote(
            name: 'local',
            type: 'local',
            fs: '${temp.path}/',
            isLocal: true,
          );
          expect(
            await send(
              parent: 'big',
              names: const ['local.txt'],
              type: JobType.copy,
              src: local,
            ),
            isTrue,
          );
          verify('local paste', maxSmall: 2, maxRootPages: 6);
          expect(fake.object('b', 'big/local.txt'), isNotNull);
          // Undo the move through the real action (refresh both panes).
          final history = c.read(undoHistoryProvider);
          final moveAction = history.firstWhere(
            (a) => a.label.contains('move'),
          );
          reset();
          final undo = undoFileAction(wctx, wref, expected: moveAction);
          await wait(() => !c.read(undoRunningProvider));
          await undo;
          verify('undo move', maxSmall: 2, maxRootPages: 0);
          expect(fake.object('b', 'src/move.txt'), isNotNull);
          expect(fake.object('b', 'big/move.txt'), isNull);
          // The jobs-done refresh HomeScreen runs after a job finishes.
          reset();
          await tester.runAsync(() => ctrl.refresh());
          await tester.pump();
          verify('refresh after undo', maxSmall: 0, maxRootPages: 6);
          expect(c.read(browserAProvider).entries.length, 5000);
          // Rename a file in place and reload through the controller.
          reset();
          final ops = c.read(fileOpsProvider);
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
          await tester.pump();
          verify('rename file', maxSmall: 8, maxRootPages: 6);
          expect(fake.object('b', 'big/renamed.txt'), isNotNull);
          // Undo that rename (undoFileAction refreshes both panes).
          final renameAction = c.read(undoHistoryProvider).first;
          reset();
          final undoRename = undoFileAction(wctx, wref, expected: renameAction);
          await wait(() => !c.read(undoRunningProvider));
          await undoRename;
          verify('undo rename file', maxSmall: 14, maxRootPages: 6);
          expect(fake.object('b', 'big/a-file.txt'), isNotNull);
          // Rename a folder in place and reload through the controller.
          reset();
          await tester.runAsync(() async {
            await ops.rename(
              _s3,
              'b/big/c-folder',
              'c-folder2',
              isDir: true,
              recordUndo: true,
              folderPartial: true,
            );
            await ctrl.reloadFolders(['b/big']);
          });
          await tester.pump();
          verify('rename folder', maxSmall: 14, maxRootPages: 6);
          expect(fake.object('b', 'big/c-folder2/inside.txt'), isNotNull);
          // New folder: the partial precheck and creation check use the direct
          // client, then the controller pages the folder again.
          reset();
          await tester.runAsync(() async {
            expect(
              await ops.nameTaken(_s3, 'b/big', 'fresh'),
              S3NameTaken.none,
            );
            await ops.newFolder(_s3, 'b/big', 'fresh', parentPartial: true);
            await ctrl.refresh();
          });
          await tester.pump();
          verify('new folder', maxSmall: 8, maxRootPages: 6);
          expect(fake.object('b', 'big/fresh/.airclone'), isNotNull);
          // ignore: avoid_print
          print('partial action ListObjects counts: $measured');

          c.dispose();
          closed = true;
          await tester.runAsync(() => raw.quit());
          await tester.pump(const Duration(seconds: 20));
        },
      );
    },
  );
}

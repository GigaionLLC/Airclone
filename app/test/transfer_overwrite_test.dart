/// Nothing the app copies, moves or uploads may land on a file that the user was
/// not asked about, whatever the screen shows and whichever way it is sent.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/browser_transfer_actions.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/commands/file_actions.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone/src/ui/paste_action.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

const _disk = Remote(
  name: 'Disk (C:)',
  type: 'local',
  fs: 'C:/',
  isLocal: true,
);
const _pinned = Remote(
  name: 'Me',
  type: 'local',
  fs: 'C:/Users/me/',
  isLocal: true,
);

/// Remotes as sets of paths; a folder ends in a slash.
class _Client implements RcloneClient, ObjectUploader {
  _Client([this.files = const {}]);

  Map<String, Set<String>> files;

  /// By fs; null is no answer.
  Map<String, bool?> ignoresCase = {};
  final calls = <(String, Map<String, dynamic>)>[];
  final uploads = <String>[];
  Completer<void>? holdUpload;
  Object? listError;
  bool finished = false;
  Completer<void>? holdRmdir;

  List<Map<String, dynamic>> sent(String method) => [
    for (final (m, p) in calls)
      if (m == method) p,
  ];

  /// Every transfer, as `from > to`.
  List<String> get transfers => [
    for (final (m, p) in calls)
      if (m.startsWith('sync/') ||
          m == 'operations/copyfile' ||
          m == 'operations/movefile')
        '${p['srcFs']}${p['srcRemote'] ?? ''} > '
            '${p['dstFs']}${p['dstRemote'] ?? ''}',
  ];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    calls.add((method, p));
    String at() =>
        '${p['fs']}${p['remote']}'.replaceFirst(':local,copy_links=true:', '');
    switch (method) {
      case 'operations/list':
        if (listError != null) throw listError!;
        var folder = at();
        if (!folder.endsWith('/') && !folder.endsWith(':')) folder += '/';
        final names = <String, bool>{};
        for (final MapEntry(key: fs, value: paths) in files.entries) {
          for (final path in paths) {
            final full = '$fs$path';
            if (!full.startsWith(folder) || full == folder) continue;
            final rest = full.substring(folder.length).split('/');
            names[rest.first] = rest.length > 1;
          }
        }
        return {
          'list': [
            for (final MapEntry(key: n, value: dir) in names.entries)
              {'Name': n, 'Path': n, 'IsDir': dir, 'Size': 1},
          ],
        };
      case 'operations/stat':
        final dir = files.entries.any(
          (e) => e.value.any((f) => '${e.key}$f'.startsWith('${at()}/')),
        );
        return {
          'item': {'Name': 'x', 'Path': 'x', 'IsDir': dir},
        };
      case 'operations/fsinfo':
        final answer = ignoresCase[p['fs']];
        return {
          if (answer != null) 'Features': {'CaseInsensitive': answer},
        };
      case 'operations/rmdir':
        await holdRmdir?.future;
      case 'job/status':
        return {'finished': finished, 'success': true};
    }
    return p['_async'] == true ? {'jobid': calls.length} : {};
  }

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    uploads.add('$fs$remote');
    await holdUpload?.future;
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

class _App {
  _App(this.tester, this.client, this.context, this.ref);
  final WidgetTester tester;
  final _Client client;
  final BuildContext context;
  final WidgetRef ref;

  TransferService get service => ref.read(transferServiceProvider);

  Future<void> settle() async {
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> send(
    List<String> names, {
    Remote from = kDrive,
    String fromPath = 'src',
    Remote to = kBox,
    String toPath = '',
    JobType type = JobType.copy,
    Iterable<String>? known,
  }) async {
    unawaited(
      transferNamesIntoFolder(
        context,
        ref,
        srcRemote: from,
        srcParentPath: fromPath,
        names: names,
        destRemote: to,
        destPath: toPath,
        type: type,
        knownNames: known,
      ),
    );
    await settle();
  }

  Future<void> answer(String button) async {
    await tester.tap(find.widgetWithText(FilledButton, button).hitTestable());
    await settle();
  }

  Future<void> choose(String button) async {
    await tester.tap(find.widgetWithText(TextButton, button).hitTestable());
    await settle();
  }
}

void _test(
  String name,
  Map<String, Set<String>> files,
  Future<void> Function(_App) body,
) => testWidgets(name, (t) async {
  final client = _Client(files);
  late BuildContext context;
  late WidgetRef ref;
  await t.pumpWidget(
    ProviderScope(
      overrides: [engineControllerProvider.overrideWith(() => _Engine(client))],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Consumer(
            builder: (c, r, _) {
              context = c;
              ref = r;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    ),
  );
  await body(_App(t, client, context, ref));
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 6));
});

Finder _asks(int n, int of) => find.text('$n of $of already exist here');
final _dialog = find.byType(AlertDialog);

void main() {
  group('the remote is asked, not the screen', () {
    _test(
      'a file the pane does not show yet',
      {
        'box:': {'a.txt'},
      },
      (app) async {
        await app.send(['a.txt'], known: const []);
        expect(_asks(1, 1), findsOneWidget);
        final list = app.client.sent('operations/list').single;
        expect(list['opt'], Remote.namesOpt);
        await app.choose('Cancel');
        expect(app.client.transfers, isEmpty);
      },
    );

    _test('unreadable: nothing is sent, whatever the pane shows', {}, (
      app,
    ) async {
      app.client.listError = RcloneException('operations/list', 'offline');
      await app.send(['a.txt'], known: const []);
      expect(find.textContaining('nothing was copied'), findsOneWidget);
      expect(app.client.transfers, isEmpty);
    });

    _test(
      'several folders cost one listing',
      {
        'box:': {'b.txt'},
      },
      (app) async {
        RcloneFile file(String n) =>
            RcloneFile(name: n, path: n, isDir: false, size: 1);
        unawaited(
          transferGroups(
            app.context,
            app.ref,
            srcRemote: kDrive,
            groups: [
              EntryGroup('one', [file('a.txt')]),
              EntryGroup('two', [file('a.txt'), file('b.txt')]),
            ],
            destRemote: kBox,
            destPath: '',
            type: JobType.copy,
            knownNames: const [],
          ),
        );
        await app.settle();
        expect(_asks(2, 2), findsOneWidget);
        await app.answer('Keep both');
        expect(app.client.transfers, [
          'work:one/a.txt > box:a.txt',
          'work:two/a.txt > box:a (2).txt',
          'work:two/b.txt > box:b (2).txt',
        ]);
        expect(app.client.sent('operations/list'), hasLength(1));
      },
    );

    _test('files dropped from several folders of the computer too', {}, (
      app,
    ) async {
      unawaited(
        uploadLocal(app.context, app.ref, ['/x/a.txt', '/y/a.txt'], kBox, ''),
      );
      await app.settle();
      expect(_asks(1, 1), findsOneWidget);
      await app.choose('Skip these');
      expect(app.client.transfers, ['/x/a.txt > box:a.txt']);
      expect(app.client.sent('operations/list'), hasLength(1));
    });

    _test(
      'a dropped folder goes under its name, also with a slash behind it',
      {
        '/x/': {'F/a.txt'},
        'box:': {'F/a.txt', 'a.txt'},
      },
      (app) async {
        unawaited(uploadLocal(app.context, app.ref, ['/x/F/'], kBox, ''));
        await app.settle();
        expect(_asks(1, 1), findsOneWidget);
        await app.answer('Keep both');
        expect(app.client.transfers, ['/x/F/ > box:F (2)/']);
      },
    );

    _test('a dropped disk, which has no name, goes nowhere', {}, (app) async {
      for (final disk in [r'D:\', '/']) {
        unawaited(uploadLocal(app.context, app.ref, [disk], kBox, ''));
        await app.settle();
        expect(find.textContaining('A whole disk'), findsOneWidget);
        await app.tester.pump(const Duration(seconds: 6));
        await app.settle();
      }
      expect(app.client.transfers, isEmpty);
    });
  });

  group('transfers that are not there yet', () {
    _test(
      'running and waiting ones, files and folders',
      {
        'work:': {'src/F/x.txt'},
      },
      (app) async {
        await app.send(['a.txt', 'F']);
        expect(app.client.transfers, hasLength(2));
        app.ref.read(queuePausedProvider.notifier).toggle();
        await app.send(['b.txt']);
        expect(app.client.transfers, hasLength(2), reason: 'b.txt waits');
        await app.send(['a.txt', 'b.txt', 'F', 'c.txt'], fromPath: 'other');
        expect(_asks(3, 4), findsOneWidget);
        await app.choose('Cancel');
        // Another folder, and another remote with the same path.
        await app.send(['a.txt'], fromPath: 'other', toPath: 'sub');
        await app.send(['a.txt'], fromPath: 'other', to: kDrive);
        expect(_dialog, findsNothing);
        // Nothing is on its way once they have ended.
        for (final j in app.ref.read(jobsControllerProvider)) {
          app.ref
              .read(jobsControllerProvider.notifier)
              .markDone(j.id, JobStatus.canceled);
        }
        await app.send(['a.txt'], fromPath: 'other');
        expect(_dialog, findsNothing);
      },
    );

    _test('the same folder under another name', {}, (app) async {
      await app.send(['a.txt'], to: _disk, toPath: 'Users/me/Docs');
      await app.send(['a.txt'], fromPath: 'b', to: _pinned, toPath: 'Docs');
      expect(_asks(1, 1), findsOneWidget);
      await app.choose('Cancel');
    });

    _test(
      'what a folder on its way will hold',
      {
        'work:': {'src/F/x.txt', 'src/F/deep/y.txt'},
      },
      (app) async {
        await app.send(['F']);
        await app.send(['x.txt', 'z.txt'], fromPath: 'b', toPath: 'F');
        expect(_asks(1, 2), findsOneWidget);
        await app.choose('Cancel');
        await app.send(['y.txt'], fromPath: 'b', toPath: 'F/deep');
        expect(_asks(1, 1), findsOneWidget);
        await app.choose('Cancel');
        await app.send(['y.txt'], fromPath: 'b', toPath: 'F/other');
        expect(_dialog, findsNothing);
      },
    );

    _test(
      'a sync with options, but not its dry run',
      {
        'work:': {'src/x.txt'},
      },
      (app) async {
        Future<void> run({required bool dryRun}) =>
            app.service.transferAdvanced(
              srcRemote: kDrive,
              srcPath: 'src',
              dstRemote: kBox,
              dstPath: 'F',
              options: TransferOptions(dryRun: dryRun),
            );
        await run(dryRun: true);
        await app.send(['x.txt'], fromPath: 'b', toPath: 'F');
        expect(_dialog, findsNothing);
        await run(dryRun: false);
        await app.send(['x.txt', 'F'], fromPath: 'c', toPath: 'F');
        expect(_asks(1, 2), findsOneWidget);
        await app.choose('Cancel');
      },
    );
  });

  group('names that differ in case', () {
    for (final (what, answer, asks) in [
      ('one file', true, true),
      ('not known', null, true),
      ('two files', false, false),
    ]) {
      _test(
        '$what on the destination',
        {
          'box:': {'A.TXT'},
        },
        (app) async {
          app.client.ignoresCase['box:'] = answer;
          await app.send(['a.txt']);
          expect(_dialog, asks ? findsOneWidget : findsNothing);
          if (asks) await app.answer('Keep both');
          expect(app.client.transfers, [
            'work:src/a.txt > box:${asks ? 'a (2).txt' : 'a.txt'}',
          ]);
          expect(app.client.sent('operations/fsinfo'), hasLength(1));
        },
      );
    }

    _test('two that arrive together', {}, (app) async {
      await app.send(['a.txt', 'A.txt', 'b.txt']);
      expect(_asks(1, 3), findsOneWidget);
      await app.choose('Replace');
      expect(app.client.transfers, [
        'work:src/a.txt > box:a.txt',
        'work:src/A.txt > box:A (2).txt',
        'work:src/b.txt > box:b.txt',
      ]);
    });

    _test(
      'nothing is asked when no name is close',
      {
        'box:': {'c.txt'},
      },
      (app) async {
        await app.send(['a.txt']);
        expect(app.client.sent('operations/fsinfo'), isEmpty);
        expect(app.client.transfers, hasLength(1));
      },
    );
  });

  group('onto itself', () {
    _test(
      'a copy beside itself keeps both',
      {
        'work:': {'src/a.txt'},
      },
      (app) async {
        // Twice: the first copy may not be there yet.
        for (var i = 0; i < 2; i++) {
          await app.send(['a.txt'], to: kDrive, toPath: 'src');
          expect(_dialog, findsNothing);
        }
        expect(app.client.transfers, [
          'work:src/a.txt > work:src/a (2).txt',
          'work:src/a.txt > work:src/a (3).txt',
        ]);
        // Deleted since: nothing is sent onto its own name.
        app.client.files = {};
        await app.send(['a.txt'], to: kDrive, toPath: 'src');
        expect(app.client.transfers, hasLength(2));
      },
    );

    _test(
      'a move to where it is, however that is written',
      {
        'C:/': {'Users/me/Docs/a.txt'},
      },
      (app) async {
        for (final path in ['Docs', 'docs']) {
          await app.send(
            ['a.txt'],
            from: _disk,
            fromPath: 'Users/me/Docs',
            to: _pinned,
            toPath: path,
            type: JobType.move,
          );
          expect(_dialog, findsNothing);
          expect(find.textContaining('Already in this folder'), findsOneWidget);
          await app.tester.pump(const Duration(seconds: 6));
          await app.settle();
        }
        expect(app.client.transfers, isEmpty);
      },
    );

    for (final type in [JobType.copy, JobType.move]) {
      _test(
        '${type.name}: a folder into itself or below',
        {
          'C:/': {'Users/me/F/deep/x.txt'},
        },
        (app) async {
          for (final path in ['F', 'F/deep', 'f/deep']) {
            await app.send(
              ['F', 'other.txt'],
              from: _disk,
              fromPath: 'Users/me',
              to: _pinned,
              toPath: path,
              type: type,
            );
            expect(
              find.textContaining('inside itself'),
              findsOneWidget,
              reason: path,
            );
            await app.tester.pump(const Duration(seconds: 6));
            await app.settle();
            // The next round is not about what this one has under way.
            for (final j in app.ref.read(jobsControllerProvider)) {
              await app.ref.read(jobsControllerProvider.notifier).stop(j.id);
            }
          }
          // The rest goes.
          expect(app.client.transfers, hasLength(3));
          expect(
            app.client.transfers,
            everyElement(startsWith('C:/Users/me/other.txt >')),
          );
        },
      );
    }

    _test(
      'a cut that did not move stays on the clipboard',
      {
        'work:': {'src/a.txt'},
      },
      (app) async {
        final clip = app.ref.read(clipboardControllerProvider.notifier);
        clip.cut(kDrive, 'src', const [
          RcloneFile(name: 'a.txt', path: 'a.txt', isDir: false, size: 1),
        ]);
        unawaited(
          pasteClipboardIntoFolder(
            app.context,
            app.ref,
            destRemote: kDrive,
            destPath: 'src',
            refreshPaneIndex: 0,
          ),
        );
        await app.settle();
        expect(_dialog, findsNothing);
        expect(app.ref.read(clipboardControllerProvider).isEmpty, isFalse);
        expect(app.client.transfers, isEmpty);
      },
    );
  });

  group('uploads from a browser', () {
    Future<void> drop(_App app, String name) async {
      unawaited(
        uploadDroppedBytes(
          app.context,
          app.ref,
          DroppedBytes(name: name, bytes: const Stream.empty()),
          kBox,
          'in',
        ),
      );
      await app.settle();
    }

    _test(
      'ask about a name that is taken',
      {
        'box:': {'in/a.txt'},
      },
      (app) async {
        await drop(app, 'a.txt');
        expect(_asks(1, 1), findsOneWidget);
        await app.choose('Cancel');
        expect(app.client.uploads, isEmpty);
        await drop(app, 'a.txt');
        await app.answer('Keep both');
        await drop(app, 'a.txt');
        await app.choose('Replace');
        await drop(app, 'b.txt');
        expect(app.client.uploads, [
          'box:in/a (2).txt',
          'box:in/a.txt',
          'box:in/b.txt',
        ]);
      },
    );

    _test(
      'files picked in the browser',
      {
        'box:': {'in/a.txt'},
      },
      (app) async {
        Future<void> pick(String button) async {
          unawaited(
            uploadFromBrowser(
              app.context,
              app.ref,
              kBox,
              'in',
              pick: () async => [
                for (final n in ['a.txt', 'b.txt'])
                  XFile.fromData(Uint8List(3), path: n, name: n, length: 3),
              ],
            ),
          );
          await app.settle();
          expect(_asks(1, 2), findsOneWidget);
          await app.tester.tap(find.text(button));
          await app.settle();
          await app.tester.pump(const Duration(seconds: 6));
          await app.settle();
        }

        await pick('Cancel');
        expect(app.client.uploads, isEmpty);
        await pick('Skip these');
        expect(app.client.uploads, ['box:in/b.txt']);
        await pick('Keep both');
        expect(app.client.uploads.skip(1), [
          'box:in/a (2).txt',
          'box:in/b.txt',
        ]);
      },
    );

    _test('go nowhere when the folder cannot be read', {}, (app) async {
      app.client.listError = RcloneException('operations/list', 'offline');
      await drop(app, 'a.txt');
      expect(app.client.uploads, isEmpty);
      expect(find.textContaining("Couldn't check"), findsOneWidget);
    });

    _test(
      'count while they run, and wait for a question',
      {
        'box:': {'in/a.txt'},
      },
      (app) async {
        app.client.holdUpload = Completer();
        await drop(app, 'b.txt');
        await app.send(['b.txt'], toPath: 'in');
        expect(_asks(1, 1), findsOneWidget);
        await drop(app, 'c.txt');
        expect(app.client.uploads, ['box:in/b.txt']);
        await app.choose('Cancel');
        expect(app.client.uploads, ['box:in/b.txt', 'box:in/c.txt']);
        app.client.holdUpload!.complete();
        await app.settle();
        await app.send(['b.txt', 'c.txt'], toPath: 'in');
        expect(_dialog, findsNothing, reason: 'this remote forgot them');
      },
    );
  });

  group('moving a folder', () {
    _test(
      'takes empty folders along and removes the source',
      {
        'work:': {'src/F/x.txt'},
      },
      (app) async {
        await app.send(['F'], type: JobType.move);
        final call = app.client.sent('sync/move').single;
        expect(call['srcFs'], 'work:src/F/');
        expect(call['dstFs'], 'box:F/');
        expect(call['createEmptySrcDirs'], isTrue);
        expect(call['deleteEmptySrcDirs'], isTrue);
        expect(app.client.sent('operations/rmdir'), isEmpty);
        app.client.finished = true;
        await app.tester.pump(const Duration(seconds: 1));
        await app.settle();
        final gone = app.client.sent('operations/rmdir').single;
        expect((gone['fs'], gone['remote']), ('work:', 'src/F'));
        expect(
          app.ref.read(jobsControllerProvider).single.status,
          JobStatus.success,
        );
      },
    );

    _test(
      'is not done before the source is gone, however slow that is',
      {
        'work:': {'src/F/x.txt'},
      },
      (app) async {
        JobStatus status() =>
            app.ref.read(jobsControllerProvider).single.status;
        await app.send(['F'], type: JobType.move);
        app.client
          ..finished = true
          ..holdRmdir = Completer();
        for (var i = 0; i < 3; i++) {
          await app.tester.pump(const Duration(seconds: 1));
        }
        expect(status(), JobStatus.running);
        app.client.holdRmdir!.complete();
        await app.settle();
        expect(status(), JobStatus.success);
        expect(app.client.sent('operations/rmdir'), hasLength(1));
      },
    );

    _test(
      'a copy leaves the source alone',
      {
        'work:': {'src/F/x.txt'},
      },
      (app) async {
        await app.send(['F']);
        app.client.finished = true;
        await app.tester.pump(const Duration(seconds: 1));
        await app.settle();
        expect(app.client.transfers, ['work:src/F/ > box:F/']);
        expect(app.client.sent('operations/rmdir'), isEmpty);
      },
    );
  });

  testWidgets('the classic layout: a question outlives its pane', (t) async {
    final shell = await pumpShell(t, dual: true);
    final pane = t.element(find.byType(BrowserPane).last);
    final ref = pane as WidgetRef;
    unawaited(
      dropOnto(
        pane,
        ref,
        1,
        PaneDragData(kDrive, '', [shell.state(0).entries.last]),
        kBox,
        '',
      ),
    );
    await t.pumpAndSettle();
    expect(_asks(1, 1), findsOneWidget);
    shell.set(singlePaneProvider, true);
    await t.pumpAndSettle();
    expect(pane.mounted, isFalse);
    await t.tap(find.text('Keep both'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(shell.client.sent('operations/copyfile'), hasLength(1));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
  }, variant: shellPlatform);
}

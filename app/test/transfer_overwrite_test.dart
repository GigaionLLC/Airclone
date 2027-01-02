/// Nothing the app copies, moves or uploads may land on a file that the user was
/// not asked about, whatever the screen shows and whichever way it is sent.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/replacement_check.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/disk_identity.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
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
import 'package:shared_preferences/shared_preferences.dart';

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
  Map<String, bool?> emptyFolders = {};
  final calls = <(String, Map<String, dynamic>)>[];
  final uploads = <String>[];
  Completer<void>? holdUpload;
  Object? listError;
  bool finished = false;
  Completer<void>? holdRmdir;
  Object? rmdirError;
  Object? statError;

  /// Keeps a look at the destination waiting.
  Completer<void>? holdLook;

  /// Folders that are not there until they are made, as `fs` and path.
  final missing = <String>{};
  bool makesFolders = true;

  /// Calls that wait before they are answered, by method.
  final hold = <String, Completer<void>>{};

  /// How many files a job says it has sent.
  int? sentFiles;
  String? jobError;
  final _stopped = <Object?>{};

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
        await hold[method]?.future;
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
        await hold[method]?.future;
        if (p['fs'] == 'box:') await holdLook?.future;
        if (statError != null) throw statError!;
        if (missing.contains(at())) return {'item': null};
        final dir = files.entries.any(
          (e) => e.value.any((f) => '${e.key}$f'.startsWith('${at()}/')),
        );
        return {
          'item': {'Name': 'x', 'Path': 'x', 'IsDir': dir},
        };
      case 'operations/fsinfo':
        final answer = ignoresCase[p['fs']];
        final empty = emptyFolders[p['fs']];
        return {
          if (answer != null || empty != null)
            'Features': {
              'CaseInsensitive': ?answer,
              'CanHaveEmptyDirectories': ?empty,
            },
        };
      case 'operations/mkdir':
        if (makesFolders) missing.remove(at());
      case 'operations/rmdir':
        await holdRmdir?.future;
        if (rmdirError != null) throw rmdirError!;
      case 'operations/copyfile' || 'operations/movefile':
        await hold[method]?.future;
      case 'core/stats':
        return {'transfers': ?sentFiles};
      case 'job/stop':
        _stopped.add(p['jobid']);
      case 'job/status':
        final stopped = _stopped.contains(p['jobid']);
        return {
          'finished': finished || stopped,
          'success': jobError == null && !stopped,
          'error': jobError ?? (stopped ? 'context canceled' : ''),
        };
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

  void becomes(RcloneClient? client) => state = EngineUi(
    phase: client == null ? EnginePhase.error : EnginePhase.ready,
    client: client,
  );
}

class _App {
  _App(this.tester, this.client, this.context, this.ref);
  final WidgetTester tester;
  final _Client client;
  final BuildContext context;
  final WidgetRef ref;

  TransferService get service => ref.read(transferServiceProvider);
  JobsController get jobs => ref.read(jobsControllerProvider.notifier);
  Job get job => ref.read(jobsControllerProvider).last;
  _Engine get engine => ref.read(engineControllerProvider.notifier) as _Engine;

  /// Lets the app ask how its jobs are doing.
  Future<void> poll() async {
    await tester.pump(const Duration(seconds: 1));
    await settle();
  }

  Future<void> retry() async {
    await service.retry(job.id);
    await settle();
  }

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
      overrides: [
        engineControllerProvider.overrideWith(() => _Engine(client)),
        // The real disk does not answer while the clock of a test stands still.
        linkCheckProvider.overrideWithValue((_) async => false),
      ],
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

Finder _asks(int n, int of) => find.text(
  of == 1
      ? 'It already exists in the destination'
      : '$n of $of already ${n == 1 ? 'exists' : 'exist'} in the destination',
);
final _dialog = find.byType(AlertDialog);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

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
        // Not about the second a.txt: nothing may replace the first.
        expect(_asks(1, 2), findsOneWidget);
        // Nothing is on its way before the last answer.
        expect(app.client.sent('operations/list'), hasLength(1));
        await app.answer('Keep both');
        expect(app.client.transfers, [
          'work:one/a.txt > box:a.txt',
          'work:two/a.txt > box:a (2).txt',
          'work:two/b.txt > box:b (2).txt',
        ]);
      },
    );

    _test('files dropped from several folders of the computer too', {}, (
      app,
    ) async {
      unawaited(
        uploadLocal(app.context, app.ref, ['/x/a.txt', '/y/a.txt'], kBox, ''),
      );
      await app.settle();
      // The second look is for the file on its way.
      expect(app.client.sent('operations/list'), hasLength(1 + 1));
      // Nothing to ask: both come along, each under a name of its own.
      expect(app.client.transfers, [
        '/x/a.txt > box:a.txt',
        '/y/a.txt > box:a (2).txt',
      ]);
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
        // Where /x is a path of the system the disk is asked about the folder,
        // which takes real time.
        for (var i = 0; i < 100 && app.client.transfers.isEmpty; i++) {
          await app.tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await app.settle();
        }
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

    _test(
      'a folder is said to be merged, a file to be replaced',
      {
        'work:': {'src/Docs/y.txt', 'src/a.txt'},
        'box:': {'Docs/x.txt', 'a.txt'},
      },
      (app) async {
        await app.send(['Docs']);
        expect(find.text('Replace'), findsNothing);
        await app.choose('Merge');
        await app.send(['Docs', 'a.txt']);
        await app.choose('Replace and merge');
        await app.send(['a.txt']);
        await app.choose('Replace');
      },
    );

    for (final type in [JobType.copy, JobType.move]) {
      _test(
        '${type.name}: a file and a folder never replace each other',
        {
          'work:': {'src/one', 'src/two/y.txt', 'src/a.txt'},
          'box:': {'one/x.txt', 'two', 'a.txt'},
        },
        (app) async {
          await app.send(['one'], type: type);
          expect(find.textContaining('There it is a folder'), findsOneWidget);
          expect(find.text('Merge'), findsNothing);
          expect(find.text('Replace'), findsNothing);
          await app.choose('Skip these');
          expect(app.client.transfers, isEmpty);
          await app.send(['two'], type: type);
          expect(find.textContaining('There it is a file'), findsOneWidget);
          expect(find.text('Replace'), findsNothing);
          await app.answer('Keep both');
          expect(app.client.transfers, ['work:src/two/ > box:two (2)/']);

          // Together with one that can be replaced, the answer is for that one.
          app.client.calls.clear();
          await app.send(['one', 'a.txt'], type: type);
          expect(find.textContaining('both are kept'), findsOneWidget);
          await app.choose('Replace');
          expect(app.client.transfers, [
            'work:src/one > box:one (2)',
            'work:src/a.txt > box:a.txt',
          ]);
        },
      );
    }

    for (final beside in [true, false]) {
      _test(
        'the number goes after the whole name of a folder, beside it $beside',
        {
          'work:': {'src/v1.2/x.txt', 'src/b.tar.gz'},
          'box:': {'v1.2/y.txt', 'b.tar.gz'},
        },
        (app) async {
          await app.send(
            ['v1.2', 'b.tar.gz'],
            to: beside ? kDrive : kBox,
            toPath: beside ? 'src' : '',
          );
          if (!beside) await app.answer('Keep both');
          final to = beside ? 'work:src/' : 'box:';
          expect(
            app.client.transfers,
            unorderedEquals([
              'work:src/v1.2/ > ${to}v1.2 (2)/',
              'work:src/b.tar.gz > ${to}b (2).tar.gz',
            ]),
          );
        },
      );
    }

    _test(
      'an archive that is kept beside another one is numbered alike',
      {
        'box:': {'b.tar.gz'},
      },
      (app) async {
        final asked = askWhereToWrite(
          app.context,
          app.ref,
          'box:b.tar.gz',
          folder: false,
        );
        await app.settle();
        await app.answer('Keep both');
        expect((await asked)?.dest, 'box:b (2).tar.gz');
      },
    );

    _test(
      'a linked folder on this computer is known to be a folder',
      {
        'C:/': {'src/one/x.txt'},
        'box:': {'one'},
      },
      (app) async {
        await app.send(
          ['one'],
          from: const Remote(
            name: 'Disk',
            type: 'local',
            fs: 'C:/',
            isLocal: true,
          ),
        );
        // The engine finds it only when asked the way folders are listed.
        final asked = app.client.calls.lastWhere(
          (c) => c.$1 == 'operations/stat',
        );
        expect(asked.$2['fs'], contains('copy_links=true'));
        expect(find.textContaining('There it is a file'), findsOneWidget);
        await app.choose('Cancel');
      },
    );

    _test(
      'what the source does not say is asked about as before',
      {
        'box:': {'one/x.txt'},
      },
      (app) async {
        app.client.statError = 'no answer';
        await app.send(['one']);
        expect(find.text('Merge'), findsOneWidget);
        await app.choose('Cancel');
      },
    );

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

    for (final (holds, asksForThem) in [
      (true, true),
      (false, null),
      (null, null),
    ]) {
      _test(
        'a copy takes empty folders along where they can be: $holds',
        {
          'work:': {'src/F/x.txt'},
        },
        (app) async {
          app.client.emptyFolders['box:'] = holds;
          await app.send(['F', 'a.txt']);
          final call = app.client.sent('sync/copy').single;
          expect(call['createEmptySrcDirs'], asksForThem);
          expect(call.containsKey('deleteEmptySrcDirs'), isFalse);
          expect(call['_config'], {'Immutable': true});
          // Only a folder is worth the question.
          expect(app.client.sent('operations/fsinfo'), hasLength(1));
        },
      );
    }

    // The engine says it is done, and has made nothing.
    for (final type in [JobType.copy, JobType.move]) {
      _test(
        '${type.name}: a folder with nothing in it is not lost',
        {
          'work:': {'src/F/'},
        },
        (app) async {
          app.client
            ..finished = true
            ..sentFiles = 0
            ..emptyFolders['box:'] = true
            ..missing.add('box:F');
          await app.send(['F'], type: type);
          await app.poll();
          final made = app.client.sent('operations/mkdir').single;
          expect((made['fs'], made['remote']), ('box:', 'F'));
          expect(app.job.status, JobStatus.success);
          final gone = type == JobType.move ? 1 : 0;
          expect(app.client.sent('operations/rmdir'), hasLength(gone));

          // Not there after all: that is said, and the old one stays.
          app.client
            ..makesFolders = false
            ..missing.add('box:in/F')
            ..calls.clear();
          await app.send(['F'], type: type, toPath: 'in');
          await app.poll();
          // It is looked for more than once.
          for (var i = 0; i < 3; i++) {
            await app.poll();
          }
          expect(app.job.status, JobStatus.failed);
          expect(app.job.error, contains('could not be made'));
          expect(app.client.sent('operations/rmdir'), isEmpty);
        },
      );
    }

    _test(
      'a copy leaves out an empty folder where there can be none',
      {
        'work:': {'src/F/'},
      },
      (app) async {
        app.client
          ..finished = true
          ..sentFiles = 0
          ..emptyFolders['box:'] = false
          ..missing.add('box:F');
        await app.send(['F']);
        await app.poll();
        expect(app.job.status, JobStatus.success);
        expect(app.client.sent('operations/mkdir'), isEmpty);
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

  group('what comes after the question', () {
    const only = {'IgnoreExisting': true};
    // Replaced even when the two look alike.
    const over = {'IgnoreTimes': true};

    _test(
      'only a name that was asked about may be replaced, on a retry too',
      {
        'box:': {'a.txt'},
      },
      (app) async {
        await app.send(['a.txt', 'b.txt']);
        await app.choose('Replace');
        List<Object?> configs() => [
          for (final p in app.client.sent('operations/copyfile')) p['_config'],
        ];
        expect(configs(), unorderedEquals([over, only]));
        for (final j in [...app.ref.read(jobsControllerProvider)]) {
          app.jobs.markDone(j.id, JobStatus.failed, error: 'offline');
          await app.service.retry(j.id);
        }
        await app.settle();
        expect(configs(), unorderedEquals([over, only, over, only]));
      },
    );

    _test(
      'the name of another case is replaced only where it is the same file',
      {
        'box:': {'A.TXT', 'b.txt'},
      },
      (app) async {
        app.client.ignoresCase['box:'] = false;
        await app.send(['a.txt', 'b.txt']);
        expect(_asks(1, 2), findsOneWidget);
        await app.choose('Replace');
        expect(
          app.client
              .sent('operations/copyfile')
              .singleWhere((p) => p['dstRemote'] == 'a.txt')['_config'],
          only,
        );
        // Another one of this name waits for it.
        for (final j in [...app.ref.read(jobsControllerProvider)]) {
          app.jobs.markDone(j.id, JobStatus.success);
        }
        app.client
          ..ignoresCase['box:'] = true
          ..calls.clear();
        await app.send(['a.txt'], fromPath: 'other');
        await app.choose('Replace');
        expect(app.client.sent('operations/copyfile').single['_config'], over);
      },
    );

    for (final type in [JobType.copy, JobType.move]) {
      _test('${type.name}: a file that was left alone is not "done"', {}, (
        app,
      ) async {
        app.client
          ..finished = true
          ..sentFiles = 0;
        await app.send(['a.txt'], type: type);
        await app.poll();
        expect(app.job.status, JobStatus.failed);
        expect(app.job.error, contains('It was not replaced'));
        app.client.sentFiles = 1;
        await app.retry();
        await app.poll();
        expect(app.job.status, JobStatus.success);
      });
    }

    _test(
      'a folder: a copy names what differs, a move keeps it',
      {
        'work:': {'src/F/x.txt'},
      },
      (app) async {
        app.client
          ..finished = true
          ..jobError = 'immutable file modified';
        await app.send(['F']);
        expect(app.client.sent('sync/copy').single['_config'], {
          'Immutable': true,
        });
        await app.poll();
        expect(app.job.error, contains('were not replaced'));

        app.client
          ..jobError = null
          ..rmdirError = RcloneException(
            'operations/rmdir',
            'directory not empty',
          );
        await app.send(['F'], type: JobType.move, toPath: 'in');
        expect(app.client.sent('sync/move').single['_config'], only);
        await app.poll();
        expect(app.job.status, JobStatus.failed);
        expect(app.job.error, contains('Not everything was moved'));
        app.client.rmdirError = null;
        await app.retry();
        await app.poll();
        expect(app.job.status, JobStatus.success);
      },
    );

    _test(
      'the question does not wait for the look at what is there',
      {
        kBox.fs: {'a.txt'},
      },
      (app) async {
        final look = app.client.holdLook = Completer();
        await app.send(['a.txt']);
        expect(_asks(1, 1), findsOneWidget);
        await app.choose('Replace');
        expect(app.client.transfers, isEmpty);
        // The look never answers in time: it goes on without it.
        await app.tester.pump(replacementCheckWait);
        app.client.holdLook = null;
        look.complete();
        await app.settle();
        expect(app.client.transfers, ['work:src/a.txt > box:a.txt']);
      },
    );

    _test('a retry looks at the source again', {}, (app) async {
      app.client.statError = RcloneException('operations/stat', 'offline');
      await app.send(['a.txt']);
      expect(app.client.transfers, ['work:src/a.txt/ > box:a.txt/']);
      app.jobs.markDone(app.job.id, JobStatus.failed, error: 'offline');
      app.client.statError = null;
      await app.retry();
      expect(app.client.transfers.last, 'work:src/a.txt > box:a.txt');
    });

    _test('Stop holds before the engine has given a number', {}, (app) async {
      app.client.hold['operations/stat'] = Completer();
      await app.send(['a.txt']);
      await app.jobs.stop(app.job.id);
      // Started again meanwhile: one of the two goes.
      await app.retry();
      app.client.hold.remove('operations/stat')!.complete();
      await app.settle();
      expect(app.client.transfers, hasLength(1));
      await app.jobs.stop(app.job.id);
      await app.settle();
      app.client.calls.clear();

      app.client.hold['operations/copyfile'] = Completer();
      await app.send(['b.txt']);
      await app.jobs.stop(app.job.id);
      expect(app.client.sent('job/stop'), isEmpty);
      app.client.hold.remove('operations/copyfile')!.complete();
      await app.settle();
      expect(app.client.sent('job/stop'), hasLength(1));
      expect(app.job.status, JobStatus.canceled);
    });

    _test('a new engine does not end the jobs of the old one', {}, (app) async {
      await app.send(['a.txt'], type: JobType.move);
      app.ref.read(queuePausedProvider.notifier).toggle();
      await app.send(['b.txt']);
      app.engine.becomes(null);
      await app.settle();
      final jobs = app.ref.read(jobsControllerProvider);
      expect(jobs.map((j) => j.status), everyElement(JobStatus.failed));
      expect(jobs.map((j) => j.error), [
        contains('before this was finished'),
        contains('before this was started'),
      ]);

      final next = _Client()..finished = true;
      app.engine.becomes(next);
      app.ref.read(queuePausedProvider.notifier).toggle();
      await app.poll();
      expect(next.calls, isEmpty);
      for (final j in jobs) {
        await app.service.retry(j.id);
      }
      await app.settle();
      expect(next.transfers, [
        'work:src/a.txt > box:a.txt',
        'work:src/b.txt > box:b.txt',
      ]);
      expect(app.client.transfers, hasLength(1));
    });

    _test('a second transfer that is refused says so', {}, (app) async {
      app.client.hold['operations/list'] = Completer();
      await app.send(['a.txt']);
      await app.send(['b.txt']);
      expect(find.textContaining('Nothing was sent'), findsOneWidget);
      app.client.hold.remove('operations/list')!.complete();
      await app.settle();
      expect(app.client.transfers, ['work:src/a.txt > box:a.txt']);
    });
  });

  testWidgets('with options: two of one name do not go to one place', (
    t,
  ) async {
    final shell = await pumpShell(t, dual: true);
    final pane = t.element(find.byType(ExplorerFileArea).first);
    RcloneFile folder(String n) =>
        RcloneFile(name: n, path: n, isDir: true, size: -1);
    unawaited(
      runAdvancedTransfer(
        pane,
        pane as WidgetRef,
        0,
        groups: [
          EntryGroup('one', [folder('F')]),
          EntryGroup('two', [folder('F')]),
        ],
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('called "F"'), findsOneWidget);
    expect(_dialog, findsNothing);
    expect(shell.client.sent('sync/copy'), isEmpty);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
  }, variant: shellPlatform);

  testWidgets('a question outlives its pane', (t) async {
    final shell = await pumpShell(t, dual: true);
    final pane = t.element(find.byType(ExplorerFileArea).last);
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

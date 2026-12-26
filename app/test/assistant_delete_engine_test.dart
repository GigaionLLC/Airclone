/// Deleting with the real engine: set AIRCLONE_RCLONE to an rclone executable.
/// It has a config of its own, and the trash is a folder of the test.
library;

import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/recycle_bin.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_rig.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

/// Says no to what begins with `big`, and never to what begins with `never`.
/// What begins with `late` it does not take after all.
class _Bin implements RecycleBin {
  _Bin(this.folder);
  final Directory folder;

  static String _name(BinEntry e) => e.path.split('/').last;

  @override
  Future<String?> nameFor(String fs, String folder) async => 'Trash';

  @override
  Future<List<BinCheck>> check(String fs, List<BinEntry> entries) async => [
    for (final e in entries)
      _name(e).startsWith('never')
          ? const BinCheck.never('This holds the system.')
          : _name(e).startsWith('big')
          ? const BinCheck.no('Too big.')
          : const BinCheck.yes(),
  ];

  @override
  Future<void> put(String fs, BinEntry entry) async {
    if (_name(entry).startsWith('late')) throw const BinRefused('Too late.');
    final to = '${folder.path}/${_name(entry)}';
    entry.isDir
        ? Directory('$fs${entry.path}').renameSync(to)
        : File('$fs${entry.path}').renameSync(to);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the real engine', skip: _exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory disk;
    late AssistantRig rig;

    /// A folder of this computer, and the same one as a saved remote, which has
    /// no trash.
    late String here;
    late String cloud;

    /// The same again, by an engine that shows links as what they lead to.
    late String seen;

    void put(String path, [String text = 'x']) => File('${disk.path}/a/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    List<String> names(String folder) => [
      for (final e in Directory(
        '${disk.path}/$folder',
      ).listSync(followLinks: false))
        e.path.split('/').last,
    ]..sort();
    Map<String, Object?> what(
      List<String> paths, {
      String? place,
      bool? dryRun,
    }) => {'place': place ?? here, 'paths': paths, 'dryRun': ?dryRun};
    Future<ActivityEntry> last() async => (await rig.log.changes()).first;

    setUp(() async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({});
      disk = Directory(
        Directory.systemTemp
            .createTempSync('airclone-delete')
            .resolveSymbolicLinksSync(),
      );
      addTearDown(() => disk.deleteSync(recursive: true));
      put('one.txt', 'one');
      put('two.txt', 'two');
      put('dir/x.txt', 'xx');
      put('dir/deep/y.txt', 'yyy');
      Directory('${disk.path}/private').createSync();
      File('${disk.path}/private/s.txt').writeAsStringSync('secret');
      final trash = Directory('${disk.path}/trash')..createSync();
      final conf = File('${disk.path}/r.conf')
        ..writeAsStringSync(
          '[al]\ntype = alias\nremote = ${disk.path}/a\n'
          '[real]\ntype = local\ncopy_links = true\n'
          '[seen]\ntype = alias\nremote = real:${disk.path}/a\n',
        );
      final engine = HttpRcloneClient(
        instanceTag: 'assistantdelete',
        rclonePath: _exe,
        configPath: conf.path,
      );
      await engine.start();
      addTearDown(engine.quit);
      rig = AssistantRig(
        engine,
        local: [folderAt('${disk.path}/a', 'A')],
        bin: _Bin(trash),
      );
      here = await rig.allow('A', {Permission.delete});
      cloud = await rig.allow('al', {Permission.delete});
      seen = await rig.allow('seen', {Permission.delete});
    });

    test('to the trash, once the user has seen what it is', () async {
      final before = names('a');
      expect(
        await rig.ask('delete', what(['dir', 'dir/x.txt'], dryRun: true)),
        {
          'planned': {
            'items': 1,
            'files': 2,
            'bytes': 5,
            'complete': true,
            'toTrash': true,
            'asks': true,
          },
          'report': {
            'deleted': 1,
            'binned': 1,
            'failed': 0,
            'refused': 0,
            'stopped': false,
          },
        },
      );
      expect(await rig.log.changes(), isEmpty);
      await expectLater(
        rig.askAllowed('delete', what(['dir']), allow: false),
        refused(AssistantCode.approvalDeclined),
      );
      expect(names('a'), before);

      late Question asked;
      final answer = await rig.askAllowed(
        'delete',
        what(['one.txt', 'dir']),
        meanwhile: (q) => asked = q,
      );
      expect(asked.title, 'Move 2 items to the Trash?');
      expect(asked.paths, ['dir', 'one.txt']);
      expect(asked.about, ['Folder with 2 files, 5 B', '']);
      expect(asked.total, 'Together 3 files, 8 B');
      expect(asked.warning, isNot(contains('cannot be undone')));
      expect(answer['report'], containsPair('binned', 2));
      expect(names('a'), ['two.txt']);
      expect(names('trash'), ['dir', 'one.txt']);
      expect(rig.window.outOfDate, ['A']);
      final row = await last();
      expect((row.path, row.outcome), ('one.txt', Outcome.done));
      expect((row.allowed, row.count), (true, 2));
      expect(row.others, ['dir']);
    });

    test('where there is no trash, the question says so', () async {
      late Question asked;
      await rig.askAllowed(
        'delete',
        what(['dir'], place: cloud),
        meanwhile: (q) => asked = q,
      );
      expect(asked.title, 'Delete the folder “dir” for good?');
      expect(asked.warning, contains('This cannot be undone'));
      expect(names('a'), ['one.txt', 'two.txt']);
      expect(names('trash'), isEmpty);

      // The trash does not take every thing. The two kinds are not mixed.
      put('big.iso');
      await expectLater(
        rig.ask('delete', what(['big.iso', 'one.txt'])),
        throwsA(
          isA<AssistantError>().having(
            (e) => e.message,
            'names it',
            contains('"big.iso"'),
          ),
        ),
      );
      put('never');
      await expectLater(
        rig.ask('delete', what(['never', 'one.txt'])),
        refused(AssistantCode.badRequest),
      );
      expect(names('a'), ['big.iso', 'never', 'one.txt', 'two.txt']);
      await rig.askAllowed(
        'delete',
        what(['big.iso']),
        meanwhile: (q) => asked = q,
      );
      expect(asked.title, 'Delete the file “big.iso” for good?');
      expect(names('a'), ['never', 'one.txt', 'two.txt']);
    });

    test('what changed since the question is not deleted', () async {
      for (final (paths, change) in [
        (['one.txt'], () => put('one.txt', 'other')),
        (['dir'], () => put('dir/deep/new.txt', '')),
        (
          ['two.txt'],
          () {
            File('${disk.path}/a/two.txt').deleteSync();
            put('two.txt/file');
          },
        ),
      ]) {
        await expectLater(
          rig.askAllowed('delete', what(paths), meanwhile: (_) => change()),
          refused(AssistantCode.approvalStale),
          reason: '$paths',
        );
        expect((await last()).allowed, true);
      }
      await expectLater(
        rig.askAllowed(
          'delete',
          what(['one.txt']),
          meanwhile: (_) => File('${disk.path}/a/one.txt').deleteSync(),
        ),
        refused(AssistantCode.notFound),
      );
      expect(names('trash'), isEmpty);
    });

    test('a new engine since the question deletes nothing', () async {
      final other = HttpRcloneClient(
        instanceTag: 'assistantdelnew',
        rclonePath: _exe,
        configPath: '${disk.path}/r.conf',
      );
      await other.start();
      addTearDown(other.quit);
      final app = rig.app.read(engineControllerProvider.notifier) as RigEngine;
      await expectLater(
        rig.askAllowed(
          'delete',
          what(['one.txt'], place: cloud),
          meanwhile: (_) => app.isNow(other),
        ),
        refused(AssistantCode.engineDown),
      );
      expect(names('a'), contains('one.txt'));
    });

    test('of a link only the link goes', () async {
      Link('${disk.path}/a/way').createSync('dir');
      Link('${disk.path}/a/out').createSync('../private');
      Link('${disk.path}/a/dir/out').createSync('../../private');
      for (final place in [here, cloud, seen]) {
        await expectLater(
          rig.ask('delete', what(['one.txt', 'out'], place: place)),
          refused(AssistantCode.linkOutside),
        );
        await expectLater(
          rig.ask('delete', what(['out/s.txt'], place: place)),
          refused(AssistantCode.linkOutside),
        );
      }
      // A link that the list does not show is not there for the assistant.
      await expectLater(
        rig.ask('delete', what(['way'], place: cloud)),
        refused(AssistantCode.notFound),
      );
      late Question asked;
      await rig.askAllowed(
        'delete',
        what(['way'], place: seen),
        meanwhile: (q) => asked = q,
      );
      expect(asked.title, 'Delete the link “way” for good?');
      expect(asked.about, ['Link. What it leads to stays.']);
      expect(names('a/dir'), ['deep', 'out', 'x.txt']);
      // The engine leaves a link that is in a folder, and so the folder too.
      final answer = await rig.askAllowed('delete', what(['dir'], place: seen));
      expect(answer['report'], containsPair('failed', 1));
      expect(answer['left'], ['dir']);
      expect(answer['maybeInPart'], true);
      expect(
        (await last()).note,
        '0 of 1 were deleted. Some of what is in a folder may be gone.',
      );
      expect(names('a/dir'), ['out']);
      expect(names('private'), ['s.txt']);
    });

    test('100 things of which 3 stay', () async {
      final paths = [
        for (var i = 0; i < 97; i++) 'many/$i.txt',
        for (var i = 0; i < 3; i++) 'locked/$i.txt',
      ];
      paths.forEach(put);
      Process.runSync('chmod', ['555', '${disk.path}/a/locked']);
      addTearDown(
        () => Process.runSync('chmod', ['755', '${disk.path}/a/locked']),
      );
      final answer = await rig.askAllowed(
        'delete',
        what(paths, place: cloud),
        meanwhile: (q) => expect(q.paths, hasLength(100)),
      );
      expect(answer['report'], {
        'deleted': 97,
        'binned': 0,
        'failed': 3,
        'refused': 0,
        'stopped': false,
      });
      expect(answer['left'], ['locked/0.txt', 'locked/1.txt', 'locked/2.txt']);
      expect(names('a/many'), isEmpty);
      final row = await last();
      expect(
        (row.outcome, row.note),
        (Outcome.failed, '97 of 100 were deleted.'),
      );
      expect(row.others, hasLength(99));

      // What the trash does not take after all stays too.
      put('late');
      final late = await rig.askAllowed('delete', what(['late']));
      expect(late['report'], containsPair('refused', 1));
      expect(late['left'], ['late']);
      expect(names('a'), contains('late'));
    });

    test('a folder with very much in it is not counted to the end', () async {
      for (var d = 0; d < 30; d++) {
        final folder = Directory('${disk.path}/a/much/$d')
          ..createSync(recursive: true);
        for (var i = 0; i < 400; i++) {
          File('${folder.path}/$i').createSync();
        }
      }
      final plan = await rig.ask('delete', what(['much'], dryRun: true));
      expect(plan['planned'], containsPair('complete', false));
      late Question asked;
      final answer = await rig.askAllowed(
        'delete',
        what(['much']),
        meanwhile: (q) => asked = q,
      );
      expect(
        asked.about.single,
        startsWith('Folder with more than 10,000 files, more than '),
      );
      expect(answer['report'], containsPair('deleted', 1));
    });

    test('neither the place itself nor what is not there', () async {
      for (final (paths, code) in [
        ([''], AssistantCode.badRequest),
        (['one.txt', ''], AssistantCode.badRequest),
        (['one.txt', 'none'], AssistantCode.notFound),
        (['../private'], AssistantCode.pathOutside),
        (['dir/..'], AssistantCode.pathOutside),
      ]) {
        await expectLater(
          rig.ask('delete', what(paths)),
          refused(code),
          reason: '$paths',
        );
      }
      expect(names('a'), ['dir', 'one.txt', 'two.txt']);
    });
  });
}

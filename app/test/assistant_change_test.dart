/// Who may change what, and when the user is asked, with an engine that is a
/// map. What really happens to files is in assistant_change_engine_test.dart.
library;

import 'dart:async';
import 'dart:convert';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/look_actions.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_rig.dart';

/// Every file by its remote and path. Folders are what files are in, and those
/// that end with a slash.
class _Cloud {
  _Cloud(this.files);
  final Set<String> files;
  bool ignoresCase = false;

  /// What the next call of this name waits for.
  final holds = <String, Completer<void>>{};
  late final engine = FakeEngine(
    _answer,
    config: const {
      'gd': {'type': 'drive'},
      'box': {'type': 'box'},
    },
  );

  static String _full(Object? fs, Object? path) {
    final top = '$fs'.replaceFirst(RegExp('^:local,copy_links=[a-z]+:'), '');
    return top.endsWith(':') || top.endsWith('/') ? '$top$path' : '$top/$path';
  }

  Map<String, Object?>? _entry(String full, String path) {
    String key(String s) => ignoresCase ? s.toLowerCase() : s;
    final isDir = files.any((f) => key(f).startsWith('${key(full)}/'));
    if (!isDir && !files.any((f) => key(f) == key(full))) return null;
    return {
      'Name': path.split('/').last,
      'Path': path,
      'IsDir': isDir,
      'Size': isDir ? -1 : 3,
      'ModTime': '2026-01-01T00:00:00Z',
    };
  }

  Future<Map<String, dynamic>> _answer(String method, Map p) async {
    await holds.remove(method)?.future;
    switch (method) {
      case 'operations/fsinfo':
        return {
          'Features': {
            'CaseInsensitive': ignoresCase,
            'CanHaveEmptyDirectories': true,
          },
        };
      case 'operations/stat':
        final path = '${p['remote']}';
        return {'item': _entry(_full(p['fs'], path), path)};
      case 'operations/list':
        final path = '${p['remote']}';
        var top = _full(p['fs'], path);
        if (path.isNotEmpty) top = '$top/';
        final names = {
          for (final f in files)
            if (f.startsWith(top) && f.length > top.length)
              f.substring(top.length).split('/').first,
        };
        return {
          'list': [
            for (final n in names)
              _entry('$top$n', path.isEmpty ? n : '$path/$n'),
          ],
        };
      case 'operations/mkdir':
        files.add('${_full(p['fs'], p['remote'])}/');
        return {};
      case 'operations/movefile' || 'operations/copyfile':
        final from = _full(p['srcFs'], p['srcRemote']);
        if (method.endsWith('movefile')) files.remove(from);
        files.add(_full(p['dstFs'], p['dstRemote']));
        return {'jobid': 1};
      case 'job/status':
        return {'finished': true, 'success': true};
      default:
        return {};
    }
  }

  /// The calls that change something.
  Iterable<String> get changes => engine.asked
      .map((c) => c.$1)
      .where(
        const {
          'operations/mkdir',
          'operations/movefile',
          'operations/copyfile',
          'sync/copy',
          'sync/move',
        }.contains,
      );
}

const _all = {...Permission.values};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Cloud cloud;
  late AssistantRig rig;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    cloud = _Cloud({'gd:a.txt', 'gd:dir/b.txt', 'box:c.txt'});
    rig = AssistantRig(cloud.engine);
  });

  Map<String, Object?> fromTo(String from, String src, String to, String dst) =>
      {'srcPlace': from, 'srcPath': src, 'dstPlace': to, 'dstPath': dst};

  Future<void> sent() async {
    while (rig.app.read(jobsControllerProvider).any((j) => j.isActive)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(
      rig.app.read(jobsControllerProvider).map((j) => j.status),
      everyElement(JobStatus.success),
    );
  }

  test('between two places both have to allow it', () async {
    for (final (command, atSource, atTarget, goes) in [
      ('copy', {Permission.read}, {Permission.add}, true),
      ('copy', {Permission.look}, {Permission.add}, false),
      ('copy', _all, {..._all}..remove(Permission.add), false),
      ('move', {Permission.read, Permission.move}, {Permission.add}, true),
      ('move', {..._all}..remove(Permission.move), _all, false),
      ('move', {..._all}..remove(Permission.read), _all, false),
      ('move', _all, {..._all}..remove(Permission.add), false),
    ]) {
      cloud = _Cloud({'gd:a.txt'});
      rig = AssistantRig(cloud.engine);
      final gd = await rig.allow('gd', atSource);
      final box = await rig.allow('box', atTarget);
      final answer = rig.ask(command, fromTo(gd, 'a.txt', box, 'n.txt'));
      final reason = '$command $atSource $atTarget';
      if (goes) {
        expect(await answer, containsPair('jobId', 1), reason: reason);
        await sent();
        expect(cloud.files, contains('box:n.txt'), reason: reason);
      } else {
        await expectLater(
          answer,
          refused(AssistantCode.notAllowedPermission),
          reason: reason,
        );
        expect(cloud.changes, isEmpty);
      }
    }
  });

  test('within one place reading is not needed', () async {
    final gd = await rig.allow('gd', {Permission.add, Permission.move});
    await rig.ask('copy', fromTo(gd, 'a.txt', gd, 'dir/a.txt'));
    await rig.ask('move', fromTo(gd, 'a.txt', gd, 'dir/m.txt'));
    await sent();
    expect(cloud.files, containsAll(['gd:dir/a.txt', 'gd:dir/m.txt']));
  });

  test('where others can see it, it is asked each time', () async {
    final gd = await rig.allow('gd', _all);
    await rig.allow('gd', _all, root: 'dir', shared: true);
    await rig.cliOn();
    // By the name of the place around it, and by a command in a terminal too.
    for (final (by, place, name) in [
      (assistant, gd, 'one.txt'),
      (terminal, 'gd', 'two.txt'),
    ]) {
      final args = fromTo(place, 'a.txt', place, 'dir/$name');
      await expectLater(
        rig.askAllowed('copy', args, by: by, allow: false),
        refused(AssistantCode.approvalDeclined),
      );
      expect(cloud.files, isNot(contains('gd:dir/$name')));
      await rig.askAllowed(
        'copy',
        args,
        by: by,
        meanwhile: (q) {
          expect(q.title, contains('where others can see it'));
          expect(q.warning, contains('marked'));
        },
      );
      await sent();
      expect(cloud.files, contains('gd:dir/$name'));
    }
    // Beside it nobody is asked.
    await rig.ask('copy', fromTo(gd, 'a.txt', gd, 'dir2.txt'));
    await sent();
  });

  test('a place that leads elsewhere meanwhile is not written to', () async {
    final gd = await rig.allow('gd', _all);
    final box = await rig.allow('box', _all);
    await expectLater(
      rig.askAllowed(
        'copy',
        fromTo(gd, 'a.txt', box, 'c.txt'),
        meanwhile: (_) => rig.settings.change(
          (now) async =>
              now.copyWith(places: [now.places.first, now.places.last.moved]),
        ),
      ),
      refused(AssistantCode.notAllowedPlace),
    );
    expect(cloud.changes, isEmpty);
  });

  test('names that Windows does not have', () async {
    rig = AssistantRig(
      (cloud = _Cloud({'C:/a.txt'})).engine,
      local: const [Remote(name: 'C', type: 'local', fs: 'C:/', isLocal: true)],
    );
    await rig.cliOn();
    Future<Object?> make(String name) => rig.ask('new_folder', {
      'place': 'C',
      'parent': '',
      'name': name,
    }, by: terminal);
    for (final name in ['a:b', r'a\b', 'CON', 'nul.txt', 'x.', 'x ', 'a?']) {
      await expectLater(
        make(name),
        refused(AssistantCode.badRequest),
        reason: name,
      );
    }
    expect(cloud.changes, isEmpty);
    expect(await make('fine'), containsPair('created', true));
  });

  test('a path of / alone is the top and does not slip into changes', () async {
    final gd = await rig.allow('gd', _all);
    Future<String> said(String command, Map<String, Object?> args) async {
      try {
        await rig.ask(command, args);
        return 'done';
      } on AssistantError catch (e) {
        return '${e.code.wire}|${e.message}';
      }
    }

    final deleteEmpty = await said('delete', {
      'place': gd,
      'paths': [''],
    });
    expect(deleteEmpty, contains('bad_request'));
    expect(
      await said('delete', {
        'place': gd,
        'paths': ['/'],
      }),
      deleteEmpty,
    );
    final renameEmpty = await said('rename', {
      'place': gd,
      'path': '',
      'newName': 'z.txt',
    });
    expect(renameEmpty, contains('bad_request'));
    expect(
      await said('rename', {'place': gd, 'path': '/', 'newName': 'z.txt'}),
      renameEmpty,
    );
    for (final command in ['copy', 'move']) {
      final srcEmpty = await said(command, {
        'srcPlace': gd,
        'srcPath': '',
        'dstPlace': gd,
        'dstPath': 'dir/x.txt',
      });
      expect(srcEmpty, contains('bad_request'));
      expect(
        await said(command, {
          'srcPlace': gd,
          'srcPath': '/',
          'dstPlace': gd,
          'dstPath': 'dir/x.txt',
        }),
        srcEmpty,
        reason: '$command srcPath',
      );
      final dstEmpty = await said(command, {
        'srcPlace': gd,
        'srcPath': 'a.txt',
        'dstPlace': gd,
        'dstPath': '',
      });
      expect(dstEmpty, contains('bad_request'));
      expect(
        await said(command, {
          'srcPlace': gd,
          'srcPath': 'a.txt',
          'dstPlace': gd,
          'dstPath': '/',
        }),
        dstEmpty,
        reason: '$command dstPath',
      );
    }
    expect(cloud.changes, isEmpty);
    // Creating a folder at the top: parent "/" is the empty parent.
    expect(
      await rig.ask('new_folder', {
        'place': 'gd',
        'parent': '/',
        'name': 'NewTop',
      }),
      containsPair('created', true),
    );
    expect(cloud.files, contains('gd:NewTop/'));
  });

  test('a place name in a question resolves like its id', () async {
    await rig.allow('gd', _all);
    await rig.allow('box', _all, shared: true);
    late Question asked;
    final answer = await rig.askAllowed(
      'copy',
      fromTo('gd', 'a.txt', 'box', 'fromname.txt'),
      meanwhile: (q) => asked = q,
    );
    expect(asked.place, 'box');
    expect(asked.from, 'gd: a.txt');
    expect(asked.title, contains('where others can see it'));
    expect(answer, containsPair('jobId', 1));
    await sent();
    expect(cloud.files, contains('box:fromname.txt'));
    final last = (await rig.log.changes()).last;
    expect(
      (last.action, last.place, last.toPlace, last.allowed),
      ('copy', 'gd', 'box', true),
    );
  });

  test('where A and a are one name', () async {
    cloud.ignoresCase = true;
    final gd = await rig.allow('gd', _all);
    await expectLater(
      rig.ask('new_folder', {'place': gd, 'parent': '', 'name': 'DIR'}),
      refused(AssistantCode.exists),
    );
    await expectLater(
      rig.ask('move', fromTo(gd, 'a.txt', gd, 'A.txt')),
      refused(AssistantCode.badRequest),
    );
    await expectLater(
      rig.ask('move', fromTo(gd, 'dir', gd, 'DIR/x')),
      refused(AssistantCode.badRequest),
    );
    expect(cloud.changes, isEmpty);
    // Only its own name in other letters is free, and nobody is asked.
    final args = {'place': gd, 'path': 'a.txt', 'newName': 'A.txt'};
    expect(await rig.ask('rename', args), {'ok': true});
    expect(cloud.files, contains('gd:A.txt'));
  });

  test('the name of what is in the way is shown as it is', () async {
    cloud.files.add('gd:x\u202Etxt.exe');
    final gd = await rig.allow('gd', {Permission.add});
    await expectLater(
      rig.ask('new_folder', {
        'place': gd,
        'parent': '',
        'name': 'x\u202Etxt.exe',
      }),
      throwsA(
        isA<AssistantError>().having(
          (e) => e.message,
          'message',
          contains('⟦U+202E⟧'),
        ),
      ),
    );
  });

  test('who goes away before it begins changes nothing', () async {
    final gd = await rig.allow('gd', _all);
    final stop = CallStop();
    final hold = cloud.holds['operations/list'] = Completer();
    final answer = rig.core.call(assistant, 'rename', {
      'place': gd,
      'path': 'a.txt',
      'newName': 'z.txt',
    }, stop: stop);
    final said = expectLater(answer, refused(AssistantCode.cancelled));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    stop.stop(AssistantCode.cancelled);
    await said;
    hold.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cloud.changes, isEmpty);
    expect((await rig.log.changes()).single.outcome, Outcome.cancelled);
  });

  test('what has begun is told as it ended, also to the list', () async {
    // Its time is over long before the engine is done.
    rig = AssistantRig(
      cloud.engine,
      callTime: const Duration(milliseconds: 200),
    );
    final gd = await rig.allow('gd', _all);
    final stop = CallStop();
    final hold = cloud.holds['operations/movefile'] = Completer();
    final answer = rig.core.call(assistant, 'rename', {
      'place': gd,
      'path': 'a.txt',
      'newName': 'z.txt',
    }, stop: stop);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(cloud.changes, ['operations/movefile']);
    expect(stop.stopped, false);
    stop.stop(AssistantCode.cancelled);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await rig.log.changes(), isEmpty);
    hold.complete();
    expect((await answer).data, {'ok': true});
    expect((await rig.log.changes()).single.outcome, Outcome.done);
  });

  test('a list of before has what the new one has', () async {
    final row = ActivityEntry(
      time: DateTime.utc(2026),
      client: 'robot',
      action: 'copy',
      place: 'A',
      path: 'x',
      toPlace: 'B',
      toPath: 'y',
      allowed: true,
      outcome: Outcome.done,
      dryRun: true,
    );
    final json = jsonDecode(jsonEncode(row.toJson())) as Map<String, dynamic>;
    final read = ActivityEntry.fromJson(json);
    expect(
      (read.toPlace, read.toPath, read.allowed, read.dryRun),
      ('B', 'y', true, true),
    );
    json.removeWhere(
      (k, _) => {'toPlace', 'toPath', 'allowed', 'dryRun'}.contains(k),
    );
    final old = ActivityEntry.fromJson(json);
    expect(
      (old.toPlace, old.toPath, old.allowed, old.dryRun),
      ('', '', false, false),
    );
  });
}

extension on PlaceGrant {
  /// The same one, ticked when it led elsewhere.
  PlaceGrant get moved => PlaceGrant(
    label: label,
    remote: remote,
    disk: disk,
    root: root,
    binding: 'another',
    allow: allow,
  );
}

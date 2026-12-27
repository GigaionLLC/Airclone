/// Airclone's own files stay closed to assistants, through every kind of place.
/// Set AIRCLONE_RCLONE to an rclone executable.
library;

import 'dart:io';

import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/places.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/task_kind.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_rig.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

const _all = {...Permission.values};
const _own = "This folder holds Airclone's own files.";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the real engine', skip: _exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory disk;
    late HttpRcloneClient engine;
    late AssistantRig rig;
    late String home;
    late String out;
    late String seen;
    late String both;
    late String join;
    late String harm;
    late String appHome;
    late File config;

    void put(String path, [String text = 'x']) => File('${disk.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    String? text(String path) {
      final f = File('${disk.path}/$path');
      return f.existsSync() ? f.readAsStringSync() : null;
    }

    Future<List<Object?>> names(String place, [String path = '']) async => [
      for (final e
          in (await rig.ask('list', {'place': place, 'path': path}))['entries']
              as List)
        (e as Map)['name'],
    ];

    Future<void> denied(String command, Map<String, Object?> args) =>
        expectLater(
          rig.ask(command, args),
          throwsA(
            isA<AssistantError>()
                .having((e) => e.code, 'code', AssistantCode.notFound)
                .having(
                  (e) => e.message,
                  'message',
                  AssistantCode.notFound.text,
                ),
          ),
          reason: '$command $args',
        );

    Future<void> refusedOwn(String command, Map<String, Object?> args) async {
      try {
        final answer = await rig
            .ask(command, args)
            .timeout(const Duration(seconds: 8));
        fail('$command was allowed: $answer');
      } on AssistantError catch (e) {
        expect(e.code, AssistantCode.badRequest, reason: '$command $args');
        expect(e.message, contains(_own), reason: '$command $args');
      } catch (e) {
        fail('$command $args: $e');
      }
    }

    setUp(() async {
      HttpOverrides.global = null;
      disk = Directory(
        Directory.systemTemp
            .createTempSync('airclone-ownfiles')
            .resolveSymbolicLinksSync(),
      );
      addTearDown(() => disk.deleteSync(recursive: true));
      final root = disk.path;
      put('home/notes.txt', 'hello');
      put('home/.config/other.ini', 'abc');
      put('home/.cache/temp.txt', 'cache');
      put('home/other.txt', 'other');
      put('out/fromout.txt', 'out');
      config = File('$root/home/.config/rclone/rclone.conf')
        ..createSync(recursive: true);
      config.writeAsStringSync('''
[seen]
type = alias
remote = $root/home

[both]
type = combine
upstreams = h=$root/home o=$root/out

[join]
type = union
upstreams = $root/home $root/out

[harm]
type = alias
remote = $root/out
''');
      put('home/custom.conf', '[custom]\ntype = drive\n');
      SharedPreferences.setMockInitialValues({
        'configPath': '$root/home/custom.conf',
      });
      engine = HttpRcloneClient(
        instanceTag: 'assistantown',
        rclonePath: _exe,
        configPath: config.path,
      );
      await engine.start();
      addTearDown(engine.quit);
      rig = AssistantRig(engine);
      rig.local = [
        folderAt('$root/home', 'Home'),
        folderAt('$root/out', 'Out'),
        folderAt(rig.home.path, 'AppHome'),
      ];
      home = await rig.allow('Home', _all);
      out = await rig.allow('Out', _all);
      appHome = await rig.allow('AppHome', _all);
      seen = await rig.allow('seen', _all);
      both = await rig.allow('both', _all);
      join = await rig.allow('join', _all);
      harm = await rig.allow('harm', _all);
      Directory(
        '${rig.home.path}/app/config-backups',
      ).createSync(recursive: true);
      File(
        '${rig.home.path}/app/config-backups/rclone-20260101-000000.conf',
      ).writeAsStringSync('old');
    });

    test('protected files are not listed, searched, shown or read', () async {
      expect(
        await names(home),
        containsAll(['notes.txt', '.config', '.cache', 'other.txt']),
      );
      expect(await names(home), isNot(contains('custom.conf')));
      expect(await names(home, '.config'), contains('other.ini'));
      expect(await names(home, '.config'), isNot(contains('rclone')));

      await denied('list', {'place': home, 'path': '.config/rclone'});
      await denied('list', {
        'place': home,
        'path': '.config/rclone/rclone.conf',
      });
      await denied('list', {'place': home, 'path': 'custom.conf'});
      await denied('details', {'place': home, 'path': 'custom.conf'});
      await denied('details', {
        'place': home,
        'path': '.config/rclone/rclone.conf',
      });
      await denied('read_file', {
        'place': home,
        'path': '.config/rclone/rclone.conf',
      });
      await denied('read_file', {'place': home, 'path': 'custom.conf'});
      await denied('search', {
        'place': home,
        'path': '.config/rclone',
        'query': 'rclone',
      });

      // The same through an alias, a union and a combine.
      for (final (place, path) in [
        (seen, '.config/rclone/rclone.conf'),
        (seen, 'custom.conf'),
        (join, '.config/rclone/rclone.conf'),
        (both, 'h/.config/rclone/rclone.conf'),
      ]) {
        await denied('read_file', {'place': place, 'path': path});
        await denied('details', {'place': place, 'path': path});
      }
      expect(await names(seen), isNot(contains('custom.conf')));
      expect(await names(seen, '.config'), isNot(contains('rclone')));
      expect(await names(join, '.config'), isNot(contains('rclone')));
      expect(await names(both, 'h'), isNot(contains('custom.conf')));

      // Airclone's app-support folder and the config backups in it.
      expect(await names(appHome), isNot(contains('app')));
      await denied('list', {'place': appHome, 'path': 'app'});
      await denied('details', {'place': appHome, 'path': 'app'});
      await denied('read_file', {
        'place': appHome,
        'path': 'app/assistant.json',
      });
      await denied('read_file', {
        'place': appHome,
        'path': 'app/config-backups/rclone-20260101-000000.conf',
      });

      // A search never names them.
      for (final query in ['conf', 'rclone', 'rc']) {
        final answer = await rig.ask('search', {
          'place': home,
          'path': '',
          'query': query,
        });
        final hits = (answer['hits'] as List).cast<Map>();
        expect(
          hits.map((h) => h['path']),
          everyElement(isNot(contains('rclone'))),
          reason: query,
        );
        expect(
          hits.map((h) => h['name']),
          isNot(contains('custom.conf')),
          reason: query,
        );
      }
      final found = await rig.ask('search', {
        'place': home,
        'path': '',
        'query': 'notes',
      });
      expect(((found['hits'] as List).single as Map)['name'], 'notes.txt');

      // Folder sizes leave them out.
      final size = await rig.ask('folder_size', {'place': home, 'path': ''});
      expect(
        (size['files'], size['bytes'], size['complete']),
        (4, 18, true),
        reason: '$size',
      );
      final sub = await rig.ask('folder_size', {
        'place': home,
        'path': '.config',
      });
      expect((sub['files'], sub['bytes']), (1, 3), reason: '$sub');
      await denied('folder_size', {'place': home, 'path': '.config/rclone'});

      await denied('open_in_airclone', {'place': home, 'path': 'custom.conf'});
      expect(
        await rig.ask('open_in_airclone', {'place': home, 'path': 'notes.txt'}),
        {'shown': true},
      );
    });

    test('nothing changes on them or on a folder that holds one', () async {
      await refusedOwn('new_folder', {
        'place': home,
        'parent': '.config/rclone',
        'name': 'new',
      });
      await refusedOwn('rename', {
        'place': home,
        'path': '.config/rclone/rclone.conf',
        'newName': 'moved.conf',
      });
      await refusedOwn('rename', {
        'place': home,
        'path': '.config/rclone',
        'newName': 'rclone2',
      });
      await refusedOwn('rename', {
        'place': home,
        'path': '.config',
        'newName': '.cfg',
      });
      await refusedOwn('copy', {
        'srcPlace': home,
        'srcPath': '.config',
        'dstPlace': out,
        'dstPath': 'copied',
      });
      await refusedOwn('copy', {
        'srcPlace': home,
        'srcPath': '.config/rclone/rclone.conf',
        'dstPlace': out,
        'dstPath': 'leak.conf',
      });
      await refusedOwn('copy', {
        'srcPlace': seen,
        'srcPath': '.config',
        'dstPlace': out,
        'dstPath': 'copied2',
      });
      await refusedOwn('copy', {
        'srcPlace': join,
        'srcPath': '.config',
        'dstPlace': out,
        'dstPath': 'copied3',
      });
      await refusedOwn('move', {
        'srcPlace': home,
        'srcPath': '.config',
        'dstPlace': out,
        'dstPath': 'moved',
      });
      await refusedOwn('move', {
        'srcPlace': out,
        'srcPath': 'fromout.txt',
        'dstPlace': home,
        'dstPath': '.config/rclone/fromout.txt',
      });
      await refusedOwn('delete', {
        'place': home,
        'paths': ['.config/rclone/rclone.conf'],
      });
      await refusedOwn('delete', {
        'place': home,
        'paths': ['.config/rclone'],
      });
      await refusedOwn('delete', {
        'place': home,
        'paths': ['.config'],
      });

      // The app-support folder and the folder holding it.
      expect(await names(appHome), isNot(contains('app')));
      await refusedOwn('copy', {
        'srcPlace': appHome,
        'srcPath': 'app',
        'dstPlace': out,
        'dstPath': 'appcopy',
      });
      await refusedOwn('move', {
        'srcPlace': appHome,
        'srcPath': 'app',
        'dstPlace': out,
        'dstPath': 'appmove',
      });
      await refusedOwn('rename', {
        'place': appHome,
        'path': 'app',
        'newName': 'app2',
      });
      await refusedOwn('delete', {
        'place': appHome,
        'paths': ['app'],
      });
      await refusedOwn('delete', {
        'place': appHome,
        'paths': ['app/assistant.json'],
      });

      // Nothing of it changed; what is beside them still can.
      expect(text('home/.config/rclone/rclone.conf'), contains('[seen]'));
      expect(text('home/custom.conf'), contains('[custom]'));
      expect(File('${rig.home.path}/app/assistant.json').existsSync(), true);
      expect(
        await rig.ask('new_folder', {
          'place': home,
          'parent': '',
          'name': 'fine',
        }),
        {'path': 'fine', 'created': true},
      );
      expect(
        await rig.ask('rename', {
          'place': home,
          'path': 'notes.txt',
          'newName': 'notes2.txt',
        }),
        {'ok': true},
      );
    });

    test(
      'an alias pointed at protected files meanwhile is checked anew',
      () async {
        final first = await rig.ask('read_file', {
          'place': harm,
          'path': 'fromout.txt',
        });
        expect(first['text'], 'out');
        await RcApi(engine).config.update(
          name: 'harm',
          parameters: {'remote': '${disk.path}/home'},
          extra: const {
            'opt': {'nonInteractive': true, 'all': true},
          },
        );
        // The changed remote gives the place a new binding; the check itself
        // must still read the alias anew.
        final catalog = await rig.catalogOf(engine);
        final place = SavedPlace(
          remote: catalog.all.singleWhere((p) => p.label == 'harm').remote,
          label: 'harm',
        );
        final binding = (await catalog.binding(place))!;
        await rig.settings.change(
          (now) async => now.copyWith(
            places: [
              for (final g in now.places)
                if (g.id != harm)
                  g
                else
                  PlaceGrant.of(
                    place,
                    binding: binding,
                    allow: g.allow,
                    shared: g.shared,
                    dryRunOnly: g.dryRunOnly,
                  ),
            ],
          ),
        );
        await denied('read_file', {
          'place': harm,
          'path': '.config/rclone/rclone.conf',
        });
      },
    );

    test('the command line of the person still reads them', () async {
      await rig.cliOn();
      final read = await rig.ask('read_file', {
        'place': home,
        'path': '.config/rclone/rclone.conf',
      }, by: terminal);
      expect('${read['text']}', contains('[seen]'));
      final listed = await rig.ask('list', {
        'place': home,
        'path': '.config/rclone',
      }, by: terminal);
      expect([
        for (final e in listed['entries'] as List) (e as Map)['name'],
      ], contains('rclone.conf'));
      final details = await rig.ask('details', {
        'place': home,
        'path': 'custom.conf',
      }, by: terminal);
      expect(details['name'], 'custom.conf');
    });

    test('a saved task the user made still runs over them', () async {
      final task = TransferTask(
        id: 'ownTask',
        name: 'Own task',
        srcFs: '${disk.path}/home/.config/rclone',
        srcLabel: 'from',
        dstFs: '${disk.path}/out/taskcopy',
        dstLabel: 'to',
        options: const TransferOptions(),
        kind: TaskKind.transfer,
      );
      rig.app.read(tasksProvider.notifier).add(task);
      final answer = await rig.ask('tasks', {
        'action': 'run',
        'taskId': 'ownTask',
      });
      final id = (answer['jobId'] as int) - 1;
      for (var i = 0; i < 1000; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final row = rig.app
            .read(jobsControllerProvider)
            .where((j) => j.id == id);
        if (row.isNotEmpty && row.single.isFinished) {
          expect(row.single.status, JobStatus.success);
          break;
        }
        if (i == 999) fail('the task did not end');
      }
      expect(text('out/taskcopy/rclone.conf'), contains('[seen]'));
    });
  });
}

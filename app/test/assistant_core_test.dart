/// Who may do what: the switches, places, permissions, limits, and the list of
/// what was done.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/commands.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/gate.dart';
import 'package:airclone/src/assistant/kept_listings.dart';
import 'package:airclone/src/assistant/look_actions.dart';
import 'package:airclone/src/assistant/place_path.dart';
import 'package:airclone/src/assistant/redact.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/state/places.dart';
import 'package:airclone/src/webui/webui_param_guards.dart';
import 'package:airclone/src/state/diagnostics.dart' show redactSensitive;
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_rig.dart';

const _config = {
  'gd': {'type': 'drive', 'token': '{"refresh_token":"one","expiry":"a"}'},
  's3': {'type': 's3', 'provider': 'Other', 'secret_access_key': 'k'},
};

Map<String, dynamic> _file(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 3,
};

FakeEngine _engine([Map<String, Object?> config = _config]) => FakeEngine(
  config: config,
  (method, params) => switch (method) {
    'operations/list' when (params['opt'] as Map)['recurse'] == true => {
      'jobid': 7,
    },
    'operations/list' => {
      'list': [
        _file([params['remote'], 'a.txt'].where((p) => p != '').join('/')),
      ],
    },
    'operations/stat' => {'item': _file(params['remote'] as String)},
    'operations/fsinfo' => {
      'Features': {'Copy': true, 'About': false},
      'Root': '/home/me/secret',
    },
    'job/status' => {
      'finished': true,
      'success': true,
      'output': {
        'list': [_file('Work/a.txt')],
      },
    },
    _ => <String, dynamic>{},
  },
);

/// Every command with arguments it takes, for the place [id].
Map<String, Map<String, Object?>> _all(String id) => {
  'places': {},
  'list': {'place': id, 'path': ''},
  'search': {'place': id, 'path': '', 'query': 'a'},
  'details': {'place': id, 'path': 'a.txt'},
  'folder_size': {'place': id, 'path': ''},
  'open_in_airclone': {'place': id, 'path': ''},
  'read_file': {'place': id, 'path': 'a.txt'},
  'new_folder': {'place': id, 'parent': '', 'name': 'n'},
  'copy': {'srcPlace': id, 'srcPath': 'a', 'dstPlace': id, 'dstPath': 'b'},
  'move': {'srcPlace': id, 'srcPath': 'a', 'dstPlace': id, 'dstPath': 'b'},
  'rename': {'place': id, 'path': 'a', 'newName': 'b'},
  'transfers': {'action': 'list'},
  'tasks': {'action': 'list'},
  'delete': {
    'place': id,
    'paths': ['a'],
  },
};

void main() {
  group('switches', () {
    test(
      'at first everything is refused, and the engine is not asked',
      () async {
        final engine = _engine();
        final rig = AssistantRig(engine);
        for (final e in _all('p_000000000000').entries) {
          await expectLater(
            rig.ask(e.key, e.value),
            refused(AssistantCode.off),
            reason: e.key,
          );
          await expectLater(
            rig.ask(e.key, e.value, by: terminal),
            refused(AssistantCode.cliOff),
            reason: e.key,
          );
        }
        expect(engine.asked, isEmpty);
      },
    );

    test('one switch does not count for the other', () async {
      final rig = AssistantRig(_engine());
      await rig.cliOn();
      await expectLater(rig.ask('places', {}), refused(AssistantCode.off));
      await rig.ask('places', {}, by: terminal);

      final other = AssistantRig(_engine());
      await other.allow('gd', {Permission.look});
      await expectLater(
        other.ask('places', {}, by: terminal),
        refused(AssistantCode.cliOff),
      );
      await other.ask('places', {});
    });

    test('turning it off counts for the next call', () async {
      final rig = AssistantRig(_engine());
      await rig.allow('gd', {Permission.look});
      await rig.ask('places', {});
      await rig.core.changeSettings(terminal, 'mcp.off', {});
      await expectLater(rig.ask('places', {}), refused(AssistantCode.off));
    });
  });

  group('the settings file', () {
    late AssistantRig rig;
    setUp(() async {
      rig = AssistantRig(_engine());
      await rig.allow('gd', {Permission.look, Permission.add}, root: 'Work');
      await rig.cliOn();
    });

    test('comes back as it was, readable for the user alone', () async {
      final now = await rig.settings.load();
      expect((now.enabled, now.cliEnabled, now.damaged), (true, true, false));
      expect(now.places.single.root, 'Work');
      expect(now.allowed(now.places.single), {Permission.look, Permission.add});
      if (!Platform.isWindows) {
        expect(rig.settings.file.statSync().modeString(), 'rw-------');
        expect(rig.settings.file.parent.statSync().modeString(), 'rwx------');
      }
      expect(File('${rig.settings.file.path}.new').existsSync(), false);
    });

    test('anything odd in it turns everything off', () async {
      final file = rig.settings.file;
      final good = file.readAsStringSync();
      String changed(void Function(Map<String, dynamic> all) how) {
        final all = jsonDecode(good) as Map<String, dynamic>;
        how(all);
        return jsonEncode(all);
      }

      Map<String, dynamic> grant(Map<String, dynamic> all) =>
          (all['places'] as List).single as Map<String, dynamic>;
      final bad = {
        'empty': '',
        'cut off': good.substring(0, good.length - 5),
        'a list': '[]',
        'newer': changed((a) => a['schema'] = 2),
        'a new field': changed((a) => a['more'] = 1),
        'a field less': changed((a) => a.remove('cliEnabled')),
        'text for a switch': changed((a) => a['enabled'] = 'true'),
        'unknown set': changed((a) => a['set'] = 'all'),
        'unknown permission': changed((a) => grant(a)['allow'] = ['root']),
        'no place': changed((a) => grant(a).remove('remote')),
        'a way out': changed((a) => grant(a)['root'] = '../x'),
        'twice': changed((a) => (a['places'] as List).add(grant(a))),
      };
      for (final MapEntry(:key, :value) in bad.entries) {
        file.writeAsStringSync(value);
        final now = await rig.settings.load();
        expect(
          (now.damaged, now.enabled, now.cliEnabled, now.places.length),
          (true, false, false, 0),
          reason: key,
        );
        for (final by in [assistant, terminal]) {
          await expectLater(
            rig.ask('places', {}, by: by),
            refused(AssistantCode.settingsDamaged),
            reason: key,
          );
        }
        // Not made good by a command either.
        await expectLater(
          rig.core.changeSettings(terminal, 'cli.on', {}),
          refused(AssistantCode.settingsDamaged),
        );
        final said = await rig.core.changeSettings(terminal, 'status', {});
        expect(said.data['damaged'], true);
        expect(file.readAsStringSync(), value, reason: key);
      }
      await rig.settings.startAnew();
      expect((await rig.settings.load()).damaged, false);
      expect(File('${file.path}.damaged').existsSync(), true);
    });

    test('one that others may write does not count', () async {
      Process.runSync('chmod', ['666', rig.settings.file.path]);
      expect((await rig.settings.load()).damaged, true);
    }, skip: Platform.isWindows);

    test(
      'dry run only is missing as false and survives rights edits',
      () async {
        final now = await rig.settings.load();
        final grant = now.places.single;
        expect(grant.dryRunOnly, false);

        // An older file without the field reads as false.
        final file = rig.settings.file;
        final old = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        ((old['places'] as List).single as Map).remove('dryRunOnly');
        file.writeAsStringSync(jsonEncode(old));
        expect((await rig.settings.load()).places.single.dryRunOnly, false);

        // A true one survives changing the rights and the ready-made set.
        final catalog = await rig.catalogOf(rig.engine);
        final whole = catalog.all.singleWhere((p) => p.label == 'gd');
        final dry = PlaceGrant.of(
          whole,
          binding: (await catalog.binding(whole))!,
          allow: grant.allow,
          dryRunOnly: true,
        );
        await rig.settings.change(
          (s) async => s.copyWith(set: AssistantSet.everything, places: [dry]),
        );
        var loaded = await rig.settings.load();
        expect(loaded.places.single.dryRunOnly, true);
        expect(loaded.allowed(loaded.places.single), {...Permission.values});
        expect(loaded.asCustom.places.single.dryRunOnly, true);
        expect(
          loaded.places.single.allowing({Permission.look}).dryRunOnly,
          true,
        );
        // And through the terminal's allow too.
        await rig.core.changeSettings(terminal, 'mcp.allow', {
          'place': 'gd',
          'permissions': ['read'],
        });
        loaded = await rig.settings.load();
        expect(loaded.places.single.dryRunOnly, true);
        expect(loaded.allowed(loaded.places.single), {...Permission.values});
        // Written in the status the command line shows.
        final status = (await rig.core.changeSettings(
          terminal,
          'status',
          {},
        )).data;
        expect((status['places'] as List).single['dryRunOnly'], true);

        // A value that is not a bool damages the file like any other bad field.
        final bad = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        ((bad['places'] as List).single as Map)['dryRunOnly'] = 'yes';
        file.writeAsStringSync(jsonEncode(bad));
        expect((await rig.settings.load()).damaged, true);
      },
    );
  });

  group('places', () {
    test(
      'a ticked name works; unticked and unknown names look the same',
      () async {
        final rig = AssistantRig(_engine());
        final id = await rig.allow('gd', {Permission.look});
        expect(
          (await rig.ask('list', {'place': 'gd', 'path': ''}))['place'],
          id,
        );
        Future<String> said(String asked) async {
          try {
            await rig.ask('list', {'place': asked, 'path': ''});
            return 'none';
          } on AssistantError catch (e) {
            return '${e.code.wire} ${e.message}';
          }
        }

        final unticked = await said('s3');
        final unknown = await said('Vault');
        final unknownId = await said('p_123456789abc');
        const frame =
            'not_allowed_place No place shared with assistants is called "%s". '
            'Use the list of places.';
        expect(unticked, frame.replaceAll('%s', 's3'));
        expect(unknown, frame.replaceAll('%s', 'Vault'));
        expect(unknownId, frame.replaceAll('%s', 'p_123456789abc'));
        final shown = await rig.ask('places', {});
        expect((shown['places']! as List).single['name'], 'gd');
      },
    );

    test('two ticked places with this name ask for the id', () async {
      final rig = AssistantRig(_engine());
      final catalog = await rig.catalogOf(rig.engine);
      final gd = catalog.all.singleWhere((p) => p.label == 'gd');
      final s3 = catalog.all.singleWhere((p) => p.label == 's3');
      final one = SavedPlace(remote: gd.remote, label: 'Same');
      final two = SavedPlace(remote: s3.remote, label: 'Same');
      await rig.settings.change(
        (now) async => now.copyWith(
          enabled: true,
          set: AssistantSet.custom,
          places: [
            PlaceGrant.of(
              one,
              binding: (await catalog.binding(one))!,
              allow: {Permission.look},
            ),
            PlaceGrant.of(
              two,
              binding: (await catalog.binding(two))!,
              allow: {Permission.look},
            ),
          ],
        ),
      );
      await expectLater(
        rig.ask('list', {'place': 'Same', 'path': ''}),
        throwsA(
          isA<AssistantError>()
              .having((e) => e.code, 'code', AssistantCode.placeUnclear)
              .having((e) => e.message, 'message', contains('Use its id')),
        ),
      );
      expect(
        (await rig.ask('list', {'place': one.id, 'path': ''}))['place'],
        one.id,
      );
      expect(
        (await rig.ask('list', {'place': two.id, 'path': ''}))['place'],
        two.id,
      );
    });

    test('a name is resolved to its id for every later look', () async {
      final rig = AssistantRig(_engine());
      final id = await rig.allow('gd', {Permission.look});
      late AllowedCall seen;
      rig.core.actions['list'] = (call, _, _) async {
        seen = call;
        return const Answer({'entries': []});
      };
      await rig.ask('list', {'place': 'gd', 'path': ''});
      expect(seen.args['place'], id);
      // A second ticked place with the same name now makes new calls by name
      // unclear, while the resolved call still goes on by its id.
      final catalog = await rig.catalogOf(rig.engine);
      final gd = catalog.all.singleWhere((p) => p.label == 'gd');
      final s3 = catalog.all.singleWhere((p) => p.label == 's3');
      final twin = SavedPlace(remote: s3.remote, label: gd.label);
      await rig.settings.change((now) async {
        final binding = (await catalog.binding(twin))!;
        return now.copyWith(
          places: [
            ...now.places,
            PlaceGrant.of(twin, binding: binding, allow: {Permission.look}),
          ],
        );
      });
      await expectLater(
        rig.ask('list', {'place': 'gd', 'path': ''}),
        refused(AssistantCode.placeUnclear),
      );
      expect((await seen.again()).args['place'], id);
    });

    test('a path of / alone is the top for folder commands', () async {
      final rig = AssistantRig(_engine());
      final id = await rig.allow('gd', {
        Permission.look,
        Permission.read,
        Permission.add,
        Permission.move,
        Permission.delete,
        Permission.tasks,
      });
      Future<Object?> askPath(
        String command,
        String path, {
        Map<String, Object?> extra = const {},
      }) => rig.ask(command, {'place': id, 'path': path, ...extra});
      expect(await askPath('list', '/'), await askPath('list', ''));
      expect(
        await askPath('search', '/', extra: const {'query': 'a'}),
        await askPath('search', '', extra: const {'query': 'a'}),
      );
      expect(await askPath('details', '/'), await askPath('details', ''));
      expect(
        await askPath('folder_size', '/'),
        await askPath('folder_size', ''),
      );
      expect(
        await askPath('open_in_airclone', '/'),
        await askPath('open_in_airclone', ''),
      );
      // Reading a file at the top is refused as before.
      await expectLater(
        askPath('read_file', '/'),
        refused(AssistantCode.notText),
      );
      await expectLater(
        askPath('read_file', ''),
        refused(AssistantCode.notText),
      );
    });

    test('other leading slashes and dots stay refused with the fix', () async {
      final rig = AssistantRig(_engine());
      final id = await rig.allow('gd', {Permission.look});
      for (final bad in ['/x', '..', './x']) {
        await expectLater(
          rig.ask('list', {'place': id, 'path': bad}),
          throwsA(
            isA<AssistantError>()
                .having((e) => e.code, 'code', AssistantCode.pathOutside)
                .having(
                  (e) => e.message,
                  'message',
                  'That path is outside the places shared with assistants. '
                      'Paths start at the top of the place without a leading "/".',
                ),
          ),
          reason: bad,
        );
      }
    });

    test('in a terminal a name will do, if only one place has it', () async {
      final rig = AssistantRig(
        _engine(),
        local: [folderAt('/one', 'Pictures'), folderAt('/two', 'Pictures')],
      );
      await rig.cliOn();
      final args = {'place': 'gd', 'path': ''};
      expect((await rig.ask('list', args, by: terminal))['path'], '');
      await expectLater(
        rig.ask('list', {'place': 'Pictures', 'path': ''}, by: terminal),
        refused(AssistantCode.placeUnclear),
      );
    });

    Future<bool> stillOpen(
      Map<String, Object?> later, {
      String at = 'x',
    }) async {
      final config = <String, Object?>{
        'x': {'type': 'alias', 'remote': 'gd:Work'},
        'gd': {..._config['gd']!},
      };
      final engine = _engine(config);
      final rig = AssistantRig(engine);
      final id = await rig.allow(at, {Permission.look});
      config.addAll(later);
      try {
        await rig.ask('list', {'place': id, 'path': ''});
        return true;
      } on AssistantError catch (e) {
        expect(e.code, AssistantCode.notAllowedPlace);
        final status = await rig.core.changeSettings(terminal, 'status', {});
        expect((status.data['places']! as List).single['paused'], true);
        return false;
      }
    }

    test('one that leads elsewhere by now is paused', () async {
      expect(await stillOpen({}), true);
      const gd = 'gd';
      final its = _config[gd]!;
      for (final (later, open) in <(Map<String, Object?>, bool)>[
        // The engine writes a new token every hour.
        (
          {
            gd: {...its, 'token': '{"refresh_token":"one","expiry":"b"}'},
          },
          true,
        ),
        (
          {
            gd: {...its, 'airclone_folder': 'Clouds'},
          },
          true,
        ),
        // And what it found out about a server.
        (
          {
            gd: {...its, 'shell_type': 'unix', 'md5sum_command': 'md5sum'},
          },
          true,
        ),
        // Another account, folder, kind or target.
        (
          {
            gd: {...its, 'token': '{"refresh_token":"two","expiry":"a"}'},
          },
          false,
        ),
        (
          {
            gd: {...its, 'root_folder_id': 'z'},
          },
          false,
        ),
        (
          {
            gd: {'type': 's3'},
          },
          false,
        ),
        (
          {
            'x': {'type': 'alias', 'remote': 'gd:Other'},
          },
          false,
        ),
        (
          {
            'x': {'type': 'alias', 'remote': '/home/me'},
          },
          false,
        ),
      ]) {
        expect(await stillOpen(later), open, reason: '$later');
      }
    });
  });

  group('permissions', () {
    test('each command needs its own, and none of them does more', () async {
      const needed = {
        'list': Permission.look,
        'search': Permission.look,
        'details': Permission.look,
        'folder_size': Permission.look,
        'open_in_airclone': Permission.look,
        'read_file': Permission.read,
        'new_folder': Permission.add,
        'copy': Permission.add,
        'move': Permission.move,
        'rename': Permission.move,
        'delete': Permission.delete,
      };
      for (final e in needed.entries) {
        final rig = AssistantRig(_engine());
        final id = await rig.allow(
          'gd',
          {...Permission.values}..remove(e.value),
        );
        await expectLater(
          rig.ask(e.key, _all(id)[e.key]!),
          refused(AssistantCode.notAllowedPermission),
          reason: e.key,
        );
      }
    });

    test('what goes into another place has to be readable', () {
      Set<Object> needs(String c, bool same) => {
        ...needsOf(c, samePlace: same),
      };
      const add = ('dstPlace', Permission.add);
      const read = ('srcPlace', Permission.read);
      const move = ('srcPlace', Permission.move);
      expect(needs('copy', true), {add});
      expect(needs('copy', false), {add, read});
      expect(needs('move', true), {move, add});
      expect(needs('move', false), {move, add, read});
    });

    test('a connection can only narrow them', () async {
      final rig = AssistantRig(_engine());
      final id = await rig.allow('gd', {Permission.read});
      const only = Caller(name: 'r', cli: false, only: {Permission.look});
      await expectLater(
        rig.ask('list', {'place': id, 'path': ''}, by: only),
        refused(AssistantCode.notAllowedPlace),
      );
      final other = await rig.allow('s3', {...Permission.values});
      await rig.ask('list', {'place': other, 'path': ''}, by: only);
      await expectLater(
        rig.ask('read_file', {'place': other, 'path': 'a'}, by: only),
        refused(AssistantCode.notAllowedPermission),
      );
    });

    test('what cannot be done yet is refused with everything allowed', () async {
      final engine = _engine();
      final rig = AssistantRig(engine);
      final id = await rig.allow('gd', {...Permission.values});
      await rig.cliOn();
      for (final e in _all(id).entries) {
        // Have tests of their own.
        if (const {
          'read_file',
          'new_folder',
          'rename',
          'copy',
          'move',
          'delete',
          'tasks',
        }.contains(e.key)) {
          continue;
        }
        if (lookActions.containsKey(e.key) ||
            const {
              'list',
              'search',
              'open_in_airclone',
              'transfers',
            }.contains(e.key)) {
          await rig.ask(e.key, e.value);
          continue;
        }
        for (final by in [assistant, terminal]) {
          await expectLater(
            rig.ask(e.key, e.value, by: by),
            refused(AssistantCode.notAvailable),
            reason: e.key,
          );
        }
      }
      // Nothing that changes anything, nothing with options, and no text of the
      // caller but as a path.
      const looks = {
        'config/paths',
        'config/get',
        'config/dump',
        'operations/list',
        'operations/stat',
        'operations/fsinfo',
        'job/status',
      };
      for (final (method, params) in engine.asked) {
        expect(looks, contains(method));
        expect(rcParamsViolation(method, params), null);
        expect(params.keys, isNot(contains('_config')));
        expect(params.keys, isNot(contains('_filter')));
      }
    });

    test('typed text is never part of an fs', () async {
      final engine = _engine();
      final rig = AssistantRig(engine);
      final id = await rig.allow('gd', {Permission.look});
      const typed = 'x,copy_links=true:y';
      for (final command in ['list', 'details', 'folder_size', 'search']) {
        await rig.ask(command, {
          'place': id,
          'path': typed,
          if (command == 'search') 'query': typed,
        });
      }
      expect(engine.asked.where((a) => a.$2['remote'] == typed), isNotEmpty);
      for (final (method, params) in engine.asked) {
        if (params['fs'] case final Object fs) {
          expect(fs, 'gd:', reason: method);
        }
      }
    });
  });

  test('arguments have to be exactly those', () async {
    final rig = AssistantRig(_engine());
    final id = await rig.allow('gd', {Permission.look});
    for (final (command, args) in <(String, Map<String, Object?>)>[
      ('list', {'place': id}),
      ('list', {'place': id, 'path': null}),
      ('list', {'place': id, 'path': 1}),
      ('list', {'place': id, 'path': '', 'fs': '/'}),
      ('list', {'place': id, 'path': '', 'limit': 501}),
      ('list', {'place': id, 'path': '', 'limit': 0}),
      ('list', {'place': id, 'path': '', 'limit': '5'}),
      ('list', {'place': id, 'path': '', 'cursor': '-1'}),
      ('search', {'place': id, 'path': '', 'query': ''}),
      ('folder_size', {'place': id, 'path': '', 'timeout': 301}),
      ('places', {'all': true}),
      ('new_folder', {'place': id, 'parent': '', 'name': 'n', 'dryRun': true}),
      (
        'delete',
        {
          'place': id,
          'paths': ['a'],
          'dryRun': 1,
        },
      ),
      ('config/dump', {}),
      ('operations/list', {'fs': '/', 'remote': ''}),
    ]) {
      await expectLater(
        rig.ask(command, args),
        refused(AssistantCode.badRequest),
        reason: '$command $args',
      );
    }
    // Known, so it gets as far as the permissions.
    await expectLater(
      rig.ask('delete', {
        'place': id,
        'paths': ['a'],
        'dryRun': true,
      }),
      refused(AssistantCode.notAllowedPermission),
    );
  });

  test('a path is names, and stays below where it starts', () {
    for (final fine in ['', 'a', 'a/b', r'a\b', 'a:b', 'a.', ' ', '...', '-']) {
      expect(isPlainPath(fine), true, reason: fine);
    }
    for (final bad in [
      '/',
      '/a',
      'a/',
      'a//b',
      '.',
      '..',
      'a/..',
      'a/./b',
      'a\x00b',
      'x' * 4097,
      List.filled(65, 'a').join('/'),
      // The engine writes a dot or a slash so where a name may not have one, and
      // a remote can be set up to make the real ones of them. A server with
      // Windows takes the other slash for one too.
      '．',
      'a/．．',
      '..／b',
      'a／．．／b',
      r'a/..\..\b',
      r'.. \b',
    ]) {
      expect(isPlainPath(bad), false, reason: bad);
    }
    for (final fine in ['a／b', '．a', r'\a', '…']) {
      expect(isPlainPath(fine), true, reason: fine);
    }
    // Windows would make a way out of these.
    for (final bad in [r'..\..\x', r'a\b', 'C:', 'a:b', '.. ', '...', 'a.']) {
      expect(isPlainPath(bad, onWindowsDisk: true), false, reason: bad);
    }
  });

  group('limits', () {
    test('60 calls a minute, for all assistants together', () async {
      var now = DateTime(2026);
      final rig = AssistantRig(_engine(), now: () => now);
      await rig.allow('gd', {Permission.look});
      await rig.cliOn();
      const another = Caller(name: 'another', cli: false);
      for (var i = 0; i < 60; i++) {
        await rig.ask('places', {}, by: i.isEven ? assistant : another);
      }
      await expectLater(
        rig.ask('places', {}, by: another),
        refused(AssistantCode.tooMany),
      );
      // It can still be turned off.
      await rig.core.changeSettings(terminal, 'mcp.off', {});
      await rig.core.changeSettings(terminal, 'cli.on', {});
      await rig.settings.change((was) async => was.copyWith(enabled: true));
      await expectLater(rig.ask('places', {}), refused(AssistantCode.tooMany));
      now = now.add(const Duration(minutes: 1));
      await rig.ask('places', {});
    });

    test('a terminal that waits for long locks nobody out', () async {
      var now = DateTime(2026);
      final rig = AssistantRig(_engine(), now: () => now);
      await rig.allow('gd', {Permission.look});
      await rig.cliOn();
      const other = Caller(name: 'airclone-cli 2', cli: true);
      for (var i = 0; i < 600; i++) {
        await rig.ask('transfers', {
          'action': 'list',
        }, by: i.isEven ? terminal : other);
      }
      await expectLater(
        rig.ask('places', {}, by: terminal),
        refused(AssistantCode.tooMany),
      );
      await rig.ask('places', {});
      // Asked once a second, for as long as it takes.
      for (var i = 0; i < 1200; i++) {
        now = now.add(const Duration(seconds: 1));
        if (i >= 60) {
          await rig.ask('transfers', {'action': 'list'}, by: terminal);
        }
      }
      expect(
        (await rig.log.looks()).where((e) => e.action == 'transfers'),
        [
          isA<ActivityEntry>().having((e) => e.client, 'client', other.name),
          isA<ActivityEntry>()
              .having((e) => e.client, 'client', terminal.name)
              .having((e) => e.repeats, 'repeats', 300 + 1140),
        ].reversed,
      );
    });

    test('an answer has an end, and says so', () async {
      final many = [for (var i = 0; i < 900; i++) _file('$i${'ü"' * 100}')];
      final rig = AssistantRig(
        FakeEngine(config: _config, (_, _) => {'list': many}),
      );
      final id = await rig.allow('gd', {Permission.look});
      final page = await rig.core.call(assistant, 'list', {
        'place': id,
        'path': '',
      });
      final rows = page.data['entries']! as List;
      expect(rows.length, inInclusiveRange(10, 499));
      expect(jsonEncode(page.data).length, lessThanOrEqualTo(kMaxAnswerChars));
      expect((page.truncated, page.cursor), (true, '${rows.length}'));
    });

    test('two long ones at a time, and time runs out', () async {
      final never = Completer<Map<String, dynamic>>();
      final rig = AssistantRig(
        FakeEngine(config: _config, (_, _) => never.future),
        callTime: const Duration(milliseconds: 300),
      );
      final id = await rig.allow('gd', {Permission.look});
      final args = {'place': id, 'path': '', 'query': 'a'};
      final two = [for (var i = 0; i < 2; i++) rig.ask('search', args)];
      final late = [
        for (final one in two) expectLater(one, refused(AssistantCode.limit)),
      ];
      expect(rig.core.running, 2);
      await expectLater(rig.ask('search', args), refused(AssistantCode.busy));
      await Future.wait(late);
      expect(rig.core.running, 0);
      // The engine is still at it.
      await expectLater(rig.ask('search', args), refused(AssistantCode.busy));
    });

    test('a search that is given up stops in the engine', () async {
      final engine = FakeEngine(
        config: _config,
        (method, _) =>
            method == 'operations/list' ? {'jobid': 7} : {'finished': false},
      );
      final rig = AssistantRig(engine);
      final id = await rig.allow('gd', {Permission.look});
      final stop = CallStop();
      final asked = expectLater(
        rig.core.call(assistant, 'search', {
          'place': id,
          'path': '',
          'query': 'a',
        }, stop: stop),
        refused(AssistantCode.cancelled),
      );
      await Future<void>.delayed(const Duration(milliseconds: 600));
      stop.stop(AssistantCode.cancelled);
      await asked;
      await Future<void>.delayed(Duration.zero);
      expect(engine.asked.map((a) => a.$1), contains('job/stop'));
    });
  });

  test('what the engine says is not passed on', () async {
    final rig = AssistantRig(
      FakeEngine(
        config: _config,
        (method, _) => throw RcloneException(
          method,
          'token=abc123 at https://me:pw@example.com for /home/me/x',
        ),
      ),
    );
    final id = await rig.allow('gd', {Permission.look});
    for (final command in ['list', 'search', 'details', 'folder_size']) {
      try {
        await rig.ask(command, _all(id)[command]!);
        fail(command);
      } on AssistantError catch (e) {
        expect(e.message, AssistantCode.engine.text);
      }
    }
  });

  group('settings from a terminal', () {
    test('allow, deny and what is left', () async {
      final rig = AssistantRig(_engine());
      Future<Map<String, Object?>> change(
        String action, [
        Map<String, Object?> args = const {},
      ]) async => (await rig.core.changeSettings(terminal, action, args)).data;

      var now = await change('mcp.allow', {
        'place': 'gd',
        'permissions': ['look', 'read'],
      });
      expect((now['enabled'], now['cliEnabled']), (true, false));
      now = await change('mcp.deny', {
        'place': 'gd',
        'permissions': ['read'],
      });
      expect((now['places']! as List).single['permissions'], ['look']);
      now = await change('mcp.deny', {
        'place': 'gd',
        'permissions': <String>[],
      });
      expect(now['places'], isEmpty);

      for (final (action, args) in <(String, Map<String, Object?>)>[
        ('mcp.on', {}),
        ('status', {'x': 1}),
        ('cli.on', {'place': 'gd'}),
        ('mcp.allow', {'place': 'gd'}),
        ('mcp.allow', {'place': 'gd', 'permissions': <String>[]}),
        (
          'mcp.allow',
          {
            'place': 'gd',
            'permissions': ['look', 'root'],
          },
        ),
      ]) {
        await expectLater(
          change(action, args),
          refused(AssistantCode.badRequest),
          reason: '$action $args',
        );
      }
      // Each change is in the list, also those that were refused.
      final list = await rig.log.changes();
      expect([
        for (final e in list) e.action,
      ], containsAll(['mcp.allow', 'mcp.deny', 'cli.on', 'unknown']));
      expect(await rig.log.looks(), isEmpty);
    });

    test('status lists permissions in the same order as the page', () async {
      final rig = AssistantRig(_engine());
      final catalog = await rig.catalogOf(rig.engine);
      final gd = catalog.all.singleWhere((p) => p.label == 'gd');
      final grant = PlaceGrant.of(
        gd,
        binding: (await catalog.binding(gd))!,
        allow: {
          Permission.tasks,
          Permission.delete,
          Permission.add,
          Permission.move,
          Permission.read,
          Permission.look,
        },
      );
      await rig.settings.change(
        (now) async => now.copyWith(
          enabled: true,
          set: AssistantSet.custom,
          places: [grant],
        ),
      );
      final status = (await rig.core.changeSettings(
        terminal,
        'status',
        {},
      )).data;
      expect((status['places']! as List).single['permissions'], [
        'look',
        'read',
        'add',
        'move',
        'delete',
        'tasks',
      ]);
    });

    test('mcp allow with / is the top of the place', () async {
      final rig = AssistantRig(_engine());
      final said = await rig.core.changeSettings(terminal, 'mcp.allow', {
        'place': 'gd',
        'path': '/',
        'permissions': ['look'],
      });
      expect((said.data['places']! as List).single['name'], 'gd');
      expect((await rig.settings.load()).places.single.root, '');
    });

    test('taking one right away does not add those of a ready set', () async {
      final rig = AssistantRig(_engine());
      await rig.allow('gd', {...Permission.values});
      await rig.settings.change(
        (now) async => now.copyWith(set: AssistantSet.lookOnly),
      );
      final now = await rig.core.changeSettings(terminal, 'mcp.deny', {
        'place': 'gd',
        'permissions': ['read'],
      });
      expect((now.data['places']! as List).single['permissions'], ['look']);
    });
  });

  group('pages after the first', () {
    late DateTime now;
    late List<String> names;
    late FakeEngine engine;
    late AssistantRig rig;
    late String id;

    /// How often the folder or everything below it was read.
    int reads() => engine.asked.where((a) => a.$1 == 'operations/list').length;

    setUp(() async {
      now = DateTime(2026);
      names = ['a1', 'a2', 'a3', 'a4', 'a5'];
      Map<String, dynamic> all(Object? at) => {
        'list': [
          for (final n in names) _file([at, n].where((p) => p != '').join('/')),
        ],
      };
      var folder = '';
      engine = FakeEngine(config: _config, (method, params) {
        if (method == 'job/status') {
          return {'finished': true, 'success': true, 'output': all(folder)};
        }
        if (method != 'operations/list') return const {};
        folder = params['remote'] as String;
        return (params['opt'] as Map)['recurse'] == true
            ? {'jobid': 7}
            : all(folder);
      });
      rig = AssistantRig(engine, now: () => now);
      id = await rig.allow('gd', {Permission.look});
      await rig.allow('s3', {Permission.look});
      await rig.cliOn();
    });

    Future<(List<Object?>, String?)> page(
      String command, {
      String? cursor,
      String? place,
      String path = '',
      String query = 'a',
      Caller by = assistant,
    }) async {
      final got = await rig.core.call(by, command, {
        'place': place ?? id,
        'path': path,
        if (command == 'search') 'query': query,
        'limit': 2,
        'cursor': ?cursor,
      });
      final rows = got.data[command == 'list' ? 'entries' : 'hits']! as List;
      return ([for (final r in rows) (r as Map)['name']], got.cursor);
    }

    for (final command in ['list', 'search']) {
      test('$command: read once, and as it was then', () async {
        final (one, two) = await page(command);
        expect(one, ['a1', 'a2']);
        names = ['a0', 'a1', 'a5'];
        final (second, three) = await page(command, cursor: two);
        final (third, end) = await page(command, cursor: three);
        expect([...second, ...third], ['a3', 'a4', 'a5']);
        expect(end, isNull);
        expect(reads(), 1);
        // From the start it is as it is now.
        expect((await page(command)).$1, ['a0', 'a1']);
        expect(reads(), 2);
      });

      test('$command: only for who has asked, and the same thing', () async {
        await page(command);
        await page(command, by: terminal);
        final before = reads();
        await page(command, cursor: '2');
        expect(reads(), before);
        final s3 = (await rig.place('s3')).id;
        for (final other in <Future<Object> Function()>[
          () => page(command, cursor: '2', path: 'sub'),
          () => page(command, cursor: '2', place: s3),
          () => page(
            command,
            cursor: '2',
            by: const Caller(name: 'robot 2', cli: false),
          ),
          // The same name, on a connection of its own.
          () => page(
            command,
            cursor: '2',
            // ignore: prefer_const_constructors
            by: Caller(name: assistant.name, cli: false),
          ),
          () => page(
            command,
            cursor: '2',
            by: Caller(name: assistant.name, cli: true),
          ),
          if (command == 'search')
            () => page(command, cursor: '2', query: 'a1'),
        ]) {
          // Kept, however many others came since.
          await page(command);
          final had = reads();
          await other();
          expect(reads(), had + 1);
        }
      });

      test('$command: gone after a minute without use', () async {
        await page(command);
        for (var i = 0; i < 3; i++) {
          now = now.add(const Duration(seconds: 59));
          await page(command, cursor: '2');
        }
        expect(reads(), 1);
        now = now.add(const Duration(seconds: 60));
        expect((await page(command, cursor: '2')).$1, ['a3', 'a4']);
        expect(reads(), 2);
      });

      test('$command: what is allowed is asked each time', () async {
        await page(command);
        final before = reads();
        await rig.settings.change((was) async => was.copyWith(enabled: false));
        await expectLater(
          page(command, cursor: '2'),
          refused(AssistantCode.off),
        );
        await rig.settings.change(
          (was) async => was.copyWith(enabled: true, places: []),
        );
        await expectLater(
          page(command, cursor: '2'),
          refused(AssistantCode.notAllowedPlace),
        );
        expect(reads(), before);
      });
    }

    test('only a few, and none that is too big', () async {
      final kept = KeptListings(() => now);
      final calls = <AllowedCall>[];
      rig.core.actions['list'] = (call, _, _) async {
        calls.add(call);
        return const Answer({});
      };
      for (var i = 0; i < 6; i++) {
        await rig.ask('list', {'place': id, 'path': '$i', 'cursor': '1'});
      }
      var read = 0;
      Future<void> ask(int i, [int name = 1]) => kept.of(calls[i], () async {
        read++;
        final file = RcloneFile(name: 'x' * name, path: '', isDir: false);
        return (rows: [file], scanned: 1, cut: false);
      });
      for (var i = 0; i < 6; i++) {
        await ask(i);
      }
      expect((kept.length, read), (KeptListings.most, 6));
      await ask(2);
      expect(read, 6);
      await ask(0);
      expect(read, 7);
      // The one used longest ago went.
      await ask(3);
      expect(read, 8);
      const half = KeptListings.mostSize ~/ 4;
      await ask(1, half);
      expect(kept.length, 4);
      await ask(4, half);
      expect(kept.length, 1);
      await ask(5, half * 2);
      expect(kept.length, 1);
    });
  });

  test('odd numbers for a page are refused', () async {
    final engine = _engine();
    final rig = AssistantRig(engine);
    final id = await rig.allow('gd', {Permission.look});
    engine.asked.clear();
    const big = 0x7fffffffffffffff;
    for (final (key, values) in [
      ('limit', <Object?>[-1, 0, big, 1.5, 2.0, 1e300, double.nan, '2', true]),
      ('limit', <Object?>[null, <Object>[], <String, Object>{}]),
      ('cursor', <Object?>['-1', '', ' 1', '1\n', '1.0', '1e3', 'NaN', '0x1']),
      ('cursor', <Object?>['1' * 10, '٣', 1, -1, null, true, <Object>[]]),
    ]) {
      for (final value in values) {
        for (final command in ['list', 'search']) {
          await expectLater(
            AssistantRig(engine).core.call(assistant, command, {
              'place': id,
              'path': '',
              if (command == 'search') 'query': 'a',
              key: value,
            }),
            refused(AssistantCode.badRequest),
            reason: '$command $key $value',
          );
        }
      }
    }
    expect(engine.asked, isEmpty);
    // The largest that there is leads past the end.
    final past = await rig.core.call(assistant, 'list', {
      'place': id,
      'path': '',
      'cursor': '9' * 9,
    });
    expect(past.data['entries'], isEmpty);
    expect((past.truncated, past.cursor), (false, null));
  });

  group('the list of what was done', () {
    ActivityEntry entry(
      String path, {
      bool looking = false,
      Outcome outcome = Outcome.done,
    }) => ActivityEntry(
      time: DateTime(2026),
      client: 'r',
      action: looking ? 'list' : 'copy',
      path: path,
      outcome: outcome,
      looking: looking,
    );

    test('every call is in it, and the same one is one row', () async {
      final rig = AssistantRig(_engine());
      final id = await rig.allow('gd', {Permission.look});
      for (var i = 0; i < 3; i++) {
        await rig.ask('list', {'place': id, 'path': 'Work'});
      }
      await expectLater(
        rig.ask('list', {'place': 'p_x', 'path': '../x'}),
        throwsA(anything),
      );
      final look = (await rig.log.looks()).single;
      expect((look.place, look.path, look.repeats), ('gd', 'Work', 3));
      final no = (await rig.log.changes()).single;
      expect((no.place, no.outcome), ('', Outcome.refused));
      expect(no.error, 'not_allowed_place');
      // Also after the app was started again.
      final again = ActivityLog(rig.log.file);
      expect((await again.looks()).single.repeats, 3);
      expect(await again.changes(), hasLength(1));
      if (!Platform.isWindows) {
        expect(rig.log.file.statSync().modeString(), 'rw-------');
      }
      await rig.log.clear();
      expect(await ActivityLog(rig.log.file).looks(), isEmpty);
    });

    test('a long wait is one row, and is not written each time', () async {
      final rig = AssistantRig(_engine());
      ActivityEntry poll() => ActivityEntry(
        time: DateTime(2026),
        client: 'cli',
        action: 'transfers',
        outcome: Outcome.done,
        looking: true,
      );
      await rig.log.add(entry('the change'));
      await rig.log.add(poll());
      final text = rig.log.file.readAsStringSync();
      for (var i = 0; i < 5000; i++) {
        await rig.log.add(poll());
      }
      expect(rig.log.file.readAsStringSync(), text);
      expect((await rig.log.looks()).single.repeats, 5001);
      // With the next one that is written it gets there too.
      await rig.log.add(entry('another'));
      final again = ActivityLog(rig.log.file);
      expect((await again.looks()).single.repeats, 5001);
      expect(await again.changes(), hasLength(2));
      expect(rig.log.file.readAsLinesSync(), hasLength(4));
    });

    test('neither looking nor refusals push a change out', () async {
      final rig = AssistantRig(_engine());
      await rig.log.add(entry('the change'));
      for (var i = 0; i < 600; i++) {
        await rig.log.add(entry('$i', looking: true));
        await rig.log.add(entry('$i', outcome: Outcome.refused));
      }
      for (final log in [rig.log, ActivityLog(rig.log.file)]) {
        final changes = await log.changes();
        expect(changes, hasLength(500));
        expect(changes.last.path, 'the change');
        expect(await log.looks(), hasLength(500));
      }
      // 1200 writes to the disk take longer than usual on a busy machine.
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('nor do calls that came to nothing', () async {
      final log = ActivityLog(
        File('${Directory.systemTemp.createTempSync().path}/l'),
      );
      addTearDown(() => log.file.parent.deleteSync(recursive: true));
      ActivityEntry entry(String path, Outcome outcome) => ActivityEntry(
        time: DateTime(2026),
        client: 'robot',
        action: 'move',
        path: path,
        outcome: outcome,
      );
      await log.add(entry('gone', Outcome.done));
      await Future.wait([
        for (var i = 0; i < 510; i++) log.add(entry('$i', Outcome.failed)),
      ]);
      expect((await log.changes()).last.path, 'gone');
    });

    test('a row that was cut off does not lose the others', () async {
      final rig = AssistantRig(_engine());
      final id = await rig.allow('gd', {Permission.look});
      await rig.ask('list', {'place': id, 'path': ''});
      // The first half of an "é".
      rig.log.file.writeAsBytesSync([0x7B, 0xC3], mode: FileMode.append);
      expect(await ActivityLog(rig.log.file).looks(), hasLength(1));
    });

    test('no text holds it up, whatever is in it', () {
      const words = [
        ...[
          'a',
          'a.',
          'pass',
          'token',
          '--pass',
          '--',
          '--a',
          'sig',
          'Bearer ',
          '/',
        ],
        ...['=', 'key ', ':key', ',pass', 'token={', 'http://', '://a:', 'a@'],
        ...[' ', '"', '-----BEGIN PRIVATE KEY-----', 'Authorization: '],
      ];
      for (final word in words) {
        final long = word * (4096 ~/ word.length);
        final time = Stopwatch()..start();
        redacted(long);
        // An error of the engine can have it in it, whole.
        redactSensitive(redactEngineLine(long));
        expect(time.elapsedMilliseconds, lessThan(1000), reason: word);
      }
    });

    test('no sign-in gets into it', () async {
      final rig = AssistantRig(_engine());
      await rig.cliOn();
      await expectLater(
        rig.ask('list', {
          'place': 'none',
          'path': 'x?access_token=abcdef123456&y',
        }, by: const Caller(name: 'Bearer abcdef123456', cli: true)),
        throwsA(anything),
      );
      final text = rig.log.file.readAsStringSync();
      expect(text, isNot(contains('abcdef123456')));
    });
  });
}

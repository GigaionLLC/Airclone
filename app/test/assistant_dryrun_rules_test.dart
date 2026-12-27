/// Dry run only rules with a map engine: the remotes behind wrappers.
library;

import 'package:airclone/src/assistant/gate.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/state/name_conflict.dart' show placeOf;
import 'package:airclone/src/state/places.dart';
import 'package:airclone/src/state/remote_reach.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_rig.dart';

const _all = {...Permission.values};

class _MapEngine extends FakeEngine {
  _MapEngine() : super((_, _) async => const {});

  static const Map<String, Map<String, dynamic>> _conf = {
    'gd': {'type': 'drive'},
    'cryptgd': {'type': 'crypt', 'remote': 'gd:x'},
    'wrapped': {'type': 'futurewrapper', 'remote': 'gd:x'},
    'mystery': {'type': 'mystery', 'upstreams': 'plain:other'},
    'broken': {'type': 'drive'},
    'plain': {'type': 'drive'},
  };

  final made = <String>[];
  final madeDirs = <String>{};

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    asked.add((method, params));
    if (method == 'config/dump') return {..._conf};
    if (method == 'config/get') {
      if (params['name'] == 'broken') {
        throw RcloneException('config/get', 'not readable');
      }
      final one = _conf[params['name']];
      if (one == null) throw RcloneException('config/get', 'not found');
      return {...one};
    }
    if (method == 'operations/list') return {'list': []};
    if (method == 'operations/stat') {
      final fs = '${params['fs']}';
      final path = '${params['remote']}';
      if (path == 'y' || madeDirs.contains('$fs$path')) {
        return {
          'item': {'Name': path, 'Path': path, 'IsDir': true, 'Size': -1},
        };
      }
      return {'item': null};
    }
    if (method == 'operations/mkdir') {
      final key = '${params['fs']}${params['remote']}';
      made.add(key);
      madeDirs.add(key);
      return {};
    }
    if (method == 'operations/fsinfo') {
      return {
        'Features': {'CaseInsensitive': false, 'CanHaveEmptyDirectories': true},
      };
    }
    if (method == 'config/paths') return const {};
    return {};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _MapEngine engine;
  late AssistantRig rig;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    engine = _MapEngine();
    rig = AssistantRig(engine);
  });

  Future<String> allow(
    String label, {
    String root = '',
    bool dry = false,
  }) async {
    final catalog = await rig.catalogOf(engine);
    final place = SavedPlace(
      remote: catalog.all.singleWhere((p) => p.label == label).remote,
      label: label,
      root: root,
    );
    final binding = await catalog.binding(place);
    await rig.settings.change(
      (now) async => now.copyWith(
        enabled: true,
        set: AssistantSet.custom,
        places: [
          ...now.places,
          PlaceGrant.of(place, binding: binding!, allow: _all, dryRunOnly: dry),
        ],
      ),
    );
    return place.id;
  }

  test('a dry cloud folder behind a crypt makes the crypt dry', () async {
    await allow('gd', root: 'x', dry: true);
    final crypt = await allow('cryptgd');
    final answer = await rig.ask('new_folder', {
      'place': crypt,
      'parent': '',
      'name': 'new',
    });
    expect(answer['dryRun'], true, reason: '$answer');
    expect(answer['planned'], {'path': 'new', 'isDir': true});
    expect(engine.made, isEmpty);

    // Another folder of the same cloud is not dry.
    final other = await allow('gd', root: 'y');
    final free = await rig.ask('new_folder', {
      'place': other,
      'parent': '',
      'name': 'new',
    });
    expect(free['dryRun'], isNull, reason: '$free');
    expect(engine.made, ['gd:y/new']);
  });

  test(
    'a remote whose settings cannot be read is dry beside a dry place',
    () async {
      final plain = await allow('plain');
      final made = await rig.ask('new_folder', {
        'place': plain,
        'parent': '',
        'name': 'before',
      });
      expect(made['dryRun'], isNull, reason: '$made');

      await allow('gd', root: 'x', dry: true);
      final broken = await allow('broken');
      final answer = await rig.ask('new_folder', {
        'place': broken,
        'parent': '',
        'name': 'new',
      });
      expect(answer['dryRun'], true, reason: '$answer');
      expect(answer['note'], kDryRunOnlyNote);
    },
  );

  test(
    'an unknown type with a remote setting follows it like an alias',
    () async {
      await allow('gd', root: 'x', dry: true);
      final wrapped = await allow('wrapped');
      final dry = await rig.ask('new_folder', {
        'place': wrapped,
        'parent': '',
        'name': 'new',
      });
      expect(dry['dryRun'], true, reason: '$dry');
      expect(engine.made, isEmpty);
    },
  );

  test(
    'an unknown type with a remote setting does not match another folder',
    () async {
      await allow('gd', root: 'y', dry: true);
      final wrapped = await allow('wrapped');
      final free = await rig.ask('new_folder', {
        'place': wrapped,
        'parent': '',
        'name': 'new',
      });
      expect(free['dryRun'], isNull, reason: '$free');
      expect(engine.made, isNotEmpty);
    },
  );

  test(
    'an unknown type with upstreams is unknown and dry beside a dry place',
    () async {
      await allow('gd', root: 'x', dry: true);
      final mystery = await allow('mystery');
      final answer = await rig.ask('new_folder', {
        'place': mystery,
        'parent': '',
        'name': 'new',
      });
      expect(answer['dryRun'], true, reason: '$answer');
      expect(engine.made, isEmpty);
    },
  );

  test(
    'a dry place whose settings cannot be read makes any change dry',
    () async {
      final plain = await allow('plain');
      await allow('broken', dry: true);
      final answer = await rig.ask('new_folder', {
        'place': plain,
        'parent': '',
        'name': 'new',
      });
      expect(answer['dryRun'], true, reason: '$answer');
      expect(answer['note'], kDryRunOnlyNote);
      expect(engine.made, isEmpty);
    },
  );

  test('a disk path stays when resolving its real path throws', () async {
    final reach = RemoteReach(
      engine,
      realPath: (_) async => throw StateError('no real path'),
    );
    final found = await reach.of('/tmp/place/', 'a');
    expect(found.disks, ['/tmp/place/a']);
    expect(found.ways, anyElement(placeOf('/tmp/place/a')));
  });
}

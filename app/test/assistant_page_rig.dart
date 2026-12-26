/// What the widget tests of the Assistant access page share: a core over
/// in-memory settings and lists, and an engine that answers from memory.
/// No real file is read or written in a widget test (real IO does not finish
/// in the test clock).
library;

import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/core.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/host.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/assistant/window_actions.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/places.dart';
import 'package:airclone/src/ui/assistant_section.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

const pageConfig = {
  'gd': {'type': 'drive', 'token': '{"refresh_token":"one","expiry":"a"}'},
  's3': {'type': 's3', 'provider': 'Other', 'secret_access_key': 'k'},
};

class PageEngine implements RcloneClient {
  PageEngine([Map<String, Object?>? config])
    : config = config == null ? {...pageConfig} : {...config};

  final Map<String, Object?> config;
  final folders = <String>{'Work', 'Work/Projects'};
  final asked = <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    asked.add((method, params));
    switch (method) {
      case 'config/dump':
        return {
          for (final e in config.entries)
            e.key: e.value is Map
                ? Map<String, dynamic>.from(e.value as Map)
                : e.value,
        };
      case 'config/get':
        return Map<String, dynamic>.from(
          config[params['name']] as Map? ?? const {},
        );
      case 'operations/stat':
        final path = params['remote'] as String? ?? '';
        final dir = path.isEmpty || folders.contains(path);
        return {
          'item': {
            'Name': path.split('/').last,
            'Path': path,
            'IsDir': dir,
            'Size': dir ? -1 : 3,
          },
        };
      case 'operations/fsinfo':
        return {
          'Features': {'About': false},
        };
      case 'operations/list':
        final path = (params['remote'] as String? ?? '').replaceAll(
          RegExp(r'/+$'),
          '',
        );
        final prefix = path.isEmpty ? '' : '$path/';
        final children = <String>{
          for (final folder in folders)
            if (folder.startsWith(prefix) &&
                !folder.substring(prefix.length).contains('/'))
              folder.substring(prefix.length),
        }.toList()..sort();
        return {
          'list': [
            for (final name in children)
              {'Name': name, 'Path': '$prefix$name', 'IsDir': true, 'Size': -1},
          ],
        };
      default:
        return <String, dynamic>{};
    }
  }

  @override
  Object? noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// `assistant.json` in memory, with the same change/startAnew contract.
class MemorySettingsFile extends AssistantSettingsFile {
  MemorySettingsFile({this.failWrites = false})
    : super(File('memory-assistant.json'));

  bool failWrites;
  var startedAnew = 0;
  var damagedSetAside = false;
  AssistantSettings _current = const AssistantSettings();

  void markDamaged() => _current = const AssistantSettings(damaged: true);

  /// Another process (the command line) wrote the file.
  void writtenElsewhere(AssistantSettings next) => _current = next;

  @override
  Future<AssistantSettings> load() async => _current;

  @override
  Future<AssistantSettings> change(
    Future<AssistantSettings> Function(AssistantSettings now) how,
  ) async {
    if (failWrites) throw const FileSystemException('No space left on device');
    if (_current.damaged) {
      throw const AssistantError(AssistantCode.settingsDamaged);
    }
    final next = await how(_current);
    _current = next;
    return next;
  }

  @override
  Future<AssistantSettings> startAnew() async {
    if (failWrites) throw const FileSystemException('No space left on device');
    if (_current.damaged) damagedSetAside = true;
    startedAnew++;
    _current = const AssistantSettings();
    return _current;
  }
}

/// `assistant.jsonl` in memory; equal repeated look entries are joined.
class MemoryActivityLog extends ActivityLog {
  MemoryActivityLog() : super(File('memory-assistant.jsonl'));

  final _list = <ActivityEntry>[];

  static String _key(ActivityEntry e) =>
      '${e.client}\u0000${e.action}\u0000${e.place}\u0000${e.path}\u0000'
      '${e.note}\u0000${e.outcome.name}\u0000${e.error}\u0000${e.dryRun}';

  void _put(ActivityEntry e) {
    final list = e.looking ? _list : _list;
    if (e.looking) {
      final at = list.indexWhere((x) => x.looking && _key(x) == _key(e));
      if (at >= 0) {
        final old = list.removeAt(at);
        list.add(
          ActivityEntry(
            time: e.time,
            client: e.client,
            action: e.action,
            place: e.place,
            path: e.path,
            toPlace: e.toPlace,
            toPath: e.toPath,
            others: e.others,
            allowed: e.allowed,
            note: e.note,
            outcome: e.outcome,
            error: e.error,
            looking: true,
            dryRun: e.dryRun,
            count: e.count ?? old.count,
            ms: e.ms,
            repeats: old.repeats + e.repeats,
          ),
        );
        return;
      }
    }
    list.add(e);
  }

  @override
  Future<void> add(ActivityEntry entry) async {
    _put(entry);
    revision.value++;
  }

  @override
  Future<List<ActivityEntry>> looks() async => [
    for (final e in _list.reversed)
      if (e.looking) e,
  ];

  @override
  Future<List<ActivityEntry>> changes() async => [
    for (final e in _list.reversed)
      if (!e.looking) e,
  ];

  @override
  Future<void> clear() async {
    _list.clear();
    revision.value++;
  }
}

class _PageWindow implements AppWindow {
  @override
  List<Job> get transfers => const [];

  @override
  Future<void> stopTransfer(int id) async {}

  @override
  Future<void> show(SavedPlace place, String folder, {String? file}) async {}

  @override
  void changed(Remote remote) {}
}

class _PageQuestionWindow implements QuestionWindow {
  @override
  Future<bool> showQuestion() async => true;

  @override
  Future<bool> endQuestion() async => true;
}

class AssistantPageRig {
  AssistantPageRig({
    Map<String, Object?>? config,
    this.local = const [],
    bool failingWrites = false,
  }) : engine = PageEngine(config),
       settings = MemorySettingsFile(failWrites: failingWrites) {
    home = Directory.systemTemp.createTempSync('airclone-page');
    addTearDown(() => home.deleteSync(recursive: true));
    log = MemoryActivityLog();
    approvals = Approvals(_PageQuestionWindow());
    core = AssistantCore(
      settings: settings,
      log: log,
      engine: () async => engine,
      places: catalogOf,
      followsLinks: () => false,
      window: _PageWindow(),
      approvals: approvals,
      read: app.read,
    );
  }

  final PageEngine engine;
  final MemorySettingsFile settings;
  List<Remote> local;

  /// For the commands. The page has a scope of its own.
  late final app = () {
    final all = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _ReadyEngine(engine)),
      ],
    );
    addTearDown(all.dispose);
    return all;
  }();
  late final Directory home;
  late final MemoryActivityLog log;
  late final Approvals approvals;
  late final AssistantCore core;

  Future<PlaceCatalog> catalogOf(RcloneClient client) async => PlaceCatalog(
    await RcApi(client).config.dump(),
    local: local,
    realPath: (path) async => path,
    identity: (path) async => 'disk-id',
  );

  Future<SavedPlace> place(String label) async =>
      (await catalogOf(engine)).all.singleWhere((p) => p.label == label);

  Future<String> allow(
    String label,
    Set<Permission> allow, {
    String root = '',
    bool shared = false,
    bool dryRunOnly = false,
  }) async {
    final catalog = await catalogOf(engine);
    final all = catalog.all.singleWhere((p) => p.label == label);
    final place = SavedPlace(remote: all.remote, label: label, root: root);
    final binding = await catalog.binding(place);
    await settings.change(
      (now) async => now.copyWith(
        enabled: true,
        set: AssistantSet.custom,
        places: [
          ...now.places.where((g) => g.id != place.id),
          PlaceGrant.of(
            place,
            binding: binding!,
            allow: allow,
            shared: shared,
            dryRunOnly: dryRunOnly,
          ),
        ],
      ),
    );
    return place.id;
  }
}

class _ReadyEngine extends EngineController {
  _ReadyEngine(this.client);
  final RcloneClient client;

  @override
  EngineUi build() =>
      EngineUi(phase: EnginePhase.ready, client: client, version: '1.76.1');
}

Future<void> pumpAssistant(
  WidgetTester tester,
  AssistantPageRig rig, {
  Skin skin = Skin.airclone,
  Brightness brightness = Brightness.light,
  Size size = const Size(560, 900),
  double textScale = 1.0,
  Widget child = const AssistantSection(),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        assistantCoreProvider.overrideWith((_) async => rig.core),
        engineControllerProvider.overrideWith(() => _ReadyEngine(rig.engine)),
      ],
      child: MaterialApp(
        theme: AppTheme.build(skin, brightness),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

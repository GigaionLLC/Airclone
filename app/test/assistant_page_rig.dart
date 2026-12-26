/// What the widget tests of the Assistant access page share: a core over a
/// temporary folder and an engine that answers from memory.
library;

import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/core.dart';
import 'package:airclone/src/assistant/host.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/places.dart';
import 'package:airclone/src/ui/assistant_section.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const pageConfig = {
  'gd': {'type': 'drive', 'token': '{"refresh_token":"one","expiry":"a"}'},
  's3': {'type': 's3', 'provider': 'Other', 'secret_access_key': 'k'},
};

class PageEngine implements RcloneClient {
  PageEngine([Map<String, Object?>? config])
    : config = {...pageConfig, ...?config};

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
        return {'list': const []};
      default:
        return <String, dynamic>{};
    }
  }

  @override
  Object? noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FailingSettingsFile extends AssistantSettingsFile {
  FailingSettingsFile(super.file);

  @override
  Future<AssistantSettings> change(
    Future<AssistantSettings> Function(AssistantSettings now) how,
  ) async => throw const FileSystemException('No space left on device');
}

class AssistantPageRig {
  AssistantPageRig({
    Map<String, Object?>? config,
    this.local = const [],
    bool failingWrites = false,
  }) : engine = PageEngine(config) {
    home = Directory.systemTemp.createTempSync('airclone-page');
    addTearDown(() => home.deleteSync(recursive: true));
    final folder = Directory('${home.path}/app')..createSync(recursive: true);
    settings = failingWrites
        ? FailingSettingsFile(File('${folder.path}/assistant.json'))
        : AssistantSettingsFile(File('${folder.path}/assistant.json'));
    log = ActivityLog(File('${folder.path}/assistant.jsonl'));
    core = AssistantCore(
      settings: settings,
      log: log,
      engine: () async => engine,
      places: catalogOf,
      followsLinks: () => false,
    );
  }

  final PageEngine engine;
  List<Remote> local;
  late final Directory home;
  late final AssistantSettingsFile settings;
  late final ActivityLog log;
  late final AssistantCore core;

  Future<PlaceCatalog> catalogOf(RcloneClient client) =>
      PlaceCatalog.read(client, local: local);

  Future<SavedPlace> place(String label) async =>
      (await catalogOf(engine)).all.singleWhere((p) => p.label == label);

  Future<String> allow(
    String label,
    Set<Permission> allow, {
    String root = '',
    bool shared = false,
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
          ),
        ],
      ),
    );
    return place.id;
  }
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
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [assistantCoreProvider.overrideWith((_) async => rig.core)],
      child: MaterialApp(
        theme: AppTheme.build(skin, brightness),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

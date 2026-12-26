/// What the tests of the assistant share: a core without the app around it.
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/core.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/gate.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/assistant/window_actions.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/places.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

const terminal = Caller(name: 'airclone-cli 1', cli: true);
const assistant = Caller(name: 'robot 1', cli: false);

Matcher refused(AssistantCode code) =>
    throwsA(isA<AssistantError>().having((e) => e.code, 'code', code));

Remote folderAt(String path, [String name = 'Folder']) =>
    Remote(name: name, type: 'local', fs: '$path/', isLocal: true);

/// An engine that is a function. It keeps what it was asked.
class FakeEngine implements RcloneClient {
  FakeEngine(this.answer, {this.config = const {}});

  final Map<String, Object?> config;
  final FutureOr<Map<String, dynamic>> Function(String method, Map params)
  answer;
  final asked = <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    asked.add((method, params));
    if (method == 'config/dump') return {...config};
    if (method == 'config/get') return {...config[params['name']] as Map};
    return await answer(method, params);
  }

  /// Where it gives files out.
  String files = '';
  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef.network('$files/${Uri.encodeComponent(remote)}');

  @override
  Object? noSuchMethod(Invocation i) => throw UnimplementedError();
}

/// A window that is a list.
class FakeWindow implements AppWindow {
  @override
  List<Job> transfers = [];
  final stopped = <int>[];
  final shown = <(String label, String folder, String? file)>[];

  @override
  Future<void> stopTransfer(int id) async => stopped.add(id);
  @override
  Future<void> show(SavedPlace place, String folder, {String? file}) async =>
      shown.add((place.label, folder, file));
}

/// A window for questions that comes up, or does not.
class FakeQuestionWindow implements QuestionWindow {
  Future<bool> Function() comesUp = () async => true;
  var small = true;
  final calls = <String>[];

  @override
  Future<bool> showQuestion() {
    calls.add('show');
    return comesUp();
  }

  @override
  Future<bool> endQuestion() async {
    calls.add('end');
    return small;
  }
}

class AssistantRig {
  AssistantRig(
    this.engine, {
    this.local = const [],
    this.followsLinks = false,
    DateTime Function()? now,
    Duration callTime = const Duration(seconds: 120),
  }) {
    home = Directory.systemTemp.createTempSync('airclone-assistant');
    addTearDown(() => home.deleteSync(recursive: true));
    settings = AssistantSettingsFile(File('${home.path}/app/assistant.json'));
    log = ActivityLog(File('${home.path}/app/assistant.jsonl'));
    core = AssistantCore(
      settings: settings,
      log: log,
      engine: () async => engine,
      places: catalogOf,
      followsLinks: () => followsLinks,
      window: window,
      approvals: approvals,
      callTime: callTime,
      now: now,
    );
  }

  final RcloneClient engine;
  List<Remote> local;
  bool followsLinks;
  final window = FakeWindow();
  final questionWindow = FakeQuestionWindow();
  late final approvals = Approvals(questionWindow);
  late final Directory home;
  late final AssistantSettingsFile settings;
  late final ActivityLog log;
  late final AssistantCore core;

  Future<PlaceCatalog> catalogOf(RcloneClient client) =>
      PlaceCatalog.read(client, local: local);

  Future<SavedPlace> place(String label) async =>
      (await catalogOf(engine)).all.singleWhere((p) => p.label == label);

  /// Ticks the place [label], or its folder [root], and turns access on.
  Future<String> allow(
    String label,
    Set<Permission> allow, {
    String root = '',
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
          ...now.places,
          PlaceGrant.of(place, binding: binding!, allow: allow),
        ],
      ),
    );
    return place.id;
  }

  Future<void> cliOn() =>
      settings.change((now) async => now.copyWith(cliEnabled: true));

  Future<Map<String, Object?>> ask(
    String command,
    Map<String, Object?> args, {
    Caller by = assistant,
  }) async => (await core.call(by, command, args)).data;
}

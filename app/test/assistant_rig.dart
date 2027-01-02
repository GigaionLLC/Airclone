/// What the tests of the assistant share: a core without the app around it.
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/console_action.dart';
import 'package:airclone/src/assistant/core.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/gate.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/assistant/window_actions.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/places.dart';
import 'package:airclone/src/state/recycle_bin.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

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
  final outOfDate = <String>[];
  @override
  void changed(Remote remote) => outOfDate.add(remote.name);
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

/// The engine of the app around the core.
class RigEngine extends EngineController {
  RigEngine(this.client);
  final RcloneClient client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: client);
  void isNow(RcloneClient other) =>
      state = EngineUi(phase: EnginePhase.ready, client: other);
  void goes() => state = const EngineUi(phase: EnginePhase.error);
}

class AssistantRig {
  AssistantRig(
    this.engine, {
    this.local = const [],
    this.followsLinks = false,
    this.now,
    this.engineKind,
    this.engineWarning,
    Duration callTime = const Duration(seconds: 120),
    this.bin = const NoBin(),
    ConsoleJobs? consoleJobs,
    ConsoleRuns? consoleRuns,
  }) : consoleJobs = consoleJobs ?? const NoConsoleJobs(),
       consoleRuns = consoleRuns ?? ConsoleRuns() {
    home = Directory.systemTemp.createTempSync('airclone-assistant');
    addTearDown(() => home.deleteSync(recursive: true));
    settings = AssistantSettingsFile(File('${home.path}/app/assistant.json'));
    log = ActivityLog(File('${home.path}/app/assistant.jsonl'));
    core = AssistantCore(
      settings: settings,
      log: log,
      engine: () async => engine,
      engineKind: engineKind,
      engineWarning: engineWarning,
      places: catalogOf,
      followsLinks: () => followsLinks,
      window: window,
      approvals: approvals,
      read: app.read,
      callTime: callTime,
      now: now,
      consoleJobs: consoleJobs,
      consoleRuns: consoleRuns,
    );
  }

  final RcloneClient engine;
  final String? Function()? engineKind;
  final Future<String?> Function()? engineWarning;
  List<Remote> local;
  bool followsLinks;
  final RecycleBin bin;
  final window = FakeWindow();
  final questionWindow = FakeQuestionWindow();
  final DateTime Function()? now;
  final ConsoleJobs consoleJobs;
  final ConsoleRuns consoleRuns;
  late final approvals = Approvals(questionWindow, now: now);
  late final app = () {
    final all = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => RigEngine(engine)),
        recycleBinProvider.overrideWithValue(bin),
      ],
    );
    addTearDown(all.dispose);
    return all;
  }();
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
          ...now.places,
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

  Future<void> cliOn() =>
      settings.change((now) async => now.copyWith(cliEnabled: true));

  Future<void> consoleOn() => settings.change(
    (now) async => now.copyWith(cliEnabled: true, consoleEnabled: true),
  );

  /// The question that is open now, or soon.
  Future<OpenQuestion> asked([bool Function(OpenQuestion)? which]) async {
    for (var i = 0; i < 2000; i++) {
      final now = approvals.open;
      if (now != null && now.onScreen && (which?.call(now) ?? true)) return now;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    throw StateError('nothing was asked');
  }

  /// Does [command], and answers its question after [meanwhile].
  Future<Map<String, Object?>> askAllowed(
    String command,
    Map<String, Object?> args, {
    FutureOr<void> Function(Question question)? meanwhile,
    bool allow = true,
    Caller by = assistant,
  }) async {
    final answer = ask(command, args, by: by);
    // It is awaited below, and can fail before that.
    answer.ignore();
    final open = await Future.any([
      asked(),
      answer.then((_) => throw StateError('done without a question')),
    ]);
    await meanwhile?.call(open.question);
    approvals.answer(open, allow: allow);
    return answer;
  }

  Future<Map<String, Object?>> ask(
    String command,
    Map<String, Object?> args, {
    Caller by = assistant,
  }) async => (await core.call(by, command, args)).data;
}

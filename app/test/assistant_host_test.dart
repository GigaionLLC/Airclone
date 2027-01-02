/// The app that was started for a program outside: when it ends by itself, and
/// what it shows before anybody has opened it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/bridge_server.dart';
import 'package:airclone/src/assistant/core.dart';
import 'package:airclone/src/assistant/host.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/places.dart';
import 'package:airclone/src/state/tray_controller.dart';
import 'package:airclone_ipc/airclone_ipc.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'assistant_rig.dart';
import 'support/beta_harness.dart';

class _Wire implements BridgeConnection {
  final _in = StreamController<Map<String, Object?>>();
  final said = <Map<String, Object?>>[];
  final _welcome = Completer<Map<String, Object?>>();

  @override
  Stream<Map<String, Object?>> get frames => _in.stream;

  @override
  Future<void> send(Map<String, Object?> frame) async {
    said.add(frame);
    if (frame['op'] == 'welcome' && !_welcome.isCompleted) {
      _welcome.complete(frame);
    }
  }

  @override
  Future<void> close() async {
    if (!_in.isClosed) await _in.close();
  }

  Future<Map<String, Object?>> get welcome => _welcome.future;
  void tell(Map<String, Object?> frame) => _in.add(frame);
}

class _Door implements BridgeListener {
  final _in = StreamController<BridgeConnection>();
  @override
  Stream<BridgeConnection> get connections => _in.stream;
  @override
  Future<void> close() async {
    if (!_in.isClosed) await _in.close();
  }

  Future<_Wire> open() async {
    final wire = _Wire();
    _in.add(wire);
    await Future<void>.delayed(Duration.zero);
    return wire;
  }
}

class _NeverReady extends EngineController {
  var builds = 0;
  @override
  EngineUi build() {
    builds++;
    return const EngineUi(phase: EnginePhase.starting);
  }
}

class _Ready extends EngineController {
  @override
  EngineUi build() => EngineUi(
    phase: EnginePhase.ready,
    client: FakeEngine((_, _) => <String, dynamic>{}),
  );
}

class _Tray extends TrayController {
  _Tray(super.ref);
  var quits = 0;
  @override
  Future<void> requestQuit() async => quits++;
}

class _Jobs extends JobsController {
  _Jobs(this.jobs);
  final List<Job> jobs;
  @override
  List<Job> build() => jobs;
}

const Map<String, Object?> _hello = {
  'v': 1,
  'op': 'hello',
  'client': {'name': 'test', 'version': '1'},
  'mode': 'cli',
  'only': null,
};

void writeChoice(Directory support, Map<String, Object?> choice) {
  final folder = Directory('${support.path}/engine-beta')
    ..createSync(recursive: true);
  File('${folder.path}/choice.json').writeAsStringSync(jsonEncode(choice));
}

Future<({AssistantCore core, ProviderContainer container})> coreFor(
  EngineController engine,
) async {
  final container = ProviderContainer(
    overrides: [engineControllerProvider.overrideWith(() => engine)],
  );
  addTearDown(container.dispose);
  final core = await container.read(assistantCoreProvider.future);
  return (core: core, container: container);
}

Future<({_Wire wire, Map<String, Object?> welcome, Duration elapsed})>
openWelcome(AssistantCore core) async {
  final door = _Door();
  final server = BridgeServer(core, door, version: '9.9');
  addTearDown(server.close);
  final wire = await door.open();
  final stopwatch = Stopwatch()..start();
  wire.tell(_hello);
  final welcome = await wire.welcome.timeout(const Duration(seconds: 6));
  stopwatch.stop();
  return (wire: wire, welcome: welcome, elapsed: stopwatch.elapsed);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Tray tray;
  late AssistantCore core;
  late Completer<void> shown;

  Future<void> start(
    WidgetTester tester, {
    bool hidden = true,
    List<Job> jobs = const [],
  }) async {
    final none = File('${Directory.systemTemp.path}/airclone-none/none');
    core = AssistantCore(
      settings: AssistantSettingsFile(none),
      log: ActivityLog(none),
      engine: () => throw UnimplementedError(),
      places: (_) async => PlaceCatalog(const {}),
      followsLinks: () => false,
      window: FakeWindow(),
      approvals: Approvals(FakeQuestionWindow()),
      read: <T>(_) => throw UnimplementedError(),
    );
    shown = Completer();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          windowShownProvider.overrideWithValue(shown.future),
          trayControllerProvider.overrideWith((ref) => tray = _Tray(ref)),
          assistantCoreProvider.overrideWith((_) => core),
          jobsControllerProvider.overrideWith(() => _Jobs(jobs)),
        ],
        child: AssistantHost(
          hidden: hidden,
          idle: Duration.zero,
          look: const Duration(seconds: 1),
          child: Consumer(
            builder: (_, ref, _) {
              ref.watch(trayControllerProvider);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
  }

  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  testWidgets('ends once, when nobody needs it', (tester) async {
    await start(tester);
    await wait(tester);
    expect(tray.quits, 1);
  });

  testWidgets('not while something is asked or sent', (tester) async {
    await start(tester);
    core.running = 1;
    await wait(tester);
    expect(tray.quits, 0);
    core.running = 0;
    await wait(tester);
    expect(tray.quits, 1);

    await tester.pumpWidget(const SizedBox());
    await start(
      tester,
      jobs: [
        Job(
          id: 1,
          type: JobType.copy,
          source: 'a:',
          dest: 'b:',
          status: JobStatus.running,
        ),
      ],
    );
    await wait(tester);
    expect(tray.quits, 0);
  });

  testWidgets('one that was opened meanwhile never does', (tester) async {
    await start(tester);
    core.running = 1;
    await wait(tester);
    shown.complete();
    await tester.pump();
    core.running = 0;
    await wait(tester);
    expect(tray.quits, 0);
  });

  testWidgets('an Airclone that the user opened never does', (tester) async {
    await start(tester, hidden: false);
    await wait(tester);
    expect(tray.quits, 0);
  });

  group('CLI welcome engine warning', () {
    test(
      'no choice and an engine that never gets ready: immediate welcome',
      () async {
        useSupportFolder(stable: false);
        final engine = _NeverReady();
        final (:core, container: _) = await coreFor(engine);
        final result = await openWelcome(core);
        expect(result.welcome['op'], 'welcome');
        expect(result.welcome.containsKey('warning'), isFalse);
        expect(result.elapsed, lessThan(const Duration(milliseconds: 200)));
        expect(
          engine.builds,
          0,
          reason: 'the choice file decides before the engine',
        );
      },
    );

    test('chosen older version and a settled engine: warning', () async {
      final support = useSupportFolder(stable: false);
      const why =
          'The rclone v1.75.2 program is not downloaded, so rclone v1.76.1 '
          'runs instead.';
      writeChoice(support, {'series': 'v1.75', 'left': 'v1.75.2', 'why': why});
      final (:core, container: _) = await coreFor(_Ready());
      final result = await openWelcome(core);
      expect(result.welcome['op'], 'welcome');
      expect(result.welcome['warning'], why);
    });

    test(
      'chosen older version and a never-ready engine: no warning after the limit',
      () async {
        final support = useSupportFolder(stable: false);
        writeChoice(support, {'series': 'v1.75'});
        final (:core, container: _) = await coreFor(_NeverReady());
        final result = await openWelcome(core);
        expect(result.welcome['op'], 'welcome');
        expect(result.welcome.containsKey('warning'), isFalse);
        expect(
          result.elapsed,
          greaterThanOrEqualTo(const Duration(seconds: 3)),
        );
        expect(result.elapsed, lessThan(const Duration(seconds: 5)));
      },
    );
  });
}

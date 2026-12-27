/// The app that was started for a program outside: when it ends by itself, and
/// what it shows before anybody has opened it.
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/core.dart';
import 'package:airclone/src/assistant/host.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/places.dart';
import 'package:airclone/src/state/tray_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_rig.dart';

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

void main() {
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
}

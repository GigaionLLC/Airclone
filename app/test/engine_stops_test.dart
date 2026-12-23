/// An engine that ends by itself comes back by itself, and when it cannot, the
/// first button starts the one that is there.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/engine_gate.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:airclone/src/state/browser_controller.dart';
import 'support/shell_harness.dart';

class _Engine extends EngineController {
  _Engine(this._first);
  final EngineUi _first;
  final asked = <String>[];

  @override
  EngineUi build() => _first;
  @override
  Future<void> startAgain() async => asked.add('start');
  @override
  Future<void> bootstrap() async => asked.add('look');
  @override
  Future<void> installAndStart() async => asked.add('download');

  void becomes(RcloneClient client) =>
      state = EngineUi(phase: EnginePhase.ready, client: client);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  (ProviderContainer, _Engine) make(RcloneClient client) {
    final c = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(
          () => _Engine(EngineUi(phase: EnginePhase.ready, client: client)),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(engineControllerProvider, (_, _) {});
    return (c, c.read(engineControllerProvider.notifier) as _Engine);
  }

  test('it is started again, but not over and over', () {
    final first = ShellClient();
    final (c, engine) = make(first);
    engine.engineDied(ShellClient());
    expect(engine.asked, isEmpty, reason: 'not the one in use');
    engine.engineDied(first);
    expect(engine.asked, ['start']);
    expect(c.read(engineControllerProvider).phase, EnginePhase.starting);
    expect(c.read(engineControllerProvider).client, isNull);

    final second = ShellClient();
    engine
      ..becomes(second)
      ..engineDied(second);
    expect(engine.asked, ['start']);
    final now = c.read(engineControllerProvider);
    expect(now.phase, EnginePhase.error);
    expect(now.message, contains('Start it again'));
  });

  test('the folder on screen is listed again, for what was cut off', () async {
    final first = ShellClient();
    final (c, engine) = make(first);
    final pane = c.read(browserAProvider.notifier);
    await pane.goTo(kDrive, '');
    final job = c
        .read(jobsControllerProvider.notifier)
        .add(type: JobType.copy, source: 's', dest: 'd');
    c.read(jobsControllerProvider.notifier).update(job.id, jobid: 1);
    engine.engineDied(first);
    await Future<void>.delayed(Duration.zero);
    final next = ShellClient();
    engine.becomes(next);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(next.sent('operations/list'), hasLength(1));
    expect(
      c.read(jobsControllerProvider).single.error,
      contains('before this was finished'),
    );
  });

  for (final (needs, first, second) in [
    (false, 'Start again', 'Download a new rclone engine'),
    (true, 'Download rclone engine', 'Look for rclone on this computer'),
  ]) {
    testWidgets('the gate offers "$first" first', (t) async {
      final ui = EngineUi(
        phase: EnginePhase.error,
        message: 'It stopped.',
        needsDownload: needs,
      );
      late _Engine engine;
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            engineControllerProvider.overrideWith(() => engine = _Engine(ui)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(body: EngineGate(engine: ui)),
          ),
        ),
      );
      await t.tap(find.widgetWithText(FilledButton, first));
      await t.tap(find.widgetWithText(TextButton, second));
      expect(
        engine.asked,
        needs ? ['download', 'look'] : ['start', 'download'],
      );
    }, variant: TargetPlatformVariant.desktop());
  }
}

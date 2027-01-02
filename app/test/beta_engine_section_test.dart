/// Settings, Engine: choosing a beta of rclone.
library;

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/engine_versions.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/archive_service.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_mode.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/settings_controller.dart';
import 'package:airclone/src/ui/beta_engine_section.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/beta_harness.dart';
import 'support/shell_harness.dart';

class _Client extends ShellClient {
  List<Object?> mounts = const [];
  List<Object?> serves = const [];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => switch (method) {
    'mount/listmounts' => {'mountPoints': mounts},
    'serve/list' => {'list': serves},
    _ => await super.rpc(method, params),
  };
}

class _Engine extends EngineController {
  _Engine(this.client, this.version, {this.mode});
  final _Client client;
  final String version;
  final EngineMode? mode;
  final asked = <String>[];
  BetaEngineError? fails;

  @override
  EngineUi build() => EngineUi(
    phase: EnginePhase.ready,
    client: client,
    version: version,
    mode: mode,
  );

  void _runs(String version, BetaChoice choice) {
    ref.read(_choice.notifier).state = choice;
    state = EngineUi(
      phase: EnginePhase.ready,
      client: client,
      version: version,
      mode: mode,
    );
  }

  @override
  Future<bool> useBeta(
    String version, {
    required Future<bool> Function() mayRestart,
    void Function(String message)? onStatus,
  }) async {
    asked.add(version);
    if (fails case final e?) throw e;
    if (!await mayRestart()) return false;
    _runs(version, BetaChoice(version: version, agreed: true));
    return true;
  }

  @override
  Future<void> useStable() async {
    asked.add('stable');
    _runs(kStable, const BetaChoice(agreed: true));
  }

  @override
  Future<void> updateEngine() async => asked.add('update');

  @override
  Future<bool> useProgram(
    String path, {
    required Future<bool> Function() mayRestart,
  }) async {
    asked.add(path);
    if (path == 'bad') throw const EngineProgramError('There is no such file.');
    if (!await mayRestart()) return false;
    await ref.read(settingsControllerProvider.notifier).setRclonePath(path);
    return true;
  }
}

/// [WidgetTester.pumpAndSettle], for a download too: the end of a stream comes
/// from outside the clock of the test.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await t.pump();
  }
  await t.pumpAndSettle();
}

final _choice = StateProvider<BetaChoice>((_) => const BetaChoice());

Future<void> pickVersion(WidgetTester t, String label) async {
  await t.tap(
    find.descendant(
      of: find.byType(BetaEngineSection),
      matching: find.byType(DropdownButtonFormField<String>),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text(label).last);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    useSupportFolder();
  });

  Future<_Engine> open(
    WidgetTester t, {
    BetaChoice choice = const BetaChoice(),
    String? version,
    bool allowed = true,
    _Client? client,
    String installed = kStable,
    String newest = kStable,
    EngineMode? mode,
    String engineMode = 'auto',
    bool inProcessLibrary = false,
    String? restartNote,
    List<Override> extraOverrides = const [],
  }) async {
    SharedPreferences.setMockInitialValues({'engineMode': engineMode});
    t.view
      ..physicalSize = const Size(900, 6000)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final engine = _Engine(
      client ?? _Client(),
      version ?? choice.version ?? kStable,
      mode: mode,
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(() => engine),
          betaEngineAllowedProvider.overrideWithValue(allowed),
          betaChoiceProvider.overrideWith((ref) async => ref.watch(_choice)),
          _choice.overrideWith((_) => choice),
          newestStableProvider.overrideWith((_) async => newest),
          installedStableProvider.overrideWith(
            (_) async => 'rclone $installed',
          ),
          engineBuiltProvider.overrideWith((ref) async {
            final v = ref.watch(engineControllerProvider).version;
            return v == kBeta ? DateTime(2026, 12, 21) : null;
          }),
          inProcessLibraryAvailableProvider.overrideWithValue(inProcessLibrary),
          if (restartNote != null)
            engineRestartNoteProvider.overrideWith((_) => restartNote),
          ...extraOverrides,
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 760,
                child: SingleChildScrollView(child: SettingsContent()),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(t);
    return engine;
  }

  final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
  const segment = 'v1.76.1 (recommended)';

  testWidgets('stable is the default, and Beta alone changes nothing', (
    t,
  ) async {
    final engine = await open(t);
    // Once in the Engine section and once in Settings → About, as on a computer.
    expect(find.text('rclone $kStable'), findsNWidgets(2));
    expect(find.text('Use the newest beta'), findsNothing);
    await pickVersion(t, 'Beta');
    await settle(t);
    expect(find.text('Use the newest beta'), findsOneWidget);
    expect(find.text('Or a certain version'), findsOneWidget);
    expect(find.text('Back to stable'), findsNothing);
    await pickVersion(t, segment);
    await settle(t);
    expect(find.text('Use the newest beta'), findsNothing);
    expect(engine.asked, isEmpty);
  }, variant: desktop);

  testWidgets('a path is used when it is applied, not while typing', (t) async {
    final client = _Client()
      ..mounts = [
        {'Fs': 'a:', 'MountPoint': 'X:'},
      ];
    final engine = await open(t, client: client);
    final settings = ProviderScope.containerOf(
      t.element(find.byType(SettingsContent)),
    );
    String saved() =>
        settings.read(settingsControllerProvider).rclonePathOverride;
    final field = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          (w.decoration?.hintText ?? '').contains('rclone.exe'),
    );
    final apply = find.text('Apply path');
    await t.tap(apply);
    await t.enterText(field, 'bad');
    await settle(t);
    expect(engine.asked, isEmpty);
    expect(saved(), '');
    await t.tap(apply);
    await settle(t);
    expect(find.text('There is no such file.'), findsOneWidget);

    await t.enterText(field, 'mine');
    await settle(t);
    expect(find.text('There is no such file.'), findsNothing);
    // A drive is connected, so it asks.
    await t.tap(apply);
    await settle(t);
    await t.tap(find.text('Not now'));
    await settle(t);
    expect(saved(), '');
    expect(find.text('mine'), findsOneWidget, reason: 'to try again later');
    await t.tap(apply);
    await settle(t);
    await t.tap(find.text('Restart anyway'));
    await settle(t);
    expect(saved(), 'mine');
    expect(engine.asked, ['bad', 'mine', 'mine']);
  }, variant: desktop);

  testWidgets('the first beta comes with a question', (t) async {
    serveVersions([kBeta]);
    final engine = await open(t);
    await pickVersion(t, 'Beta');
    await settle(t);
    await t.tap(find.text('Use the newest beta'));
    await settle(t);
    expect(find.text('Use a beta of rclone?'), findsOneWidget);
    expect(find.textContaining('publishes no checksums'), findsOneWidget);
    expect(find.textContaining('rclone.org over a secure'), findsOneWidget);
    // Enter is the safe answer, and so is Escape.
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    expect(engine.asked, isEmpty);

    await t.tap(find.text('Use the newest beta'));
    await settle(t);
    await t.tap(find.text('Use a beta'));
    await settle(t);
    expect(engine.asked, [kBeta]);
    expect(
      find.text('rclone 1.77.0 beta 10947, built December 21, 2026'),
      findsNWidgets(2),
    );
    expect(find.text('Check for updates'), findsOneWidget, reason: 'the app');

    // The second one does not ask again.
    await t.enterText(
      find.widgetWithText(TextField, 'Or a certain version'),
      kNewerBeta.substring(1),
    );
    await t.tap(find.text('Use'));
    await settle(t);
    expect(find.text('Use a beta of rclone?'), findsNothing);
    expect(engine.asked, [kBeta, kNewerBeta]);

    await t.tap(find.text('Back to stable'));
    await settle(t);
    expect(engine.asked.last, 'stable');
    expect(find.text('rclone $kStable'), findsNWidgets(2));
    expect(find.text('Back on the stable engine.'), findsOneWidget);
  }, variant: desktop);

  testWidgets('a version typed wrong, and one that is gone', (t) async {
    final engine = await open(t, choice: const BetaChoice(agreed: true));
    await pickVersion(t, 'Beta');
    await settle(t);
    final field = find.widgetWithText(TextField, 'Or a certain version');
    await t.enterText(field, '1.77.0');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
    expect(find.text(kBetaVersionHint), findsOneWidget);
    expect(engine.asked, isEmpty);

    engine.fails = const BetaEngineError('It was not found.');
    await t.enterText(field, kBeta);
    await t.tap(find.text('Use'));
    await settle(t);
    expect(find.text('It was not found.'), findsOneWidget);
    expect(find.text(kBetaVersionHint), findsNothing);
  }, variant: desktop);

  testWidgets('what is running is asked about first', (t) async {
    final client = _Client()
      ..mounts = [
        {'Fs': 'drive:', 'MountPoint': 'X:'},
      ]
      ..serves = [
        {'id': 'a'},
        {'id': 'b'},
      ];
    final engine = await open(
      t,
      choice: const BetaChoice(version: kBeta, agreed: true),
      client: client,
    );
    ProviderScope.containerOf(t.element(find.byType(SettingsContent)))
        .read(jobsControllerProvider.notifier)
        .add(
          type: JobType.copy,
          source: 'a',
          dest: 'b',
          status: JobStatus.running,
        );
    await pickVersion(t, segment);
    await settle(t);
    expect(find.text('Restart the engine now?'), findsOneWidget);
    for (final text in [
      '1 transfer is running. The restart stops it',
      'X: is mounted through Airclone and will be disconnected',
      '2 things that are served on the network stop',
    ]) {
      expect(find.textContaining(text), findsOneWidget);
    }
    await t.tap(find.text('Not now'));
    await settle(t);
    expect(engine.asked, isEmpty);
    await pickVersion(t, segment);
    await settle(t);
    await t.tap(find.text('Restart anyway'));
    await settle(t);
    expect(engine.asked, ['stable']);
  }, variant: desktop);

  // Also run with --dart-define=AIRCLONE_MAS=true (see engine_program_test.dart).
  testWidgets('a build that may start no program offers no path', (t) async {
    await open(t);
    expect(
      find.text('Apply path'),
      subprocessAllowedHere ? findsOneWidget : findsNothing,
    );
  }, variant: desktop);

  testWidgets('an archive that goes on is not asked about', (t) async {
    final engine = await open(
      t,
      choice: const BetaChoice(version: kBeta, agreed: true),
    );
    final c = ProviderScope.containerOf(
      t.element(find.byType(SettingsContent)),
    );
    final id = c
        .read(jobsControllerProvider.notifier)
        .add(
          type: JobType.archive,
          source: 'a',
          dest: 'b',
          status: JobStatus.running,
        )
        .id;
    // Its files are being put in place, by the engine.
    await pickVersion(t, segment);
    await settle(t);
    expect(find.textContaining('The restart stops it'), findsOneWidget);
    await t.tap(find.text('Not now'));
    await settle(t);
    expect(engine.asked, isEmpty);
    // Its own program is at work.
    c.read(archiveServiceProvider).onTheirOwn.add(id);
    await pickVersion(t, segment);
    await settle(t);
    expect(engine.asked, ['stable']);
  }, variant: desktop);

  testWidgets('a stable version that is newer than the beta', (t) async {
    const beta = BetaChoice(version: kBeta);
    await open(t, choice: beta);
    expect(find.textContaining('newer than this beta'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await open(t, choice: beta, installed: 'v1.77.0');
    expect(
      find.text(
        'rclone 1.77.0 (stable) is newer than this beta, and is installed. Go '
        'back to stable to use it.',
      ),
      findsOneWidget,
    );
  }, variant: desktop);

  testWidgets('looking for a newer beta', (t) async {
    serveVersions([kBeta]);
    final engine = await open(
      t,
      choice: const BetaChoice(version: kBeta, agreed: true),
      newest: 'v1.77.0',
    );
    await t.tap(find.text('Check for a newer beta'));
    await settle(t);
    expect(
      find.text(
        'rclone 1.77.0 (stable) is out, and newer than this beta. Go back to '
        'stable, then check for updates.',
      ),
      findsOneWidget,
    );
    expect(find.text('There is no newer beta.'), findsOneWidget);
    serveVersions([kNewerBeta]);
    await t.tap(find.text('Check for a newer beta'));
    await settle(t);
    await t.tap(find.text('Update to beta 10960'));
    await settle(t);
    expect(engine.asked, [kNewerBeta]);
  }, variant: desktop);

  testWidgets('a beta that was given up is said', (t) async {
    await open(
      t,
      choice: const BetaChoice(left: kBeta, why: 'It did not start.'),
    );
    expect(
      find.text(
        'rclone 1.77.0 beta 10947 did not work, so Airclone went back to the '
        'stable engine. It did not start.',
      ),
      findsOneWidget,
    );
  }, variant: desktop);

  testWidgets('and once outside Settings, but not again', (t) async {
    const text =
        'rclone 1.77.0 beta 10947 did not work, so Airclone went back to the '
        'stable engine.';
    for (final told in [false, true]) {
      await t.pumpWidget(const SizedBox());
      await pumpShell(
        t,
        overrides: [
          betaEngineAllowedProvider.overrideWithValue(true),
          betaChoiceProvider.overrideWith(
            (_) async => BetaChoice(left: kBeta, why: 'x', told: told),
          ),
        ],
      );
      await t.pump();
      expect(find.text(text), told ? findsNothing : findsOneWidget);
    }
  }, variant: desktop);

  testWidgets('a test release says that its engine is a beta', (t) async {
    await open(t, version: kBeta);
    expect(
      find.text('rclone 1.77.0 beta 10947, built December 21, 2026'),
      findsNWidgets(2),
    );
    expect(find.textContaining('test version of Airclone'), findsOneWidget);
  }, variant: desktop);

  testWidgets('not offered where Airclone may not bring an engine', (t) async {
    await open(t, allowed: false);
    expect(find.text(segment), findsNothing);
    expect(find.text('Beta'), findsNothing);
  }, variant: desktop);

  testWidgets(
    'an iPhone build offers two engines and says why an old one is gone',
    (t) async {
      final gone = older2EngineVersion;
      final why =
          'rclone ${gone.version} $kEngineNotIncludedInBuild, so rclone '
          '${currentEngineVersion.version} runs instead.';
      await open(
        t,
        version: currentEngineVersion.version,
        choice: BetaChoice(left: gone.version, why: why),
        extraOverrides: [
          offeredEngineVersionsProvider.overrideWithValue(
            engineVersionsForPlatform('ios'),
          ),
        ],
      );
      expect(
        find.text('rclone ${currentEngineVersion.version}'),
        findsNWidgets(2),
      );
      expect(find.text(why), findsOneWidget);
      await t.tap(
        find.descendant(
          of: find.byType(BetaEngineSection),
          matching: find.byType(DropdownButtonFormField<String>),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('v1.75.2 (older)'), findsWidgets);
      expect(find.text('v1.74.4 (older)'), findsNothing);
      expect(find.text('v1.73.5 (older)'), findsNothing);
    },
    variant: desktop,
  );

  testWidgets(
    'in-process shows the running kind, the version choice, and the restart '
    'note, and offers no beta',
    (t) async {
      const note =
          'rclone v1.75.2 will be used after Airclone restarts. The engine '
          'running now is unchanged.';
      await open(
        t,
        mode: EngineMode.inProcess,
        engineMode: 'inProcess',
        inProcessLibrary: true,
        restartNote: note,
      );
      expect(find.text('Running: In-process'), findsOneWidget);
      expect(find.text(note), findsOneWidget);
      expect(find.byType(SegmentedButton<EngineMode>), findsOneWidget);
      await t.tap(
        find.descendant(
          of: find.byType(BetaEngineSection),
          matching: find.byType(DropdownButtonFormField<String>),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('v1.75.2 (older)'), findsWidgets);
      expect(find.text('Beta'), findsNothing);
      expect(
        find.textContaining('Betas of rclone are programs of their own'),
        findsNothing,
      );
    },
    variant: desktop,
  );

  testWidgets('a build with only one kind shows no choice of kind', (t) async {
    await open(
      t,
      mode: EngineMode.inProcess,
      engineMode: 'inProcess',
      inProcessLibrary: false,
    );
    expect(find.byType(SegmentedButton<EngineMode>), findsNothing);
    expect(find.text('Running: In-process'), findsOneWidget);
  }, variant: desktop);
}

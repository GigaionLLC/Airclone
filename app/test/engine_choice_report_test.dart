/// The engine version and kind that are really running in the problem report,
/// the status line and the Assistant's status answer, not what is chosen.
@TestOn('vm')
library;

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/state/app_info.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_mode.dart';
import 'package:airclone/src/state/install_source.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_rig.dart';
import 'support/beta_harness.dart';
import 'support/shell_harness.dart';

class _FixedEngine extends EngineController {
  _FixedEngine(this.ui);
  final EngineUi ui;
  @override
  EngineUi build() => ui;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await t.pump();
  }
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'problem report shows the engine really running, not the choice',
    (t) async {
      SharedPreferences.setMockInitialValues({'engineMode': 'inProcess'});
      useSupportFolder();
      String? copied;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied =
                  (call.arguments as Map<Object?, Object?>)['text'] as String?;
            }
            return null;
          });
      t.view
        ..physicalSize = const Size(900, 8000)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await t.pumpWidget(
        ProviderScope(
          overrides: [
            engineControllerProvider.overrideWith(
              () => _FixedEngine(
                EngineUi(
                  phase: EnginePhase.ready,
                  version: 'v1.76.1',
                  client: ShellClient(),
                  mode: EngineMode.binary,
                ),
              ),
            ),
            appVersionProvider.overrideWith((_) async => '1.5.0'),
            installSourceProvider.overrideWith(
              (_) async => const InstallSource(
                channel: InstallChannel.directDownload,
                storeName: 'Direct',
              ),
            ),
            betaEngineAllowedProvider.overrideWithValue(false),
            engineChoiceAllowedProvider.overrideWithValue(false),
            betaChoiceProvider.overrideWith((_) async => const BetaChoice()),
            engineBuiltProvider.overrideWith((_) async => null),
            inProcessLibraryAvailableProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(child: SettingsContent()),
            ),
          ),
        ),
      );
      await _settle(t);
      await t.ensureVisible(find.text('Copy report'));
      await t.pumpAndSettle();
      await t.tap(find.text('Copy report'));
      await _settle(t);
      expect(copied, isNotNull);
      expect(copied, contains('Engine:   v1.76.1'));
      expect(copied, contains('Mode:     binary'));
      expect(copied, isNot(contains('Mode:     inProcess')));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets('status line shows the kind and version really running', (
    t,
  ) async {
    await pumpShell(t, engineMode: EngineMode.inProcess);
    expect(
      find.textContaining('engine ok · In-process · rclone v1.2.3'),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  test('Assistant status names the kind and version really running', () async {
    final engine = FakeEngine(
      (method, params) async => method == 'core/version'
          ? {'version': 'v1.75.2'}
          : {'list': <Object?>[]},
    );
    final rig = AssistantRig(engine, engineKind: () => 'In-process');
    final status = (await rig.core.changeSettings(
      terminal,
      'status',
      const {},
    )).data;
    expect(status['engine'], 'v1.75.2');
    expect(status['engineKind'], 'In-process');
    expect(status['engineKind'], isNot('Binary'));
  });
}

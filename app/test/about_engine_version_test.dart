/// Settings → About shows the running rclone version, read-only, on every
/// platform including the store builds — and offers no download or update
/// button there (the computer keeps its Engine section for that).
library;

import 'package:airclone/src/rclone/rclone_engine.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/install_source.dart';
import 'package:airclone/src/state/website.dart';
import 'package:airclone/src/ui/about_section.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

const _direct = InstallSource(
  channel: InstallChannel.directDownload,
  storeName: 'the Airclone releases page',
);
const _play = InstallSource(
  channel: InstallChannel.playStore,
  storeName: 'Google Play',
  storeUrl: 'market://details?id=com.gigaionllc.airclone',
);
const _appStore = InstallSource(
  channel: InstallChannel.appStore,
  storeName: 'the App Store',
);

EngineUi _engine(String version, {bool builtIn = true}) => EngineUi(
  phase: EnginePhase.ready,
  version: version,
  client: _QuietClient(),
  builtIn: builtIn,
);

class _QuietClient implements RcloneClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => const {};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this._ui);
  final EngineUi _ui;
  @override
  EngineUi build() => _ui;
}

Future<void> _pump(
  WidgetTester tester, {
  required EngineUi engine,
  required InstallSource source,
  Size size = const Size(360, 740),
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        engineControllerProvider.overrideWith(() => _Engine(engine)),
        installSourceProvider.overrideWith((_) async => source),
        openInBrowserProvider.overrideWithValue((_) async => true),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: AboutSection(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, source) in [
    ('direct download', _direct),
    ('Play Store', _play),
    ('App Store', _appStore),
  ]) {
    for (final size in const [Size(360, 740), Size(320, 640)]) {
      testWidgets('$name at ${size.width.round()}: rclone version, read-only', (
        tester,
      ) async {
        await _pump(
          tester,
          engine: _engine('v1.76.1'),
          source: source,
          size: size,
        );
        expect(find.text('rclone v1.76.1, built in'), findsOneWidget);
        // No download or update button lives in About.
        expect(find.textContaining('Check for updates'), findsNothing);
        expect(find.textContaining('Update to'), findsNothing);
        expect(find.textContaining('Download'), findsNothing);
        for (final button in tester.widgetList<ButtonStyleButton>(
          find.byType(ButtonStyleButton),
        )) {
          final label = button.child?.toString() ?? '';
          expect(label, isNot(contains('rclone')));
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the version is the one the running engine reports', (
    tester,
  ) async {
    await _pump(tester, engine: _engine('v1.77.2'), source: _play);
    expect(find.text('rclone v1.77.2, built in'), findsOneWidget);
  });

  testWidgets('not running yet says so honestly', (tester) async {
    await _pump(
      tester,
      engine: const EngineUi(phase: EnginePhase.starting),
      source: _direct,
    );
    expect(find.text('rclone (not running)'), findsOneWidget);
  });

  testWidgets(
    'a named, downloaded, beta or Web UI engine shows only the version',
    (tester) async {
      await _pump(
        tester,
        engine: _engine('v1.76.1', builtIn: false),
        source: _direct,
      );
      expect(find.text('rclone v1.76.1'), findsOneWidget);
      expect(find.textContaining('built in'), findsNothing);
    },
  );

  group('whether the running engine came with Airclone', () {
    bool builtIn({
      bool isWeb = false,
      bool inProcess = false,
      bool isAndroid = false,
      bool isBeta = false,
      String? runningPath = '/opt/Airclone/rclone',
      String? bundledPath = '/opt/Airclone/rclone',
      String? overridePath = '',
    }) => RcloneEngine.engineIsBuiltIn(
      isWeb: isWeb,
      inProcess: inProcess,
      isAndroid: isAndroid,
      isBeta: isBeta,
      runningPath: runningPath,
      bundledPath: bundledPath,
      overridePath: overridePath,
    );

    test('the bundled desktop binary that came beside the app', () {
      expect(builtIn(), isTrue);
    });

    test('a program named in Settings is another rclone', () {
      expect(
        builtIn(
          runningPath: '/opt/custom/rclone',
          overridePath: '/opt/custom/rclone',
        ),
        isFalse,
      );
    });

    test('a downloaded or updated engine in the app data dir is not', () {
      expect(
        builtIn(runningPath: '/app-data/engine/rclone', overridePath: ''),
        isFalse,
      );
    });

    test('a beta chosen in Settings is not', () {
      expect(builtIn(isBeta: true), isFalse);
    });

    test('the Web UI host engine is not', () {
      expect(
        builtIn(isWeb: true, runningPath: null, bundledPath: null),
        isFalse,
      );
    });

    test('the in-process library and Android APK engine are', () {
      expect(
        builtIn(inProcess: true, runningPath: null, bundledPath: null),
        isTrue,
      );
      expect(
        builtIn(isAndroid: true, runningPath: null, bundledPath: null),
        isTrue,
      );
    });
  });
}

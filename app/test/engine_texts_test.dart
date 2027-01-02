/// Sign-in and Serve texts for the in-process engine and builds without the
/// separate program.
@TestOn('vm')
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:airclone/src/rclone/engine_versions.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/add_remote_controller.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_mode.dart';
import 'package:airclone/src/state/providers_provider.dart';
import 'package:airclone/src/state/reconnect.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/serve_controller.dart';
import 'package:airclone/src/state/serve_policy.dart';
import 'package:airclone/src/ui/add_remote/sign_in_step.dart';
import 'package:airclone/src/ui/add_remote_dialog.dart';
import 'package:airclone/src/ui/beta_engine_section.dart';
import 'package:airclone/src/ui/serve_panel.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/beta_harness.dart';

class _Client implements RcloneClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => switch (method) {
    'config/get' => {
      'type': params?['name'] == 'icloud' ? 'iclouddrive' : 'drive',
      'token': '{"access_token":"x","refresh_token":"y"}',
      'trust_token': 't',
      'cookies': 'c',
    },
    _ => <String, dynamic>{},
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this.ui);
  final EngineUi ui;
  @override
  EngineUi build() => ui;
}

class _QuietServeController extends ServeController {
  @override
  List<ServeServer> build() => const [];
}

/// A version older than the two newest, for the sign-in limit text. People
/// can still point Airclone at their own older rclone on a computer.
const _olderThan175 = PinnedEngineVersion('v1.74.4', '2026-07-08', {});

const _drive = RcloneProvider(
  name: 'drive',
  description: 'Google Drive',
  options: [
    ProviderOption(name: 'client_id'),
    ProviderOption(name: 'token', advanced: true),
  ],
);

const _icloud = RcloneProvider(
  name: 'iclouddrive',
  description: 'iCloud Drive',
  options: [
    ProviderOption(name: 'trust_token'),
    ProviderOption(name: 'cookies'),
  ],
);

Override _engineUi({
  required EngineMode mode,
  required String version,
  RcloneClient? client,
}) => engineControllerProvider.overrideWith(
  () => _FakeEngine(
    EngineUi(
      phase: EnginePhase.ready,
      version: version,
      client: client ?? _Client(),
      mode: mode,
    ),
  ),
);

Future<void> _pumpDialogButton(
  WidgetTester tester, {
  required Future<void> Function(BuildContext) open,
  required EngineMode mode,
  required String version,
  List<RcloneProvider> providers = const [_drive],
}) async {
  tester.view
    ..physicalSize = const Size(420, 900)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        _engineUi(mode: mode, version: version),
        providersProvider.overrideWith((ref) async => providers),
        urlOpenerProvider.overrideWithValue((_) async => true),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => open(ctx),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _openNewCloud(
  WidgetTester tester, {
  required EngineMode mode,
  required String version,
  List<RcloneProvider> providers = const [_drive],
  String tile = 'Google Drive',
}) async {
  await _pumpDialogButton(
    tester,
    open: showAddRemoteDialog,
    mode: mode,
    version: version,
    providers: providers,
  );
  await tester.tap(find.text(tile));
  await tester.pumpAndSettle();
}

const _gd = Remote(name: 'gd', type: 'drive', fs: 'gd:');
const _icloudRemote = Remote(
  name: 'icloud',
  type: 'iclouddrive',
  fs: 'icloud:',
);

Future<void> _openReconnect(
  WidgetTester tester, {
  required EngineMode mode,
  required String version,
  required Remote remote,
  required List<RcloneProvider> providers,
}) async {
  tester.view
    ..physicalSize = const Size(375, 812)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        _engineUi(mode: mode, version: version),
        providersProvider.overrideWith((ref) async => providers),
        urlOpenerProvider.overrideWithValue((_) async => true),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showReconnectRemoteDialog(ctx, remote),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _pumpConfirmOlder(
  WidgetTester tester, {
  required PinnedEngineVersion pin,
  required bool inProcess,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => confirmOlderEngine(
                ctx,
                pin,
                const [],
                downloads: false,
                inProcess: inProcess,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    useSupportFolder();
  });

  test('only a browser sign-in on an in-process engine older than 1.75', () {
    expect(
      inProcessCannotShowBrowserSignIn(
        mode: EngineMode.inProcess,
        version: 'v1.74.4',
      ),
      isTrue,
    );
    expect(
      inProcessCannotShowBrowserSignIn(
        mode: EngineMode.inProcess,
        version: 'v1.73.5',
      ),
      isTrue,
    );
    expect(
      inProcessCannotShowBrowserSignIn(
        mode: EngineMode.inProcess,
        version: 'v1.75.2',
      ),
      isFalse,
    );
    expect(
      inProcessCannotShowBrowserSignIn(
        mode: EngineMode.inProcess,
        version: 'v1.76.1',
      ),
      isFalse,
    );
    expect(
      inProcessCannotShowBrowserSignIn(
        mode: EngineMode.binary,
        version: 'v1.74.4',
      ),
      isFalse,
      reason: 'the program has a log to read the link from',
    );
    expect(
      inProcessCannotShowBrowserSignIn(
        mode: EngineMode.inProcess,
        version: null,
      ),
      isFalse,
    );
  });

  test('the sign-in warning names both versions and Settings > Engine', () {
    expect(
      browserSignInEngineTooOldText('v1.74.4'),
      'rclone 1.74.4 cannot open a sign-in page inside Airclone. Choose '
      'rclone 1.75.2 or newer in Settings > Engine, add this cloud, then you '
      'can go back.',
    );
    expect(
      browserSignInEngineTooOldText('v1.73.5'),
      contains('rclone 1.73.5 cannot open a sign-in page inside Airclone.'),
    );
    // The sentences shown on iPhone, iPad and the Mac App Store never name a
    // command line or a program to install.
    for (final text in [
      browserSignInEngineTooOldText('v1.74.4'),
      olderEngineBrowserSignInLimit(_olderThan175),
      serveUnavailableText(inProcess: true, subprocessAllowed: false),
    ]) {
      final lower = text.toLowerCase();
      expect(lower, isNot(contains('command line')));
      expect(lower, isNot(contains('install')));
      expect(lower, isNot(contains('download')));
      expect(RegExp(r'\brclone\.exe\b').hasMatch(lower), isFalse);
    }
  });

  testWidgets('a new browser sign-in warns before it starts and opens Engine', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(420, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _openNewCloud(tester, mode: EngineMode.inProcess, version: 'v1.74.4');
    const text =
        'rclone 1.74.4 cannot open a sign-in page inside Airclone. Choose '
        'rclone 1.75.2 or newer in Settings > Engine, add this cloud, then '
        'you can go back.';
    expect(find.text(text), findsOneWidget);
    expect(find.byKey(const ValueKey('sign-in-primary')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('sign-in-primary')))
          .onPressed,
      isNull,
      reason: 'the sign-in cannot work on this engine',
    );
    expect(
      find.byKey(const ValueKey('signin-engine-settings')),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Other ways to sign in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other ways to sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Show me the link'), findsNothing);
    expect(find.text('Authorize on another device'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('signin-engine-settings')),
    );
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(900, 700);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('signin-engine-settings')));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsDialog), findsOneWidget);
    expect(find.byType(SettingsContent), findsOneWidget);
    final scroll = tester.state<ScrollableState>(
      find
          .ancestor(
            of: find.byType(SettingsContent),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(scroll.position.pixels, greaterThan(0));
  });

  testWidgets('no warning on a program engine, a new engine, or code sign-in', (
    tester,
  ) async {
    for (final (mode, version) in [
      (EngineMode.binary, 'v1.74.4'),
      (EngineMode.inProcess, 'v1.75.2'),
      (EngineMode.binary, 'v1.76.1'),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await _openNewCloud(tester, mode: mode, version: version);
      expect(
        find.byKey(const ValueKey('signin-engine-too-old')),
        findsNothing,
        reason: '$mode $version',
      );
    }
    await tester.pumpWidget(const SizedBox());
    await _openReconnect(
      tester,
      mode: EngineMode.inProcess,
      version: 'v1.74.4',
      remote: _icloudRemote,
      providers: const [_icloud],
    );
    expect(find.textContaining('Sign in to icloud again'), findsOneWidget);
    expect(find.byKey(const ValueKey('signin-engine-too-old')), findsNothing);
  });

  testWidgets('re-connecting a browser cloud warns the same way', (
    tester,
  ) async {
    await _openReconnect(
      tester,
      mode: EngineMode.inProcess,
      version: 'v1.73.5',
      remote: _gd,
      providers: const [_drive],
    );
    expect(
      find.text(
        'rclone 1.73.5 cannot open a sign-in page inside Airclone. Choose '
        'rclone 1.75.2 or newer in Settings > Engine, add this cloud, then '
        'you can go back.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('signin-engine-settings')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('sign-in-primary')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('confirmOlderEngine lists the browser sign-in limit only for '
      'in-process and below 1.75', (tester) async {
    await _pumpConfirmOlder(tester, pin: _olderThan175, inProcess: true);
    expect(
      find.textContaining(
        'With the in-process engine, rclone 1.74.4 cannot open a sign-in page '
        'inside Airclone',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('rclone 1.75.2 or newer can'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await _pumpConfirmOlder(tester, pin: _olderThan175, inProcess: false);
    expect(
      find.textContaining('cannot open a sign-in page inside Airclone'),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox());
    await _pumpConfirmOlder(tester, pin: olderEngineVersion, inProcess: true);
    expect(
      find.textContaining('cannot open a sign-in page inside Airclone'),
      findsNothing,
      reason: '1.75 has config/oauthstatus',
    );
  });

  testWidgets('Settings offers 1.75.2 and not the retired versions', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(900, 6000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _engineUi(mode: EngineMode.inProcess, version: 'v1.76.1'),
          betaEngineAllowedProvider.overrideWithValue(true),
          inProcessLibraryAvailableProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: SingleChildScrollView(child: SettingsContent()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BetaEngineSection),
        matching: find.byType(DropdownButtonFormField<String>),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('v1.75.2 (older)'), findsWidgets);
    expect(find.text('v1.74.4 (older)'), findsNothing);
    expect(find.text('v1.73.5 (older)'), findsNothing);
  });

  test('Serve texts: in-process advice and a no-program sentence', () {
    expect(
      serveUnavailableText(inProcess: true, subprocessAllowed: true),
      'Sharing a folder as a server needs the separate rclone program. '
      'Choose Auto or Binary in Settings > Engine.',
    );
    expect(
      serveUnavailableText(inProcess: false, subprocessAllowed: true),
      'The rclone engine cannot start a server. It is not running, or it is '
      'too old. See Engine in Settings.',
    );
    final noProgram = serveUnavailableText(
      inProcess: true,
      subprocessAllowed: false,
    );
    expect(noProgram, isNotEmpty);
    expect(noProgram, isNot(contains('Choose Auto or Binary')));
    expect(noProgram.toLowerCase(), isNot(contains('install')));
    expect(noProgram.toLowerCase(), isNot(contains('command')));
    expect(
      RegExp(r'\brclone\b', caseSensitive: false).hasMatch(noProgram),
      isFalse,
    );
    expect(serveDisabledText(subprocessAllowed: false), noProgram);
    expect(
      servePossibleFor(
        macAppStore: false,
        mobile: false,
        subprocessAllowed: false,
      ),
      isFalse,
      reason: 'a build without the program hides the Serve entry',
    );
  });

  testWidgets('Serve panel in-process says it needs the separate program', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _engineUi(mode: EngineMode.inProcess, version: 'v1.76.1'),
          serveTypesProvider.overrideWith((_) async => const <String>[]),
          serveControllerProvider.overrideWith(_QuietServeController.new),
          remotesProvider.overrideWith((_) async => const <Remote>[]),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showServeDialog(ctx),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Sharing a folder as a server needs the separate rclone program. '
        'Choose Auto or Binary in Settings > Engine.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('It is not running, or it is too old'),
      findsNothing,
    );
  });
}

/// Where an ended iCloud session is turned into "Sign in again": the failed
/// folder, the connection test, and the phone remote sheet. All use the
/// provider-option detection and the Apple-specific session errors.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/add_remote_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/providers_provider.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/connection_test_dialog.dart';
import 'package:airclone/src/ui/layout_kit/folder_failed.dart';
import 'package:airclone/src/ui/mobile_action_sheets.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

const _icloud = RcloneProvider(
  name: 'iclouddrive',
  description: 'iCloud Drive and Photos',
  options: [
    ProviderOption(name: 'apple_id', sensitive: true),
    ProviderOption(name: 'password', isPassword: true),
    ProviderOption(name: 'trust_token', sensitive: true, hide: true),
    ProviderOption(name: 'cookies', sensitive: true, hide: true),
  ],
);

const _remote = Remote(name: 'icloud', type: 'iclouddrive', fs: 'icloud:');

const _errors = [
  'trust token expired, please reauth',
  'HTTP error 421 (421) returned body: "Invalid global session"',
  'Missing X-APPLE-WEBAUTH-TOKEN',
];

class _FailingClient implements RcloneClient {
  _FailingClient(this.error);
  final String error;
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    calls.add(method);
    if (method == 'config/get') {
      return const {
        'type': 'iclouddrive',
        'service': 'drive',
        'apple_id': 'me@example.com',
        'password': 'OBSCURED',
        'trust_token': 'OLD',
        'cookies': 'OLD',
      };
    }
    if (method == 'config/oauthstatus') return const {'status': 'stopped'};
    if (method == 'operations/about' || method == 'operations/list') {
      throw RcloneException(method, error);
    }
    return const {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

List<Override> _overrides(RcloneClient client) => [
  engineControllerProvider.overrideWith(() => _FakeEngine(client)),
  providersProvider.overrideWith((ref) async => [_icloud]),
  urlOpenerProvider.overrideWithValue((_) async => true),
];

void main() {
  test('the folder failure words cover every iCloud session error', () {
    for (final error in _errors) {
      expect(
        folderFailureReason(
          error,
          remote: 'icloud',
          isLocal: false,
          atTop: true,
          usesSignIn: true,
        ),
        'The sign-in for icloud no longer works.',
        reason: error,
      );
    }
  });

  for (final error in _errors) {
    testWidgets('connection test leads to Sign in again: $error', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = _FailingClient(error);
      await tester.pumpWidget(
        ProviderScope(
          overrides: _overrides(client),
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showConnectionTest(ctx, client, _remote),
                    child: const Text('test'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('test'));
      await tester.pumpAndSettle();
      expect(
        find.text('The sign-in for icloud no longer works.'),
        findsOneWidget,
      );
      expect(find.text('Sign in again'), findsOneWidget);
      await tester.tap(find.text('Sign in again'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to icloud again'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('phone remote sheet offers Sign in again for iCloud', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._overrides(_FailingClient(_errors.first)),
          remotesProvider.overrideWith((_) async => const [_remote]),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (ctx, ref, _) {
              ref.watch(providersProvider);
              return Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showMobileRemoteSheet(ctx, ref, _remote),
                    child: const Text('open sheet'),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in again'), findsOneWidget);
    await tester.tap(find.text('Sign in again'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to icloud again'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed folder card offers Sign in again for iCloud', (
    tester,
  ) async {
    final client = _ICloudFailingList();
    await pumpShell(
      tester,
      client: client,
      open: _remote,
      overrides: [
        providersProvider.overrideWith((ref) async => [_icloud]),
        remotesProvider.overrideWith((_) => const [_remote]),
      ],
    );
    await tester.pumpAndSettle();
    final texts = tester
        .widgetList<Text>(find.byType(Text, skipOffstage: false))
        .map((t) => t.data)
        .toList();
    expect(
      find.text('The sign-in for icloud no longer works.', skipOffstage: false),
      findsOneWidget,
      reason: '$texts',
    );
    expect(find.text('Sign in again', skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _ICloudFailingList extends ShellClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    final target = '${params?['fs'] ?? params?['remote'] ?? ''}';
    if (method == 'operations/list' && target.startsWith('icloud')) {
      throw RcloneException(method, 'Missing X-APPLE-WEBAUTH-TOKEN');
    }
    return super.rpc(method, params);
  }
}

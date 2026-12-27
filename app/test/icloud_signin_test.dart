/// iCloud sign-in again: rclone's `iclouddrive` Config() is a code flow
/// (`2fa_do` / `2fa_sms_select` / `2fa_sms_*`), not an OAuth token.
///
/// The fake engine below answers the way rclone v1.76.1's Config() does,
/// including that a fresh state ignores trust_token and cookies, that an SMS
/// code check clears the pending auth session, and that blank/wrong codes are
/// errors. State and widget tests both run at a narrow phone width.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/add_remote_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/providers_provider.dart';
import 'package:airclone/src/state/reconnect.dart';
import 'package:airclone/src/ui/add_remote_dialog.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

const _icloudProvider = RcloneProvider(
  name: 'iclouddrive',
  description: 'iCloud Drive and Photos',
  options: [
    ProviderOption(
      name: 'service',
      required: true,
      defaultStr: 'drive',
      examples: [
        OptionExample(value: 'drive', help: 'iCloud Drive'),
        OptionExample(value: 'photos', help: 'iCloud Photos'),
      ],
    ),
    ProviderOption(name: 'apple_id', required: true, sensitive: true),
    ProviderOption(name: 'password', required: true, isPassword: true),
    ProviderOption(name: 'trust_token', sensitive: true, hide: true),
    ProviderOption(name: 'cookies', sensitive: true, hide: true),
    ProviderOption(name: '_auth_session', sensitive: true, hide: true),
    ProviderOption(name: 'client_id', advanced: true),
    ProviderOption(name: 'encoding', advanced: true),
  ],
);

const _icloudRemote = Remote(
  name: 'icloud',
  type: 'iclouddrive',
  fs: 'icloud:',
);

/// A fake engine that walks rclone 1.76.1's iclouddrive Config() states.
class _ICloudClient implements RcloneClient {
  _ICloudClient() {
    stored.addAll(const {
      'type': 'iclouddrive',
      'service': 'drive',
      'apple_id': 'me@example.com',
      'password': 'OBSCURED-OLD-PASSWORD',
      'trust_token': 'OLD-TRUST',
      'cookies': 'OLD-COOKIES',
    });
  }

  final calls = <({String method, Map<String, dynamic>? params})>[];
  final stored = <String, String>{};

  /// When true, the saved password is refused until one is typed.
  bool rejectSavedPassword = false;
  bool passwordAccepted = false;
  int _authCount = 0;
  String? activeSession;
  final sessions = <String>[];

  /// One-shot failures for a code answer, in order, before normal handling.
  final codeFailures = <String>[];

  Iterable<({String method, Map<String, dynamic>? params})> to(String m) =>
      calls.where((c) => c.method == m);

  Iterable<({String method, Map<String, dynamic>? params})> get writes =>
      calls.where(
        (c) => const {
          'config/create',
          'config/update',
          'config/delete',
        }.contains(c.method),
      );

  Map<String, dynamic> _question(String state, String name, String help) => {
    'State': state,
    'Option': {
      'Name': name,
      'Type': 'string',
      'Required': true,
      'Sensitive': true,
      'Help': help,
    },
  };

  Map<String, dynamic> _configCall(String method, Map<String, dynamic>? raw) {
    final params = raw ?? const <String, dynamic>{};
    final parameters =
        (params['parameters'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final opt = (params['opt'] as Map?)?.cast<String, dynamic>() ?? const {};
    final cont = opt['continue'] == true;
    final state = cont ? '${opt['state'] ?? ''}' : '';
    final result = cont ? '${opt['result'] ?? ''}' : '';

    if (method == 'config/create' && !cont) {
      stored
        ..clear()
        ..['type'] = '${params['type']}';
    }
    for (final e in parameters.entries) {
      if (!e.key.startsWith('config_')) stored[e.key] = '${e.value}';
    }

    final answeringCode =
        result.toLowerCase() != 'sms' &&
        (state == '2fa_do' || state.startsWith('2fa_sms_'));
    if (answeringCode && codeFailures.isNotEmpty) {
      throw RcloneException('config/update', codeFailures.removeAt(0));
    }

    switch (state) {
      case '':
        final pw = parameters['password']?.toString();
        if (pw == 'wrong-secret') {
          throw RcloneException(
            'config/update',
            'sign in failed: incorrect username or password',
          );
        }
        if (pw != null) {
          passwordAccepted = true;
          stored['password'] = 'OBSCURED($pw)';
        }
        if (rejectSavedPassword && !passwordAccepted) {
          throw RcloneException(
            'config/update',
            'sign in failed: incorrect username or password',
          );
        }
        // rclone ignores the old trust_token and cookies on a fresh state.
        stored['_auth_session'] = '';
        stored['cookies'] = 'NEW-COOKIES-${++_authCount}';
        activeSession = 'SESSION-$_authCount';
        sessions.add(activeSession!);
        stored['_auth_session'] = activeSession!;
        return _question(
          '2fa_do',
          'config_2fa',
          "Two-factor authentication: enter your 2FA code or type 'sms' for "
              'a text message',
        );
      case '2fa_do':
        if (result.toLowerCase() == 'sms') {
          return {
            'State': '2fa_sms_select',
            'Option': {
              'Name': 'config_2fa_phone',
              'Type': 'string',
              'Exclusive': true,
              'Help': 'Select phone number for SMS verification',
              'Examples': [
                {'Value': '1_sms', 'Help': '+1 555 0100'},
                {'Value': '2_sms', 'Help': '+1 555 0101'},
              ],
            },
          };
        }
        if (result == '123456') {
          stored['trust_token'] = 'NEW-TRUST';
          stored['_auth_session'] = '';
          return const {};
        }
        throw RcloneException(
          'config/update',
          'validate2FACode failed: HTTP error 409 (409 ) returned body: '
              '"{\\"securityCode\\":{\\"valid\\":false}}"',
        );
      case '2fa_sms_select':
        if (result == '1_sms' || result == '2_sms') {
          final phone = result == '1_sms' ? '+1 555 0100' : '+1 555 0101';
          return _question(
            '2fa_sms_$result',
            'config_2fa_sms',
            'Enter the verification code sent to $phone',
          );
        }
        throw RcloneException('config/update', 'invalid phone selection');
      default:
        if (state.startsWith('2fa_sms_')) {
          if (result == '654321') {
            if (stored['_auth_session'] != activeSession) {
              throw RcloneException(
                'config/update',
                'auth session state lost, please reconfigure',
              );
            }
            stored['trust_token'] = 'NEW-TRUST';
            stored['_auth_session'] = '';
            return const {};
          }
          // rclone clears the pending auth session on a rejected SMS code.
          stored['_auth_session'] = '';
          throw RcloneException(
            'config/update',
            'validateSMSCode: HTTP error 409 (409 ) returned body: '
                '"{\\"securityCode\\":{\\"valid\\":false}}"',
          );
        }
        throw RcloneException('config/update', 'unknown state "$state"');
    }
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    calls.add((method: method, params: params));
    switch (method) {
      case 'config/get':
        return {...stored};
      case 'config/update':
      case 'config/create':
        return _configCall(method, params);
      case 'config/delete':
      case 'config/oauthstop':
        return const {};
      case 'operations/about':
        return const {'free': 1024, 'total': 4096};
      default:
        return const <String, dynamic>{};
    }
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

ProviderContainer _container(_ICloudClient client) {
  final c = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _FakeEngine(client)),
      providersProvider.overrideWith((ref) async => [_icloudProvider]),
      urlOpenerProvider.overrideWithValue((_) async => true),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('iCloud is detected from options', () {
    test('trust_token + cookies, no OAuth token', () {
      expect(providerUsesCodeSignIn(_icloudProvider), isTrue);
      expect(providerUsesSignIn(_icloudProvider), isTrue);
      expect(providerUsesBrowserSignIn(_icloudProvider), isFalse);
      // Not the name: the same options under another name still detect.
      const renamed = RcloneProvider(
        name: 'apple-cloud',
        description: '',
        options: [
          ProviderOption(name: 'trust_token'),
          ProviderOption(name: 'cookies'),
        ],
      );
      expect(providerUsesCodeSignIn(renamed), isTrue);
      const drive = RcloneProvider(
        name: 'drive',
        description: '',
        options: [ProviderOption(name: 'token')],
      );
      expect(providerUsesBrowserSignIn(drive), isTrue);
      expect(providerUsesCodeSignIn(drive), isFalse);
      expect(providerUsesSignIn(drive), isTrue);
      const sftp = RcloneProvider(
        name: 'sftp',
        description: '',
        options: [ProviderOption(name: 'host')],
      );
      expect(providerUsesSignIn(sftp), isFalse);
    });

    test('providers expose iCloud as a sign-in backend', () async {
      final c = _container(_ICloudClient());
      await c.read(providersProvider.future);
      expect(c.read(remoteUsesSignInProvider('iclouddrive')), isTrue);
      expect(c.read(remoteUsesCodeSignInProvider('iclouddrive')), isTrue);
    });
  });

  group('iCloud session errors', () {
    for (final message in const [
      'trust token expired, please reauth',
      'HTTP error 421 (421) returned body: "Invalid global session"',
      'Missing X-APPLE-WEBAUTH-TOKEN',
    ]) {
      test('lead to Sign in again: $message', () {
        expect(looksLikeExpiredSignIn(message), isTrue);
      });
    }

    test('a bare 421 is not an expired sign-in', () {
      expect(
        looksLikeExpiredSignIn('HTTP error 421 Misdirected Request'),
        isFalse,
      );
      expect(looksLikeExpiredSignIn('Invalid global session'), isFalse);
    });
  });

  group('state: reconnect through rclone config/update', () {
    test('startReconnect keeps the remote and sends no token answer', () async {
      final client = _ICloudClient();
      final c = _container(client);
      await c
          .read(addRemoteControllerProvider.notifier)
          .startReconnect(_icloudRemote);
      final s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.setup);
      expect(s.reconnect, isTrue);
      expect(s.isEdit, isTrue);
      expect(s.sticky, isEmpty);
      expect(s.values.containsKey('trust_token'), isFalse);
      expect(s.values.containsKey('cookies'), isFalse);
      expect(s.values.containsKey('_auth_session'), isFalse);
      expect(client.writes, isEmpty);
    });

    test('signing in starts Apple 2FA via config/update', () async {
      final client = _ICloudClient();
      final c = _container(client);
      final ctrl = c.read(addRemoteControllerProvider.notifier);
      await ctrl.startReconnect(_icloudRemote);
      await ctrl.signIn(SignInMethod.thisDevice);
      final call = client.writes.single;
      expect(call.method, 'config/update');
      expect(call.params!['name'], 'icloud');
      expect(call.params!['parameters'], isEmpty);
      final opt = call.params!['opt'] as Map<String, dynamic>;
      expect(opt['nonInteractive'], isTrue);
      expect(opt['obscure'], isTrue);
      expect(opt.containsKey('continue'), isFalse);
      final s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudCodeQuestion);
      expect(s.questionState, '2fa_do');
    });

    test('a wrong code stays on the question and can be tried again', () async {
      final client = _ICloudClient();
      final c = _container(client);
      final ctrl = c.read(addRemoteControllerProvider.notifier);
      await ctrl.startReconnect(_icloudRemote);
      await ctrl.signIn(SignInMethod.thisDevice);
      await ctrl.answer('111111');
      var s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudCodeQuestion);
      expect(s.questionError, contains('did not work'));
      expect(s.error, isNull);
      await ctrl.answer('123456');
      s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.done);
      expect(s.reconnect, isTrue);
      expect(client.stored['trust_token'], 'NEW-TRUST');
      expect(client.writes.every((x) => x.method == 'config/update'), isTrue);
    });

    test('a 5xx from Apple stays verbatim on the code screen', () async {
      final client = _ICloudClient()
        ..codeFailures.add(
          'validate2FACode failed: HTTP error 503 (503 Service Unavailable) '
          'returned body: ""',
        );
      final c = _container(client);
      final ctrl = c.read(addRemoteControllerProvider.notifier);
      await ctrl.startReconnect(_icloudRemote);
      await ctrl.signIn(SignInMethod.thisDevice);
      await ctrl.answer('123456');
      var s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudCodeQuestion);
      expect(s.questionError, contains('HTTP error 503'));
      expect(s.questionError, isNot(contains('did not work')));
      await ctrl.answer('123456');
      s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.done);
    });

    test('a timeout stays verbatim on the code screen', () async {
      final client = _ICloudClient()
        ..codeFailures.add(
          'validate2FACode failed: Post '
          '"https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/'
          'securitycode": context deadline exceeded',
        );
      final c = _container(client);
      final ctrl = c.read(addRemoteControllerProvider.notifier);
      await ctrl.startReconnect(_icloudRemote);
      await ctrl.signIn(SignInMethod.thisDevice);
      await ctrl.answer('123456');
      var s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudCodeQuestion);
      expect(s.questionError, contains('context deadline exceeded'));
      expect(s.questionError, isNot(contains('did not work')));
      await ctrl.answer('123456');
      s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.done);
    });

    test('a refused code from rclone says the code did not work', () async {
      final client = _ICloudClient()
        ..codeFailures.add(
          'validate2FACode failed: HTTP error 409 (409 ) returned body: '
          '"{\\"securityCode\\":{\\"valid\\":false}}"',
        );
      final c = _container(client);
      final ctrl = c.read(addRemoteControllerProvider.notifier);
      await ctrl.startReconnect(_icloudRemote);
      await ctrl.signIn(SignInMethod.thisDevice);
      await ctrl.answer('123456');
      final s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudCodeQuestion);
      expect(s.questionError, contains('That code did not work'));
    });

    test('a blank code is refused locally and asks again', () async {
      final client = _ICloudClient();
      final c = _container(client);
      final ctrl = c.read(addRemoteControllerProvider.notifier);
      await ctrl.startReconnect(_icloudRemote);
      await ctrl.signIn(SignInMethod.thisDevice);
      final before = client.calls.length;
      await ctrl.answer('   ');
      final s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudCodeQuestion);
      expect(s.questionError, contains('Enter the code'));
      expect(client.calls.length, before);
    });

    test('sms, phone choice, wrong SMS code retry, then success', () async {
      final client = _ICloudClient();
      final c = _container(client);
      final ctrl = c.read(addRemoteControllerProvider.notifier);
      await ctrl.startReconnect(_icloudRemote);
      await ctrl.signIn(SignInMethod.thisDevice);
      await ctrl.answer('sms');
      var s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudPhoneQuestion);
      expect(s.question!.examples.map((e) => e.help), [
        '+1 555 0100',
        '+1 555 0101',
      ]);
      await ctrl.answer('2_sms');
      s = c.read(addRemoteControllerProvider);
      expect(s.question!.name, kICloudSmsQuestion);
      expect(s.question!.help, contains('+1 555 0101'));

      // Wrong SMS code clears rclone's pending auth session; the next try
      // must send it back so rclone can continue instead of starting over.
      await ctrl.answer('000000');
      s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudSmsQuestion);
      expect(s.questionError, contains('did not work'));
      expect(client.stored['_auth_session'], isEmpty);

      await ctrl.answer('654321');
      s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.done);
      final retry = client.writes.last.params!;
      final sent = retry['parameters'] as Map<String, dynamic>;
      expect(sent['_auth_session'], client.sessions.first);
      expect(client.stored['trust_token'], 'NEW-TRUST');
    });

    test('Apple asking for the password lets it be typed in', () async {
      final client = _ICloudClient()..rejectSavedPassword = true;
      final c = _container(client);
      final ctrl = c.read(addRemoteControllerProvider.notifier);
      await ctrl.startReconnect(_icloudRemote);
      await ctrl.signIn(SignInMethod.thisDevice);
      var s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudPasswordQuestion);
      expect(s.error, isNull);

      // A blank password stays on the password question, nothing sent.
      final before = client.writes.length;
      await ctrl.answer('');
      s = c.read(addRemoteControllerProvider);
      expect(s.question!.name, kICloudPasswordQuestion);
      expect(s.questionError, contains('Enter the password'));
      expect(client.writes.length, before);

      // A refused typed password says so and asks again.
      await ctrl.answer('wrong-secret');
      s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudPasswordQuestion);
      expect(s.questionError, contains('did not accept that password'));

      await ctrl.answer('typed-secret');
      s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudCodeQuestion);
      final last = client.writes.last;
      expect(last.method, 'config/update');
      final params = last.params!['parameters'] as Map<String, dynamic>;
      expect(params.keys, ['password']);
      expect(params['password'], 'typed-secret');
      expect((last.params!['opt'] as Map)['obscure'], isTrue);
      expect(client.stored['service'], 'drive');
    });

    test('cancel deletes nothing and keeps the saved sign-in', () async {
      final client = _ICloudClient();
      final c = _container(client);
      final ctrl = c.read(addRemoteControllerProvider.notifier);
      await ctrl.startReconnect(_icloudRemote);
      await ctrl.signIn(SignInMethod.thisDevice);
      await ctrl.cancelSignIn();
      final s = c.read(addRemoteControllerProvider);
      expect(s.phase, AddPhase.setup);
      expect(s.reconnect, isTrue);
      expect(client.to('config/delete'), isEmpty);
      expect(client.to('config/oauthstop'), isEmpty);
      expect(client.stored['trust_token'], 'OLD-TRUST');
      expect(client.stored['password'], 'OBSCURED-OLD-PASSWORD');
    });

    test('Edit remote and Save asks Apple for a new code today', () async {
      final client = _ICloudClient();
      final c = _container(client);
      final ctrl = c.read(addRemoteControllerProvider.notifier);
      await ctrl.startEdit(_icloudRemote);
      expect(c.read(addRemoteControllerProvider).isEdit, isTrue);
      ctrl.setValue('description', 'My iCloud');
      await ctrl.submitEdit();
      final call = client.writes.single;
      expect(call.method, 'config/update');
      expect((call.params!['opt'] as Map)['continue'], isNull);
      final s = c.read(addRemoteControllerProvider);
      // rclone's Config starts at state "" even on an update, ignores the old
      // trust token/cookies and returns the 2FA question: so Save asks a code.
      expect(s.phase, AddPhase.question);
      expect(s.question!.name, kICloudCodeQuestion);
      expect(s.questionState, '2fa_do');
    });
  });

  group('widgets at narrow phone width', () {
    const phone = Size(320, 640);

    Future<void> pump(
      WidgetTester tester,
      _ICloudClient client, {
      Size size = phone,
      bool edit = false,
    }) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            engineControllerProvider.overrideWith(() => _FakeEngine(client)),
            providersProvider.overrideWith((ref) async => [_icloudProvider]),
            urlOpenerProvider.overrideWithValue((_) async => true),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(0.5)),
              child: child!,
            ),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => edit
                        ? showEditRemoteDialog(ctx, _icloudRemote)
                        : showReconnectRemoteDialog(ctx, _icloudRemote),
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

    testWidgets('first page fits iCloud: code on Apple devices, no browser', (
      tester,
    ) async {
      await pump(tester, _ICloudClient());
      expect(find.text('Sign in to icloud again'), findsOneWidget);
      expect(
        find.textContaining('verification code to the Apple devices'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          "Settings > [your name] > iCloud > iCloud.com > "
          'Allow Data Access',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Access iCloud Data on the Web'),
        findsOneWidget,
      );
      expect(find.text('Other ways to sign in'), findsNothing);
      expect(find.textContaining('browser'), findsNothing);
      expect(find.textContaining('never sees'), findsNothing);
      expect(find.text('Send a code'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('code question: blank and wrong can be retried, then done', (
      tester,
    ) async {
      final client = _ICloudClient();
      await pump(tester, client);
      await tester.tap(find.byKey(const ValueKey('sign-in-primary')));
      await tester.pumpAndSettle();
      expect(find.text('Enter the verification code'), findsOneWidget);
      expect(find.textContaining('type sms'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final calls = client.writes.length;
      await tester.tap(find.byKey(const ValueKey('icloud-code-continue')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter the code Apple sent'), findsOneWidget);
      expect(client.writes.length, calls);
      expect(tester.takeException(), isNull);

      await tester.enterText(
        find.byKey(const ValueKey('icloud-code-field')),
        '111111',
      );
      await tester.tap(find.byKey(const ValueKey('icloud-code-continue')));
      await tester.pumpAndSettle();
      expect(find.textContaining('did not work'), findsOneWidget);
      expect(find.text('Enter the verification code'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.enterText(
        find.byKey(const ValueKey('icloud-code-field')),
        '123456',
      );
      await tester.tap(find.byKey(const ValueKey('icloud-code-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Signed in to icloud again'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sms: phone number names, wrong SMS code retried, then done', (
      tester,
    ) async {
      final client = _ICloudClient();
      await pump(tester, client);
      await tester.tap(find.byKey(const ValueKey('sign-in-primary')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('icloud-code-field')),
        'sms',
      );
      await tester.tap(find.byKey(const ValueKey('icloud-code-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Choose a phone number'), findsOneWidget);
      expect(find.text('+1 555 0100'), findsOneWidget);
      expect(find.text('+1 555 0101'), findsOneWidget);
      expect(find.text('1_sms'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('icloud-phone-2_sms')));
      await tester.tap(find.byKey(const ValueKey('icloud-phone-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Enter the text message code'), findsOneWidget);
      expect(find.textContaining('+1 555 0101'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.enterText(
        find.byKey(const ValueKey('icloud-code-field')),
        '000000',
      );
      await tester.tap(find.byKey(const ValueKey('icloud-code-continue')));
      await tester.pumpAndSettle();
      expect(find.textContaining('did not work'), findsOneWidget);
      expect(find.text('Enter the text message code'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('icloud-code-field')),
        '654321',
      );
      await tester.tap(find.byKey(const ValueKey('icloud-code-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Signed in to icloud again'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('password is asked when Apple refuses the saved one', (
      tester,
    ) async {
      final client = _ICloudClient()..rejectSavedPassword = true;
      await pump(tester, client);
      await tester.tap(find.byKey(const ValueKey('sign-in-primary')));
      await tester.pumpAndSettle();
      expect(find.text('Enter your Apple Account password'), findsOneWidget);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('icloud-password-field')),
          matching: find.byType(TextField),
        ),
      );
      expect(field.obscureText, isTrue);
      expect(tester.takeException(), isNull);
      await tester.enterText(
        find.byKey(const ValueKey('icloud-password-field')),
        'typed-secret',
      );
      await tester.tap(find.byKey(const ValueKey('icloud-password-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Enter the verification code'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Edit remote Save shows the verification code screen too', (
      tester,
    ) async {
      final client = _ICloudClient();
      await pump(tester, client, edit: true);
      expect(find.text('Save changes'), findsOneWidget);
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the verification code'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

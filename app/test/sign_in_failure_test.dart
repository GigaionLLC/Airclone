import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/sign_in_failure.dart';
import 'package:airclone/src/ui/shell/status_bar.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart' show Text;
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

const _refused =
    'work did not accept the user name or password. Check them '
    'and try again.';

class _Refusing extends ShellClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) => method == 'operations/list'
      ? throw RcloneException(method, '401 Unauthorized')
      : super.rpc(method, params);
}

void main() {
  String? why(String error, {bool usesSignIn = false}) =>
      signInFailureReason(error, remote: 'work', usesSignIn: usesSignIn);

  test('a wrong password is said in plain words', () {
    for (final error in const [
      "couldn't list files: Unauthorized: 401 Unauthorized",
      'ssh: handshake failed: ssh: unable to authenticate, attempted methods '
          '[none password]',
      'NewFs: 530 Login incorrect.',
      'The attempted logon is invalid.',
      'HTTP error 401 (401) returned body: ""',
    ]) {
      expect(why(error), _refused, reason: error);
    }
    expect(
      why('InvalidAccessKeyId: status code: 403'),
      contains('access keys'),
    );
    expect(
      why('401 Unauthorized', usesSignIn: true),
      'The sign-in for work no longer works.',
    );
  });

  test('another failure is not called a wrong password', () {
    for (final error in const [
      'permission denied',
      'directory not found',
      'dial tcp 10.0.0.1:401: connection refused',
      'open /photos/401.jpg: file not found',
    ]) {
      expect(why(error), isNull, reason: error);
    }
  });

  testWidgets('the Airclone layout says it, with the reason below', (t) async {
    await pumpShell(t, client: _Refusing());
    expect(find.text(_refused), findsOneWidget);
    expect(find.textContaining('401 Unauthorized'), findsOneWidget);
  }, variant: shellPlatform);

  for (final phase in EnginePhase.values) {
    if (phase == EnginePhase.ready) continue;
    testWidgets('its status bar is in plain words: ${phase.name}', (t) async {
      await pumpApp(t, phase: phase);
      final statusBar = find.byType(ShellStatusBar);
      final said = t
          .widget<Text>(
            find.descendant(of: statusBar, matching: find.byType(Text)).first,
          )
          .data!;
      expect(said, isNot(matches('needsPassword|provisioning|locating|idle')));
      if (phase == EnginePhase.needsPassword) {
        expect(said, 'engine needs your password');
      }
    }, variant: shellPlatform);
  }
}

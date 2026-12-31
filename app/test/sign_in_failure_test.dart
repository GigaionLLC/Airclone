import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/sign_in_failure.dart';
import 'package:airclone/src/ui/add_remote_dialog.dart';
import 'package:airclone/src/ui/explorer/explorer_status_bar.dart';
import 'package:airclone/src/ui/layout_kit/folder_failed.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart' show Navigator, Text;
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

const _refused =
    'work did not accept the user name or password. Check them '
    'and try again.';

class _Refusing extends ShellClient {
  _Refusing([this.error = '401 Unauthorized']);
  final String error;
  bool refuses = true;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) => method == 'operations/list' && refuses
      ? throw RcloneException(method, error)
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

  testWidgets('a refused password says it, with the reason below', (t) async {
    await pumpShell(t, client: _Refusing());
    expect(find.text(_refused), findsOneWidget);
    await t.tap(
      find.descendant(
        of: find.byType(KitFolderFailed),
        matching: find.text('Details'),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('401 Unauthorized'), findsOneWidget);
  }, variant: shellPlatform);

  test('only a refused password, or key, is repaired by editing', () {
    bool edits(String error, {bool usesSignIn = false}) =>
        looksLikeWrongPassword(error, usesSignIn: usesSignIn);
    expect(edits('401 Unauthorized'), isTrue);
    expect(edits('NewFs: 530 Login incorrect.'), isTrue);
    expect(edits('InvalidAccessKeyId: status code: 403'), isTrue);
    expect(edits('401 Unauthorized', usesSignIn: true), isFalse);
    expect(edits('permission denied'), isFalse);
    expect(edits('dial tcp: i/o timeout'), isFalse);
  });

  for (final layout in [
    AppLayout.explorer,
    if (AppLayout.mac.isInBuild) AppLayout.mac,
    if (AppLayout.linux.isInBuild) AppLayout.linux,
  ]) {
    testWidgets('${layout.name}: a refused password offers the dialog that '
        'corrects it', (t) async {
      final client = _Refusing();
      final shell = await pumpShell(
        t,
        client: client,
        // A service with a password.
        open: const Remote(name: 'nas', type: 'sftp', fs: 'nas:'),
        prefs: {'layout_desktop': layout.name, 'mac_enter_hint_seen': true},
      );
      await t.pumpAndSettle();
      expect(find.text('Sign in again'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
      await t.tap(find.text('Edit remote\u2026'));
      await t.pumpAndSettle();
      final dialog = t.widget<AddRemoteDialog>(find.byType(AddRemoteDialog));
      expect(dialog.editRemote!.name, 'nas');
      expect(dialog.reconnect, isFalse);
      // Closed, the folder is asked for once more, and shows what it has now.
      client.refuses = false;
      Navigator.of(t.element(find.byType(AddRemoteDialog))).pop();
      await t.pumpAndSettle();
      expect(find.text('Edit remote\u2026'), findsNothing);
      expect(shell.state(0).error, isNull);
      expect(shell.state(0).entries, isNotEmpty);
    }, variant: shellPlatform);

    testWidgets('${layout.name}: another failure does not', (t) async {
      await pumpShell(
        t,
        client: _Refusing('dial tcp: i/o timeout'),
        open: const Remote(name: 'nas', type: 'sftp', fs: 'nas:'),
        prefs: {'layout_desktop': layout.name, 'mac_enter_hint_seen': true},
      );
      await t.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Edit remote\u2026'), findsNothing);
    }, variant: shellPlatform);
  }

  for (final phase in EnginePhase.values) {
    if (phase == EnginePhase.ready) continue;
    testWidgets('its status bar is in plain words: ${phase.name}', (t) async {
      await pumpShell(
        t,
        phase: phase,
        prefs: const {'layout_desktop': 'explorer'},
        settle: phase != EnginePhase.provisioning,
      );
      final statusBar = find.byType(ExplorerStatusBar);
      expect(statusBar, findsOneWidget);
      final said = [
        for (final text in t.widgetList<Text>(
          find.descendant(of: statusBar, matching: find.byType(Text)),
        ))
          text.data ?? '',
      ].join(' ');
      expect(said, isNot(matches('needsPassword|provisioning|locating|idle')));
      final words = explorerEngineText(phase)?.$1;
      if (words != null) {
        expect(
          find.descendant(of: statusBar, matching: find.text(words)),
          findsOneWidget,
          reason: phase.name,
        );
      }
      if (phase == EnginePhase.needsPassword) {
        expect(find.text('Engine needs your password'), findsOneWidget);
      }
    }, variant: shellPlatform);
  }
}

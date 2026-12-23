/// Google limits the sign-in every rclone app shares: who is told, where, and
/// that the files stay where they are when the notice comes.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/google_sign_in.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/add_remote/own_client_id_step.dart';
import 'package:airclone/src/ui/layout_kit/folder_failed.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_files.dart';
import 'support/linux_rig.dart' show pumpLinux;
import 'support/mac_files.dart' show FilesClient;
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _limited =
    "googleapi: Error 403: Quota exceeded for quota metric 'Queries' and limit "
    "'Queries per minute' of service 'drive.googleapis.com', rateLimitExceeded";

/// [kDrive] as it comes from the config: signed in with the shared id.
final _shared = [
  remotesProvider.overrideWith(
    (_) => [
      kBox,
      Remote(
        name: kDrive.name,
        type: kDrive.type,
        fs: kDrive.fs,
        sharesGoogleSignIn: true,
      ),
    ],
  ),
];

final _bar = find.textContaining('Your own sign-in avoids that');

void main() {
  test('who shares it', () {
    const signedIn = {'type': 'drive', 'token': '{"access_token":"x"}'};
    expect(sharesGoogleSignIn(signedIn), isTrue);
    expect(sharesGoogleSignIn({...signedIn, 'client_id': ''}), isTrue);
    expect(sharesGoogleSignIn({...signedIn, 'type': 'google photos'}), isTrue);
    for (final other in [
      {...signedIn, 'client_id': 'mine.apps.googleusercontent.com'},
      {...signedIn, 'service_account_file': '/key.json'},
      {...signedIn, 'service_account_credentials': '{}'},
      {...signedIn, 'env_auth': 'true'},
      {...signedIn, 'type': 'dropbox'},
      {...signedIn, 'type': 'google cloud storage'},
      const {'type': 'drive'},
      const {'type': 'crypt', 'remote': 'gdrive:'},
    ]) {
      expect(sharesGoogleSignIn(other), isFalse, reason: '$other');
    }
  });

  test('a limit is explained only to who shares the sign-in', () {
    String why({required bool shares}) => folderFailureReason(
      _limited,
      remote: 'gdrive',
      isLocal: false,
      atTop: true,
      usesSignIn: true,
      sharesGoogle: shares,
    );
    expect(why(shares: true), contains('every rclone app shares'));
    expect(why(shares: false), contains('too many requests'));
  });

  for (final (name, pump) in [
    (
      'Windows Style',
      (WidgetTester t, List<Override> o) => pumpExplorerFiles(t, overrides: o),
    ),
    (
      'macOS Style',
      (WidgetTester t, List<Override> o) =>
          pumpMac(t, client: FilesClient(), overrides: o),
    ),
    (
      'Linux Style',
      (WidgetTester t, List<Override> o) =>
          pumpLinux(t, client: FilesClient(), overrides: o),
    ),
  ]) {
    testWidgets('$name: a line below the files, until it is closed', (t) async {
      await pump(t, const []);
      final file = find.text('Archive').hitTestable();
      final before = t.getTopLeft(file.first);
      expect(_bar, findsNothing);
      await t.pumpWidget(const SizedBox());

      await pump(t, _shared);
      expect(_bar, findsOneWidget);
      expect(find.text('Why?'), findsOneWidget);
      expect(find.text('Set up my own'), findsOneWidget);
      expect(t.getTopLeft(file.first), before, reason: 'nothing moved');
      expect(t.getTopLeft(_bar).dy, greaterThan(before.dy));

      final close = find.descendant(
        of: find.ancestor(of: _bar, matching: find.byType(Row)).last,
        matching: find.byTooltip('Close'),
      );
      await t.tap(close.last);
      await t.pumpAndSettle();
      expect(_bar, findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(googleNoticeKey), [kDrive.name]);
    }, variant: shellPlatform);
  }

  for (final limited in [false, true]) {
    testWidgets('the choice says why, now: $limited', (t) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [googleLimitsNowProvider.overrideWithValue(limited)],
          child: MaterialApp(
            theme: AppTheme.build(Skin.windows, Brightness.light),
            home: const Scaffold(body: SharedClientIdChoice()),
          ),
        ),
      );
      expect(
        find.textContaining(limited ? 'now limits' : 'From April 1, 2027'),
        findsOneWidget,
      );
      expect(find.textContaining("Google's decision"), findsOneWidget);
      expect(find.text('Read what rclone says about it'), findsOneWidget);
      expect(find.textContaining('Sign in again'), findsOneWidget);
    });
  }
}

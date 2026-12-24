/// Which copies of Airclone link to the website, which has download buttons.
/// A copy from a store must not (Microsoft policy 10.2.5, docs/store/README.md).
library;

import 'dart:io';

import 'package:airclone/src/headless/cli_info.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/install_source.dart';
import 'package:airclone/src/state/website.dart';
import 'package:airclone/src/ui/about_section.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shell_harness.dart';

InstallSource _from(InstallChannel channel) =>
    InstallSource(channel: channel, storeName: channel.name);

bool _allowed(
  InstallSource? source, {
  bool isWeb = false,
  bool isIOS = false,
  bool appleStoreBuild = false,
}) => websiteLinksAllowedFor(
  source: source,
  isWeb: isWeb,
  isIOS: isIOS,
  appleStoreBuild: appleStoreBuild,
);

/// Never has links to the website, whatever says where it came from.
const _storeApp = kMacAppStoreBuild || kIosAppStoreBuild || kPlayBuild;

void main() {
  final direct = _from(InstallChannel.directDownload);

  group('the rule', () {
    for (final channel in InstallChannel.values) {
      final want = channel == InstallChannel.directDownload;
      test('${channel.name}: ${want ? 'links' : 'no links'}', () {
        expect(_allowed(_from(channel)), want);
      });
    }

    test('what each installer on Android means', () {
      InstallSource by(String? i) => androidInstallSource(i, 'com.example.app');
      expect(_allowed(by('com.android.vending')), isFalse);
      expect(_allowed(by('com.google.android.packageinstaller')), isTrue);
    }, skip: kPlayBuild);

    test('the bundle for Google Play has none, whoever installed it', () async {
      for (final installer in <String?>[
        null,
        '',
        'com.google.android.packageinstaller',
        'com.sec.android.easyMover',
        'com.example.otherstore',
      ]) {
        final source = androidInstallSource(
          installer,
          'com.example.app',
          playBuild: true,
        );
        expect(_allowed(source), isFalse, reason: 'installer=$installer');
      }
      final failed = await askAndroidInstallSource(
        () async => throw StateError('no answer'),
        'com.example.app',
        playBuild: true,
      );
      expect(_allowed(failed), isFalse);
    });

    test('no links while the source is not known', () {
      expect(_allowed(null), isFalse);
    });

    test('no links in the browser, on iOS, or in an Apple store build', () {
      expect(_allowed(direct, isWeb: true), isFalse);
      expect(_allowed(direct, isIOS: true), isFalse);
      expect(_allowed(direct, appleStoreBuild: true), isFalse);
    });
  });

  group('Settings, About', () {
    Future<List<String>> pump(
      WidgetTester t,
      InstallSource source, {
      bool opens = true,
    }) async {
      final opened = <String>[];
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            installSourceProvider.overrideWith((_) async => source),
            openInBrowserProvider.overrideWithValue((url) async {
              opened.add(url);
              return opens;
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.build(Skin.airclone, Brightness.light),
            home: const Scaffold(body: AboutSection()),
          ),
        ),
      );
      await t.pumpAndSettle();
      return opened;
    }

    testWidgets('a download opens the website only when asked', (t) async {
      final opened = await pump(t, direct);
      expect(find.text('Licenses'), findsOneWidget);
      expect(opened, isEmpty);
      await t.tap(find.text('User guide'));
      await t.pumpAndSettle();
      expect(opened, ['https://airclone.app/guide/']);
      await t.tap(find.text('Website'));
      await t.pumpAndSettle();
      expect(opened.last, 'https://airclone.app/');
      expect(find.textContaining('No browser opened'), findsNothing);
    }, skip: _storeApp);

    testWidgets('without a browser the address can be read', (t) async {
      await pump(t, direct, opens: false);
      await t.tap(find.text('User guide'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('https://airclone.app/guide/'),
        findsOneWidget,
      );
    }, skip: _storeApp);

    for (final channel in InstallChannel.values.where(
      (c) => c != InstallChannel.directDownload,
    )) {
      testWidgets('${channel.name} shows the licenses and no address', (
        t,
      ) async {
        await pump(t, _from(channel));
        expect(find.text('Licenses'), findsOneWidget);
        expect(find.byType(OutlinedButton), findsOneWidget);
        expect(find.textContaining('airclone.app'), findsNothing);
      });
    }

    testWidgets('Settings has the section', (t) async {
      await pumpShell(
        t,
        open: null,
        overrides: [installSourceProvider.overrideWith((_) async => direct)],
      );
      Navigator.of(t.element(find.byType(Scaffold).first)).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
            body: SingleChildScrollView(child: SettingsContent(embedded: true)),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(AboutSection, skipOffstage: false), findsOneWidget);
      expect(
        find.text('User guide', skipOffstage: false),
        _storeApp ? findsNothing : findsOneWidget,
      );
    }, variant: shellPlatform);
  });

  test('--help names the guide in a download, and as before in a store', () {
    final download = usageText('1.2.3', websiteLinks: true);
    expect(download, contains('User guide: https://airclone.app/guide/'));
    expect(download, isNot(contains('github.com')));
    final store = usageText('1.2.3');
    expect(store, isNot(contains('airclone.app')));
    expect(
      store,
      contains('Documentation: https://github.com/GigaionLLC/Airclone'),
    );
  });

  /// Every use of the address goes through the rule above. A second copy of it
  /// somewhere in the app would not.
  test('the address is written in one file of the app', () {
    final files = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('https://airclone.app'))
          f.path.replaceAll(r'\', '/'),
    ];
    expect(files, ['lib/src/state/website.dart']);
  });

  test('only the guarded places use it', () {
    final users = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            RegExp('kWebsiteUrl|kGuideUrl').hasMatch(f.readAsStringSync()))
          f.path.replaceAll(r'\', '/'),
    ]..sort();
    expect(users, [
      'lib/src/headless/cli_info.dart',
      'lib/src/state/website.dart',
      'lib/src/ui/about_section.dart',
    ]);
  });
}

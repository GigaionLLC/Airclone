import 'dart:io';

import 'package:airclone/src/state/install_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:airclone/src/state/build_flavor.dart';

/// The store-routing rules behind the v0.6.0 Microsoft Store certification
/// failure (policy 10.2.5: a Store product must update only through the Store).
/// The detection itself needs a device; what is pinned here is the mapping —
/// which installers count as store-managed, and what link each one gets.
void main() {
  group('androidInstallSource', () {
    const pkg = 'com.gigaionllc.airclone';

    test('Play Store install is managed and deep-links into Play', () {
      final s = androidInstallSource('com.android.vending', pkg);
      expect(s.channel, InstallChannel.playStore);
      expect(s.managedByStore, isTrue);
      expect(s.storeUrl, 'market://details?id=$pkg');
    });

    test('legacy Play installer id is still Play', () {
      expect(
        androidInstallSource('com.google.android.feedback', pkg).channel,
        InstallChannel.playStore,
      );
    });

    test('Amazon, F-Droid and Galaxy each get their own scheme', () {
      expect(
        androidInstallSource('com.amazon.venezia', pkg).storeUrl,
        'amzn://apps/android?p=$pkg',
      );
      expect(
        androidInstallSource('org.fdroid.fdroid', pkg).storeUrl,
        'fdroid.link://details?id=$pkg',
      );
      expect(
        androidInstallSource('com.sec.android.app.samsungapps', pkg).storeUrl,
        'samsungapps://ProductDetail/$pkg',
      );
    });

    test('a sideloaded APK stays on the direct-download path', () {
      // `adb install` leaves no installer; a file manager sets the system
      // package installer. Neither is a store, so the GitHub release check —
      // which is exactly what these users installed the app for — still runs.
      for (final installer in <String?>[
        null,
        '',
        'com.android.packageinstaller',
        'com.google.android.packageinstaller',
        'com.some.filemanager',
      ]) {
        final s = androidInstallSource(installer, pkg);
        expect(
          s.channel,
          InstallChannel.directDownload,
          reason: 'installer=$installer',
        );
        expect(s.managedByStore, isFalse);
      }
    }, skip: kPlayBuild);

    test('a bundle built for Google Play is never a direct download', () {
      for (final installer in <String?>[
        null,
        '',
        'com.google.android.packageinstaller',
        'com.sec.android.easyMover',
      ]) {
        final s = androidInstallSource(installer, pkg, playBuild: true);
        expect(
          s.channel,
          InstallChannel.playStore,
          reason: 'installer=$installer',
        );
        expect(s.storeUrl, 'market://details?id=$pkg');
      }
      // Another known store that installed it still brings its updates.
      expect(
        androidInstallSource(
          'com.amazon.venezia',
          pkg,
          playBuild: true,
        ).channel,
        InstallChannel.amazonAppstore,
      );
    });

    // Run it also with --dart-define=AIRCLONE_PLAY=true.
    test(
      'when Android gives no answer, the mark of the build decides',
      () async {
        final s = await askAndroidInstallSource(
          () async => throw StateError('no answer'),
          pkg,
        );
        expect(
          s.channel,
          kPlayBuild ? InstallChannel.playStore : InstallChannel.directDownload,
        );
      },
    );

    test('CI marks the bundle for Google Play, and only that', () {
      var bundles = 0;
      final lanes = Directory(
        '../.github/workflows',
      ).listSync().whereType<File>().where((f) => f.path.endsWith('.yml'));
      for (final lane in lanes) {
        for (final line in lane.readAsLinesSync()) {
          final text = line.trim();
          if (text.startsWith('#')) continue;
          final bundle = text.contains('flutter build appbundle');
          if (bundle) bundles++;
          expect(
            text.contains('--dart-define=AIRCLONE_PLAY=true'),
            bundle,
            reason: '${lane.path}: $text',
          );
        }
      }
      expect(bundles, greaterThan(0));
    });
  });

  group('linuxInstallSource', () {
    /// This test used to assert the bug. It read "Flatpak and Snap own their
    /// own updates" and expected a bare FLATPAK_ID to mean Flathub - but every
    /// Flatpak sets FLATPAK_ID, including the single-file bundle attached to
    /// each GitHub release. Airclone is not on Flathub, so those users were told
    /// "Airclone updates through Flathub" and the update check was skipped for
    /// a bundle that cannot update itself.
    test('an unmarked Flatpak is the GitHub bundle, not Flathub', () {
      final s = linuxInstallSource({'FLATPAK_ID': 'com.gigaionllc.airclone'});
      expect(s.channel, InstallChannel.directDownload);
      expect(
        s.managedByStore,
        isFalse,
        reason: 'the update check must run for the release bundle',
      );
      expect(s.storeName, isNot('Flathub'));
    });

    test('a Flatpak built for Flathub says so, and Flathub owns updates', () {
      final s = linuxInstallSource({
        'FLATPAK_ID': 'com.gigaionllc.airclone',
        kInstallChannelEnv: kFlathubChannelValue,
      });
      expect(s.channel, InstallChannel.flathub);
      expect(s.managedByStore, isTrue);
      expect(s.storeName, 'Flathub');
    });

    /// A stray environment variable must not be able to switch off updates on
    /// an ordinary install. The marker only counts inside a real sandbox.
    test('the marker outside a Flatpak changes nothing', () {
      final s = linuxInstallSource({kInstallChannelEnv: kFlathubChannelValue});
      expect(s.channel, InstallChannel.directDownload);
      expect(s.managedByStore, isFalse);
    });

    test('a marker with any other value is not Flathub', () {
      for (final v in ['', 'Flathub', 'FLATHUB', 'github', 'snap']) {
        expect(
          linuxInstallSource({
            'FLATPAK_ID': 'com.gigaionllc.airclone',
            kInstallChannelEnv: v,
          }).channel,
          InstallChannel.directDownload,
          reason: 'value "$v"',
        );
      }
    });

    test('Snap still owns its own updates', () {
      expect(
        linuxInstallSource({'SNAP': '/snap/airclone/12'}).channel,
        InstallChannel.snapStore,
      );
    });

    test('a plain tarball is a direct download', () {
      expect(
        linuxInstallSource(const {}).channel,
        InstallChannel.directDownload,
      );
      // An empty value is not a Flatpak — treat it as absent.
      expect(
        linuxInstallSource(const {'FLATPAK_ID': '', 'SNAP': ''}).channel,
        InstallChannel.directDownload,
      );
    });
  });

  group('microsoftStoreUrl', () {
    test('deep-links to the product page when the PFN is known', () {
      expect(
        microsoftStoreUrl('Gigaion.Airclone_abc123'),
        'ms-windows-store://pdp/?PFN=Gigaion.Airclone_abc123',
      );
    });

    test('falls back to the Store updates page without a PFN', () {
      // Never a download link: the fallback still lands the user where an
      // update is actually applied.
      for (final pfn in <String?>[null, '']) {
        expect(
          microsoftStoreUrl(pfn),
          'ms-windows-store://downloadsandupdates',
        );
      }
    });
  });

  group('windowsPackageFamilyName', () {
    test('returns null for an unpackaged process', () {
      // The test runner is never MSIX-packaged, so this exercises the real
      // GetCurrentPackageFamilyName call (on Windows) and its non-Windows
      // short-circuit elsewhere. What matters is that neither path throws or
      // leaks the allocation — a crash here would take the whole Settings
      // panel down on the one build that must not crash: the Store one.
      expect(windowsPackageFamilyName(), isNull);
      expect(Platform.isWindows || windowsPackageFamilyName() == null, isTrue);
    });
  });

  group('macAppStoreReceiptPresent', () {
    const exe = '/Applications/Airclone.app/Contents/MacOS/airclone';

    test('true when the bundle carries a _MASReceipt', () {
      expect(
        macAppStoreReceiptPresent(
          exe,
          (p) => p == '/Applications/Airclone.app/Contents/_MASReceipt/receipt',
        ),
        isTrue,
      );
    });

    test('false for a direct download (dmg) with no receipt', () {
      expect(macAppStoreReceiptPresent(exe, (_) => false), isFalse);
    });

    test('short/odd executable paths never crash', () {
      expect(macAppStoreReceiptPresent('airclone', (_) => true), isFalse);
    });
  });

  // Issue #34. A sideloaded IPA must hear about new versions; an App Store or
  // TestFlight copy must keep deferring to the store.
  group('iosSideloaded', () {
    const exe =
        '/private/var/containers/Bundle/Application/ABC-123/Runner.app/Runner';

    test('true when the bundle carries the profile it was signed with', () {
      expect(
        iosSideloaded(
          exe,
          (p) =>
              p ==
              '/private/var/containers/Bundle/Application/ABC-123/Runner.app/'
                  'embedded.mobileprovision',
        ),
        isTrue,
      );
    });

    test('false for an App Store / TestFlight install (Apple strips it)', () {
      expect(iosSideloaded(exe, (_) => false), isFalse);
    });

    test('short/odd executable paths never crash', () {
      expect(iosSideloaded('Runner', (_) => true), isFalse);
      expect(iosSideloaded('', (_) => true), isFalse);
    });
  });
}

/// How THIS copy of Airclone was installed — and therefore where its updates
/// must come from.
///
/// Airclone ships through several channels from one codebase: the Microsoft
/// Store (MSIX), Google Play, the Apple App Store, Flathub/Snap, and plain
/// downloads from the GitHub releases page. Each channel is detected at RUNTIME
/// here, because most binaries are the same in several channels. The bundle for
/// Google Play is also marked when it is built ([kPlayBuild]), because Android
/// does not always say who installed an app.
///
/// This is not cosmetic. Microsoft Store policy **10.2.5** ("Installing and
/// Updating Store Apps") requires a Store-distributed product to update only
/// through the Store — Airclone's v0.6.0 submission failed certification
/// precisely because its "Check for updates" offered an "Open release" button
/// pointing at the GitHub releases page. Google Play (§"Device and Network
/// Abuse") and the App Store (§2.4.5 / 3.2.2) have the same rule. So a
/// store-managed install must never be shown a download link out of band, and
/// must not even ask GitHub what the latest version is.
///
/// The rule this file exists to enforce:
///   managed channel  -> point at the store, never at a download;
///   direct download  -> the GitHub release check, as before.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'host_platform.dart';

import '../native/native_probes.dart' as native;
import '../rclone/rclone_engine.dart' show RcloneEngine;
import 'build_flavor.dart';

/// The distribution channel this install came from.
enum InstallChannel {
  /// Packaged MSIX from the Microsoft Store.
  microsoftStore,

  /// Installed by the Play Store app.
  playStore,

  /// Amazon Appstore (Android, `com.amazon.venezia`).
  amazonAppstore,

  /// F-Droid (Android).
  fDroid,

  /// Samsung Galaxy Store (Android).
  galaxyStore,

  /// Apple App Store / Mac App Store (a `_MASReceipt` in the bundle, or iOS).
  appStore,

  /// Flathub (Linux, `FLATPAK_ID` in the environment).
  flathub,

  /// Snap Store (Linux, `SNAP` in the environment).
  snapStore,

  /// A plain download: the installer, the portable zip, a sideloaded APK, the
  /// `.dmg`, the tarball. Airclone updates itself by pointing at the GitHub
  /// release, which is exactly what these users asked for.
  directDownload,
}

/// Where this install's updates come from, resolved once at runtime.
@immutable
class InstallSource {
  const InstallSource({
    required this.channel,
    required this.storeName,
    this.storeUrl,
  });

  final InstallChannel channel;

  /// Display name of the channel, phrased to drop into a sentence
  /// ("updates come from **the Microsoft Store**").
  final String storeName;

  /// A deep link that opens this app's page (or the updates page) in its store.
  /// Null when the channel has no launchable deep link — the UI then explains
  /// where updates come from without offering a button, which is still correct
  /// and still never links to a download.
  final String? storeUrl;

  /// True when the platform's store owns updates, so the app must not check
  /// GitHub or surface a download link.
  bool get managedByStore => channel != InstallChannel.directDownload;

  @override
  bool operator ==(Object other) =>
      other is InstallSource &&
      other.channel == channel &&
      other.storeName == storeName &&
      other.storeUrl == storeUrl;

  @override
  int get hashCode => Object.hash(channel, storeName, storeUrl);

  @override
  String toString() => 'InstallSource($channel, url: $storeUrl)';
}

/// The direct-download fallback, used for every unrecognised install.
const InstallSource _direct = InstallSource(
  channel: InstallChannel.directDownload,
  storeName: 'the Airclone releases page',
);

/// Android installer package names that mean "a store manages this app".
/// Anything else — `com.android.packageinstaller`, a file manager, `null` for
/// an `adb install` — is a sideload, which we keep updating from GitHub.
const Map<String, InstallChannel> _androidStoreInstallers = {
  'com.android.vending': InstallChannel.playStore,
  'com.google.android.feedback': InstallChannel.playStore, // legacy Play id
  'com.amazon.venezia': InstallChannel.amazonAppstore,
  'com.amazon.mShop.android.shopping': InstallChannel.amazonAppstore,
  'org.fdroid.fdroid': InstallChannel.fDroid,
  'org.fdroid.basic': InstallChannel.fDroid,
  'com.sec.android.app.samsungapps': InstallChannel.galaxyStore,
};

/// Builds the [InstallSource] for an Android install given the package that
/// installed us and our own [packageName]. Pure so the installer-id → channel
/// mapping (and its store deep links) is unit-tested without a device.
///
/// A bundle built for Google Play ([playBuild]) is never a direct download,
/// whatever installer Android names.
InstallSource androidInstallSource(
  String? installer,
  String packageName, {
  bool playBuild = kPlayBuild,
}) {
  final channel =
      _androidStoreInstallers[installer] ??
      (playBuild ? InstallChannel.playStore : null);
  switch (channel) {
    case InstallChannel.playStore:
      return InstallSource(
        channel: InstallChannel.playStore,
        storeName: 'Google Play',
        // `market:` is the Play app's own scheme — it opens the installed Play
        // client directly rather than bouncing through a browser.
        storeUrl: 'market://details?id=$packageName',
      );
    case InstallChannel.amazonAppstore:
      return InstallSource(
        channel: InstallChannel.amazonAppstore,
        storeName: 'the Amazon Appstore',
        storeUrl: 'amzn://apps/android?p=$packageName',
      );
    case InstallChannel.fDroid:
      return InstallSource(
        channel: InstallChannel.fDroid,
        storeName: 'F-Droid',
        storeUrl: 'fdroid.link://details?id=$packageName',
      );
    case InstallChannel.galaxyStore:
      return InstallSource(
        channel: InstallChannel.galaxyStore,
        storeName: 'the Galaxy Store',
        storeUrl: 'samsungapps://ProductDetail/$packageName',
      );
    default:
      // Sideloaded APK (our own release asset, or someone else's build).
      return _direct;
  }
}

/// Builds the [InstallSource] for a Linux install from the environment: Flatpak
/// and Snap both advertise themselves there, and both own their own updates.
/// Pure for testing; production passes [HostPlatform.environment].
InstallSource linuxInstallSource(Map<String, String> env) {
  // The MARKER, not FLATPAK_ID. Every Flatpak sets FLATPAK_ID, including the
  // single-file bundle on each GitHub release, so keying on it told those users
  // "Airclone updates through Flathub" and skipped the update check - for an app
  // that is not on Flathub, in a bundle that cannot update itself. An unmarked
  // Flatpak is a direct download and is treated as one. See
  // [flathubChannelMarked].
  //
  // Sandbox LIMITS still key on FLATPAK_ID (mountPossibleFor, via
  // kRunningInFlatpak), because those apply to both builds equally.
  if (flathubChannelMarked(env)) {
    return const InstallSource(
      channel: InstallChannel.flathub,
      storeName: 'Flathub',
    );
  }
  if ((env['SNAP'] ?? '').isNotEmpty) {
    return const InstallSource(
      channel: InstallChannel.snapStore,
      storeName: 'the Snap Store',
    );
  }
  return _direct;
}

/// The Microsoft Store deep link for a packaged app, given its package family
/// name. A PFN we could read gives the product's own page; otherwise we fall
/// back to the Store's "Downloads and updates" screen, which still lands the
/// user exactly where an update is applied. Pure for testing.
String microsoftStoreUrl(String? packageFamilyName) =>
    (packageFamilyName != null && packageFamilyName.isNotEmpty)
    ? 'ms-windows-store://pdp/?PFN=$packageFamilyName'
    : 'ms-windows-store://downloadsandupdates';

/// This process's Windows package family name, or null when the app is running
/// unpackaged (the installer/zip builds). Read from the same App Model API that
/// [RcloneEngine.isStoreManaged] uses to decide packaged-ness, so the link and
/// the decision can never disagree about which build this is.
String? windowsPackageFamilyName() => native.windowsPackageFamilyName();

/// True when this macOS build was installed from the Mac App Store: such a
/// bundle carries a `Contents/_MASReceipt/receipt` that a direct download never
/// has. [executable] is `Platform.resolvedExecutable`
/// (`Airclone.app/Contents/MacOS/airclone`), so the receipt sits two levels up.
/// Pure (takes the path + an existence probe) so it is testable off-macOS.
bool macAppStoreReceiptPresent(
  String executable,
  bool Function(String path) exists,
) {
  final parts = executable.split('/');
  if (parts.length < 3) return false;
  // …/Contents/MacOS/<exe> -> …/Contents
  final contents = parts.sublist(0, parts.length - 2).join('/');
  return exists('$contents/_MASReceipt/receipt');
}

/// True when this iOS app was SIDELOADED (AltStore, SideStore, Sideloadly, or
/// anything else that signed `airclone-ios-unsigned.ipa` with someone's own
/// Apple ID). Such a bundle always carries the `embedded.mobileprovision` it was
/// signed with; an App Store or TestFlight install never does, because Apple
/// strips it. [executable] is `Platform.resolvedExecutable`
/// (`Runner.app/Runner`), so the profile sits beside it. Pure, like
/// [macAppStoreReceiptPresent], so it is testable off-iOS.
bool iosSideloaded(String executable, bool Function(String path) exists) {
  final i = executable.lastIndexOf('/');
  if (i <= 0) return false;
  return exists('${executable.substring(0, i)}/embedded.mobileprovision');
}

/// [androidInstallSource] with the installer that [askInstaller] names. When it
/// fails (an older platform side), nobody is named.
Future<InstallSource> askAndroidInstallSource(
  Future<String?> Function() askInstaller,
  String packageName, {
  bool playBuild = kPlayBuild,
}) async {
  String? installer;
  try {
    installer = await askInstaller();
  } catch (_) {
    // Not named: a download, except in the bundle for Google Play.
  }
  return androidInstallSource(installer, packageName, playBuild: playBuild);
}

/// Resolves how this copy was installed. Cheap and side-effect-free; cached by
/// the provider below because packaging cannot change within a run.
Future<InstallSource> detectInstallSource() async {
  if (HostPlatform.isWindows) {
    if (!RcloneEngine.isStoreManaged()) return _direct;
    return InstallSource(
      channel: InstallChannel.microsoftStore,
      storeName: 'the Microsoft Store',
      storeUrl: microsoftStoreUrl(windowsPackageFamilyName()),
    );
  }
  if (HostPlatform.isAndroid) {
    return askAndroidInstallSource(
      () => const MethodChannel(
        'airclone/native',
      ).invokeMethod<String>('installerPackage'),
      (await PackageInfo.fromPlatform()).packageName,
    );
  }
  if (HostPlatform.isIOS) {
    // App Store and TestFlight deliver their own updates. A sideloaded copy
    // (the unsigned IPA from GitHub, issue #34) does not, so it is a direct
    // download and hears about new versions - as text only on iOS: the App
    // Store binary must never link out to another way of getting the app.
    final sideloaded = iosSideloaded(
      Platform.resolvedExecutable,
      (p) => File(p).existsSync(),
    );
    return sideloaded
        ? _direct
        : const InstallSource(
            channel: InstallChannel.appStore,
            storeName: 'the App Store',
          );
  }
  if (HostPlatform.isMacOS) {
    final fromStore = macAppStoreReceiptPresent(
      Platform.resolvedExecutable,
      (p) => File(p).existsSync(),
    );
    return fromStore
        ? const InstallSource(
            channel: InstallChannel.appStore,
            storeName: 'the Mac App Store',
            storeUrl: 'macappstore://showUpdatesPage',
          )
        : _direct;
  }
  if (HostPlatform.isLinux) return linuxInstallSource(HostPlatform.environment);
  return _direct;
}

/// This install's channel. A [FutureProvider] because Android's answer comes
/// over a platform channel; Riverpod caches it, so the detection runs once.
final installSourceProvider = FutureProvider<InstallSource>(
  (ref) => detectInstallSource(),
);

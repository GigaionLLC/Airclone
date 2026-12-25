/// The official website, and which copies of Airclone may link to it.
///
/// Every page of the website has download buttons. A copy that came from a
/// store must not offer a way to get the app outside that store: Microsoft
/// failed Airclone for that once (policy 10.2.5), and Google and Apple have the
/// same rule. So only a direct download links there. See docs/store/README.md.
///
/// Airclone never contacts the website by itself. These addresses are only
/// handed to the browser, when a person presses the button (PRIVACY.md).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'build_flavor.dart';
import 'host_platform.dart';
import 'install_source.dart';

const String kWebsiteUrl = 'https://airclone.app/';
const String kGuideUrl = 'https://airclone.app/guide/';

/// Whether this copy may link to the website: only a direct download.
///
/// On Android that is an APK which no known store installed. The bundle for
/// Google Play is marked when it is built, so it is never taken for one
/// ([androidInstallSource]).
///
/// Also no links when:
///
/// - [source] is null while it is still being looked up;
/// - in a browser ([isWeb]) the page cannot tell which copy serves it, and that
///   may be one from a store;
/// - on iPhone and iPad the sideloaded copy is the same program as the one in
///   the App Store, so none of them links out;
/// - an Apple store build ([appleStoreBuild]) counts even without the receipt
///   that [source] is read from.
bool websiteLinksAllowedFor({
  required InstallSource? source,
  required bool isWeb,
  required bool isIOS,
  required bool appleStoreBuild,
}) =>
    source != null &&
    !source.managedByStore &&
    !isWeb &&
    !isIOS &&
    !appleStoreBuild;

/// [websiteLinksAllowedFor] for the running copy.
final websiteLinksProvider = Provider<bool>(
  (ref) => websiteLinksAllowedFor(
    source: ref.watch(installSourceProvider).valueOrNull,
    isWeb: HostPlatform.isWeb,
    isIOS: HostPlatform.isIOS,
    appleStoreBuild: kMacAppStoreBuild || kIosAppStoreBuild,
  ),
);

/// Opens an address in the browser. False when nothing could open it, as on a
/// television without a browser. A provider so that a test can watch it.
final openInBrowserProvider = Provider<Future<bool> Function(String url)>(
  (ref) => (url) async {
    try {
      return await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      return false;
    }
  },
);

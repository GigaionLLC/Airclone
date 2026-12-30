import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'build_flavor.dart';
import 'host_platform.dart';

/// The single enterprise kill-switch for the Serve feature. Defaults to enabled;
/// an MDM / managed-config / policy source can later override this provider to
/// disable serving fleet-wide. Every serve entry point — the toolbar button, the
/// dialog, and `ServeController.start()` itself — checks this one provider, so
/// flipping it to false hides the UI and refuses new servers (while
/// `panicStopAll()` stays callable to tear down anything already running).
///
/// Also folded in here: the **Mac App Store** build cannot offer this feature at
/// all - the MAS entitlement set deliberately omits com.apple.security.network.server.
/// Gating it at this one provider means every existing entry point already
/// honours it, and a MAS build hides the UI rather than failing at runtime.
/// See state/build_flavor.dart and dev/plans/apple-appstore-plan.md Gate C1.
/// Android and iOS neither: see [servePossibleFor].
final serveEnabledProvider = Provider<bool>(
  (ref) => servePossibleFor(
    // Its Web UI too: the engine behind it is the one of that app.
    macAppStore: kInMacAppStore,
    mobile: HostPlatform.isMobile,
    subprocessAllowed: subprocessAllowedHere,
  ),
);

/// What the Serve panel says when the engine reports no serve types.
String serveUnavailableText({
  required bool inProcess,
  required bool subprocessAllowed,
}) {
  if (!subprocessAllowed) {
    // A build without the separate program: no advice to choose the other
    // kind, and no command line or program to install.
    return 'Sharing a folder as a server is not available in this copy of '
        'Airclone.';
  }
  if (inProcess) {
    return 'Sharing a folder as a server needs the separate rclone program. '
        'Choose Auto or Binary in Settings > Engine.';
  }
  return 'The rclone engine cannot start a server. It is not running, or it '
      'is too old. See Engine in Settings.';
}

/// What the Serve dialog says when serving is disabled.
String serveDisabledText({required bool subprocessAllowed}) => subprocessAllowed
    ? 'Serving is disabled by policy.'
    : serveUnavailableText(inProcess: true, subprocessAllowed: false);

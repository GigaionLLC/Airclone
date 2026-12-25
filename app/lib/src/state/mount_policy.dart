import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'build_flavor.dart';
import 'flatpak_host_access.dart';
import 'host_platform.dart';

/// Enterprise kill-switch for the Mount feature (parallels [serveEnabledProvider]).
/// Defaults to enabled; a managed-config/MDM source can override it to disable
/// mounting fleet-wide. Checked by the toolbar button, the dialog, and
/// `MountController.mount()` itself so it can't be bypassed.
///
/// Also folded in here: the **Mac App Store** build cannot offer this feature at
/// all - FUSE is impossible under the App Sandbox, so there is nothing to degrade to.
/// Gating it at this one provider means every existing entry point already
/// honours it, and a MAS build hides the UI rather than failing at runtime.
/// See state/build_flavor.dart and dev/plans/apple-appstore-plan.md Gate C1.
/// A **Flatpak** is folded in too, but conditionally: it can mount once the user
/// has granted it host command access, through the host-side fusermount wrapper.
/// See [mountPossibleFor] and state/flatpak_host_access.dart.
final mountEnabledProvider = Provider<bool>(
  (ref) => mountPossibleFor(
    // Its Web UI too: the engine behind it is the one of that app.
    macAppStore: kInMacAppStore,
    flatpak: kRunningInFlatpak,
    flatpakHostMount: kFlatpakHostCommandsAllowed,
    mobile: HostPlatform.isMobile,
  ),
);

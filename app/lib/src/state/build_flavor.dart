/// What KIND of build this binary is — decided at COMPILE time.
///
/// Distinct from [InstallChannel] in `install_source.dart`, which detects at
/// RUNTIME where an already-built binary was installed from. Both exist because
/// they answer different questions:
///
/// - *"Where do my updates come from?"* is a runtime question. One macOS binary
///   can legitimately arrive as a `.dmg` download or (in principle) a store
///   package, so `install_source.dart` sniffs for a `_MASReceipt` and adjusts.
/// - *"May I spawn a subprocess?"* is a BUILD question. The Mac App Store binary
///   is signed with the App Sandbox entitlement and must not contain the spawn
///   path at all; the `.dmg` binary must keep it. That is not a preference a
///   running app can discover — it is baked into how the artifact was signed.
///
/// So this flag is set once, on the build command line:
///
///     flutter build macos --dart-define=AIRCLONE_MAS=true
///
/// `bool.fromEnvironment` is a compile-time constant, so the branches it guards
/// are const-folded and the unreachable path is tree-shaken out of the binary —
/// which is precisely what a sandboxed store build needs. Defaults to `false`,
/// so every existing build (DMG, Windows, Linux, Android) is unchanged.
///
/// See `dev/plans/apple-appstore-plan.md` Gate C1.
library;

import 'host_platform.dart';

/// True only in a Mac App Store build (`--dart-define=AIRCLONE_MAS=true`).
const bool kMacAppStoreBuild = bool.fromEnvironment('AIRCLONE_MAS');

/// The same for iPhone and iPad (`--dart-define=AIRCLONE_IOS_STORE=true`).
///
/// Only for what an Apple review decides. What iOS itself allows is a runtime
/// question, see [subprocessAllowedFor].
const bool kIosAppStoreBuild = bool.fromEnvironment('AIRCLONE_IOS_STORE');

/// True only in the App Bundle for Google Play (`--dart-define=AIRCLONE_PLAY=true`).
///
/// What Android says about the installer is not enough there: after a move to a
/// new phone, or through a store the app does not know, the bundle would pass
/// for a download. The APKs on the Releases page must not carry this mark.
const bool kPlayBuild = bool.fromEnvironment('AIRCLONE_PLAY');

/// An Android build that comes with the older rclone engines, inside the APK or
/// as Google Play modules: the release builds and the F-Droid recipe, both after
/// tool/build_android_engines.py. A plain build from source without that script
/// has the current engine only and offers no choice.
const bool kOlderEnginesBuild = bool.fromEnvironment('AIRCLONE_OLDER_ENGINES');

/// True only in the Web UI files that the Mac App Store app has inside it
/// (`flutter build web --dart-define=AIRCLONE_MAS_WEB=true`).
///
/// They run in a browser, so they are not [kMacAppStoreBuild]: that one also
/// says that the config is among the app's own files, which in a browser would
/// make every new user look like an old one (`startLookIntro`).
const bool kMacAppStoreWebUi = bool.fromEnvironment('AIRCLONE_MAS_WEB');

/// Whether this is part of the Mac App Store app, and so what its review sees:
/// the app itself, or its Web UI.
const bool kInMacAppStore = kMacAppStoreBuild || kMacAppStoreWebUi;

/// Whether the Mac App Store app has the macOS Style layout, from 1.3.0. It is
/// called "macOS Style" there and nothing else ([kInMacAppStore] in
/// `look_intro.dart`), and the review notes say that it is there.
///
/// `false` on this line takes it out of the app and of its Web UI again; the
/// tests follow. Its paragraph in the review notes then has to go too.
const bool kMacStyleInMacAppStore = true;

/// Whether the macOS Style layout is in this binary at all. Where it is not, the
/// code is missing, not hidden. Never in the iPhone and iPad version from the
/// App Store.
const bool kMacLayoutInBuild =
    !kIosAppStoreBuild && (kMacStyleInMacAppStore || !kInMacAppStore);

/// True when this process is running inside a Flatpak sandbox.
///
/// Flatpak exports `FLATPAK_ID` into every sandboxed process; nothing outside
/// one sets it. Read at call time rather than cached at startup so a test can
/// exercise both, via [runningInFlatpak].
bool get kRunningInFlatpak => runningInFlatpak(HostPlatform.environment);

/// [kRunningInFlatpak] against an explicit environment, so it is testable.
bool runningInFlatpak(Map<String, String> environment) =>
    (environment['FLATPAK_ID'] ?? '').isNotEmpty;

/// The environment variable a FLATHUB build sets to say where it came from.
///
/// Needed because [runningInFlatpak] cannot answer that. Flatpak exports
/// `FLATPAK_ID` into every sandboxed process, so the single-file `.flatpak`
/// attached to each GitHub release sets it exactly as a Flathub install would.
/// Treating any Flatpak as Flathub told the release-bundle users that "Airclone
/// updates through Flathub" - Airclone is not on Flathub - and switched off the
/// update check, so a bundle that cannot update itself never heard about a new
/// version either.
///
/// A future Flathub manifest sets this in `finish-args`
/// (`--env=AIRCLONE_INSTALL_CHANNEL=flathub`). The manifest in
/// `app/linux/packaging/` must NOT: that one builds the direct-download bundle,
/// and marking it would recreate the bug. See dev/plans/flathub-plan.md.
const String kInstallChannelEnv = 'AIRCLONE_INSTALL_CHANNEL';

/// The value of [kInstallChannelEnv] that means a Flathub build.
const String kFlathubChannelValue = 'flathub';

/// True only for a Flatpak that was BUILT FOR Flathub.
///
/// Both halves are required. The marker alone is not enough: an environment
/// variable set on an ordinary, unsandboxed install would otherwise switch off
/// its update check and its engine updates, and a stray `export` should not
/// be able to do that.
bool flathubChannelMarked(Map<String, String> environment) =>
    runningInFlatpak(environment) &&
    environment[kInstallChannelEnv] == kFlathubChannelValue;

/// [flathubChannelMarked] for the running process.
bool get kFlathubChannel => flathubChannelMarked(HostPlatform.environment);

/// Where the other Linux packages live, for a Flatpak user who needs one that
/// can mount. The LATEST release page, not a pinned version: a link baked into a
/// build should still land on something current years later.
const String kReleasesPageUrl =
    'https://github.com/GigaionLLC/Airclone/releases/latest';

/// The console's answer to `rclone mount` inside a Flatpak.
///
/// The generic answer points at the toolbar's Mount button, which is the wrong
/// place to send a Flatpak user: inside the sandbox it can only explain that
/// mounting is impossible.
const String kFlatpakMountConsoleHint =
    'In the Flatpak, mounting needs a permission that lets Airclone run commands '
    'outside its sandbox. "Mount as a drive" explains how to grant it; the '
    'AppImage and the tar.gz mount without it.';

/// Whether mounting a remote as a drive can work here.
///
/// Pure and parameterised, like the rest of this file.
///
/// Mounting is FUSE, and FUSE needs `/dev/fuse` plus the privileges to use it.
/// Two shipped builds cannot have that, and both would otherwise offer a button
/// that fails:
///  - the **Mac App Store** build, where the App Sandbox forbids FUSE outright,
///  - a **Flatpak**, UNLESS the user has granted it host command access.
///
/// The Flatpak case is conditional, not a flat no. A mount made inside the
/// sandbox is invisible to every other program, so the Flatpak mounts through a
/// fusermount wrapper that runs on the host (app/linux/packaging/
/// fusermount-wrapper.sh). That needs `org.freedesktop.Flatpak`, which lets the
/// app run any command on the host. The manifest does not request it - Flathub
/// would not accept it, and it is too broad to grant every user silently - so
/// [flatpakHostMount] is whether the user granted it themselves. See
/// state/flatpak_host_access.dart.
///
/// Note what is NOT requested for this: `--device=all`. Exposing /dev/fuse
/// inside the sandbox would still mount into the sandbox's own namespace, where
/// nothing else can see it.
///
/// Nor can anything be mounted on Android or iOS ([mobile]), which give an app no
/// filesystem driver.
///
/// Gating it here means every entry point — the toolbar button, the dialog, and
/// `MountController.mount()` — already honours it, and the build hides the
/// feature instead of failing at run time.
bool mountPossibleFor({
  required bool macAppStore,
  required bool flatpak,
  bool flatpakHostMount = false,
  bool mobile = false,
}) => !mobile && !macAppStore && (!flatpak || flatpakHostMount);

/// Whether serving to the network can work here. Not on a phone, a tablet or a
/// television, which stop an app nobody is looking at, and the Mac App Store
/// build has no permission for it. Pure - unit-tested.
bool servePossibleFor({
  required bool macAppStore,
  required bool mobile,
  bool subprocessAllowed = true,
}) => !macAppStore && !mobile && subprocessAllowed;

/// Whether a live QR scan is possible here, for importing a config by camera.
///
/// Pure and parameterised so the rule is unit-testable off-device, like every
/// other policy in this file.
///
/// The scanner is `flutter_zxing`, which reaches a camera through the `camera`
/// plugin: Android and iOS by itself, **macOS** through the copy of
/// `camera_desktop` in `packages/camera_desktop_macos`. That copy leaves out
/// Windows and Linux on purpose (GStreamer), so those two have no camera path
/// at all and keep the file-based flows — not because a PC never has a webcam,
/// but because nothing in the dependency tree can drive one.
///
/// Two deliberate exclusions:
///  - **Android TV**: a television has no camera, and offering a scanner that
///    cannot open is the dead end a TV review fails on.
///  - **A Mac App Store build**: scanning needs
///    `com.apple.security.device.camera`, and under the App Sandbox every
///    entitlement has to be justified to App Review and declared in the privacy
///    label. Adding one is a submission decision rather than a code change, so
///    until it is taken the MAS build keeps the file-based flows. The
///    direct-download macOS build has no sandbox and carries the entitlement.
bool qrCameraScanAvailableFor({
  required bool isAndroid,
  required bool isIOS,
  required bool isMacOS,
  required bool isAndroidTv,
  required bool macAppStore,
}) {
  if (isAndroidTv) return false;
  if (isAndroid || isIOS) return true;
  return isMacOS && !macAppStore;
}

/// Whether this build may `fork`/`exec` a bundled rclone binary.
///
/// Pure and parameterised rather than reading the globals directly, so the
/// policy is unit-testable without a MAS build or an iOS device — the same
/// shape as [resolveEngineMode] in `engine_mode.dart`, which consumes this.
///
/// - **Mac App Store:** forbidden. A sandboxed app may only execute code that
///   was bundled and signed with it, and an `inherit`-sandboxed child cannot
///   receive the security-scoped folder grants the parent holds — so rclone,
///   which does all the local file I/O, would be unable to read the very
///   folders the user just picked.
/// - **iOS:** forbidden outright by the OS; there is no subprocess API at all.
/// - **Everywhere else:** allowed, and still the default engine.
bool subprocessAllowedFor({required bool macAppStore, required bool isIOS}) =>
    !macAppStore && !isIOS;

/// [subprocessAllowedFor] applied to the platform this binary is running on.
bool get subprocessAllowedHere => subprocessAllowedFor(
  macAppStore: kMacAppStoreBuild,
  isIOS: HostPlatform.isIOS,
);

/// Whether this build must keep its rclone config in APP-PRIVATE storage, at a
/// path we choose explicitly, rather than letting rclone resolve its own default.
///
/// Note what this is NOT about: under the macOS App Sandbox `$HOME` is already
/// redirected into the app's container, so rclone's default
/// `$HOME/.config/rclone/rclone.conf` is perfectly writable there. Nothing is
/// blocked. The reason to be explicit is that several features need to *locate*
/// the active config file, and the way they do it today is
/// `Process.run(rclone, ['config', 'file'])` - a subprocess, which a sandboxed
/// or iOS build cannot spawn. Without an explicit path, config backup, restore
/// and "export exact copy" all fail with "Couldn't locate the config" on a build
/// that is otherwise working fine.
///
/// - **Android** already does this, for a stronger reason: its sandbox genuinely
///   has nowhere else the engine may read a config from.
/// - **Mac App Store / iOS** join it, so the path is known without spawning.
/// - **Desktop** keeps rclone's own default, so Airclone and the `rclone` CLI
///   share one config - which is the whole point on a machine that has both.
bool configMustBeAppPrivateFor({
  required bool isAndroid,
  required bool macAppStore,
  required bool isIOS,
}) => isAndroid || macAppStore || isIOS;

/// [configMustBeAppPrivateFor] applied to the platform this binary is running on.
bool get configMustBeAppPrivateHere => configMustBeAppPrivateFor(
  isAndroid: HostPlatform.isAndroid,
  macAppStore: kMacAppStoreBuild,
  isIOS: HostPlatform.isIOS,
);

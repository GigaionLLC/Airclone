import 'dart:io';

import '../state/display_name.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../rclone/rclone_engine.dart';
import '../rclone/engine_versions.dart';
import '../rclone/rclone_version.dart';
import '../state/advanced_mode.dart';
import '../state/android_native.dart';
import '../state/app_info.dart';
import '../state/biometric_unlock.dart';
import '../state/build_kind.dart';
import '../state/cache_crypto.dart';
import '../state/close_to_tray.dart';
import '../state/config_password_vault.dart';
import '../state/config_transfer_controller.dart';
import '../state/diagnostics.dart';
import '../update/self_update_target.dart';
import '../update/update_controller.dart';
import '../state/download_settings.dart';
import '../state/build_flavor.dart';
import '../state/engine_controller.dart';
import '../state/engine_flags.dart';
import '../state/engine_mode.dart';
import '../state/external_config_backup.dart';
import '../state/host_platform.dart';
import '../state/in_browser.dart';
import '../state/folder_sizes.dart';
import '../state/ios_background.dart';
import '../state/install_source.dart';
import '../state/interface_scale.dart';
import '../state/jobs_controller.dart';
import '../state/local_locations.dart';
import '../state/open_external.dart';
import '../state/native_actions_policy.dart';
import '../state/recent_locations.dart';
import '../rclone/models/mount_options.dart';
import '../state/mount_defaults.dart';
import '../state/mount_policy.dart';
import '../state/remotes_provider.dart';
import '../state/settings_controller.dart';
import '../state/app_layout.dart';
import '../state/device_form.dart';
import '../state/look_intro.dart';
import '../state/look_preview.dart';
import '../state/tray_controller.dart';
import '../state/title_bar.dart';
import '../state/window_backdrop.dart';
import '../assistant/host.dart' show assistantPossibleHere;
import 'about_section.dart';
import 'assistant_section.dart';
import 'beta_engine_section.dart';
import 'commands/file_actions.dart' show revealInFiles;
import 'config_encryption_dialog.dart';
import 'config_export_dialog.dart';
import 'format.dart';
import '../state/transfers_list.dart';
import 'photo_backup_section.dart';
import 'tray_settings_section.dart';
import 'config_import_dialog.dart';
import 'dialog_body.dart';
import 'layouts/layout_spec.dart';
import 'engine_restart_dialog.dart';
import 'external_backup_dialogs.dart';
import 'media_capabilities_dialog.dart';
import 'mount_options_editor.dart';
import 'offline_qr_dialog.dart';
import 'remove_all_remotes.dart';
import 'scan_from_desktop_sheet.dart';
import 'tasks_panel.dart';
import 'theme/tokens.dart';
import 'thumbnail_settings.dart';
import 'webui_section.dart';
import 'look_intro.dart';
import 'mount_panel.dart';

/// Opens the app settings dialog (theme, engine path override, update check).
/// With [engine], scrolls to the Engine section.
Future<void> showSettingsDialog(BuildContext context, {bool engine = false}) =>
    showDialog(
      context: context,
      builder: (_) => SettingsDialog(focusEngine: engine),
    );

/// Closes the dialog on top (such as Add a cloud) and opens Settings at
/// Engine.
void openSettingsAtEngine(BuildContext context) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final host = navigator.context;
  if (navigator.canPop()) navigator.pop();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (host.mounted) showSettingsDialog(host, engine: true);
  });
}

/// Settings panel shown as a centered desktop dialog. Lives entirely off
/// [settingsControllerProvider] plus the app-info providers.
class SettingsDialog extends ConsumerStatefulWidget {
  const SettingsDialog({super.key, this.focusEngine = false});

  /// Scroll to Settings > Engine when opened.
  final bool focusEngine;

  @override
  ConsumerState<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<SettingsDialog> {
  final _engineKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.focusEngine) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealEngine());
    }
  }

  Future<void> _revealEngine() async {
    for (var i = 0; i < 4 && mounted; i++) {
      final context = _engineKey.currentContext;
      if (context != null && context.mounted) {
        await Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 150),
          alignment: 0.05,
        );
        return;
      }
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Dialog(
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 480,
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(Space.x5),
            child: SettingsContent(engineSectionKey: _engineKey),
          ),
        ),
      ),
    );
  }
}

/// The settings sections themselves — shared between the desktop dialog and
/// the phone shell's full-screen Settings tab. Sections that only make sense
/// with a desktop window/engine (backdrop, rclone path override) hide
/// themselves on mobile.
class SettingsContent extends ConsumerWidget {
  const SettingsContent({
    super.key,
    this.embedded = false,
    this.engineSectionKey,
  });

  /// True when shown as a plain screen (phone Settings tab) rather than a
  /// dismissable dialog.
  final bool embedded;

  /// Anchor for opening Settings at the Engine section.
  final Key? engineSectionKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final advanced = ref.watch(advancedModeProvider);
    final desktop =
        HostPlatform.isWindows || HostPlatform.isMacOS || HostPlatform.isLinux;
    // Only an engine that Airclone starts itself takes them: not the one inside
    // the app (iOS, the Mac App Store), nor the host's, seen from a browser.
    final engineChoice = ref.watch(engineChoiceAllowedProvider);
    final libraryAvailable = ref.watch(inProcessLibraryAvailableProvider);
    final showKindChoice = engineKindChoiceShownFor(
      subprocessAllowed: subprocessAllowedHere,
      libraryAvailable: libraryAvailable,
    );
    final engineFlags =
        advanced && !HostPlatform.isWeb && subprocessAllowedHere;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Header(showClose: !embedded),
        const SizedBox(height: Space.x4),
        // Deprecated and hidden: Advanced mode is always on.
        if (ref.watch(advancedModeSwitchProvider)) ...[
          _ModeSection(),
          const SizedBox(height: Space.x5),
        ],
        const _GroupHeader('Appearance'),
        const LayoutSettingsSection(),
        const SizedBox(height: Space.x4),
        _ThemeSection(),
        if (desktop) ...[
          const SizedBox(height: Space.x4),
          const _FolderSizeSettings(),
        ],
        // The rows of the layout in use.
        const SizedBox(height: Space.x4),
        ...layoutSpec(ref.watch(chosenLayoutProvider)).settings,
        if (desktop) _InterfaceSizeSection(),
        if (desktop) ...[const SizedBox(height: Space.x4), _BackdropSection()],
        const SizedBox(height: Space.x5),
        const _GroupHeader('Thumbnails and previews'),
        const ThumbnailSettingsSection(),
        // Tray (#54): close-to-tray and the sign-in launch. Desktop only.
        if (desktop) ...[
          const SizedBox(height: Space.x5),
          const _GroupHeader('Tray'),
          const TraySettingsSection(),
        ],
        if (desktop || advanced || HostPlatform.isIOS) ...[
          const SizedBox(height: Space.x5),
          const _GroupHeader('Transfers'),
          const _OpenTransfersRow(),
          if (HostPlatform.isIOS) const _IosKeepScreenOnRow(),
          // Desktop only: Android's directory picker returns SAF content://
          // URIs, which can't be a default download folder for the engine.
          if (desktop) _DownloadsSection(),
          if (advanced) ...[
            if (desktop) const SizedBox(height: Space.x4),
            _ConcurrencySection(),
          ],
        ],
        // Automation: NOT advanced-gated, on purpose. Scheduling shipped several
        // releases ago and was effectively invisible - behind advanced mode,
        // behind a 700dp shell, and behind an arranged two-pane layout. This is
        // the surface that says it exists and what it means on this platform.
        const SizedBox(height: Space.x5),
        const _GroupHeader('Automation'),
        const _SectionLabel(
          'Scheduled tasks',
          help: 'Saved transfers that run by themselves.',
        ),
        const AutomationSettingsSection(),
        // Android: photo backup + the background-execution constraints. Renders
        // nothing elsewhere (the widget gates itself), so no platform branch.
        if (HostPlatform.isAndroid) ...[
          const SizedBox(height: Space.x4),
          const PhotoBackupSection(),
        ],
        // Remote access: the Web UI. Desktop only (a phone is not the machine
        // you point a browser at) and NOT advanced-gated — the thing an
        // operator most needs to see is who can currently reach it.
        if (desktop) ...[
          const SizedBox(height: Space.x5),
          const _GroupHeader('Remote access'),
          const WebUiSection(),
        ],
        // Assistant access: desktop only, never the Mac App Store build,
        // phones, TV or a browser. Not gated on Advanced mode.
        if (assistantPossibleHere) ...[
          const SizedBox(height: Space.x5),
          const _GroupHeader('Assistant access'),
          const AssistantSection(),
        ],
        // A phone has the version choice only where the build came with older
        // engines, and it needs no Advanced mode.
        if (desktop || engineFlags || engineChoice) ...[
          const SizedBox(height: Space.x5),
          KeyedSubtree(
            key: engineSectionKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _GroupHeader('Engine'),
                if (desktop) ...[
                  if (showKindChoice) ...[
                    _EngineModeSection(),
                    const SizedBox(height: Space.x4),
                  ],
                  if (subprocessAllowedHere) ...[
                    _RclonePathSection(),
                    const SizedBox(height: Space.x4),
                  ],
                  _EngineVersionSection(),
                ],
                if (!desktop && engineChoice) _EngineVersionSection(),
                if (engineFlags) ...[
                  if (desktop || engineChoice) const SizedBox(height: Space.x4),
                  _EngineFlagsSection(),
                ],
              ],
            ),
          ),
        ],
        // Security: OS-vault release of the encrypted-config password. The vault
        // opt-in ("Remember config password") works on every platform's keystore;
        // biometric RELEASE is phone-first — its row hides itself where the device
        // has no enrolled fingerprint/face (desktop today, until local_auth_windows
        // lands). Shown on all platforms so mobile — the whole point of biometric
        // unlock — can reach both toggles.
        const SizedBox(height: Space.x5),
        const _GroupHeader('Security'),
        _RememberPasswordSection(),
        _BiometricUnlockSection(),
        // Opt-IN: the default is that nothing is remembered, and someone who
        // wants a trail can go and ask for one.
        if (advanced) ...[const SizedBox(height: Space.x4), _RecentsSection()],
        // Config: visible on every platform (mobile is read-only — the path
        // picker/switch is desktop-only, but everyone sees where their remotes
        // live, whether it's encrypted, and how many are configured).
        const SizedBox(height: Space.x5),
        const _GroupHeader('Config'),
        const _ConfigSection(),
        // Mounts: only where mounting exists at all. mountEnabledProvider is
        // false on a Mac App Store build (FUSE is impossible under the App
        // Sandbox), and there is nothing to configure on a platform that cannot
        // mount, so the whole group hides rather than offering dead controls.
        if (desktop && ref.watch(mountEnabledProvider)) ...[
          const SizedBox(height: Space.x5),
          const _GroupHeader('Mounts'),
          const _MountDefaultsSection(),
        ] else if (desktop && kRunningInFlatpak) ...[
          // A Flatpak cannot mount, and the group used to simply vanish. That is
          // the one outcome worse than a dead control: somebody who reads that
          // Airclone mounts drives, opens Settings to find where, and finds
          // nothing, reasonably concludes Airclone is broken. The limit is the
          // PACKAGE's, and this says so where they are already looking.
          //
          // Also in the simple mode, unlike the Mount button.
          const SizedBox(height: Space.x5),
          const _GroupHeader('Mounts'),
          const _FlatpakMountNotice(),
        ],
        const SizedBox(height: Space.x5),
        const _GroupHeader('Storage & updates'),
        // A browser has no folder to keep copies in.
        if (!HostPlatform.isWeb) ...[
          _CacheSection(),
          const SizedBox(height: Space.x4),
        ],
        _UpdatesSection(),
        // Diagnostics last: it exists to be found AFTER something has gone
        // wrong, and it is the only supported way to get evidence out of the
        // app (Airclone sends no telemetry — see state/diagnostics.dart).
        const SizedBox(height: Space.x5),
        const _GroupHeader('Diagnostics'),
        const _DiagnosticsSection(),
        const SizedBox(height: Space.x5),
        const _GroupHeader('About'),
        const AboutSection(),
      ],
    );
  }
}

/// A small all-caps label that groups the settings sections below it.
/// Settings → Mounts: what a NEW mount starts from.
///
/// The same [MountOptionsEditor] the mount dialog uses, bound to the persisted
/// defaults instead of to one mount's transient copy. Sharing the widget is the
/// point: two editors would eventually disagree about what an option is called
/// or which values it offers.
///
/// The subtitle is not decoration. rclone fixes a VFS's options AT MOUNT TIME
/// and exposes no RC to change them afterwards, so editing here genuinely does
/// nothing to a drive that is already mounted — better to say so than to let a
/// user conclude the setting is broken.
class _MountDefaultsSection extends ConsumerWidget {
  const _MountDefaultsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final defaults = ref.watch(mountDefaultsProvider);
    final atShipped = defaults == MountOptions.defaults;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Defaults for new mounts',
                style: TextStyle(
                  color: c.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (!atShipped)
              TextButton(
                onPressed: () =>
                    ref.read(mountDefaultsProvider.notifier).reset(),
                style: TextButton.styleFrom(
                  foregroundColor: c.primary,
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: Space.x2),
                ),
                child: const Text('Restore recommended'),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Changing these does not affect a mount that is already running - '
          'unmount and mount it again to apply them.',
          style: TextStyle(color: c.textFaint, fontSize: 11),
        ),
        const SizedBox(height: Space.x3),
        MountOptionsEditor(
          value: defaults,
          onChanged: (v) => ref.read(mountDefaultsProvider.notifier).set(v),
        ),
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x3),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          color: c.textFaint,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

/// Deprecated and hidden, see [advancedModeSwitchProvider]: the easy vs
/// advanced mode toggle, pinned at the top of Settings as a prominent
/// card so power-user features (Sync, filters, dry-run, saved + scheduled
/// tasks) are easy to discover and switch on.
class _ModeSection extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final advanced = ref.watch(advancedModeProvider);
    return Container(
      padding: const EdgeInsets.all(Space.x3),
      decoration: BoxDecoration(
        color: advanced ? c.primary.withValues(alpha: 0.08) : c.surfaceSunken,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(
          color: advanced ? c.primary.withValues(alpha: 0.40) : c.border,
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.tune, size: 20, color: advanced ? c.primary : c.textMuted),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Advanced mode',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Power-user features: Sync, include/exclude/filter, dry-run, '
                  'and saved + scheduled tasks.',
                  style: TextStyle(color: c.textFaint, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.x2),
          Switch(
            value: advanced,
            onChanged: ref.read(advancedModeProvider.notifier).set,
          ),
        ],
      ),
    );
  }
}

/// Where downloads go: a remembered default folder + an "always ask" toggle.
class _DownloadsSection extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final dir = ref.watch(downloadDirProvider);
    final always = ref.watch(downloadAlwaysPromptProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel(
          'Downloads',
          help: 'Where downloaded files are saved.',
        ),
        Row(
          children: [
            Icon(Icons.folder_outlined, size: 16, color: c.textMuted),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Text(
                dir ?? 'Ask each time (no default set)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: dir == null ? c.textFaint : c.textMuted,
                  fontSize: 13,
                ),
              ),
            ),
            TextButton(
              onPressed: () => pickDownloadDir(ref),
              child: const Text('Change'),
            ),
            if (dir != null)
              IconButton(
                onPressed: () =>
                    ref.read(downloadDirProvider.notifier).set(null),
                icon: const Icon(Icons.close, size: 16),
                tooltip: 'Clear default',
                color: c.textFaint,
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: Space.x1),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Always ask where to save',
                    style: TextStyle(color: c.text, fontSize: 13),
                  ),
                  Text(
                    'Prompt for a folder on every download.',
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                ],
              ),
            ),
            Switch(
              value: always,
              onChanged: ref.read(downloadAlwaysPromptProvider.notifier).set,
            ),
          ],
        ),
      ],
    );
  }
}

/// The copies of files that were previewed or opened: size and clear.
class _CacheSection extends ConsumerStatefulWidget {
  @override
  ConsumerState<_CacheSection> createState() => _CacheSectionState();
}

class _CacheSectionState extends ConsumerState<_CacheSection> {
  int? _size;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _refreshSize();
  }

  Future<void> _refreshSize() async {
    final s = await copyCacheSize();
    if (mounted) setState(() => _size = s);
  }

  Future<void> _clear() async {
    setState(() => _clearing = true);
    await clearCopyCache();
    if (!mounted) return;
    setState(() => _clearing = false);
    _refreshSize();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel(
          'Cache',
          help:
              'Copies of files you previewed or opened in another app. They are '
              'trimmed on their own; Clear cache empties it now. Stored '
              'thumbnails are under Thumbnails and previews.',
        ),
        _LineAndButton(
          icon: Icons.image_outlined,
          line: _size == null
              ? 'Calculating…'
              : 'On disk: ${humanSize(_size!)}',
          button: TextButton(
            onPressed: _clearing ? null : _clear,
            child: Text(_clearing ? 'Clearing…' : 'Clear cache'),
          ),
        ),
      ],
    );
  }
}

/// Best-effort guess of rclone's default config location on this OS, WITHOUT
/// shelling out — just the conventional path derived from the environment, for
/// DISPLAY in the Config section. Null when the environment doesn't reveal a
/// home/appdata dir (the section then shows "rclone default"). The engine still
/// lets rclone resolve its own default at spawn time; this never drives config.
String? conventionalRcloneConfigPath() {
  if (HostPlatform.isWindows) {
    final appData = HostPlatform.environment['APPDATA'];
    if (appData == null || appData.isEmpty) return null;
    return '${appData.replaceAll(r'\', '/')}/rclone/rclone.conf';
  }
  // POSIX: XDG override wins, else ~/.config/rclone/rclone.conf (rclone's default).
  final xdg = HostPlatform.environment['XDG_CONFIG_HOME'];
  if (xdg != null && xdg.isNotEmpty) return '$xdg/rclone/rclone.conf';
  final home = HostPlatform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    return '$home/.config/rclone/rclone.conf';
  }
  return null;
}

/// The Config section: where the active rclone config lives, whether it's
/// encrypted, how many remotes it holds, and (desktop) actions to point Airclone
/// at a different config file or return to rclone's default. Mobile renders the
/// same status read-only — the app-private config there isn't user-relocatable.
///
/// Switching runs a pre-flight validation: a plaintext pick must parse via
/// `rclone config dump` before we persist + restart; an *encrypted* pick is
/// allowed through (it gates on the launch password) since a non-interactive
/// dump would fail it for the wrong reason.
class _ConfigSection extends ConsumerStatefulWidget {
  const _ConfigSection();

  @override
  ConsumerState<_ConfigSection> createState() => _ConfigSectionState();
}

class _ConfigSectionState extends ConsumerState<_ConfigSection> {
  /// The resolved path shown in the row (override / Android app-private / the
  /// conventional desktop default). Null once resolved means "rclone default"
  /// (no override and no discoverable conventional path).
  String? _activePath;
  bool _resolved = false;
  bool _switching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _resolvePath();
  }

  /// Resolves the display path off the same [resolveConfigPath] the engine uses,
  /// falling back to the conventional default for display only.
  Future<void> _resolvePath() async {
    final override = ref.read(settingsControllerProvider).configPathOverride;
    // Confined platforms (Android, Mac App Store, iOS) keep the config in
    // app-private storage, so the conventional $HOME path below would be a
    // confident lie there.
    String? appPrivatePath;
    if (configMustBeAppPrivateHere) {
      try {
        final support = await getApplicationSupportDirectory();
        appPrivatePath = '${support.path}/rclone.conf';
      } catch (_) {
        /* leave null → "rclone default" */
      }
    }
    final resolved =
        resolveConfigPath(
          appPrivateOnly: configMustBeAppPrivateHere,
          appPrivateConfigPath: appPrivatePath,
          override: override,
        ) ??
        conventionalRcloneConfigPath();
    if (mounted) {
      setState(() {
        _activePath = resolved;
        _resolved = true;
      });
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _switching = false;
      _error = message;
    });
  }

  /// Runs `rclone config dump --config <picked>` and reports whether it loaded.
  /// Process.run returns a result even on a non-zero exit (no throw), so the
  /// catch only fires on the short timeout or a spawn failure — both "couldn't
  /// validate" → block the switch.
  Future<bool> _validatesAsConfig(String rclone, String configPath) async {
    try {
      final res = await Process.run(
        rclone,
        configDumpArgs(configPath),
      ).timeout(const Duration(seconds: 10));
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<void> _useDifferentConfig() async {
    // Grab the messenger before any await so the post-switch confirmation never
    // touches a possibly-unmounted context.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final file = await openFile(confirmButtonText: 'Use this config');
    if (file == null || !mounted) return;
    final picked = file.path;
    setState(() {
      _switching = true;
      _error = null;
    });
    try {
      final rclone = await ref
          .read(engineControllerProvider.notifier)
          .program();
      if (rclone == null) {
        _fail('The rclone engine was not found — set its path above first.');
        return;
      }
      // Encrypted picks are allowed and gate on launch; detect encryption from
      // the file header (out-of-band) and skip the dump probe for them.
      final encrypted = await RcloneEngine.isConfigEncrypted(
        rclone,
        configPath: picked,
      );
      if (!encrypted && !await _validatesAsConfig(rclone, picked)) {
        _fail('Not a valid rclone config (or wrong password).');
        return;
      }
      await ref
          .read(settingsControllerProvider.notifier)
          .setConfigPathOverride(picked);
      // A config-file change re-runs the encryption gate against the NEW file
      // (switchConfigAndStart), so an encrypted pick reaches the password gate
      // instead of spawning with the previous config's password.
      await ref.read(engineControllerProvider.notifier).switchConfigAndStart();
      if (!mounted) return;
      // Report the ACTUAL outcome — the engine parks failures in a phase rather
      // than throwing, so a locked/dead engine must not read as success. On
      // needsPassword the EngineGate shows its own prompt (behind this dialog),
      // so just point the user there.
      final phase = ref.read(engineControllerProvider).phase;
      final failed =
          phase != EnginePhase.ready && phase != EnginePhase.needsPassword;
      setState(() {
        _switching = false;
        _error = failed
            ? 'The engine could not start with the selected config.'
            : null;
      });
      await _resolvePath();
      if (phase == EnginePhase.ready) {
        messenger?.showSnackBar(
          const SnackBar(content: Text('Switched to the selected config.')),
        );
      } else if (phase == EnginePhase.needsPassword) {
        messenger?.showSnackBar(
          const SnackBar(
            content: Text("Enter the config's password to finish switching."),
          ),
        );
      }
    } catch (_) {
      _fail('Not a valid rclone config (or wrong password).');
    }
  }

  Future<void> _backToDefault() async {
    setState(() {
      _switching = true;
      _error = null;
    });
    await ref
        .read(settingsControllerProvider.notifier)
        .setConfigPathOverride(null);
    // Re-gate against the (plaintext) default: switchConfigAndStart clears the
    // stale password so the cache key + "Encrypted" badge don't stay bound to
    // the just-abandoned encrypted override.
    await ref.read(engineControllerProvider.notifier).switchConfigAndStart();
    if (!mounted) return;
    setState(() => _switching = false);
    await _resolvePath();
  }

  Future<void> _openFolder() async {
    final p = _activePath;
    if (p == null) return;
    await revealInFiles(context, ref, p);
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final desktop =
        HostPlatform.isWindows || HostPlatform.isMacOS || HostPlatform.isLinux;
    // Re-resolve the display path whenever the persisted override changes — the
    // async first load, or a switch/back-to-default from another Settings view.
    ref.listen(settingsControllerProvider.select((s) => s.configPathOverride), (
      _,
      _,
    ) {
      _resolvePath();
    });
    final hasOverride =
        ref.watch(
          settingsControllerProvider.select((s) => s.configPathOverride),
        ) !=
        null;
    // "Encrypted?" reads the live engine state: the held config password is
    // non-null only for an unlocked encrypted config (unencrypted → null).
    final encrypted = ref.watch(cachePassphraseProvider) != null;
    // Remote count is the remotes list length (includes the synthetic local peer
    // on desktop), or null while the engine hasn't answered config/dump yet.
    final remotes = ref.watch(remotesProvider).valueOrNull;
    final count = remotes == null ? null : savedOnly(remotes).length;
    // Neither the number nor whether it is encrypted is known before that.
    final ready = ref.watch(engineControllerProvider.select((e) => e.isReady));
    final note = ref.watch(cloudsNoteProvider);
    final countLabel = count == null || !ready
        ? 'counting remotes…'
        : (count == 1 ? '1 remote' : '$count remotes');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionLabel(
          'Config location',
          help: desktop
              ? 'Where your remotes are stored. Point Airclone at a different '
                    'rclone config file, or return to the default.'
              : 'Where your remotes are stored on this device.',
        ),
        Row(
          children: [
            Icon(Icons.description_outlined, size: 16, color: c.textMuted),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Text(
                _resolved ? (_activePath ?? 'rclone default') : 'Locating…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _activePath == null ? c.textFaint : c.textMuted,
                  fontSize: 13,
                ),
              ),
            ),
            if (hasOverride) ...[
              const SizedBox(width: Space.x2),
              _CustomBadge(),
            ],
            if (desktop && _activePath != null)
              IconButton(
                onPressed: _openFolder,
                icon: const Icon(Icons.folder_open, size: 16),
                tooltip: 'Open containing folder',
                color: c.textMuted,
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: Space.x1),
        Row(
          children: [
            Icon(
              encrypted ? Icons.lock_outline : Icons.lock_open_outlined,
              size: 14,
              color: c.textFaint,
            ),
            const SizedBox(width: Space.x2),
            Flexible(
              child: Text(
                note ??
                    (ready
                        ? '${encrypted ? 'Encrypted' : 'Not encrypted'}  ·  '
                              '$countLabel'
                        : countLabel),
                style: TextStyle(color: c.textFaint, fontSize: 12),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.x2),
          Text(_error!, style: TextStyle(color: c.error, fontSize: 12)),
        ],
        // Phones only. The config lives in the app's private sandbox
        // (`/data/user/0/<pkg>/files` on Android, the app container on iOS),
        // which the OS DELETES on uninstall — verified on an Android 15 device:
        // uninstall + reinstall leaves no `files/` directory at all. Airclone
        // also sets `allowBackup=false` on purpose, so the config never rides
        // along in an ADB or cloud backup where it could be read off-device.
        // On desktop the config sits outside the app in rclone's own directory
        // and survives reinstalling, except one that the Microsoft Store version
        // made: Windows deletes it with the app. The guide says to export it
        // first ("Before you uninstall on a computer").
        //
        // [_ExternalBackupSection] is the opt-in way out of that, and owns the
        // copy for BOTH states so the two can never contradict each other.
        // Android's own; a browser is not a desktop either.
        if (!desktop && !ref.watch(inBrowserProvider))
          const _ExternalBackupSection(),
        if (desktop) ...[
          const SizedBox(height: Space.x3),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: Space.x2,
                  children: [
                    FilledButton.icon(
                      onPressed: _switching ? null : _useDifferentConfig,
                      icon: const Icon(Icons.folder_open_outlined, size: 16),
                      label: const Text('Use a different config file…'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: c.primary,
                      ),
                    ),
                    if (hasOverride)
                      TextButton(
                        onPressed: _switching ? null : _backToDefault,
                        child: const Text('Back to default'),
                      ),
                  ],
                ),
              ),
              if (_switching)
                const SizedBox(
                  height: 14,
                  width: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          // Native rclone config encryption (encrypt / change-password / remove).
          // Desktop-only: the underlying `rclone config encryption` CLI needs a
          // binary the in-process engine doesn't have.
          const ConfigEncryptionControls(),
        ],
        // Seam for the follow-up config tools (import / export / automatic
        // backups — plan §§2-4); a later agent mounts them here.
        const _ConfigToolsHook(),
      ],
    );
  }
}

/// A small "Custom" pill shown beside the path when a config override is active,
/// so it reads distinctly from the rclone default.
class _CustomBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.x2, vertical: 1),
      decoration: BoxDecoration(
        color: c.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      child: Text(
        'Custom',
        style: TextStyle(
          color: c.primary,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// The config tools mounted beneath the location + status block (plan §§3-4):
/// Import… / Export… wizards, plus a "Restore a backup…" row over the always-on
/// automatic backups (plan §2). Every mutating path here snapshots the active
/// config first (via [ConfigTransferController]) so a bad import/restore is one
/// tap away from undo.
class _ConfigToolsHook extends ConsumerStatefulWidget {
  const _ConfigToolsHook();

  @override
  ConsumerState<_ConfigToolsHook> createState() => _ConfigToolsHookState();
}

class _ConfigToolsHookState extends ConsumerState<_ConfigToolsHook> {
  bool _showBackups = false;
  Future<List<File>>? _backups;
  bool _restoring = false;
  String? _message;

  void _toggleBackups() {
    setState(() {
      _showBackups = !_showBackups;
      // Load lazily the first time the row is opened (and refresh on re-open).
      if (_showBackups) {
        _backups = ref.read(configTransferControllerProvider).listBackups();
      }
    });
  }

  Future<void> _restore(File f) async {
    final c = AircloneTheme.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        backgroundColor: c.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        title: Text(
          'Restore this backup?',
          style: TextStyle(
            color: c.text,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: DialogBody(
          width: 420,
          child: Text(
            'This overwrites your active rclone config with '
            '${_backupLabel(f.path)} and restarts the engine. Your current '
            'config is snapshotted first, so this is reversible.',
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(
          Space.x4,
          0,
          Space.x4,
          Space.x4,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TextStyle(color: c.textMuted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: c.error,
              foregroundColor: c.onPrimary,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _restoring = true;
      _message = null;
    });
    try {
      await ref.read(configTransferControllerProvider).restoreBackup(f.path);
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _message = 'Restored ${_backupLabel(f.path)} and restarted the engine.';
        // The restore added a safety snapshot of the just-replaced config.
        _backups = ref.read(configTransferControllerProvider).listBackups();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _message = 'Restore failed: $e';
      });
    }
  }

  /// `rclone-YYYYMMDD-HHMMSS[-n].conf` → a readable UTC label; the raw basename
  /// if it doesn't match (a hand-dropped file in the folder).
  static String _backupLabel(String path) {
    final base = path.replaceAll('\\', '/').split('/').last;
    final m = RegExp(
      r'^rclone-(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})(?:-(\d+))?\.conf$',
    ).firstMatch(base);
    if (m == null) return base;
    final dup = m.group(7);
    return '${m.group(1)}-${m.group(2)}-${m.group(3)} '
        '${m.group(4)}:${m.group(5)}:${m.group(6)} UTC'
        '${dup != null ? ' (#$dup)' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final web = ref.watch(inBrowserProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.x4),
        _SectionLabel(
          'Import & export',
          help: web
              ? 'Move your remotes to another device.'
              : 'Move your remotes to another device, or roll back to an '
                    'automatic backup.',
        ),
        // Importing, removing all and restoring first save a backup on the
        // computer that has the config, which a browser cannot do.
        if (web) ...[
          Text(
            'To import a config file, restore a backup or remove all remotes, '
            'use Airclone on the computer that runs this Web UI. With Docker, '
            'see the Docker page of the guide.',
            style: TextStyle(color: c.textMuted, fontSize: 12),
          ),
          const SizedBox(height: Space.x2),
        ],
        // A Wrap (not a Row) so the buttons flow to a second line on a narrow
        // dialog rather than overflowing.
        Wrap(
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            // Four config-transfer actions, the same set on desktop and mobile:
            // a specific config FILE, or the offline "data-in-the-QR" method.
            if (!web)
              OutlinedButton.icon(
                onPressed: () => showConfigImportDialog(context),
                icon: const Icon(Icons.file_download_outlined, size: 16),
                label: const Text('Import File Config'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.text,
                  side: BorderSide(color: c.borderStrong),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            OutlinedButton.icon(
              onPressed: () => showConfigExportDialog(context),
              icon: const Icon(Icons.file_upload_outlined, size: 16),
              label: const Text('Export File Config'),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.text,
                side: BorderSide(color: c.borderStrong),
                visualDensity: VisualDensity.compact,
              ),
            ),
            OutlinedButton.icon(
              // QR import is phone-camera only. A phone scans the QR live; a
              // Wherever a camera can actually be driven — phones, and a Mac,
              // which has a built-in one that the scanner reaches through the
              // camera plugin. Windows and Linux are given no camera plugin and
              // keep the file-based flows; so does a television, which has no
              // camera, and offering it a scanner that cannot open is exactly
              // the dead end a TV review fails on. See qrCameraScanAvailableFor.
              onPressed: () => importConfigByQr(context),
              icon: const Icon(Icons.qr_code_scanner, size: 16),
              label: const Text('Import QR Config'),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.text,
                side: BorderSide(color: c.borderStrong),
                visualDensity: VisualDensity.compact,
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => showOfflineQrDialog(context),
              icon: const Icon(Icons.qr_code_2, size: 16),
              label: const Text('Export QR Config'),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.text,
                side: BorderSide(color: c.borderStrong),
                visualDensity: VisualDensity.compact,
              ),
            ),
            // Danger-styled, and last. It belongs with the config actions
            // because the backup it takes first is what makes starting over
            // recoverable — but it is the only button here that removes
            // anything, so it must not look like its neighbours.
            if (!web)
              OutlinedButton.icon(
                onPressed: () => showRemoveAllRemotesDialog(context, ref),
                icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                label: const Text('Remove all remotes'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.error,
                  side: BorderSide(color: c.error.withValues(alpha: 0.5)),
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
        if (!web) ...[
          const SizedBox(height: Space.x3),
          InkWell(
            onTap: _toggleBackups,
            borderRadius: BorderRadius.circular(Radii.sm),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x1),
              child: Row(
                children: [
                  Icon(
                    _showBackups ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: c.textMuted,
                  ),
                  const SizedBox(width: Space.x1),
                  Flexible(
                    child: Text(
                      'Restore a backup…',
                      style: TextStyle(color: c.textMuted, fontSize: 12),
                    ),
                  ),
                  if (_restoring) ...[
                    const SizedBox(width: Space.x2),
                    const SizedBox(
                      height: 12,
                      width: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_showBackups) _backupsList(c),
        ],
        if (_message != null) ...[
          const SizedBox(height: Space.x2),
          Text(_message!, style: TextStyle(color: c.textFaint, fontSize: 12)),
        ],
      ],
    );
  }

  Widget _backupsList(AircloneColors c) => FutureBuilder<List<File>>(
    future: _backups,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return Padding(
          padding: const EdgeInsets.only(top: Space.x2, left: Space.x5),
          child: Text(
            'Loading…',
            style: TextStyle(color: c.textFaint, fontSize: 12),
          ),
        );
      }
      final files = snap.data ?? const <File>[];
      if (files.isEmpty) {
        return Padding(
          padding: const EdgeInsets.only(top: Space.x2, left: Space.x5),
          child: Text(
            'No backups yet — one is made automatically before an import, '
            'replace, or config switch.',
            style: TextStyle(color: c.textFaint, fontSize: 12),
          ),
        );
      }
      return Column(
        children: [
          for (final f in files)
            Padding(
              padding: const EdgeInsets.only(top: Space.x1, left: Space.x5),
              child: Row(
                children: [
                  Icon(Icons.history, size: 14, color: c.textFaint),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: Text(
                      _backupLabel(f.path),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.textMuted, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: _restoring ? null : () => _restore(f),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Restore'),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _Header extends StatelessWidget {
  const _Header({this.showClose = true});

  /// False when the content is embedded in the phone shell's Settings tab —
  /// there is no dialog route to pop there.
  final bool showClose;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Row(
      children: [
        Icon(Icons.settings_outlined, size: 20, color: c.primary),
        const SizedBox(width: Space.x2),
        Text(
          'Settings',
          style: TextStyle(
            color: c.text,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        if (showClose)
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close, size: 18),
            tooltip: 'Close',
            color: c.textMuted,
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }
}

/// Section title + spacing helper shared by the panels below.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label, {this.help});
  final String label;
  final String? help;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: c.text,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (help != null) ...[
          const SizedBox(height: 2),
          Text(help!, style: TextStyle(color: c.textFaint, fontSize: 11)),
        ],
        const SizedBox(height: Space.x2),
      ],
    );
  }
}

/// Something to read and its button, which goes below it where the two do not fit
/// beside each other: on a phone with large text.
class _LineAndButton extends StatelessWidget {
  const _LineAndButton({
    required this.icon,
    required this.line,
    required this.button,
  });
  final IconData icon;
  final String line;
  final Widget button;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Space.x2,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: c.textMuted),
              const SizedBox(width: Space.x2),
              Flexible(
                child: Text(
                  line,
                  style: TextStyle(color: c.textMuted, fontSize: 13),
                ),
              ),
            ],
          ),
          button,
        ],
      ),
    );
  }
}

/// Desktop engine choice: spawn `rclone rcd` (Binary), embed rclone in-process
/// via librclone (In-process), or Auto (pick per platform + availability).
/// Changing it tears down + restarts the engine ([switchEngineAndStart]). The
/// in-process engine only runs when its library was bundled in this build.
class _EngineModeSection extends ConsumerStatefulWidget {
  @override
  ConsumerState<_EngineModeSection> createState() => _EngineModeSectionState();
}

class _EngineModeSectionState extends ConsumerState<_EngineModeSection> {
  bool _switching = false;

  Future<void> _select(EngineMode mode) async {
    if (_switching) return;
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _switching = true);
    try {
      await ref
          .read(engineControllerProvider.notifier)
          .changeEngineMode(
            mode,
            mayRestart: () async =>
                mounted && await confirmEngineRestart(context, container),
          );
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final mode = ref.watch(
      settingsControllerProvider.select((s) => s.engineMode),
    );
    final libAvailable = ref.watch(inProcessLibraryAvailableProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionLabel(
          'Engine',
          help: libAvailable
              ? 'Binary runs rclone as a separate process; In-process embeds '
                    'rclone inside Airclone (no subprocess). Auto picks for you.'
              : 'Runs rclone as a separate process. The in-process engine was '
                    'not bundled in this build.',
        ),
        SegmentedButton<EngineMode>(
          segments: const [
            ButtonSegment(
              value: EngineMode.auto,
              icon: Icon(Icons.auto_mode_outlined, size: 16),
              label: Text('Auto'),
            ),
            ButtonSegment(
              value: EngineMode.binary,
              icon: Icon(Icons.terminal_outlined, size: 16),
              label: Text('Binary'),
            ),
            ButtonSegment(
              value: EngineMode.inProcess,
              icon: Icon(Icons.memory_outlined, size: 16),
              label: Text('In-process'),
            ),
          ],
          selected: {mode},
          showSelectedIcon: false,
          onSelectionChanged: _switching ? null : (sel) => _select(sel.first),
        ),
        if (_switching) ...[
          const SizedBox(height: Space.x2),
          Text(
            'Restarting engine…',
            style: TextStyle(color: c.textFaint, fontSize: 11),
          ),
        ] else if (!libAvailable && mode == EngineMode.inProcess) ...[
          const SizedBox(height: Space.x2),
          Text(
            'The in-process engine is not available in this build — Airclone '
            'will use the binary engine instead.',
            style: TextStyle(color: c.warning, fontSize: 11),
          ),
        ],
      ],
    );
  }
}

/// The rows of the list above it with pictures: the page everybody sees once.
class _ChooseLookButton extends StatelessWidget {
  const _ChooseLookButton();

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: OutlinedButton.icon(
      onPressed: () => showLookIntro(context, LookIntroReason.settings),
      icon: const Icon(Icons.palette_outlined, size: 16),
      label: const Text('Choose with pictures…'),
    ),
  );
}

class _FolderSizeSettings extends ConsumerWidget {
  const _FolderSizeSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final automatic = ref.watch(automaticFolderSizesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel('Folder sizes on this computer'),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('By themselves')),
            ButtonSegment(value: false, label: Text('When I click')),
          ],
          selected: {automatic ?? true},
          onSelectionChanged: (picked) => ref
              .read(automaticFolderSizesProvider.notifier)
              .set(picked.single),
        ),
      ],
    );
  }
}

class _ThemeSection extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(
      settingsControllerProvider.select((s) => s.themeMode),
    );
    // The words alone fit then. On the smallest phones they shrink a little
    // rather than break in two.
    final large = hasLargeText(context);
    final ctrl = ref.read(settingsControllerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel(
          'Theme',
          help: 'Light, dark, or the same as your system.',
        ),
        SegmentedButton<ThemeMode>(
          segments: [
            ButtonSegment(
              value: ThemeMode.system,
              icon: large
                  ? null
                  : const Icon(Icons.brightness_auto_outlined, size: 16),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('System'),
              ),
            ),
            ButtonSegment(
              value: ThemeMode.light,
              icon: large
                  ? null
                  : const Icon(Icons.light_mode_outlined, size: 16),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Light'),
              ),
            ),
            ButtonSegment(
              value: ThemeMode.dark,
              icon: large
                  ? null
                  : const Icon(Icons.dark_mode_outlined, size: 16),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Dark'),
              ),
            ),
          ],
          selected: {mode},
          showSelectedIcon: false,
          onSelectionChanged: (sel) => ctrl.setThemeMode(sel.first),
        ),
      ],
    );
  }
}

/// Which look the app has: the rows of [kLookRows], as on the page with pictures.
class LayoutSettingsSection extends ConsumerWidget {
  const LayoutSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final form = ref.watch(deviceFormProvider);
    final rows = ref.watch(lookRowsProvider);
    final statusOn = ref.watch(layoutStatusProvider);
    final offered = ref.watch(offeredLooksProvider);
    final now = ref.watch(currentLookProvider);
    final hasExperimental = rows.any(
      (row) => statusOn(row.layout, form) == LayoutStatus.experimental,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel(
          'Layout',
          help: 'How Airclone is arranged, and its colors and shapes.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: _Named(
            'Layout',
            child: DropdownButton<Look>(
              value: now,
              // The names are long for a phone: up to two lines there.
              isExpanded: true,
              itemHeight: null,
              dropdownColor: c.surfaceRaised,
              underline: const SizedBox.shrink(),
              borderRadius: BorderRadius.circular(Radii.md),
              items: [
                for (final row in offered)
                  DropdownMenuItem(
                    value: row.look,
                    child: Text(
                      statusOn(row.layout, form) == LayoutStatus.experimental
                          ? '${row.fullName} - experimental'
                          : row.fullName,
                    ),
                  ),
                // What some people have from before is no row. It stays theirs
                // until they choose one.
                if (!offered.any((row) => row.look == now))
                  DropdownMenuItem(
                    value: now,
                    child: Text(lookName(now, rows: rows)),
                  ),
              ],
              onChanged: (look) {
                if (look != null && look != now) {
                  ref.read(lookPreviewProvider.notifier).use(look);
                }
              },
            ),
          ),
        ),
        const _ChooseLookButton(),
        if (hasExperimental) ...[
          const SizedBox(height: Space.x2),
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Show experimental layouts',
                        style: TextStyle(color: c.text, fontSize: 13),
                      ),
                      Text(
                        'Layouts that are still being tested on this kind of '
                        'device. Turning this off goes back to a finished one.',
                        style: TextStyle(color: c.textFaint, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.x2),
                Switch(
                  value: ref.watch(showExperimentalLayoutsProvider),
                  onChanged: ref
                      .read(showExperimentalLayoutsProvider.notifier)
                      .set,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.x4),
      ],
    );
  }
}

/// Whether a layout with a row in the title bar leaves that to Windows. Not
/// there where that is not a choice.
class TitleBarSettingsRow extends ConsumerWidget {
  const TitleBarSettingsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = layoutSpec(ref.watch(chosenLayoutProvider)).titleBar;
    if (!ref.watch(titleBarSupportedProvider) || look == null) {
      return const SizedBox.shrink();
    }
    final c = AircloneTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x4),
      child: MergeSemantics(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Use the Windows title bar',
                    style: TextStyle(color: c.text, fontSize: 13),
                  ),
                  Text(
                    look.holdsTabs
                        ? 'The tabs then go below the title bar instead of in it.'
                        : 'The toolbar then goes below the title bar instead of in it.',
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.x2),
            Switch(
              value: ref.watch(useWindowsTitleBarProvider),
              onChanged: ref.read(useWindowsTitleBarProvider.notifier).set,
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells a screen reader what a picker without a label of its own is for.
class _Named extends StatelessWidget {
  const _Named(this.name, {required this.child});
  final String name;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(label: name, child: child),
  );
}

/// Airclone's own zoom (issue #32), on top of the OS's display scale. Desktop
/// only: phones follow the system display size, the browser has its own zoom.
class _InterfaceSizeSection extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final scale = ref.watch(interfaceScaleProvider);
    final fromEnv = interfaceScaleFromEnvironment();
    // The saved value is always one of these, but AIRCLONE_SCALE can be any
    // number in range: show it as its own entry rather than a wrong one.
    final options = {...kInterfaceScales, scale}.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel(
          'Interface size',
          help:
              'Makes everything in Airclone larger or smaller, on top of your '
              "display's own scaling. The mouse pointer and other apps are not "
              'affected.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: DropdownButton<double>(
            key: const ValueKey('interface-size'),
            value: scale,
            dropdownColor: c.surfaceRaised,
            underline: const SizedBox.shrink(),
            borderRadius: BorderRadius.circular(Radii.md),
            items: [
              for (final s in options)
                DropdownMenuItem(
                  value: s,
                  child: Text('${(s * 100).round()}%'),
                ),
            ],
            onChanged: (v) {
              if (v != null) ref.read(interfaceScaleProvider.notifier).set(v);
            },
          ),
        ),
        if (fromEnv)
          Padding(
            padding: const EdgeInsets.only(top: Space.x1),
            child: Text(
              '$kInterfaceScaleEnv is set, so Airclone starts at that size '
              'every time. A change here lasts until you close it.',
              style: TextStyle(color: c.textMuted, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

class _BackdropSection extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final backdrop = ref.watch(windowBackdropProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel(
          'Window background',
          help:
              'Translucent materials need OS support (Mica is Windows 11). '
              'Falls back to a normal window where unavailable.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: DropdownButton<WindowBackdrop>(
            value: backdrop,
            dropdownColor: c.surfaceRaised,
            underline: const SizedBox.shrink(),
            borderRadius: BorderRadius.circular(Radii.md),
            items: [
              for (final b in WindowBackdrop.values)
                DropdownMenuItem(value: b, child: Text(b.label)),
            ],
            onChanged: (v) {
              if (v != null) {
                ref.read(windowBackdropProvider.notifier).set(v);
              }
            },
          ),
        ),
        if (backdrop == WindowBackdrop.mica ||
            backdrop == WindowBackdrop.acrylic) ...[
          const SizedBox(height: 2),
          Text(
            layoutSpec(ref.watch(chosenLayoutProvider)).isSolid
                ? 'The ${ref.watch(chosenLayoutProvider).label} layout is '
                      'solid, so this does not show there yet.'
                : 'Tip: the effect shows behind the app. Some surfaces stay '
                      'solid for readability.',
            style: TextStyle(color: c.textFaint, fontSize: 11),
          ),
        ],
      ],
    );
  }
}

class _RclonePathSection extends ConsumerStatefulWidget {
  @override
  ConsumerState<_RclonePathSection> createState() => _RclonePathSectionState();
}

class _RclonePathSectionState extends ConsumerState<_RclonePathSection> {
  late final TextEditingController _c = TextEditingController(
    text: ref.read(settingsControllerProvider).rclonePathOverride,
  );
  bool _dirty = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    if (_busy || !_dirty) return;
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    var used = false;
    try {
      used = await container
          .read(engineControllerProvider.notifier)
          .useProgram(
            _c.text,
            mayRestart: () async =>
                mounted && await confirmEngineRestart(context, container),
          );
    } on EngineProgramError catch (e) {
      error = e.message;
    } catch (_) {
      error = 'That did not work. Please try again.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      if (used) {
        _dirty = false;
        _c.text = container.read(settingsControllerProvider).rclonePathOverride;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    // Reflect the async-loaded value until the user starts editing.
    ref.listen(settingsControllerProvider.select((s) => s.rclonePathOverride), (
      prev,
      next,
    ) {
      if (!_dirty && next != _c.text) _c.text = next;
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel(
          'rclone engine path',
          help:
              'Optional. Leave blank to let Airclone locate rclone for you. '
              'The engine restarts to use another one.',
        ),
        TextField(
          controller: _c,
          enabled: !_busy,
          decoration: InputDecoration(
            isDense: true,
            hintText: r'e.g. C:\Tools\rclone.exe',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.md),
            ),
          ),
          onChanged: (_) {
            if (!_dirty || _error != null) {
              setState(() {
                _dirty = true;
                _error = null;
              });
            }
          },
          onSubmitted: (_) => _apply(),
        ),
        if (_error case final error?) ...[
          const SizedBox(height: Space.x2),
          Text(error, style: TextStyle(color: c.error, fontSize: 12)),
        ],
        const SizedBox(height: Space.x2),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _dirty && !_busy ? _apply : null,
            icon: const Icon(Icons.restart_alt, size: 16),
            label: const Text('Apply path'),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              backgroundColor: c.primary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Desktop: shows the running rclone engine version with a "check for updates"
/// affordance that can download + hot-swap a newer verified engine build.
/// Mirrors the app-updates section's visual pattern but drives the engine via
/// [EngineController.updateEngine] (Android bundles its engine — desktop-gated).
class _EngineVersionSection extends ConsumerStatefulWidget {
  @override
  ConsumerState<_EngineVersionSection> createState() =>
      _EngineVersionSectionState();
}

class _EngineVersionSectionState extends ConsumerState<_EngineVersionSection> {
  // Idle when all flags are false and both strings are null. The check/update
  // lifecycle is tracked with these so feedback renders inline, matching the
  // Engine-flags "Apply & restart" and app "Check for updates" patterns.
  bool _checking = false;
  bool _updating = false;
  String? _latest; // latest tag resolved by the last successful check
  String? _error; // friendly message when a check/update failed
  bool _updated = false; // success confirmation after a hot-swap
  bool _bundled =
      false; // Store-managed (MSIX) build — engine updates with the app, no in-app update

  @override
  void initState() {
    super.initState();
    // The packaged Store (MSIX) build must not offer an in-app engine download —
    // it updates only when the app itself updates. Every build now bundles the
    // engine, so the signal is "am I the packaged Store build?" ([isStoreManaged]),
    // not merely "is a binary beside the app?". Resolved once (sync, cached).
    // An Android engine only ever comes with the app.
    _bundled = HostPlatform.isAndroid || RcloneEngine.isStoreManaged();
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
      _latest = null;
      _updated = false;
    });
    try {
      final latest = await RcloneEngine.latestAvailableVersion();
      if (!mounted) return;
      setState(() {
        _latest = latest;
        _checking = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = "Couldn't reach the rclone download server. Try again.";
        _checking = false;
      });
    }
  }

  Future<void> _update() async {
    final container = ProviderScope.containerOf(context, listen: false);
    if (!await confirmEngineRestart(context, container) || !mounted) return;
    setState(() {
      _updating = true;
      _error = null;
    });
    try {
      await ref.read(engineControllerProvider.notifier).updateEngine();
      if (!mounted) return;
      setState(() {
        _updating = false;
        _updated = true;
        _latest = null; // now running the latest — clear the update CTA
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _updating = false;
        _error = 'Update failed. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final running = ref.watch(
      engineControllerProvider.select((e) => e.version),
    );
    final runningMode = ref.watch(
      engineControllerProvider.select((e) => e.mode),
    );
    final restartNote = ref.watch(engineRestartNoteProvider);
    // Only offer an update when the resolved latest is strictly newer than the
    // engine we're actually running.
    final newer =
        running != null &&
        _latest != null &&
        RcloneEngine.compareRcloneVersions(_latest!, running) > 0;
    final busy = _checking || _updating;
    final runsBeta =
        running != null && (RcloneVersion.parse(running)?.isBeta ?? false);
    final engineChoice = ref.watch(betaChoiceProvider).valueOrNull;
    final choseBeta = engineChoice?.version != null;
    final choseVersion = choseBeta || engineChoice?.series != null;
    final oldPin = pinnedEngineVersions
        .where((pin) => running != null && running.contains(pin.version))
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel(
          'rclone engine version',
          help: 'The engine that powers transfers, mounts, and serve.',
        ),
        Row(
          children: [
            Icon(Icons.memory_outlined, size: 16, color: c.textMuted),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    running != null
                        ? engineLabel(
                            running,
                            built: ref.watch(engineBuiltProvider).valueOrNull,
                          )
                        : 'rclone (not running)',
                    style: TextStyle(color: c.textMuted, fontSize: 13),
                  ),
                  if (runningMode != null)
                    Text(
                      'Running: ${engineModeLabel(runningMode)}',
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                ],
              ),
            ),
            const SizedBox(width: Space.x2),
            // The section below looks for newer ones then.
            if (choseVersion)
              const SizedBox.shrink()
            else if (_bundled)
              Text(
                'Bundled with the app',
                style: TextStyle(color: c.textMuted, fontSize: 12),
              )
            else if (busy)
              const SizedBox(
                height: 14,
                width: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else if (newer)
              FilledButton.icon(
                onPressed: _update,
                icon: const Icon(Icons.upgrade, size: 16),
                label: Text('Update to $_latest'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: c.primary,
                ),
              )
            else
              TextButton(
                onPressed: running == null ? null : _check,
                child: const Text('Check for updates'),
              ),
          ],
        ),
        if (runsBeta && !choseBeta) ...[
          const SizedBox(height: Space.x1),
          Text(
            'This is a test version of Airclone, which comes with a beta of '
            'rclone.',
            style: TextStyle(color: c.textMuted, fontSize: 12),
          ),
        ],
        if (oldPin != null &&
            oldPin.version != currentEngineVersion.version) ...[
          const SizedBox(height: Space.x1),
          Text(
            '${oldPin.version} was released ${oldPin.released}. It has known '
            'security holes fixed in newer rclone releases. Until you go '
            'back, extracting archives, two-way sync and actions on links on '
            'this computer are off.',
            style: TextStyle(color: c.warning, fontSize: 12),
          ),
        ],
        // Archive extraction requires the security and byte-accounting fixes.
        // Said above already for one that was chosen here.
        if (running != null &&
            !RcloneEngine.meetsSecureRclone(running) &&
            (oldPin == null || oldPin == currentEngineVersion)) ...[
          const SizedBox(height: Space.x1),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 14, color: c.warning),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  'This rclone is older than '
                  '${RcloneEngine.secureRcloneVersion}, which fixed security '
                  'issues. Until the engine is updated, extracting archives, '
                  'two-way sync and actions on links on this computer are '
                  'off.',
                  style: TextStyle(color: c.warning, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: Space.x1),
          Text(_error!, style: TextStyle(color: c.error, fontSize: 12)),
        ] else if (_updating) ...[
          const SizedBox(height: Space.x1),
          Text(
            'Downloading and restarting the engine…',
            style: TextStyle(color: c.textMuted, fontSize: 12),
          ),
        ] else if (_updated || (_latest != null && !newer)) ...[
          const SizedBox(height: Space.x1),
          Row(
            children: [
              Icon(Icons.check_circle_outline, size: 14, color: c.success),
              const SizedBox(width: Space.x2),
              Text(
                _updated ? 'Engine updated.' : 'Up to date.',
                style: TextStyle(color: c.success, fontSize: 12),
              ),
            ],
          ),
        ],
        if (restartNote != null) ...[
          const SizedBox(height: Space.x1),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.restart_alt, size: 14, color: c.warning),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  restartNote,
                  style: TextStyle(color: c.warning, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
        if (ref.watch(engineChoiceAllowedProvider)) const BetaEngineSection(),
      ],
    );
  }
}

/// Opt-in to storing the encrypted-config password in the OS credential vault so
/// the config can unlock without re-typing — on desktop for scheduled/background
/// runs, and everywhere as the prerequisite for biometric release (below).
/// Default OFF and security-sensitive, so the sub-label is deliberately blunt
/// about the exposure. Toggling OFF wipes any stored password immediately;
/// toggling ON captures the currently-unlocked password now (if any) so it takes
/// effect without waiting for the next unlock.
/// Opt-in for the Home screen's "Recent" trail.
///
/// Default off. The list is session-only either way, but while it exists it
/// puts remote and folder names on the first screen of the app, where anyone
/// glancing at the window can read them — that is a choice to offer, not one to
/// make on someone's behalf.
class _RecentsSection extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final on = ref.watch(recentsEnabledProvider);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Remember recent folders',
                style: TextStyle(
                  color: c.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Shows the folders you have opened in a "Recent" row on the '
                'Home screen. Never written to disk — the list is dropped when '
                'Airclone closes, and turning this off clears it immediately.',
                style: TextStyle(color: c.textFaint, fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(width: Space.x3),
        Switch(
          value: on,
          onChanged: (v) => ref.read(recentsEnabledProvider.notifier).set(v),
        ),
      ],
    );
  }
}

class _RememberPasswordSection extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final remember = ref.watch(rememberConfigPasswordProvider);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Remember config password',
                style: TextStyle(
                  color: c.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                "Stored in your device's secure credential store (Windows "
                'Credential Manager / macOS Keychain / Linux Secret Service / '
                'Android Keystore / iOS Keychain) so the config can unlock '
                'without re-typing; anyone who can unlock your device can '
                'recover it. Toggling off clears the stored password immediately.',
                style: TextStyle(color: c.textFaint, fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(width: Space.x3),
        Switch(
          value: remember,
          onChanged: (v) async {
            final messenger = ScaffoldMessenger.maybeOf(context);
            await ref.read(rememberConfigPasswordProvider.notifier).set(v);
            final vault = ref.read(configPasswordVaultProvider);
            if (v) {
              // If the config is already unlocked this session, capture that
              // password now so the setting takes effect without a restart.
              final held = ref.read(cachePassphraseProvider);
              if (held != null && held.isNotEmpty) await vault.save(held);
            } else {
              // Opted out — remove any stored password from the OS vault now.
              // The sub-label promises immediate removal, so a failed delete
              // (locked keyring, Secret Service down) must be surfaced rather
              // than silently leaving the recoverable secret behind.
              final removed = await vault.clear();
              if (!removed) {
                messenger?.showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Could not remove the stored password from the OS '
                      'credential vault — it may still be present.',
                    ),
                  ),
                );
              }
            }
          },
        ),
      ],
    );
  }
}

/// Phone-first: RELEASE the vault-stored config password with a fingerprint/face
/// prompt at launch instead of the typing gate (plan §6). Rendered ONLY where the
/// device actually has an enrolled biometric — [BiometricUnlock.available] — so
/// it hides itself on desktop (until local_auth_windows) and on phones with no
/// biometric set up. Enabled ONLY once "Remember config password" is on, because
/// biometric gates the release of a *stored* secret; with nothing stored the
/// toggle is meaningless, so it disables and explains rather than lying.
///
/// The sub-label is deliberately honest about the threat model: this is a
/// casual-access gate on an already-unlocked device, NOT protection against
/// someone who knows the device passcode (they can reach the keystore anyway).
class _BiometricUnlockSection extends ConsumerStatefulWidget {
  @override
  ConsumerState<_BiometricUnlockSection> createState() =>
      _BiometricUnlockSectionState();
}

class _BiometricUnlockSectionState
    extends ConsumerState<_BiometricUnlockSection> {
  // Null while the async capability probe is in flight; the section renders
  // nothing until it resolves so the switch never flickers in then out. The
  // probe is guarded in the seam, so a throwing platform simply resolves false.
  bool? _available;

  @override
  void initState() {
    super.initState();
    _probe();
  }

  Future<void> _probe() async {
    final ok = await ref.read(biometricUnlockProvider).available();
    if (mounted) setState(() => _available = ok);
  }

  @override
  Widget build(BuildContext context) {
    // Hidden entirely until we know the device has a biometric — and hidden for
    // good where it doesn't (desktop today, or no enrolled fingerprint/face).
    // Collapsing to a zero-size box (no leading gap) keeps the Security group
    // tight where only "Remember config password" applies.
    if (_available != true) return const SizedBox.shrink();
    final c = AircloneTheme.of(context);
    final remember = ref.watch(rememberConfigPasswordProvider);
    final on = ref.watch(biometricUnlockOptInProvider);
    return Padding(
      padding: const EdgeInsets.only(top: Space.x4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Unlock with fingerprint / face',
                  style: TextStyle(
                    // Dimmed while inert (no stored password to release).
                    color: remember ? c.text : c.textFaint,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  remember
                      ? 'Adds a fingerprint or face prompt to unlock the config '
                            'on launch — your config password still works as a '
                            'fallback. Protects against casual access on an '
                            'unlocked device — not against someone who knows your '
                            'device passcode.'
                      : "Turn on 'Remember config password' first — "
                            'biometric unlock releases the stored password, so '
                            'with nothing stored there is nothing to unlock.',
                  style: TextStyle(color: c.textFaint, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.x3),
          Switch(
            // Meaningless without a stored password: show off and disable until
            // "Remember config password" is on (gating a secret that isn't there
            // would just prompt for a fingerprint that releases nothing).
            value: on && remember,
            onChanged: remember
                ? (v) => ref.read(biometricUnlockOptInProvider.notifier).set(v)
                : null,
          ),
        ],
      ),
    );
  }
}

/// Advanced: how many transfers may run at once (0 = unlimited).
class _ConcurrencySection extends ConsumerWidget {
  static const _options = [0, 1, 2, 3, 4, 6, 8];

  String _label(int v) => v == 0 ? 'Unlimited' : '$v at a time';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final value = ref.watch(transferConcurrencyProvider);
    // Guard against a persisted value that isn't in the preset list.
    final current = _options.contains(value) ? value : 0;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Concurrent transfers',
          style: TextStyle(
            color: c.text,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          'Run a limited number of transfers at once; the rest wait in '
          'the queue.',
          style: TextStyle(color: c.textFaint, fontSize: 11),
        ),
      ],
    );
    final choice = DropdownButton<int>(
      value: current,
      dropdownColor: c.surfaceRaised,
      underline: const SizedBox.shrink(),
      borderRadius: BorderRadius.circular(Radii.md),
      items: [
        for (final v in _options)
          DropdownMenuItem(value: v, child: Text(_label(v))),
      ],
      onChanged: (v) {
        if (v != null) {
          ref.read(transferConcurrencyProvider.notifier).set(v);
        }
      },
    );
    if (hasLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [words, choice],
      );
    }
    return Row(
      children: [
        Expanded(child: words),
        const SizedBox(width: Space.x3),
        choice,
      ],
    );
  }
}

/// Advanced: extra flags appended to the rclone engine command line.
class _EngineFlagsSection extends ConsumerStatefulWidget {
  @override
  ConsumerState<_EngineFlagsSection> createState() =>
      _EngineFlagsSectionState();
}

class _EngineFlagsSectionState extends ConsumerState<_EngineFlagsSection> {
  late final TextEditingController _c = TextEditingController(
    text: ref.read(engineFlagsProvider),
  );
  bool _dirty = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    await ref.read(engineFlagsProvider.notifier).set(_c.text.trim());
    setState(() => _dirty = false);
    await ref.read(engineControllerProvider.notifier).restartEngine();
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    // Reflect the async-loaded value until the user starts editing.
    ref.listen(engineFlagsProvider, (prev, next) {
      if (!_dirty && next != _c.text) _c.text = next;
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel(
          'Engine flags',
          help:
              'Optional global flags added to the rclone engine, e.g. '
              '--transfers 8 --fast-list. Applied when the engine restarts.',
        ),
        // One-tap presets for common flags; they compose into the text below
        // (which stays the source of truth).
        Wrap(
          spacing: Space.x2,
          runSpacing: Space.x1,
          children: [
            for (final f in const [
              '--fast-list',
              '--transfers 8',
              '--checkers 16',
              '--no-traverse',
            ])
              FilterChip(
                label: Text(
                  f,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                ),
                visualDensity: VisualDensity.compact,
                selected: hasEngineFlag(_c.text, f),
                onSelected: (_) => setState(() {
                  _c.text = toggleEngineFlag(_c.text, f);
                  _dirty = true;
                }),
              ),
          ],
        ),
        const SizedBox(height: Space.x2),
        TextField(
          controller: _c,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            hintText: r'--transfers 8 --checkers 16',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.md),
            ),
          ),
          onChanged: (_) {
            if (!_dirty) setState(() => _dirty = true);
          },
          onSubmitted: (_) => _apply(),
        ),
        const SizedBox(height: Space.x2),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _dirty ? _apply : null,
            icon: const Icon(Icons.restart_alt, size: 16),
            label: const Text('Apply & restart engine'),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              backgroundColor: c.primary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Settings → Config → "Survive uninstall": the opt-in copy of the config kept
/// outside the app sandbox (state/external_config_backup.dart).
///
/// Owns the copy for BOTH states. When off it states plainly that uninstalling
/// loses everything — the default is safe, not silent. When on it shows what
/// exists, where, and how it is protected, because a backup the user has
/// forgotten the nature of is worse than none.
class _ExternalBackupSection extends ConsumerStatefulWidget {
  const _ExternalBackupSection();

  @override
  ConsumerState<_ExternalBackupSection> createState() =>
      _ExternalBackupSectionState();
}

class _ExternalBackupSectionState
    extends ConsumerState<_ExternalBackupSection> {
  String? _notice;

  Future<void> _toggle(bool on) async {
    setState(() => _notice = null);
    if (on) {
      final enabled = await showExternalBackupSetupDialog(context);
      if (enabled && mounted) {
        setState(() => _notice = 'Backup created.');
      }
      return;
    }
    // Turning it off DELETES the external file — say so before doing it, since
    // the user may be relying on it to survive the uninstall they are planning.
    final confirmed = await _confirmDisable();
    if (!confirmed || !mounted) return;
    try {
      await ref.read(externalBackupProvider.notifier).disable();
      if (mounted) setState(() => _notice = 'Backup removed from this device.');
    } catch (e) {
      if (mounted) {
        setState(() => _notice = e is ExternalBackupError ? e.message : '$e');
      }
    }
  }

  Future<bool> _confirmDisable() async {
    final c = AircloneTheme.of(context);
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            backgroundColor: c.surfaceRaised,
            title: const Text('Turn off and delete the backup?'),
            content: DialogBody(
              width: 400,
              child: Text(
                'The backup file will be deleted from this device. If you '
                'uninstall Airclone after this, your remotes are gone.',
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text('Keep it', style: TextStyle(color: c.textMuted)),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: c.error,
                  foregroundColor: c.onPrimary,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Turn off'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _backupNow() async {
    setState(() => _notice = null);
    try {
      await ref.read(externalBackupProvider.notifier).backupNow();
      if (mounted) setState(() => _notice = 'Backed up.');
    } catch (e) {
      if (mounted) {
        setState(() => _notice = e is ExternalBackupError ? e.message : '$e');
      }
    }
  }

  /// Offers whatever backup is already on the device — the manual counterpart to
  /// the automatic offer at startup, for when the user dismissed that or wants
  /// to pull the remotes in again later.
  Future<void> _restore() async {
    setState(() => _notice = null);
    final found = await findExternalBackup();
    if (!mounted) return;
    if (found == null) {
      setState(() => _notice = 'No backup found on this device.');
      return;
    }
    await showRestoreBackupOffer(context, found);
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final backup = ref.watch(externalBackupProvider);
    final storageOk = ref.watch(allFilesAccessProvider).valueOrNull ?? true;
    final encrypted = backup.mode == ExternalBackupMode.encrypted;
    // A backup file present while the feature is off (see below).
    final stale = ref.watch(externalBackupFileProvider).valueOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.x4),
        const _SectionLabel(
          'Survive uninstall',
          help:
              'Your remotes live in private app storage that no backup can '
              'reach — safe, but uninstalling deletes them. Turn this on to '
              'keep an encrypted copy in a folder outside the app.',
        ),
        Row(
          children: [
            Icon(
              backup.enabled
                  ? (encrypted ? Icons.lock_outline : Icons.lock_open)
                  : Icons.delete_forever_outlined,
              size: 16,
              color: backup.enabled
                  ? (encrypted ? c.success : c.error)
                  : c.textMuted,
            ),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Text(
                switch (backup.mode) {
                  ExternalBackupMode.off =>
                    'Off — uninstalling Airclone loses your remotes.',
                  ExternalBackupMode.encrypted =>
                    'On, encrypted with your passphrase.',
                  ExternalBackupMode.plaintext =>
                    'On, NOT encrypted — anything on this device can read it.',
                },
                style: TextStyle(
                  color: backup.mode == ExternalBackupMode.plaintext
                      ? c.error
                      : c.textMuted,
                  fontSize: 13,
                ),
              ),
            ),
            if (backup.busy)
              const SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Switch(value: backup.enabled, onChanged: (v) => _toggle(v)),
          ],
        ),
        if (backup.enabled) ...[
          const SizedBox(height: 4),
          Text(
            '${externalBackupDir(androidStorageRoot)}/'
            '${encrypted ? kEncryptedBackupName : kPlaintextBackupName}'
            '${backup.lastWrittenAt != null ? '  ·  updated ${_relative(backup.lastWrittenAt!)}' : ''}',
            style: TextStyle(color: c.textFaint, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Text(
            'Kept up to date automatically whenever your remotes change.',
            style: TextStyle(color: c.textFaint, fontSize: 11),
          ),
        ],
        // The mode lives in SharedPreferences (wiped by uninstall) but the file
        // does not, so straight after a reinstall the switch reads off beside a
        // real backup. Say that out loud — a user who just restored from it
        // would otherwise assume they are still covered.
        if (!backup.enabled && stale != null) ...[
          const SizedBox(height: Space.x2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.history_toggle_off, size: 14, color: c.warning),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  'A backup from a previous install is still on this device, '
                  'but it is no longer being kept up to date. Turn this on to '
                  'resume.',
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
        if (!storageOk) ...[
          const SizedBox(height: Space.x2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.folder_off_outlined, size: 14, color: c.warning),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  'Airclone needs access to all files to write outside its own '
                  'storage.',
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: () async {
                  await requestAllFilesAccess();
                  ref.invalidate(allFilesAccessProvider);
                },
                child: const Text('Grant'),
              ),
            ],
          ),
        ],
        if (backup.error != null) ...[
          const SizedBox(height: Space.x2),
          Text(backup.error!, style: TextStyle(color: c.error, fontSize: 12)),
        ],
        if (_notice != null) ...[
          const SizedBox(height: Space.x2),
          Text(_notice!, style: TextStyle(color: c.textMuted, fontSize: 12)),
        ],
        const SizedBox(height: Space.x2),
        Wrap(
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            if (backup.enabled)
              OutlinedButton.icon(
                onPressed: backup.busy ? null : _backupNow,
                icon: const Icon(Icons.backup_outlined, size: 16),
                label: const Text('Back up now'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.text,
                  side: BorderSide(color: c.borderStrong),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            OutlinedButton.icon(
              onPressed: backup.busy ? null : _restore,
              icon: const Icon(Icons.restore, size: 16),
              label: const Text('Restore from backup…'),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.text,
                side: BorderSide(color: c.borderStrong),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// "2 minutes ago"-style, coarse on purpose — the exact second is noise.
  static String _relative(DateTime at) {
    final d = DateTime.now().difference(at);
    if (d.inSeconds < 60) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    if (d.inHours < 24) return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }
}

/// Settings → Diagnostics: the local error log, and the two ways to get it OUT
/// of the app — clipboard, or a saved/shared `.txt`.
///
/// Airclone sends no telemetry, so this is the ONLY channel by which a failure
/// reaches a maintainer, and it is entirely user-driven: nothing leaves the
/// device until the user copies or saves it, and everything in it was redacted
/// as it was recorded (state/diagnostics.dart).
class _DiagnosticsSection extends ConsumerStatefulWidget {
  const _DiagnosticsSection();

  @override
  ConsumerState<_DiagnosticsSection> createState() =>
      _DiagnosticsSectionState();
}

class _DiagnosticsSectionState extends ConsumerState<_DiagnosticsSection> {
  bool _expanded = false;
  String? _status; // transient confirmation ("Copied", "Saved to …")

  /// How many entries the inline list shows before it stops. The full set still
  /// goes into a copied/saved report; this only keeps Settings scrollable.
  static const int _visibleLimit = 40;

  /// The full report by default. Copying passes a [scope] and a size budget;
  /// a saved or shared file passes neither and holds everything.
  Future<DiagnosticsReport> _report({
    ReportScope scope = ReportScope.all,
    int? maxChars,
  }) async {
    // Read before the first await: the widget may be disposed by the time the
    // version providers answer, and a disposed State has no MediaQuery.
    final size = mounted ? MediaQuery.sizeOf(context) : null;
    final version = await ref.read(appVersionProvider.future);
    final source = await ref.read(installSourceProvider.future);
    final engine = ref.read(engineControllerProvider);
    final built = await ref.read(engineBuiltProvider.future);
    return buildDiagnosticsReport(
      describeEnvironment(
        appVersion: version,
        installChannel: source.channel.name,
        buildKind: currentBuildKind(width: size?.width, height: size?.height),
        engineVersion: engineLabelInFull(engine.version, built: built),
        engineMode: engine.mode?.name,
      ),
      ref.read(diagnosticsProvider),
      minLevel: scope.minLevel,
      maxChars: maxChars,
    );
  }

  /// Copies everything when it fits in a GitHub issue; otherwise the most
  /// useful part that does, and says which (#36). The user should never have
  /// to choose a level to file a usable report; the menu is there for when
  /// they want less.
  Future<void> _copy([ReportScope scope = ReportScope.all]) async {
    final report = await _report(
      scope: scope,
      maxChars: kClipboardReportBudget,
    );
    await Clipboard.setData(ClipboardData(text: report.text));
    if (!mounted) return;
    final hint = report.complete || scope != ReportScope.all
        ? ''
        : ' Use ${HostPlatform.isAndroid || HostPlatform.isIOS ? 'Share' : 'Save'}'
              ' report for everything.';
    setState(() => _status = '${report.summary}$hint');
  }

  /// Desktop writes wherever the user chooses. Mobile has no save dialog worth
  /// the name, so the report is written into the same cache staging dir
  /// "Open in another app" uses and handed to the share sheet — the phone-native
  /// way to get a file into an email or an issue tracker.
  Future<void> _saveOrShare() async {
    try {
      final text = (await _report()).text;
      if (HostPlatform.isAndroid || HostPlatform.isIOS) {
        final path = await writeSharableTextFile(
          'airclone-diagnostics.txt',
          text,
        );
        await handOffToOs(
          path,
          mime: 'text/plain',
          mode: ExternalOpenMode.share,
        );
        if (mounted) setState(() => _status = 'Shared.');
        return;
      }
      final location = await getSaveLocation(
        suggestedName: 'airclone-diagnostics.txt',
      );
      if (location == null) return;
      await File(location.path).writeAsString(text);
      if (mounted) setState(() => _status = 'Saved.');
    } catch (e) {
      if (mounted) setState(() => _status = "Couldn't save the report: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final entries = ref.watch(diagnosticsProvider);
    final errors = entries
        .where((e) => e.level.index >= DiagLevel.error.index)
        .length;
    final fatal = entries.where((e) => e.level == DiagLevel.fatal).length;
    final onlyNotices = entries.every((e) => e.level == DiagLevel.notice);
    final visible = entries.reversed.take(_visibleLimit).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel(
          'Problem report',
          help:
              'Airclone never sends error reports anywhere. Problems are '
              'recorded on this device only, with secrets and personal details '
              'removed, so you can choose to attach them to a bug report.',
        ),
        Row(
          children: [
            Icon(
              errors > 0
                  ? Icons.report_problem_outlined
                  : Icons.check_circle_outline,
              size: 16,
              color: fatal > 0
                  ? c.error
                  : errors > 0
                  ? c.warning
                  : c.success,
            ),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Text(
                entries.isEmpty
                    ? 'Nothing recorded this session.'
                    // Notices are expected events, not problems. Saying so
                    // keeps a routine Android background kill from being
                    // reported as a bug (#36).
                    : onlyNotices
                    ? '${entries.length} notice${entries.length == 1 ? '' : 's'}'
                          ', no problems.'
                    : '${entries.length} event${entries.length == 1 ? '' : 's'} '
                          'recorded'
                          '${fatal > 0 ? ', $fatal fatal' : ''}'
                          '${errors - fatal > 0 ? ', ${errors - fatal} error${errors - fatal == 1 ? '' : 's'}' : ''}.',
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.x2),
        Wrap(
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  onPressed: _copy,
                  icon: const Icon(Icons.copy_all_outlined, size: 16),
                  label: const Text('Copy report'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.text,
                    side: BorderSide(color: c.borderStrong),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                PopupMenuButton<ReportScope>(
                  tooltip: 'Copy only part of the report',
                  icon: Icon(Icons.arrow_drop_down, color: c.textMuted),
                  onSelected: _copy,
                  itemBuilder: (_) => [
                    for (final scope in ReportScope.values)
                      PopupMenuItem(value: scope, child: Text(scope.label)),
                  ],
                ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: _saveOrShare,
              icon: Icon(
                HostPlatform.isAndroid || HostPlatform.isIOS
                    ? Icons.ios_share
                    : Icons.save_alt,
                size: 16,
              ),
              label: Text(
                HostPlatform.isAndroid || HostPlatform.isIOS
                    ? 'Share report'
                    : 'Save report…',
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.text,
                side: BorderSide(color: c.borderStrong),
                visualDensity: VisualDensity.compact,
              ),
            ),
            // A maintainer's tool (player format plan, A0.1): what this
            // build's libmpv can open, for dev/media-support-matrix.md. Not in
            // the simple mode, and absent on the web build, where the browser is the decoder and there is no libmpv.
            if (ref.watch(advancedModeProvider) && !HostPlatform.isWeb)
              OutlinedButton.icon(
                onPressed: () => showMediaCapabilitiesDialog(context),
                icon: const Icon(Icons.movie_filter_outlined, size: 16),
                label: const Text('Media capabilities'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.text,
                  side: BorderSide(color: c.borderStrong),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            if (entries.isNotEmpty)
              TextButton(
                onPressed: () {
                  ref.read(diagnosticsProvider.notifier).clear();
                  setState(() => _status = null);
                },
                child: Text('Clear', style: TextStyle(color: c.textMuted)),
              ),
          ],
        ),
        if (_status != null) ...[
          const SizedBox(height: Space.x1),
          Text(_status!, style: TextStyle(color: c.textMuted, fontSize: 12)),
        ],
        if (entries.isNotEmpty) ...[
          const SizedBox(height: Space.x2),
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(Radii.sm),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x1),
              child: Row(
                children: [
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: c.textMuted,
                  ),
                  const SizedBox(width: Space.x1),
                  Text(
                    _expanded ? 'Hide details' : 'Show recent events',
                    style: TextStyle(color: c.textMuted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(Radii.md),
                border: Border.all(color: c.border),
              ),
              padding: const EdgeInsets.all(Space.x2),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: visible.length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: SelectableText(
                    visible[i].format(),
                    style: TextStyle(
                      color: switch (visible[i].level) {
                        DiagLevel.fatal || DiagLevel.error => c.error,
                        DiagLevel.warning => c.warning,
                        DiagLevel.notice => c.textMuted,
                      },
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _UpdatesSection extends ConsumerStatefulWidget {
  @override
  ConsumerState<_UpdatesSection> createState() => _UpdatesSectionState();
}

class _UpdatesSectionState extends ConsumerState<_UpdatesSection> {
  bool _checking = false;

  @override
  Widget build(BuildContext context) {
    final version = ref.watch(appVersionProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('Updates'),
        _LineAndButton(
          icon: Icons.info_outline,
          line: 'Airclone ${version.valueOrNull ?? '…'}',
          button: TextButton(
            onPressed: () => setState(() => _checking = true),
            child: const Text('Check for updates'),
          ),
        ),
        if (_checking) ...[const SizedBox(height: Space.x2), _UpdateResult()],
      ],
    );
  }
}

class _UpdateResult extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final update = ref.watch(updateCheckProvider);
    return update.when(
      loading: () => Row(
        children: [
          const SizedBox(
            height: 14,
            width: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: Space.x2),
          Text('Checking…', style: TextStyle(color: c.textMuted, fontSize: 13)),
        ],
      ),
      error: (e, _) => Text(
        "Couldn't check for updates.",
        style: TextStyle(color: c.error, fontSize: 13),
      ),
      // Sealed switch: the store-managed arm is not optional, so no build can
      // ever fall through to an out-of-store download link (Store policy
      // 10.2.5 — the finding that failed v0.6.0 certification).
      data: (status) => switch (status) {
        StoreManagedUpdates(:final source) => _storeManagedRow(c, source),
        ReleaseUpdateInfo(hasUpdate: false) => _upToDateRow(c),
        ReleaseUpdateInfo(
          :final latestTag,
          :final url,
          :final currentVersion,
        ) =>
          _releaseRow(c, latestTag, url, currentVersion),
      },
    );
  }

  /// Store build: say where updates come from, and offer only the store itself.
  Widget _storeManagedRow(AircloneColors c, InstallSource source) {
    final url = source.storeUrl;
    return Row(
      children: [
        Icon(Icons.storefront_outlined, size: 16, color: c.textMuted),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Text(
            'Airclone updates through ${source.storeName}.',
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
        ),
        if (url != null)
          TextButton(
            onPressed: () =>
                launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
            child: Text('Open ${source.storeName}'),
          ),
      ],
    );
  }

  Widget _upToDateRow(AircloneColors c) => Row(
    children: [
      Icon(Icons.check_circle_outline, size: 16, color: c.success),
      const SizedBox(width: Space.x2),
      Text(
        "You're up to date",
        style: TextStyle(color: c.success, fontSize: 13),
      ),
    ],
  );

  Widget _releaseRow(
    AircloneColors c,
    String latestTag,
    String url,
    String currentVersion,
  ) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: Space.x3,
      vertical: Space.x2,
    ),
    decoration: BoxDecoration(
      // The palette has no dedicated `infoBg`; derive a soft tint.
      color: c.info.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(Radii.md),
      border: Border.all(color: c.border),
    ),
    child: Row(
      children: [
        Icon(Icons.upgrade, size: 16, color: c.info),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Text(
            // iOS reaches this only when sideloaded (issue #34), and says it in
            // words: the same binary ships in the App Store, which must never
            // link out to another way of getting the app.
            HostPlatform.isIOS
                ? '$latestTag available. Get it the same way you installed '
                      'this copy.'
                : '$latestTag available',
            style: TextStyle(
              color: c.text,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (url.isNotEmpty && !HostPlatform.isIOS)
          TextButton(
            onPressed: () =>
                launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
            child: const Text('Open release'),
          ),
        // Offered only where BOTH are true: this build has a key to verify
        // a download with, and this package can replace itself. Otherwise
        // the release link above is the whole answer, which is what every
        // build does today.
        _InstallUpdateButton(tag: latestTag, currentVersion: currentVersion),
      ],
    ),
  );
}

/// Download, verify, install - for the packages that can, and only when this
/// build can check that what it downloaded is genuine.
class _InstallUpdateButton extends ConsumerWidget {
  const _InstallUpdateButton({required this.tag, required this.currentVersion});

  final String tag;
  final String currentVersion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final source = ref.watch(installSourceProvider).valueOrNull;
    if (source == null) return const SizedBox.shrink();
    final target = currentSelfUpdateTarget(source);
    if (!canOfferSelfUpdate(target)) return const SizedBox.shrink();

    // With close-to-tray on, the X button only hides the window, so the
    // installer would keep waiting. Ask for a real quit instead, through the
    // same path (and mounts guard) as the tray's Quit item.
    final closeToTray =
        ref.watch(closeToTrayProvider) == true &&
        ref.watch(trayAvailableProvider);
    final job = ref.watch(updateJobProvider);
    return switch (job) {
      UpdateDownloading(:final fraction) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 14,
            width: 14,
            child: CircularProgressIndicator(strokeWidth: 2, value: fraction),
          ),
          const SizedBox(width: Space.x2),
          Text(
            fraction == null
                ? 'Downloading…'
                : 'Downloading ${(fraction * 100).round()}%',
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
        ],
      ),
      UpdateReady(:final canInstall, :final file) =>
        canInstall
            ? FilledButton(
                onPressed: () => ref.read(updateJobProvider.notifier).install(),
                child: const Text('Install'),
              )
            // This package cannot replace itself yet, so the useful thing is
            // the file: verified, and somewhere the user can get at it.
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Downloaded and checked.',
                    style: TextStyle(color: c.textMuted, fontSize: 13),
                  ),
                  if (ref.watch(revealEnabledProvider))
                    TextButton(
                      onPressed: () => revealInFiles(context, ref, file.path),
                      child: const Text('Show the file'),
                    ),
                ],
              ),
      UpdateInstalled() => Text(
        'Installed. Restart Airclone to use it.',
        style: TextStyle(color: c.success, fontSize: 13),
      ),
      // Windows: the installer cannot replace a running program, so it waits
      // for Airclone to close. Airclone does not close itself - an app that
      // vanishes mid-sentence is one nobody trusts twice.
      UpdateAwaitingExit() => Flexible(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                closeToTray
                    ? 'Quit Airclone to finish updating. It will start again '
                          'by itself.'
                    : 'Close Airclone to finish updating. It will start again '
                          'by itself.',
                style: TextStyle(color: c.success, fontSize: 13),
              ),
            ),
            if (closeToTray) ...[
              const SizedBox(width: Space.x2),
              TextButton(
                onPressed: () => ref.read(trayControllerProvider).requestQuit(),
                child: const Text('Quit'),
              ),
            ],
          ],
        ),
      ),
      UpdateFailed(:final message) => Flexible(
        child: Text(
          displayText(message),
          style: TextStyle(color: c.error, fontSize: 13),
        ),
      ),
      UpdateIdle() => FilledButton(
        onPressed: () => ref
            .read(updateJobProvider.notifier)
            .download(tag: tag, target: target, currentVersion: currentVersion),
        child: const Text('Download update'),
      ),
    };
  }
}

/// Settings → Mounts in a Flatpak: why the group has no controls.
///
/// Deliberately the same message as the toolbar's dialog, reached from the one
/// place a user looks without finding the button first.
class _FlatpakMountNotice extends StatelessWidget {
  const _FlatpakMountNotice();

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(Icons.usb_off_outlined, size: 16, color: c.textMuted),
        ),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Text(
            'The Flatpak build can mount only with a permission that lets '
            'Airclone run commands outside its sandbox. The AppImage and tar.gz '
            'mount without it.',
            style: TextStyle(color: c.textMuted, fontSize: 13, height: 1.4),
          ),
        ),
        TextButton(
          onPressed: () => showMountUnavailableInFlatpakDialog(context),
          child: const Text('How to enable'),
        ),
      ],
    );
  }
}

/// iOS: keep the screen on while a transfer runs (#52). iOS suspends an app
/// shortly after the phone locks, so without this a long sync stops there.
class _OpenTransfersRow extends ConsumerWidget {
  const _OpenTransfersRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x3),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Open the list when a transfer starts',
                  style: TextStyle(color: c.text, fontSize: 13),
                ),
                Text(
                  'When this is off, the Transfers button shows how far it is.',
                  style: TextStyle(color: c.textFaint, fontSize: 11),
                ),
              ],
            ),
          ),
          Switch(
            value: ref.watch(openTransfersProvider),
            onChanged: ref.read(openTransfersProvider.notifier).set,
          ),
        ],
      ),
    );
  }
}

class _IosKeepScreenOnRow extends ConsumerWidget {
  const _IosKeepScreenOnRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Keep the screen on during transfers',
                style: TextStyle(color: c.text, fontSize: 13),
              ),
              Text(
                'iOS stops apps soon after the screen locks, so a long sync '
                'needs the screen on. Leaving Airclone gives a transfer about '
                '30 seconds to finish.',
                style: TextStyle(color: c.textFaint, fontSize: 11),
              ),
            ],
          ),
        ),
        Switch(
          value: ref.watch(iosKeepScreenOnProvider),
          onChanged: ref.read(iosKeepScreenOnProvider.notifier).set,
        ),
      ],
    );
  }
}

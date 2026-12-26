import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/android_native.dart';
import '../state/browser_controller.dart';
import '../state/engine_controller.dart';
import '../state/host_platform.dart';
import 'theme/tokens.dart';
import '../rclone/rclone_engine.dart';

/// The startup surface for phases that need the user's attention.
class EngineGate extends ConsumerWidget {
  const EngineGate({
    super.key,
    required this.engine,
    this.alignment = Alignment.center,
  });
  final EngineUi engine;
  final Alignment alignment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    if (engine.phase == EnginePhase.needsPassword) {
      return _PasswordGate(message: engine.message, alignment: alignment);
    }
    final notInstalled = engine.phase == EnginePhase.notInstalled;
    final error = engine.phase == EnginePhase.error;
    final ctrl = ref.read(engineControllerProvider.notifier);
    final busy =
        engine.phase == EnginePhase.locating ||
        engine.phase == EnginePhase.provisioning ||
        engine.phase == EnginePhase.starting;

    // On Android the engine is bundled in the APK: there is nothing to
    // download, so the gate only ever offers a re-check.
    // A store-managed build refuses to download the engine (installAndStart
    // throws), so offering the button there only produced an error. That was
    // already true of the Microsoft Store build; a marked Flathub build now
    // joins it. Android bundles its engine and never downloads one.
    final canDownload =
        !HostPlatform.isAndroid && !RcloneEngine.isStoreManaged();
    // Scroll view inside the Center: centered when it fits, scrollable when a
    // phone's soft keyboard (or a tiny window) squeezes the viewport.
    return Align(
      alignment: alignment,
      child: SingleChildScrollView(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          margin: const EdgeInsets.all(Space.x4),
          padding: const EdgeInsets.all(Space.x6),
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(color: c.border),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  error ? Icons.error_outline : Icons.cloud_sync_outlined,
                  size: 40,
                  color: error ? c.error : c.primary,
                ),
                const SizedBox(height: Space.x4),
                Text(
                  error
                      ? 'Engine error'
                      : notInstalled
                      ? 'Set up the rclone engine'
                      : 'Starting Airclone',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: Space.x2),
                Text(
                  engine.message ??
                      (notInstalled
                          ? 'Airclone uses the rclone engine. Download it now — nothing else to install.'
                          : 'Please wait…'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.textMuted, fontSize: 13),
                ),
                const SizedBox(height: Space.x5),
                if (busy)
                  const SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                if (notInstalled && canDownload ||
                    error && canDownload && engine.needsDownload)
                  FilledButton.icon(
                    onPressed: ctrl.installAndStart,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('Download rclone engine'),
                  )
                else if (error)
                  FilledButton.icon(
                    onPressed: ctrl.startAgain,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Start again'),
                  ),
                if (error && canDownload) ...[
                  const SizedBox(height: Space.x2),
                  engine.needsDownload
                      ? TextButton(
                          onPressed: ctrl.bootstrap,
                          child: const Text('Look for rclone on this computer'),
                        )
                      : TextButton(
                          onPressed: ctrl.installAndStart,
                          child: const Text('Download a new rclone engine'),
                        ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Password prompt for an encrypted rclone config. The password is sent to the
/// controller (→ RCLONE_CONFIG_PASS) and never persisted.
class _PasswordGate extends ConsumerStatefulWidget {
  const _PasswordGate({this.message, required this.alignment});
  final String? message;
  final Alignment alignment;

  @override
  ConsumerState<_PasswordGate> createState() => _PasswordGateState();
}

class _PasswordGateState extends ConsumerState<_PasswordGate> {
  final _c = TextEditingController();
  final _focus = FocusNode(debugLabel: 'config password');

  @override
  void initState() {
    super.initState();
    // Autofocus gives way to a window that has the focus already.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    if (_c.text.isEmpty) return;
    ref.read(engineControllerProvider.notifier).unlockAndStart(_c.text);
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    // Scroll view inside the Center: the soft keyboard shrinks the viewport
    // right when this card's password field needs to stay reachable.
    return Align(
      alignment: widget.alignment,
      child: SingleChildScrollView(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          margin: const EdgeInsets.all(Space.x4),
          padding: const EdgeInsets.all(Space.x6),
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(color: c.border),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 40, color: c.primary),
                const SizedBox(height: Space.x4),
                Text(
                  'Unlock your config',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: Space.x2),
                Text(
                  widget.message ?? 'Your rclone config is encrypted.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.textMuted, fontSize: 13),
                ),
                const SizedBox(height: Space.x5),
                TextField(
                  controller: _c,
                  focusNode: _focus,
                  obscureText: true,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Config password',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Radii.md),
                    ),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: Space.x4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _submit,
                    icon: const Icon(Icons.lock_open, size: 18),
                    label: const Text('Unlock'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [StorageAccessBanner] on top of the start page of [pane] and of every folder
/// of the device, for as long as Android leaves the files out of those.
class StorageAccessHint extends ConsumerWidget {
  const StorageAccessHint({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(needsFileAccessProvider, (was, now) {
      final s = ref.read(paneProvider(pane));
      if (was == true && !now && (s.remote?.isLocal ?? false)) {
        unawaited(ref.read(paneProvider(pane).notifier).refresh());
      }
    });
    final here = ref.watch(
      paneProvider(
        pane,
      ).select((s) => !s.activeIsConsole && (s.remote?.isLocal ?? true)),
    );
    return here && ref.watch(needsFileAccessProvider)
        ? const Padding(
            padding: EdgeInsets.symmetric(horizontal: Space.x3),
            child: StorageAccessBanner(),
          )
        : const SizedBox.shrink();
  }
}

/// Android: a tappable prompt to grant All Files Access, shown until granted.
/// Watches the app lifecycle so returning from the settings screen re-checks
/// the permission and dismisses the banner without a restart.
class StorageAccessBanner extends ConsumerStatefulWidget {
  const StorageAccessBanner({super.key});

  @override
  ConsumerState<StorageAccessBanner> createState() =>
      _StorageAccessBannerState();
}

class _StorageAccessBannerState extends ConsumerState<StorageAccessBanner>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(allFilesAccessProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.x3),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: requestAllFilesAccess,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.all(Space.x3),
          decoration: BoxDecoration(
            color: c.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(color: c.primary.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Icon(Icons.folder_off_outlined, size: 18, color: c.primary),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  // "this device", not "this phone": the same shell runs on
                  // Android TV, where a set-top box is emphatically not a phone.
                  'Allow file access to browse this device\'s storage',
                  style: TextStyle(color: c.text, fontSize: 12),
                ),
              ),
              Icon(Icons.chevron_right, size: 16, color: c.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

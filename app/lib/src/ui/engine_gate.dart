import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/android_native.dart';
import '../state/browser_controller.dart';
import '../state/device_form.dart';
import '../state/engine_controller.dart';
import '../state/host_platform.dart';
import 'theme/tokens.dart';
import 'touch.dart' show OwnKeys;
import '../rclone/rclone_engine.dart';

/// [EngineGate] over the window while the engine needs the user, with the files
/// still usable beside it. A television has it in its page of files instead,
/// where the arrow keys lead to it: see [EngineGateBeside].
class EngineGateOver extends ConsumerWidget {
  const EngineGateOver({super.key});

  /// What the path and status bars take at a desk, and the bar with the tabs
  /// under a thumb.
  static const double _statusBar = 56;
  static const double _bottomBar = 80;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(engineControllerProvider);
    if (!engine.needsAttention) return const SizedBox.shrink();
    final media = MediaQuery.of(context);
    final desk = ref.watch(deviceFormProvider) == DeviceForm.desktop;
    final wide = media.size.width >= 700;
    final bar =
        media.viewPadding.bottom + (desk && wide ? _statusBar : _bottomBar);
    return Padding(
      padding: media.viewPadding.copyWith(
        bottom: max(media.viewInsets.bottom, bar),
      ),
      child: EngineGate(
        engine: engine,
        alignment: wide ? Alignment.bottomRight : Alignment.bottomCenter,
      ),
    );
  }
}

/// [files] of a television, with [EngineGate] on their right while the engine
/// needs the user. In one page, so that a remote gets from one to the other.
class EngineGateBeside extends ConsumerWidget {
  const EngineGateBeside({super.key, required this.files, this.frame});
  final Widget files;

  /// What the layout puts around the card, such as larger letters.
  final Widget Function(BuildContext context, Widget card)? frame;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(engineControllerProvider);
    final card = EngineGate(engine: engine, takeFocus: true);
    // The files keep their place, and with it their state, when the card goes.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(flex: 4, child: files),
        if (!HostPlatform.isWeb && engine.needsAttention)
          Expanded(flex: 3, child: frame?.call(context, card) ?? card),
      ],
    );
  }
}

/// The startup surface for phases that need the user's attention.
class EngineGate extends ConsumerWidget {
  const EngineGate({
    super.key,
    required this.engine,
    this.alignment = Alignment.center,
    this.takeFocus = false,
  });
  final EngineUi engine;
  final Alignment alignment;

  /// Put the focus on the button too, for a remote. The password always gets it.
  final bool takeFocus;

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
            child: OwnKeys(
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
                    textAlign: TextAlign.center,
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
                    _MainButton(
                      takeFocus: takeFocus,
                      onPressed: ctrl.installAndStart,
                      icon: Icons.download,
                      label: 'Download rclone engine',
                    )
                  else if (error)
                    _MainButton(
                      takeFocus: takeFocus,
                      onPressed: ctrl.startAgain,
                      icon: Icons.refresh,
                      label: 'Start again',
                    ),
                  if (error && canDownload) ...[
                    const SizedBox(height: Space.x2),
                    engine.needsDownload
                        ? TextButton(
                            onPressed: ctrl.bootstrap,
                            child: const Text(
                              'Look for rclone on this computer',
                            ),
                          )
                        : TextButton(
                            onPressed: ctrl.installAndStart,
                            child: const Text(
                              'Download a new rclone engine',
                              textAlign: TextAlign.center,
                            ),
                          ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MainButton extends StatefulWidget {
  const _MainButton({
    required this.takeFocus,
    required this.onPressed,
    required this.icon,
    required this.label,
  });
  final bool takeFocus;
  final VoidCallback onPressed;
  final IconData icon;
  final String label;

  @override
  State<_MainButton> createState() => _MainButtonState();
}

class _MainButtonState extends State<_MainButton> {
  final _focus = FocusNode(debugLabel: 'engine button');

  @override
  void initState() {
    super.initState();
    if (!widget.takeFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    focusNode: _focus,
    onPressed: widget.onPressed,
    icon: Icon(widget.icon, size: 18),
    label: Text(widget.label, textAlign: TextAlign.center),
  );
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
    final password = _c.text;
    if (password.isEmpty) return;
    // The card can still be here when the answer is, and then it asks again.
    _c.clear();
    _focus.requestFocus();
    ref.read(engineControllerProvider.notifier).unlockAndStart(password);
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
            child: OwnKeys(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline, size: 40, color: c.primary),
                  const SizedBox(height: Space.x4),
                  Text(
                    'Unlock your config',
                    textAlign: TextAlign.center,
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
                    autocorrect: false,
                    enableSuggestions: false,
                    smartDashesType: SmartDashesType.disabled,
                    smartQuotesType: SmartQuotesType.disabled,
                    textCapitalization: TextCapitalization.none,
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

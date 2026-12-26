import 'package:flutter/material.dart';
import '../../state/display_name.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/build_flavor.dart' show kMacAppStoreWebUi;
import '../../state/closed_folder.dart' show looksNotPermitted;
import '../../state/diagnostics.dart' show redactSensitive;
import '../../state/google_sign_in.dart';
import '../../state/listing_error.dart';
import '../../state/local_locations.dart' show foldersNeedGrantProvider;
import '../../state/reconnect.dart';
import '../../state/sign_in_failure.dart';
import '../../state/windows_disks.dart';
import '../add_remote_dialog.dart';
import '../commands/window_scope.dart';
import '../disclosure.dart';
import '../shell/sidebar_actions.dart' show addFolderViaPicker;
import '../theme/tokens.dart';
import 'text_size.dart';

/// Why a folder could not be listed, in words for people. [error] is what the
/// engine said, which the card keeps under Details. A failure this does not know
/// is not given a cause. [needsGrant] is `foldersNeedGrantProvider`.
String folderFailureReason(
  String error, {
  required String remote,
  required bool isLocal,
  required bool atTop,
  bool usesSignIn = false,
  bool sharesGoogle = false,
  bool needsGrant = false,
}) {
  final e = error.toLowerCase();
  bool says(List<String> phrases) => phrases.any(e.contains);
  if (error == kListingStopped) return 'You stopped it before it had loaded.';
  if (diskGoneReason(error) case final why?) return why;
  if (says(const ["didn't find section in config file"])) {
    return '$remote is no longer set up in Airclone.';
  }
  if (signInFailureReason(error, remote: remote, usesSignIn: usesSignIn)
      case final why?) {
    return why;
  }
  if (sharesGoogle && looksRateLimited(error)) {
    return 'Google limits the sign-in that every rclone app shares. With a '
        'sign-in of your own this goes away.';
  }
  if (looksLikeMissingFolder(error)) {
    return atTop && isLocal
        ? 'It is not connected, or it is not there any more.'
        : 'It is not there any more. It may have been moved, renamed or '
              'deleted.';
  }
  if (isLocal && looksNotPermitted(error)) {
    if (needsGrant) {
      return 'macOS does not let Airclone open it. Add the folder again to allow '
          'it.';
    }
    if (kMacAppStoreWebUi) {
      return 'macOS lets Airclone open only the folders that were added in the '
          'app on the Mac.';
    }
  }
  if (says(const [
    'permission denied',
    'operation not permitted',
    'access is denied',
    'accessdenied',
    'access denied',
    'forbidden',
    'insufficient permission',
  ])) {
    return 'You do not have permission to open it.';
  }
  if (says(const [
    'too many requests',
    'rate limit',
    'ratelimit',
    'quota exceeded',
    'slow down',
  ])) {
    return '$remote is getting too many requests. Wait a moment and try again.';
  }
  if (says(const [
    'no such host',
    'connection refused',
    'connection reset',
    'network is unreachable',
    'no route to host',
    'dial tcp',
    'i/o timeout',
    'timed out',
    'timeout',
    'deadline exceeded',
    'connectex',
  ])) {
    return isLocal
        ? 'It did not answer.'
        : '$remote did not answer. Check your internet connection, or try '
              'again later.';
  }
  if (says(const ['engine not ready', 'engine is not ready'])) {
    return 'The engine is not running yet.';
  }
  return 'Something went wrong while opening it.';
}

/// What repairs [remote] when its folder could not be listed because of [error]:
/// the words of the button, and the dialog behind it. Null when there is nothing
/// to repair, or nothing that a dialog can.
(String, Future<void> Function(BuildContext context))? folderRepair(
  WidgetRef ref,
  Remote remote,
  String error,
) {
  if (remote.isLocal) {
    return ref.watch(foldersNeedGrantProvider) && looksNotPermitted(error)
        ? (kAddFolderAgain, (_) => addFolderViaPicker(ref, startIn: remote.fs))
        : null;
  }
  final usesSignIn = ref.watch(remoteUsesSignInProvider(remote.type));
  final sharesGoogle = ref
      .watch(sharedGoogleRemotesProvider)
      .contains(remote.name);
  if (usesSignIn &&
      (looksLikeExpiredSignIn(error) ||
          sharesGoogle && looksRateLimited(error))) {
    return (
      'Sign in again',
      (context) => showReconnectRemoteDialog(context, remote),
    );
  }
  return looksLikeWrongPassword(error, usesSignIn: usesSignIn)
      ? (kEditRemote, (context) => showEditRemoteDialog(context, remote))
      : null;
}

const kEditRemote = 'Edit remote\u2026';
const kAddFolderAgain = 'Add the folder again\u2026';

/// How the card of [KitFolderFailed] looks.
@immutable
class KitFailedLook {
  const KitFailedLook({
    required this.card,
    required this.border,
    required this.text,
    required this.quietText,
    required this.accent,
    required this.onAccent,
    required this.button,
    required this.buttonBorder,
    required this.stoppedIcon,
    required this.diskIcon,
    required this.remoteIcon,
    this.radius = Radii.md,
    this.buttonRadius = Radii.sm,
    this.titleSize = 14,
    this.textSize = 12,
    this.buttonSize = const Size(80, 32),
  });

  final Color card;
  final Color border;
  final Color text;
  final Color quietText;

  /// The button that is the thing to do.
  final Color accent;
  final Color onAccent;

  /// The other button.
  final Color button;
  final Color buttonBorder;

  /// The user stopped it; a disk, or a remote, could not show the folder.
  final IconData stoppedIcon;
  final IconData diskIcon;
  final IconData remoteIcon;
  final double radius;
  final double buttonRadius;
  final double titleSize;
  final double textSize;
  final Size buttonSize;
}

/// In place of the files when a folder could not be listed at all.
class KitFolderFailed extends ConsumerStatefulWidget {
  const KitFolderFailed({super.key, required this.pane, required this.look});
  final int pane;
  final KitFailedLook look;

  @override
  ConsumerState<KitFolderFailed> createState() => _KitFolderFailedState();
}

class _KitFolderFailedState extends ConsumerState<KitFolderFailed> {
  bool _open = false;

  /// It takes a while, and this card can be gone by then.
  Future<void> _repair(Future<void> Function(BuildContext) dialog) async {
    final w = windowOf(context, ref);
    final pane = ref.read(paneProvider(widget.pane).notifier);
    final tab = pane.currentTab;
    await dialog(w.context);
    // Repaired or not, only a new listing can say so.
    await pane.refresh(tab: tab);
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final st = ref.watch(paneProvider(widget.pane));
    final (remote, error) = (st.remote, st.error);
    if (remote == null || error == null) return const SizedBox();
    final usesSignIn = ref.watch(remoteUsesSignInProvider(remote.type));
    final sharesGoogle = ref
        .watch(sharedGoogleRemotesProvider)
        .contains(remote.name);
    final repair = folderRepair(ref, remote, error);
    final stopped = error == kListingStopped;
    final name = st.path.isEmpty ? remote.name : st.path.split('/').last;
    void again() => ref.read(paneProvider(widget.pane).notifier).refresh();
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(look.buttonRadius),
    );
    final size = look.buttonSize;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.x4),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          liveRegion: true,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 400),
            padding: const EdgeInsets.all(Space.x5),
            decoration: BoxDecoration(
              color: look.card,
              border: Border.all(color: look.border),
              borderRadius: BorderRadius.circular(look.radius),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  stopped
                      ? look.stoppedIcon
                      : remote.isLocal
                      ? look.diskIcon
                      : look.remoteIcon,
                  size: 40,
                  color: look.quietText,
                ),
                const SizedBox(height: Space.x3),
                Text(
                  stopped
                      ? '${displayName(name)} was not loaded'
                      : 'Cannot show ${displayName(name)}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: look.titleSize,
                    fontWeight: FontWeight.w600,
                    color: look.text,
                  ),
                ),
                const SizedBox(height: Space.x1),
                Text(
                  folderFailureReason(
                    error,
                    remote: remote.name,
                    isLocal: remote.isLocal,
                    atTop: st.path.isEmpty,
                    usesSignIn: usesSignIn,
                    sharesGoogle: sharesGoogle,
                    needsGrant: ref.watch(foldersNeedGrantProvider),
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: look.textSize,
                    color: look.quietText,
                  ),
                ),
                const SizedBox(height: Space.x4),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: Space.x2,
                  runSpacing: Space.x2,
                  children: [
                    if (repair case (final label, final dialog))
                      FilledButton(
                        style: FilledButton.styleFrom(
                          shape: shape,
                          minimumSize: size,
                          textStyle: barButtonText(
                            context,
                            size: look.textSize,
                          ),
                        ),
                        onPressed: () => _repair(dialog),
                        child: Text(label),
                      ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        shape: shape,
                        minimumSize: size,
                        foregroundColor: repair != null
                            ? look.text
                            : look.onAccent,
                        backgroundColor: repair != null
                            ? look.button
                            : look.accent,
                        side: BorderSide(
                          color: repair != null
                              ? look.buttonBorder
                              : look.accent,
                        ),
                        textStyle: barButtonText(context, size: look.textSize),
                      ),
                      onPressed: again,
                      child: Text(stopped ? 'Load it' : 'Try again'),
                    ),
                  ],
                ),
                // Nothing went wrong, so there is nothing more to tell.
                if (!stopped) ...[
                  const SizedBox(height: Space.x2),
                  Disclosure(
                    label: 'Details',
                    expanded: _open,
                    onToggle: () => setState(() => _open = !_open),
                    children: [
                      SelectableText(
                        redactSensitive(error),
                        style: TextStyle(
                          fontSize: look.textSize,
                          color: look.quietText,
                        ),
                      ),
                    ],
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

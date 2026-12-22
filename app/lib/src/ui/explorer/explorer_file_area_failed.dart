import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/sign_in_failure.dart';
import '../../state/diagnostics.dart' show redactSensitive;
import '../../state/listing_error.dart';
import '../../state/reconnect.dart';
import '../add_remote_dialog.dart';
import '../commands/window_scope.dart';
import '../disclosure.dart';
import '../theme/tokens.dart';
import 'explorer_style.dart';

/// Why a folder could not be listed, in words for people. [error] is what the
/// engine said, which the card keeps under Details. A failure this does not know
/// is not given a cause.
String explorerFailureReason(
  String error, {
  required String remote,
  required bool isLocal,
  required bool atTop,
  bool usesSignIn = false,
}) {
  final e = error.toLowerCase();
  bool says(List<String> phrases) => phrases.any(e.contains);
  if (error == kListingStopped) return 'You stopped it before it had loaded.';
  if (says(const ["didn't find section in config file"])) {
    return '$remote is no longer set up in Airclone.';
  }
  if (signInFailureReason(error, remote: remote, usesSignIn: usesSignIn)
      case final why?) {
    return why;
  }
  if (looksLikeMissingFolder(error)) {
    return atTop && isLocal
        ? 'It is not connected, or it is not there any more.'
        : 'It is not there any more. It may have been moved, renamed or '
              'deleted.';
  }
  if (says(const [
    'permission denied',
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

/// In place of the files when a folder could not be listed at all.
class ExplorerFolderFailed extends ConsumerStatefulWidget {
  const ExplorerFolderFailed({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<ExplorerFolderFailed> createState() =>
      _ExplorerFolderFailedState();
}

class _ExplorerFolderFailedState extends ConsumerState<ExplorerFolderFailed> {
  bool _open = false;

  /// Signing in takes a while, and this card can be gone by then.
  Future<void> _signIn(BrowserState s) async {
    final w = windowOf(context, ref);
    final pane = ref.read(paneProvider(widget.pane).notifier);
    final tab = pane.currentTab;
    await showReconnectRemoteDialog(w.context, s.remote!);
    // Signed in or not, only a new listing can say so.
    await pane.refresh(tab: tab);
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final st = ref.watch(paneProvider(widget.pane));
    final (remote, error) = (st.remote, st.error);
    if (remote == null || error == null) return const SizedBox();
    final usesSignIn = ref.watch(remoteUsesSignInProvider(remote.type));
    final signIn = usesSignIn && looksLikeExpiredSignIn(error);
    final stopped = error == kListingStopped;
    final name = st.path.isEmpty ? remote.name : st.path.split('/').last;
    void again() => ref.read(paneProvider(widget.pane).notifier).refresh();
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.sm),
    );
    const size = Size(80, 32);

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
              color: s.flyout,
              border: Border.all(color: s.c.border),
              borderRadius: BorderRadius.circular(Radii.md),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  stopped
                      ? FluentIcons.dismiss_circle_20_regular
                      : remote.isLocal
                      ? FluentIcons.folder_prohibited_20_regular
                      : FluentIcons.cloud_dismiss_20_regular,
                  size: 40,
                  color: s.c.textMuted,
                ),
                const SizedBox(height: Space.x3),
                Text(
                  stopped ? '$name was not loaded' : 'Cannot show $name',
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: s.c.text,
                  ),
                ),
                const SizedBox(height: Space.x1),
                Text(
                  explorerFailureReason(
                    error,
                    remote: remote.name,
                    isLocal: remote.isLocal,
                    atTop: st.path.isEmpty,
                    usesSignIn: usesSignIn,
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: s.c.textMuted),
                ),
                const SizedBox(height: Space.x4),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: Space.x2,
                  runSpacing: Space.x2,
                  children: [
                    if (signIn)
                      FilledButton(
                        style: FilledButton.styleFrom(
                          shape: shape,
                          minimumSize: size,
                          textStyle: explorerButtonText(context),
                        ),
                        onPressed: () => _signIn(st),
                        child: const Text('Sign in again'),
                      ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        shape: shape,
                        minimumSize: size,
                        foregroundColor: signIn ? s.c.text : s.c.onPrimary,
                        backgroundColor: signIn ? s.field : s.c.primary,
                        side: BorderSide(
                          color: signIn ? s.c.borderStrong : s.c.primary,
                        ),
                        textStyle: explorerButtonText(context),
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
                        style: TextStyle(fontSize: 12, color: s.c.textMuted),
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

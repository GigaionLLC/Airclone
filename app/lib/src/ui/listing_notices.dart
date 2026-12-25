/// What a pane says about a listing that failed, is out of date, or came back
/// short. Shared by every layout.
///
/// Functions, not widgets: they use the pane's own context and `ref`, which
/// outlive the notice. Signing in takes a while, and the notice can be gone by
/// then.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/quick/quick_connections.dart';
import '../rclone/models/remote.dart';
import '../state/browser_controller.dart';
import '../state/build_flavor.dart' show kMacAppStoreWebUi;
import '../state/closed_folder.dart' show looksNotPermitted;
import '../state/diagnostics.dart' show redactSensitive;
import '../state/google_sign_in.dart';
import '../state/local_locations.dart' show foldersNeedGrantProvider;
import '../state/reconnect.dart';
import '../state/sign_in_failure.dart';
import 'add_remote_dialog.dart';
import 'quick_connect_dialog.dart';
import 'layout_kit/folder_failed.dart'
    show folderFailureReason, kAddFolderAgain;
import 'shell/sidebar_actions.dart' show addFolderViaPicker;
import 'theme/tokens.dart';

/// In place of the rows when the folder could not be listed at all.
Widget listingFailedMessage(
  BuildContext context,
  WidgetRef ref,
  int index,
  BrowserState state,
) {
  final c = AircloneTheme.of(context);
  final signInAgain = _signInAgain(context, ref, index, state);
  final closed = _closedFolder(ref, state);
  final refused = closed ?? _signInRefused(ref, state);
  return Padding(
    padding: const EdgeInsets.all(Space.x6),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (refused != null) ...[
          Text(
            refused,
            textAlign: TextAlign.center,
            style: TextStyle(color: c.error, fontSize: 13),
          ),
          const SizedBox(height: Space.x2),
        ],
        Text(
          redactSensitive(state.error!),
          textAlign: TextAlign.center,
          style: refused == null
              ? TextStyle(color: c.error, fontSize: 13)
              : TextStyle(color: c.textMuted, fontSize: 12),
        ),
        const SizedBox(height: Space.x4),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            if (signInAgain != null)
              FilledButton.icon(
                onPressed: signInAgain,
                icon: const Icon(Icons.login, size: 18),
                label: const Text('Sign in again'),
              ),
            if (closed != null && ref.watch(foldersNeedGrantProvider))
              FilledButton(
                onPressed: () async {
                  final pane = ref.read(paneProvider(index).notifier);
                  await addFolderViaPicker(ref, startIn: state.remote!.fs);
                  await pane.refresh();
                },
                child: const Text(kAddFolderAgain),
              ),
            OutlinedButton.icon(
              onPressed: ref.read(paneProvider(index).notifier).refresh,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Try again'),
            ),
          ],
        ),
      ],
    ),
  );
}

/// In plain words, when the remote did not let us in.
String? _signInRefused(WidgetRef ref, BrowserState state) {
  final remote = state.remote;
  if (remote == null) return null;
  return signInFailureReason(
    state.error!,
    remote: remote.name,
    usesSignIn: ref.watch(remoteUsesSignInProvider(remote.type)),
  );
}

/// In plain words, when macOS keeps a folder of this computer closed to the app.
String? _closedFolder(WidgetRef ref, BrowserState state) {
  final remote = state.remote;
  final needsGrant = ref.watch(foldersNeedGrantProvider);
  if (remote == null || !remote.isLocal || !looksNotPermitted(state.error!)) {
    return null;
  }
  if (!needsGrant && !kMacAppStoreWebUi) return null;
  return folderFailureReason(
    state.error!,
    remote: remote.name,
    isLocal: true,
    atTop: state.openFolder.isEmpty,
    needsGrant: needsGrant,
  );
}

/// Opens "Sign in again" for a listing that failed because the sign-in
/// stopped working, the one listing error with a one-press fix. Null for
/// every other failure.
VoidCallback? _signInAgain(
  BuildContext context,
  WidgetRef ref,
  int index,
  BrowserState state,
) {
  final remote = state.remote;
  final offer =
      remote != null &&
      (looksLikeExpiredSignIn(state.error) ||
          looksRateLimited(state.error) &&
              ref.watch(sharedGoogleRemotesProvider).contains(remote.name)) &&
      ref.watch(remoteUsesSignInProvider(remote.type));
  if (!offer) return null;
  return () async {
    await showReconnectRemoteDialog(context, remote);
    // Signed in or not, only a new listing can say so.
    if (!context.mounted) return;
    if (ref.read(paneProvider(index)).error != null) {
      await ref.read(paneProvider(index).notifier).refresh();
    }
  };
}

/// Above rows that a failed refresh could not replace: they may be out of
/// date, why, and what to do about it. Stays up while trying again, so the
/// rows are never unmarked and the list does not jump.
Widget staleListingBar(
  BuildContext context,
  WidgetRef ref,
  int index,
  BrowserState state,
) {
  final c = AircloneTheme.of(context);
  final signInAgain = _signInAgain(context, ref, index, state);
  final why = redactSensitive(state.error!);
  final message = Row(
    children: [
      Icon(Icons.sync_problem, size: 16, color: c.warning),
      const SizedBox(width: Space.x2),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Couldn't refresh this folder. What you see may be out of date.",
              style: TextStyle(color: c.text, fontSize: 12),
            ),
            Tooltip(
              message: why,
              child: Text(
                state.remote == null
                    ? why
                    : folderFailureReason(
                        state.error!,
                        remote: state.remote!.name,
                        isLocal: state.remote!.isLocal,
                        atTop: state.openFolder.isEmpty,
                        usesSignIn: ref.watch(
                          remoteUsesSignInProvider(state.remote!.type),
                        ),
                        sharesGoogle: ref
                            .watch(sharedGoogleRemotesProvider)
                            .contains(state.remote!.name),
                        needsGrant: ref.watch(foldersNeedGrantProvider),
                      ),
                style: TextStyle(color: c.textMuted, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    ],
  );
  final actions = Wrap(
    alignment: WrapAlignment.end,
    children: [
      if (signInAgain != null)
        TextButton(onPressed: signInAgain, child: const Text('Sign in again')),
      TextButton(
        // Never disabled: that would take a TV remote's focus off it.
        onPressed: ref.read(paneProvider(index).notifier).refresh,
        child: Text(state.loading ? 'Trying again…' : 'Try again'),
      ),
    ],
  );
  return Container(
    color: c.warningBg,
    padding: const EdgeInsets.symmetric(
      horizontal: Space.x3,
      vertical: Space.x1,
    ),
    child: LayoutBuilder(
      // A phone or a narrow pane has no room for the buttons beside the text.
      builder: (_, box) => box.maxWidth < 480
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                message,
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            )
          : Row(
              children: [
                Expanded(child: message),
                const SizedBox(width: Space.x2),
                actions,
              ],
            ),
    ),
  );
}

/// Below the files of a remote that uses the Google sign-in every rclone app
/// shares: what Google changes, and the way out. Below, not above: it can come a
/// moment after the rows, and those must stay where they are. Null when there is
/// nothing to say, or it was closed for this remote.
Widget? googleSignInBar(BuildContext context, WidgetRef ref, Remote? remote) {
  if (remote == null || !ref.watch(showsGoogleNoticeProvider(remote.name))) {
    return null;
  }
  final c = AircloneTheme.of(context);
  final message = Row(
    children: [
      Icon(Icons.info_outline, size: 16, color: c.info),
      const SizedBox(width: Space.x2),
      Expanded(
        child: Text(
          ref.watch(googleLimitsNowProvider)
              ? 'Google now limits the sign-in that every rclone app shares, so '
                    'this cloud can be slow. Your own sign-in avoids that.'
              : 'From April 1, 2027, Google limits the sign-in that every '
                    'rclone app shares, and this cloud will be slow. Your own '
                    'sign-in avoids that.',
          style: TextStyle(color: c.text, fontSize: 12),
        ),
      ),
    ],
  );
  final actions = Wrap(
    alignment: WrapAlignment.end,
    children: [
      TextButton(
        onPressed: () => launchUrl(
          Uri.parse(kGoogleNewsUrl),
          mode: LaunchMode.externalApplication,
        ),
        child: const Text('Why?'),
      ),
      TextButton(
        onPressed: () => showReconnectRemoteDialog(context, remote),
        child: const Text('Set up my own'),
      ),
      IconButton(
        tooltip: 'Close',
        iconSize: 16,
        visualDensity: VisualDensity.compact,
        color: c.textMuted,
        onPressed: () =>
            ref.read(googleNoticeClosedProvider.notifier).close(remote.name),
        icon: const Icon(Icons.close),
      ),
    ],
  );
  return Container(
    color: c.info.withValues(alpha: 0.12),
    padding: const EdgeInsets.symmetric(
      horizontal: Space.x3,
      vertical: Space.x1,
    ),
    child: LayoutBuilder(
      builder: (_, box) => box.maxWidth < 560
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                message,
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            )
          : Row(
              children: [
                Expanded(child: message),
                const SizedBox(width: Space.x2),
                actions,
              ],
            ),
    ),
  );
}

/// Above the files of a server opened with Quick Connect, until it is closed for
/// that one. Null for every other place.
Widget? quickConnectBar(BuildContext context, WidgetRef ref, Remote? remote) {
  if (remote == null || !remote.temporary) return null;
  final all = ref.watch(quickConnectionsProvider);
  final connection = all.where((q) => q.name == remote.name).firstOrNull;
  if (connection == null ||
      ref.watch(_quickBarsClosedProvider).contains(connection)) {
    return null;
  }
  final c = AircloneTheme.of(context);
  final message = Row(
    children: [
      Icon(Icons.bolt, size: 16, color: c.primary),
      const SizedBox(width: Space.x2),
      Expanded(
        child: Text(
          'Temporary connection. It is gone when you close Airclone.',
          style: TextStyle(color: c.text, fontSize: 12),
        ),
      ),
    ],
  );
  final actions = Wrap(
    alignment: WrapAlignment.end,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      TextButton(
        onPressed: () => saveQuickConnection(context, ref, connection),
        child: const Text('Save this connection'),
      ),
      TextButton(
        onPressed: () => askDisconnectQuick(context, ref, connection),
        child: const Text('Disconnect'),
      ),
      IconButton(
        tooltip: 'Close',
        iconSize: 16,
        visualDensity: VisualDensity.compact,
        color: c.textMuted,
        onPressed: () => ref
            .read(_quickBarsClosedProvider.notifier)
            .update((closed) => {...closed, connection}),
        icon: const Icon(Icons.close),
      ),
    ],
  );
  return Container(
    color: c.primary.withValues(alpha: 0.1),
    padding: const EdgeInsets.symmetric(
      horizontal: Space.x3,
      vertical: Space.x1,
    ),
    child: LayoutBuilder(
      builder: (_, box) => box.maxWidth < 560
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                message,
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            )
          : Row(
              children: [
                Expanded(child: message),
                const SizedBox(width: Space.x2),
                actions,
              ],
            ),
    ),
  );
}

final _quickBarsClosedProvider = StateProvider<Set<QuickConnection>>(
  (_) => const {},
);

/// `1 item` / `N items` — used in both hidden-name surfaces below.
String _items(int n) => n == 1 ? '1 item' : '$n items';

/// The empty-pane message for a listing rclone returned NOTHING from because
/// it could not decrypt the names. Replaces "Empty folder", which is the wrong
/// answer here and the expensive one: it sends the user looking for missing
/// data instead of a mismatched key.
Widget hiddenNamesMessage(AircloneColors c, int n) => Padding(
  padding: const EdgeInsets.all(Space.x6),
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.lock_outline, size: 28, color: c.warning),
      const SizedBox(height: Space.x3),
      Text(
        '${_items(n)} hidden',
        style: TextStyle(
          color: c.text,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: Space.x2),
      Text(
        'rclone could not decrypt their names, so it returned none of them. '
        "This folder is not empty — the crypt remote's password or salt "
        'probably does not match the data it wraps.',
        textAlign: TextAlign.center,
        style: TextStyle(color: c.textMuted, fontSize: 12, height: 1.4),
      ),
    ],
  ),
);

/// The same fact as a strip above a listing that DID return entries — some of
/// them were still withheld.
Widget hiddenNamesBanner(AircloneColors c, int n) => Container(
  padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: Space.x2),
  color: c.warningBg,
  child: Row(
    children: [
      Icon(Icons.lock_outline, size: 16, color: c.warning),
      const SizedBox(width: Space.x2),
      Expanded(
        child: Text(
          '${_items(n)} hidden here: rclone could not decrypt the names. '
          "The crypt remote's password or salt may not match this data.",
          style: TextStyle(color: c.textMuted, fontSize: 11),
        ),
      ),
    ],
  ),
);

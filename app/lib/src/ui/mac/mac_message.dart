/// What stands in the place of files while there are none to show.
library;

import '../../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/diagnostics.dart' show redactSensitive;
import '../../state/google_sign_in.dart';
import '../../state/layout_options.dart';
import '../../state/local_locations.dart';
import '../../state/reconnect.dart' show remoteUsesSignInProvider;
import '../commands/window_scope.dart';
import '../layout_kit/facts.dart' show countOf;
import '../layout_kit/folder_failed.dart';
import '../theme/tokens.dart';
import 'mac_icons.dart';
import 'mac_style.dart';

/// What is known of a folder. Empty only after a listing that succeeded, and
/// [failed] only without rows: a failed refresh keeps showing what was there.
enum MacFolderState { notAsked, loading, failed, empty, shown }

MacFolderState macFolderState(BrowserState s, String folder) {
  final rows = s.childrenOf(folder);
  final first = folder == s.path;
  if (rows != null && s.shownIn(folder, rows).isNotEmpty) {
    return MacFolderState.shown;
  }
  if (first ? s.loading : s.tree.loading.contains(folder)) {
    return MacFolderState.loading;
  }
  if ((first ? s.error : s.tree.errors[folder]) != null) {
    return MacFolderState.failed;
  }
  return rows == null ? MacFolderState.notAsked : MacFolderState.empty;
}

/// The message for [folder] of a pane, or nothing while it has rows. For a whole
/// pane and for one column alike.
class MacFolderMessage extends ConsumerWidget {
  const MacFolderMessage({super.key, required this.pane, this.folder});
  final int pane;

  /// Null is the folder that is open.
  final String? folder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(paneProvider(pane));
    final remote = s.remote;
    if (remote == null) return const SizedBox();
    final at = folder ?? s.openFolder;
    final ctrl = ref.read(paneProvider(pane).notifier);
    final name = at.isEmpty ? remote.name : at.split('/').last;
    switch (macFolderState(s, at)) {
      case MacFolderState.shown:
        return const SizedBox();
      case MacFolderState.notAsked || MacFolderState.loading:
        return MacMessage.loading(name: name);
      case MacFolderState.empty:
        if (at == s.path && s.isBigFolderIncomplete) {
          return const SizedBox();
        }
        final hidden =
            s.columns?.listings[at]?.hiddenNames ??
            (at == s.path ? s.hiddenUndecryptable : 0);
        final leftOut = s.leftOutIn(at);
        if (hidden == 0 && leftOut > 0) {
          return MacMessage(
            glyph: Glyph.hidden,
            title: countOf(leftOut, 'hidden item'),
            text: 'Nothing else is in this folder.',
            actions: [
              (
                'Show hidden files',
                () => ref
                    .read(layoutOptionsProvider.notifier)
                    .change((o) => o.copyWith(hiddenItems: true)),
              ),
            ],
          );
        }
        return MacMessage(
          glyph: hidden > 0 ? Glyph.encrypt : Glyph.folder,
          title: hidden > 0 ? 'Names cannot be read' : 'Empty folder',
          text: hidden == 0
              ? null
              : hidden == 1
              ? '1 name could not be decrypted.'
              : '$hidden names could not be decrypted.',
        );
      case MacFolderState.failed:
        return _failed(context, ref, remote, at, name, ctrl);
    }
  }

  Widget _failed(
    BuildContext context,
    WidgetRef ref,
    Remote remote,
    String at,
    String name,
    BrowserController ctrl,
  ) {
    final s = ref.watch(paneProvider(pane));
    final error = (at == s.path ? s.error : s.tree.errors[at])!;
    final usesSignIn = ref.watch(remoteUsesSignInProvider(remote.type));
    final sharesGoogle = ref
        .watch(sharedGoogleRemotesProvider)
        .contains(remote.name);
    final needsGrant = ref.watch(foldersNeedGrantProvider);
    final stopped = error == kListingStopped;
    final tab = ctrl.currentTab;
    // The folder of this message, whatever is open by then.
    Future<void> again() => at == s.path
        ? ctrl.refresh(tab: tab)
        : ctrl.reloadFolders([at], tab: tab);
    return MacMessage(
      glyph: stopped
          ? Glyph.folder
          : remote.isLocal
          ? Glyph.folderBlocked
          : Glyph.cloudOff,
      title: stopped
          ? '${displayName(name)} was not loaded'
          : 'Cannot show ${displayName(name)}',
      text: folderFailureReason(
        error,
        remote: remote.name,
        isLocal: remote.isLocal,
        atTop: at.isEmpty,
        usesSignIn: usesSignIn,
        sharesGoogle: sharesGoogle,
        needsGrant: needsGrant,
      ),
      details: stopped ? null : redactSensitive(error),
      actions: [
        if (folderRepair(ref, remote, error) case (final label, final dialog))
          (
            label,
            () async {
              await dialog(windowOf(context, ref).context);
              // Repaired or not, only a new listing can say so.
              await again();
            },
          ),
        (stopped ? 'Load it' : 'Try again', again),
      ],
    );
  }
}

/// An icon, a title, a line or two, and buttons. It scrolls where it does not
/// fit, as in a narrow column or with large text.
class MacMessage extends StatelessWidget {
  const MacMessage({
    super.key,
    this.glyph,
    required this.title,
    this.text,
    this.details,
    this.actions = const [],
  }) : _busy = false;

  /// [name] is only said to a screen reader: a spinner needs no words.
  const MacMessage.loading({super.key, required String name})
    : title = name,
      glyph = null,
      text = null,
      details = null,
      actions = const [],
      _busy = true;

  final Glyph? glyph;
  final String title;
  final String? text;

  /// What the engine said, in a tooltip on the title.
  final String? details;

  /// The first is the thing to do.
  final List<(String, VoidCallback)> actions;
  final bool _busy;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    if (_busy) {
      return Center(
        child: Semantics(
          label: 'Loading $title',
          liveRegion: true,
          child: SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: s.detail),
          ),
        ),
      );
    }
    Widget heading = Text(
      title,
      textAlign: TextAlign.center,
      style: s.text(13, weight: FontWeight.w600),
    );
    if (details case final said?) {
      heading = Tooltip(message: said, child: heading);
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.x3),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          liveRegion: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (glyph case final glyph?) ...[
                  MacIcon(glyph, size: 32, color: s.detail),
                  const SizedBox(height: Space.x2),
                ],
                heading,
                if (text case final text?) ...[
                  const SizedBox(height: Space.x1),
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: s.text(12, color: s.detail),
                  ),
                ],
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: Space.x3),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: Space.x2,
                    runSpacing: Space.x2,
                    children: [
                      for (final (label, run) in actions)
                        OutlinedButton(onPressed: run, child: Text(label)),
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

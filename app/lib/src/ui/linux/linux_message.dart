/// What stands in the place of files while there are none to show, and the
/// message at the bottom of the window.
library;

import '../../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/diagnostics.dart' show redactSensitive;
import '../../state/google_sign_in.dart';
import '../../state/layout_options.dart';
import '../../state/local_locations.dart' show foldersNeedGrantProvider;
import '../../state/reconnect.dart';
import '../commands/window_scope.dart';
import '../layout_kit/folder_failed.dart';
import '../theme/tokens.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_style.dart';

/// What is known of a folder. [empty] only after a listing that succeeded,
/// [failed] only without rows, since a failed refresh keeps what was there, and
/// [allHidden] when there is something that is not shown.
enum LinuxFolderState { loading, failed, empty, allHidden, shown }

LinuxFolderState linuxFolderState(BrowserState s) {
  final rows = s.openEntries;
  if (rows.isNotEmpty) {
    return s.shownIn(s.openFolder, rows).isEmpty
        ? LinuxFolderState.allHidden
        : LinuxFolderState.shown;
  }
  if (s.openLoading) return LinuxFolderState.loading;
  return s.openError != null ? LinuxFolderState.failed : LinuxFolderState.empty;
}

/// The page for the open folder of [pane], or nothing while it has rows.
class LinuxFolderMessage extends ConsumerWidget {
  const LinuxFolderMessage({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(paneProvider(pane));
    final remote = s.remote;
    if (remote == null) return const SizedBox();
    final at = s.openFolder;
    final name = at.isEmpty ? remote.name : at.split('/').last;
    switch (linuxFolderState(s)) {
      case LinuxFolderState.shown:
        return const SizedBox();
      case LinuxFolderState.loading:
        return LinuxMessage.loading(name: name);
      case LinuxFolderState.allHidden:
        final n = s.leftOutIn(at);
        return LinuxMessage(
          glyph: Glyph.hidden,
          title: n == 1 ? '1 hidden file' : '$n hidden files',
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
      case LinuxFolderState.empty:
        if (at == s.path && s.isBigFolderIncomplete) {
          return const SizedBox();
        }
        final locked = at == s.path ? s.hiddenUndecryptable : 0;
        return LinuxMessage(
          glyph: locked > 0 ? Glyph.encrypt : Glyph.folder,
          title: locked > 0 ? 'Names cannot be read' : 'Folder is empty',
          text: locked == 0
              ? null
              : locked == 1
              ? '1 name could not be decrypted.'
              : '$locked names could not be decrypted.',
        );
      case LinuxFolderState.failed:
        return _failed(context, ref, remote, at, name, s.openError!);
    }
  }

  Widget _failed(
    BuildContext context,
    WidgetRef ref,
    Remote remote,
    String at,
    String name,
    String error,
  ) {
    final usesSignIn = ref.watch(remoteUsesSignInProvider(remote.type));
    final sharesGoogle = ref
        .watch(sharedGoogleRemotesProvider)
        .contains(remote.name);
    final stopped = error == kListingStopped;
    final pane = ref.read(paneProvider(this.pane).notifier);
    final tab = pane.currentTab;
    // This tab, whichever is in front by then.
    Future<void> again() => pane.refresh(tab: tab);
    return LinuxMessage(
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
        needsGrant: ref.watch(foldersNeedGrantProvider),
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

/// A large pale icon, a title, a line of text and a button where there is
/// something to do. It scrolls where it does not fit.
class LinuxMessage extends StatelessWidget {
  const LinuxMessage({
    super.key,
    this.glyph,
    required this.title,
    this.text,
    this.details,
    this.actions = const [],
  }) : _busy = false;

  /// [name] is only said to a screen reader: a ring needs no words.
  const LinuxMessage.loading({super.key, required String name})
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

  /// Less room than this and the icon is smaller, then gone.
  static const double _roomy = 420;
  static const double _tight = 240;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    if (_busy) {
      return Center(
        child: Semantics(
          label: 'Loading $title',
          liveRegion: true,
          child: SizedBox.square(
            dimension: 32,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: s.color.second,
            ),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final small = box.maxHeight < _roomy || box.maxWidth < _roomy;
        Widget heading = Text(
          title,
          textAlign: TextAlign.center,
          style: small ? s.bigTitle : s.pageTitle,
        );
        if (details case final said?) {
          heading = Tooltip(message: said, child: heading);
        }
        return Center(
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.all(Space.x4),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              liveRegion: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (glyph case final glyph?
                        when box.maxHeight >= _tight) ...[
                      LinuxIcon(
                        glyph,
                        size: small
                            ? LinuxSizes.pageIcon / 2
                            : LinuxSizes.pageIcon,
                        color: s.color.offIcon,
                      ),
                      const SizedBox(height: Space.x4),
                    ],
                    heading,
                    if (text case final text?) ...[
                      const SizedBox(height: Space.x2),
                      Text(
                        displayText(text),
                        textAlign: TextAlign.center,
                        style: s.body,
                      ),
                    ],
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: Space.x5),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: LinuxSizes.cardRadius,
                        runSpacing: LinuxSizes.cardRadius,
                        children: [
                          for (final (i, (label, run)) in actions.indexed)
                            LinuxTextButton(
                              label: label,
                              action: i == 0
                                  ? LinuxAction.main
                                  : LinuxAction.other,
                              onPressed: run,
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
      },
    );
  }
}

/// What the layout changes about the theme of the whole app, so that the
/// messages every shared action shows look like this one's, and all text is in
/// the font of the system.
ThemeData linuxTheme(ThemeData base, DeviceForm form) {
  final c = base.brightness == Brightness.dark
      ? LinuxColors.dark
      : LinuxColors.light;
  final fonts = LinuxStyle.fonts;
  TextTheme own(TextTheme t) => t.apply(
    fontFamily: fonts.first,
    fontFamilyFallback: fonts.skip(1).toList(),
  );
  return base.copyWith(
    textTheme: own(base.textTheme),
    primaryTextTheme: own(base.primaryTextTheme),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.message,
      actionTextColor: Colors.white,
      actionBackgroundColor: c.messageButton,
      contentTextStyle: TextStyle(
        color: Colors.white,
        fontSize: LinuxStyle.textSize,
        fontFamily: fonts.first,
        fontFamilyFallback: fonts.skip(1).toList(),
      ),
      elevation: 0,
      shape: const StadiumBorder(),
      // On a television nothing is only said in passing, and the edges are lost.
      // Under fingers there is a strip of buttons at the bottom.
      insetPadding: switch (form) {
        DeviceForm.tv => const EdgeInsets.all(LinuxSizes.tvInset),
        DeviceForm.phone || DeviceForm.tablet => const EdgeInsets.all(
          LinuxSizes.messageInset,
        ).copyWith(bottom: LinuxSizes.messageInset + 56),
        _ => const EdgeInsets.all(LinuxSizes.messageInset),
      },
    ),
  );
}

/// The message at the bottom, for what only this layout says. It takes the place
/// of the one before it, and may never be the only way to undo something.
void showLinuxMessage(
  BuildContext context,
  String text, {
  (String, VoidCallback)? action,
}) => ScaffoldMessenger.maybeOf(context)
  ?..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: Text(displayText(text)),
      duration: LinuxStyle.messageTime,
      action: action == null
          ? null
          : SnackBarAction(label: action.$1, onPressed: action.$2),
    ),
  );

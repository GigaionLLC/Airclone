import 'package:flutter/material.dart';

import '../state/android_native.dart';
import '../state/host_platform.dart';
import '../state/open_external.dart';
import 'icons/app_glyph.dart';
import 'theme/motion.dart';
import 'theme/tokens.dart';
import '../state/build_flavor.dart';

/// Actions offered when right-clicking a file or folder row.
enum FileMenuAction {
  folderSize,
  select,
  showInFolder,
  open,
  preview,
  openExternal,
  share,
  openWith,
  revealInFolder,
  openTerminal,
  copyPath,
  checksums,
  showThumbnail,
  download,
  copy,
  cut,
  paste,
  copyTo,
  moveTo,
  rename,
  delete,
  publicLink,
  openInOtherPane,
  compress,
  extractHere,
  extractTo,
  listArchive,
  setSyncSource,
  syncToHere,
}

/// Actions offered when right-clicking empty space in a pane.
enum EmptyMenuAction {
  calculateSizes,
  paste,
  undo,
  setSyncSource,
  syncToHere,
  newFolder,
  refresh,
  selectAll,
  openTerminal,
}

/// A source label short enough for a menu row. The tail is the part that
/// identifies a folder, so a long path loses its head, not its end.
String _shortLabel(String label) =>
    label.length <= 34 ? label : '…${label.substring(label.length - 33)}';

/// One row (or a separator) in a context menu.
class _Entry<T> {
  const _Entry.item(
    this.value,
    this.icon,
    this.label, {
    this.glyph,
    this.danger = false,
  }) : isDivider = false;
  const _Entry.divider()
    : value = null,
      icon = null,
      glyph = null,
      label = null,
      danger = false,
      isDivider = true;

  final T? value;
  final IconData? icon;

  /// Instead of [icon], for what no icon font has a sign for.
  final Glyph? glyph;
  final String? label;
  final bool danger;
  final bool isDivider;
}

_Entry<T> _item<T>(
  T value,
  IconData? icon,
  String label, {
  Glyph? glyph,
  bool danger = false,
}) => _Entry<T>.item(value, icon, label, glyph: glyph, danger: danger);

/// Shows the rich right-click menu for a file/folder row and resolves to the
/// chosen [FileMenuAction], or `null` if dismissed. Appears instantly (no fetch,
/// no scale-in) at [globalPosition].
Future<FileMenuAction?> showFileContextMenu(
  BuildContext context,
  Offset globalPosition, {
  required bool isDir,
  String? folderSizeLabel,
  required bool canPaste,
  bool canPublicLink = false,
  bool isLocal = false,
  bool isArchive = false,
  bool canOpenTerminal = false,
  String? showThumbnailLabel,
  bool canSelect = false,
  bool showInFolder = false,
  bool advanced = false,
  String syncSourceLabel = '',
}) {
  final entries = <_Entry<FileMenuAction>>[
    // Touch entry point to multi-select: picks this item and drops the pane into
    // selection mode (tap toggles others; the phone selection bar takes over).
    if (canSelect) ...[
      _item(FileMenuAction.select, Icons.check_circle_outline, 'Select'),
      const _Entry.divider(),
    ],
    // A search result lives somewhere under the pane's folder; this leaves the
    // results for that folder with the entry selected.
    if (showInFolder)
      _item(
        FileMenuAction.showInFolder,
        Icons.drive_folder_upload_outlined,
        'Show in folder',
      ),
    if (isDir && folderSizeLabel != null)
      _item(FileMenuAction.folderSize, Icons.straighten, folderSizeLabel),
    if (isDir)
      _item(FileMenuAction.open, Icons.folder_open_outlined, 'Open')
    else ...[
      _item(FileMenuAction.preview, Icons.visibility_outlined, 'Preview'),
      // Hand the file to another app (a video player, a photo viewer, an editor)
      // when the in-app preview isn't the right tool. Cloud objects are staged
      // to the app cache first — see open_external.dart. Skipped for a LOCAL
      // file on desktop, which already gets the sharper "Open with default app"
      // below; on a phone that row is absent, so this is its only route. On iOS
      // it opens QuickLook (#49).
      if (canOpenExternally && !(isLocal && HostPlatform.isDesktop))
        _item(
          FileMenuAction.openExternal,
          Icons.open_in_new,
          '$openExternallyLabel…',
        ),
      // Phones only: a television has nothing to share to, and a desktop has no
      // share sheet ([ExternalOpenMode.share] degrades there to a plain open).
      if (canOpenExternally &&
          (HostPlatform.isIOS ||
              (HostPlatform.isAndroid && !androidIsTelevision)))
        _item(FileMenuAction.share, Icons.ios_share, 'Share…'),
    ],
    // Local files/folders interop with the OS via official, verifiable actions.
    // Desktop only: phones have no "open a path with the default app" /
    // file-explorer reveal (those spawn OS processes).
    if (isLocal && HostPlatform.isDesktop) ...[
      if (!isDir)
        _item(
          FileMenuAction.openWith,
          Icons.open_in_new_outlined,
          'Open with default app',
        ),
      // Reveal spawns a process (`open -R` / `explorer /select,` / dbus-send),
      // so a store build cannot offer it. "Open with default app" above stays:
      // it goes through url_launcher (NSWorkspace), not a spawn.
      if (subprocessAllowedHere)
        _item(
          FileMenuAction.revealInFolder,
          Icons.folder_open_outlined,
          'Show in File Explorer',
        ),
    ] else if (!isLocal && !HostPlatform.isAndroid)
      // Android's folder picker returns SAF content:// URIs, which rclone's
      // local backend can't write to — phones download via Copy → Paste into
      // a local folder instead.
      _item(FileMenuAction.download, Icons.download_outlined, 'Download'),
    if (canOpenTerminal)
      _item(FileMenuAction.openTerminal, Icons.terminal, 'Open in Terminal'),
    _item(FileMenuAction.copyPath, Icons.content_copy_outlined, 'Copy path'),
    if (!isDir)
      _item(FileMenuAction.checksums, Icons.tag_outlined, 'Checksums…'),
    // Only for a file whose thumbnail is not made unasked: it is not on this
    // device, or large. The default is to draw none rather than download it
    // silently; this is how a user asks for that one file anyway.
    if (showThumbnailLabel != null)
      _item(
        FileMenuAction.showThumbnail,
        Icons.cloud_download_outlined,
        showThumbnailLabel,
      ),
    const _Entry.divider(),
    _item(FileMenuAction.copy, Icons.copy_outlined, 'Copy'),
    _item(FileMenuAction.cut, Icons.content_cut_outlined, 'Cut'),
    if (canPaste)
      _item(FileMenuAction.paste, Icons.content_paste_outlined, 'Paste'),
    const _Entry.divider(),
    _item(FileMenuAction.copyTo, Icons.drive_file_move_outline, 'Copy to…'),
    _item(
      FileMenuAction.moveTo,
      Icons.drive_file_move_rtl_outlined,
      'Move to…',
    ),
    if (isDir)
      _item(
        FileMenuAction.openInOtherPane,
        null,
        'Open on the other side',
        glyph: Glyph.openInOtherPane,
      ),
    // Folders only. A sync's endpoints are directories, and offering it on a
    // file would mark something that cannot be synced from.
    if (advanced && isDir) ...[
      const _Entry.divider(),
      _item(
        FileMenuAction.setSyncSource,
        Icons.my_location_outlined,
        'Set as sync source',
      ),
      if (syncSourceLabel.isNotEmpty)
        _item(
          FileMenuAction.syncToHere,
          Icons.sync_outlined,
          'Sync ${_shortLabel(syncSourceLabel)} into this folder…',
          danger: true,
        ),
    ],
    // Archive: Compress anything; Extract/List only for a recognised archive.
    // rclone exposes no RC method for archives, so this shells out to the
    // `rclone archive` CLI - impossible in a store build, which may not spawn and
    // bundles no binary. The leading divider is inside the gate so hiding the
    // block cannot leave two dividers stacked.
    if (subprocessAllowedHere) ...[
      const _Entry.divider(),
      _item(FileMenuAction.compress, Icons.folder_zip_outlined, 'Compress…'),
      if (isArchive) ...[
        _item(
          FileMenuAction.extractHere,
          Icons.unarchive_outlined,
          'Extract here',
        ),
        _item(
          FileMenuAction.extractTo,
          Icons.drive_folder_upload_outlined,
          'Extract to…',
        ),
        _item(
          FileMenuAction.listArchive,
          Icons.list_alt_outlined,
          'List contents…',
        ),
      ],
    ],
    const _Entry.divider(),
    _item(FileMenuAction.rename, Icons.edit_outlined, 'Rename'),
    _item(FileMenuAction.delete, Icons.delete_outline, 'Delete', danger: true),
    if (canPublicLink) ...[
      const _Entry.divider(),
      _item(FileMenuAction.publicLink, Icons.link_outlined, 'Get public link'),
    ],
  ];
  return _show<FileMenuAction>(context, globalPosition, entries);
}

/// Shows the right-click menu for empty pane space and resolves to the chosen
/// [EmptyMenuAction], or `null` if dismissed. [canPaste] reveals Paste.
/// [advanced] reveals the sync-source block (Settings → Advanced), which is
/// where a one-way sync belongs: it deletes. [syncSourceLabel] is the currently
/// marked source, non-empty only when syncing into HERE is possible — the mark
/// exists and does not overlap this folder.
Future<EmptyMenuAction?> showEmptyContextMenu(
  BuildContext context,
  Offset globalPosition, {
  required bool canPaste,
  String? undoLabel,
  String? sizesLabel,
  bool canOpenTerminal = false,
  bool advanced = false,
  String syncSourceLabel = '',
}) {
  final entries = <_Entry<EmptyMenuAction>>[
    if (canPaste)
      _item(EmptyMenuAction.paste, Icons.content_paste_outlined, 'Paste'),
    if (undoLabel != null) _item(EmptyMenuAction.undo, Icons.undo, undoLabel),
    if (sizesLabel != null)
      _item(EmptyMenuAction.calculateSizes, Icons.straighten, sizesLabel),
    if (advanced) ...[
      const _Entry.divider(),
      _item(
        EmptyMenuAction.setSyncSource,
        Icons.my_location_outlined,
        'Set as sync source',
      ),
      // Named, not just "Sync to here": the source was chosen minutes ago and
      // somewhere else entirely, so the row itself has to say what is about to
      // overwrite this folder.
      if (syncSourceLabel.isNotEmpty)
        _item(
          EmptyMenuAction.syncToHere,
          Icons.sync_outlined,
          'Sync ${_shortLabel(syncSourceLabel)} to here…',
          danger: true,
        ),
      const _Entry.divider(),
    ],
    _item(
      EmptyMenuAction.newFolder,
      Icons.create_new_folder_outlined,
      'New folder',
    ),
    _item(EmptyMenuAction.refresh, Icons.refresh_outlined, 'Refresh'),
    _item(EmptyMenuAction.selectAll, Icons.select_all_outlined, 'Select all'),
    if (canOpenTerminal) ...[
      const _Entry.divider(),
      _item(EmptyMenuAction.openTerminal, Icons.terminal, 'Open in Terminal'),
    ],
  ];
  return _show<EmptyMenuAction>(context, globalPosition, entries);
}

Future<T?> _show<T>(
  BuildContext context,
  Offset globalPosition,
  List<_Entry<T>> entries,
) {
  return Navigator.of(context).push(
    _ContextMenuRoute<T>(
      position: globalPosition,
      colors: AircloneTheme.of(context),
      entries: entries,
      transitionDuration: motionDuration(
        context,
        const Duration(milliseconds: 60),
      ),
    ),
  );
}

/// A near-instant popup route for the context menu: no barrier tint, an almost
/// imperceptible fade, and no scale/grow animation — so it feels as snappy as a
/// native OS menu.
class _ContextMenuRoute<T> extends PopupRoute<T> {
  _ContextMenuRoute({
    required this.position,
    required this.colors,
    required this.entries,
    required this.transitionDuration,
  });

  final Offset position;
  final AircloneColors colors;
  final List<_Entry<T>> entries;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => 'Dismiss menu';

  @override
  final Duration transitionDuration;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return CustomSingleChildLayout(
      delegate: _MenuLayout(position, MediaQuery.of(context).size),
      child: _MenuPanel<T>(
        colors: colors,
        entries: entries,
        onSelected: (v) => Navigator.of(context).pop(v),
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FadeTransition(opacity: animation, child: child);
  }
}

/// Positions the menu at the cursor, nudged to stay on screen.
class _MenuLayout extends SingleChildLayoutDelegate {
  _MenuLayout(this.target, this.screen);
  final Offset target;
  final Size screen;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(
        constraints.biggest,
      ).deflate(const EdgeInsets.all(4));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var x = target.dx;
    var y = target.dy;
    if (x + childSize.width > screen.width) {
      x = screen.width - childSize.width - 4;
    }
    if (y + childSize.height > screen.height) {
      y = screen.height - childSize.height - 4;
    }
    return Offset(x.clamp(4, screen.width), y.clamp(4, screen.height));
  }

  @override
  bool shouldRelayout(_MenuLayout oldDelegate) =>
      oldDelegate.target != target || oldDelegate.screen != screen;
}

class _MenuPanel<T> extends StatelessWidget {
  const _MenuPanel({
    required this.colors,
    required this.entries,
    required this.onSelected,
  });

  final AircloneColors colors;
  final List<_Entry<T>> entries;
  final void Function(T value) onSelected;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surfaceRaised,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: colors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(vertical: Space.x1),
        // In a low window, or with large text, its end would be out of reach.
        child: SingleChildScrollView(
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final e in entries)
                  if (e.isDivider)
                    Divider(
                      height: 9,
                      thickness: 1,
                      color: colors.border,
                      indent: Space.x2,
                      endIndent: Space.x2,
                    )
                  else
                    _MenuRow<T>(
                      colors: colors,
                      entry: e,
                      onTap: () => onSelected(e.value as T),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({
    required this.colors,
    required this.entry,
    required this.onTap,
  });

  final AircloneColors colors;
  final _Entry<T> entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = entry.danger ? colors.error : colors.text;
    return InkWell(
      onTap: onTap,
      hoverColor: colors.primary.withValues(alpha: 0.10),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x3,
          vertical: Space.x2,
        ),
        child: Row(
          children: [
            if (entry.glyph case final glyph?)
              AppGlyph(
                glyph,
                size: 18,
                color: colors.textMuted,
                style: GlyphStyle.soft,
              )
            else
              Icon(
                entry.icon,
                size: 18,
                color: entry.danger ? colors.error : colors.textMuted,
              ),
            const SizedBox(width: Space.x3),
            Text(
              entry.label ?? '',
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: Space.x5),
          ],
        ),
      ),
    );
  }
}

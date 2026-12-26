import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';
import 'column_header.dart';
import 'file_icon.dart';
import 'folder_size_cell.dart';
import 'file_tap.dart';
import 'format.dart';
import 'native_drag.dart';
import 'pane_drag.dart';
import 'theme/tokens.dart';
import 'touch.dart';
import 'tv_row_actions.dart';

import '../state/display_name.dart';

/// One Details row: icon · name · size · modified · ⋯, shared by the flat list
/// and the tree so the two cannot drift apart (tree-view plan §4.B).
///
/// The row knows nothing about WHERE the file lives. The caller decides what
/// "selected" means, what a drag carries, and where a drop lands — which is
/// the point: in the tree those come from the row's own parent folder, and a
/// row that read `state.path` for itself would rebuild the v0.5.0 bug.
class FileRow extends ConsumerStatefulWidget {
  const FileRow({
    super.key,
    required this.file,
    required this.selected,
    required this.selectionMode,
    required this.dragData,
    required this.onOpen,
    required this.onToggle,
    required this.onPreview,
    required this.onContextMenu,
    required this.onDropInto,
    this.indent = 0,
    this.leading,
    this.cursor = false,
    this.tapOpensFolder = true,
    this.showDetails = true,
    this.onlineOnly = false,
    this.subtitle,
    this.showModified = true,
    this.undoToggle,
  });

  final RcloneFile file;

  /// A muted second label after the name — a search result's folder. Null in
  /// the browser, where every row's folder is the pane's.
  final String? subtitle;

  /// False drops the Modified column — search results, whose scan skips
  /// modification times (`noModTime`) and would show an empty column.
  final bool showModified;

  /// True when this is a cloud placeholder whose contents are not on this
  /// device. Shown with a cloud icon so the download prompt on opening it is
  /// expected rather than a surprise.
  final bool onlineOnly;

  final bool selected;

  /// Touch multi-select mode: a plain tap toggles the row (folders included)
  /// instead of opening/previewing — the phone convention.
  final bool selectionMode;

  /// What dragging this row carries. Built by the caller so the parent path
  /// inside it is the row's real folder.
  final PaneDragData dragData;

  /// Double-click (and single tap on a folder when [tapOpensFolder]).
  final VoidCallback onOpen;
  final VoidCallback onToggle;

  /// Takes [onToggle] back when the click turns out to start a double-click.
  /// Null where toggling again does that, which is every multi-select list.
  final VoidCallback? undoToggle;
  final VoidCallback onPreview;
  final void Function(Offset globalPosition) onContextMenu;
  final void Function(PaneDragData) onDropInto;

  /// Left inset before [leading] — the tree's depth indentation.
  final double indent;

  /// Whether to draw the Size and Modified columns.
  ///
  /// False only where the row genuinely has no room for them: the tree on a
  /// narrow pane, where those two fixed columns plus the indentation would
  /// leave the name nothing to occupy. Dropping them is what lets the tree
  /// keep its indentation on a phone, and the indentation IS the tree — a
  /// tree squeezed to zero indent is just a list with arrows.
  final bool showDetails;

  /// A slot before the icon — the tree's disclosure arrow. Null in the list.
  final Widget? leading;

  /// Draw the keyboard-cursor outline (the tree's focused row).
  final bool cursor;

  /// Whether a single tap on a folder opens it (the flat list navigates into
  /// it) rather than selecting it (the tree selects; expansion is the arrow
  /// or a double-click).
  final bool tapOpensFolder;

  @override
  ConsumerState<FileRow> createState() => _FileRowState();
}

class _FileRowState extends ConsumerState<FileRow> {
  bool _hover = false;

  /// The row's ⋯ button, kept out of D-pad traversal on a television — see
  /// [tvSkippableFocusNode] for why.
  late final FocusNode _menuFocus = tvSkippableFocusNode('file row actions');

  @override
  void dispose() {
    _menuFocus.dispose();
    super.dispose();
  }

  void _setHover(bool v) {
    if (_hover != v) setState(() => _hover = v);
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final onOpen = widget.onOpen;
    final onToggle = widget.onToggle;
    final onPreview = widget.onPreview;
    final onContextMenu = widget.onContextMenu;
    final selected = widget.selected;

    final c = AircloneTheme.of(context);
    final t = AircloneTheme.tokensOf(context);
    final widths = ref.watch(columnWidthsProvider);

    // Skins with dividers (Airclone) use a flat full-width fill + bottom line;
    // divider-less skins (Explorer/Finder) use a rounded selection + hover fill.
    final Color? rowColor = selected
        ? c.primary.withValues(alpha: 0.12)
        : (_hover ? c.surfaceSunken.withValues(alpha: 0.7) : null);

    final BoxBorder? border;
    if (widget.cursor) {
      border = Border.all(color: c.primary.withValues(alpha: 0.7));
    } else if (t.rowDividers) {
      border = Border(
        bottom: BorderSide(color: c.border.withValues(alpha: 0.4)),
      );
    } else {
      border = null;
    }

    final VoidCallback onTap;
    // Null when the tap opens something; see [FileTapTarget.undoTap].
    VoidCallback? undoTap = widget.undoToggle ?? onToggle;
    if (widget.selectionMode) {
      onTap = onToggle;
    } else if (file.isDir) {
      onTap = widget.tapOpensFolder ? onOpen : onToggle;
      if (widget.tapOpensFolder) undoTap = null;
    } else {
      onTap = isTouchPrimary ? onPreview : onToggle;
    }

    final base = MouseRegion(
      onEnter: (_) => _setHover(true),
      onExit: (_) => _setHover(false),
      child: GestureDetector(
        onSecondaryTapUp: (d) => onContextMenu(d.globalPosition),
        // Touch: long-press = the row's context menu (no right button), and a
        // single tap opens/previews (phone file-manager convention) instead of
        // toggling selection.
        onLongPressStart: (d) => onContextMenu(d.globalPosition),
        child: FileTapTarget(
          id: (
            widget.dragData.remote.fs,
            widget.dragData.parentPath,
            file.name,
          ),
          onTap: onTap,
          undoTap: undoTap,
          onDoubleTap: file.isDir ? onOpen : onPreview,
          child: Container(
            height: AircloneTheme.rowHeightOf(context),
            padding: const EdgeInsets.symmetric(horizontal: Space.x3),
            decoration: BoxDecoration(
              color: rowColor,
              borderRadius: t.rowDividers && !widget.cursor
                  ? null
                  : BorderRadius.circular(t.selectionRadius),
              border: border,
            ),
            child: Row(
              children: [
                if (widget.indent > 0) SizedBox(width: widget.indent),
                ?widget.leading,
                SizedBox(
                  width: 22,
                  child: selected
                      ? Icon(Icons.check_box, size: 16, color: c.primary)
                      : Icon(
                          widget.onlineOnly ? kOnlineOnlyIcon : iconFor(file),
                          size: 17,
                          color: widget.onlineOnly
                              ? c.textMuted
                              : iconColorFor(file, c),
                        ),
                ),
                const SizedBox(width: Space.x2),
                Expanded(
                  child: widget.subtitle == null
                      ? Text(
                          displayName(file.name),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.text, fontSize: t.bodySize),
                        )
                      : NameWithSubtitle(
                          name: file.name,
                          subtitle: widget.subtitle!,
                          nameStyle: TextStyle(
                            color: c.text,
                            fontSize: t.bodySize,
                          ),
                          subtitleStyle: TextStyle(
                            color: c.textFaint,
                            fontSize: 12,
                          ),
                        ),
                ),
                if (widget.showDetails) ...[
                  const SizedBox(width: Space.x2),
                  SizedBox(
                    width: widths.size,
                    child: file.isDir
                        ? FolderSizeCell(
                            at: (
                              remote: widget.dragData.remote,
                              path: joinPath(
                                widget.dragData.parentPath,
                                file.name,
                              ),
                            ),
                            style: TextStyle(color: c.textFaint, fontSize: 12),
                          )
                        : Text(
                            humanSize(file.size),
                            textAlign: TextAlign.right,
                            style: TextStyle(color: c.textFaint, fontSize: 12),
                          ),
                  ),
                  if (widget.showModified) ...[
                    const SizedBox(width: Space.x2),
                    SizedBox(
                      width: widths.modified,
                      child: Text(
                        relativeTime(file.modTime),
                        textAlign: TextAlign.right,
                        style: TextStyle(color: c.textFaint, fontSize: 12),
                      ),
                    ),
                  ],
                ],
                SizedBox(
                  width: 28,
                  child: Builder(
                    builder: (bctx) => IconButton(
                      // A television reported the D-pad drifting onto this
                      // button while moving through the list. Directional
                      // traversal picks by geometry, and a second focusable in
                      // a right-hand column is a second thing UP/DOWN can land
                      // on - so on a TV this stops being a traversal stop and
                      // the row answers RIGHT instead (see [TvRowMenuKey]). It
                      // stays visible and clickable for a pointer.
                      focusNode: _menuFocus,
                      icon: Icon(Icons.more_vert, size: 15, color: c.textFaint),
                      tooltip: 'Actions',
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        final box = bctx.findRenderObject() as RenderBox?;
                        final pos = box == null
                            ? Offset.zero
                            : box.localToGlobal(box.size.center(Offset.zero));
                        onContextMenu(pos);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Folders accept in-app drops (copy INTO the folder). The whole row is the
    // drag source — drop it in-app OR onto the OS (local files copy out).
    Widget row = base;
    if (file.isDir) {
      row = NativePaneDropRegion(
        onDrop: widget.onDropInto,
        highlightColor: c.primary,
        child: base,
      );
    }

    // TV only: RIGHT opens this row's actions, replacing the arrow-key route to
    // the ⋯ that [tvSkippableFocusNode] just removed. A no-op everywhere else.
    return TvRowMenuKey(
      onMenu: onContextMenu,
      child: NativePaneDraggable(data: widget.dragData, child: row),
    );
  }
}

/// A name and a muted label after it on one line, the NAME first.
///
/// An even split of the width cut both to a few letters on a phone (search
/// results read "long-…  Airclo…"). The name now gets its full width, and the
/// label whatever is left; only a name too long for the row shares it, 70/30,
/// so the label never vanishes entirely.
@visibleForTesting
class NameWithSubtitle extends StatelessWidget {
  const NameWithSubtitle({
    super.key,
    required this.name,
    required this.subtitle,
    required this.nameStyle,
    required this.subtitleStyle,
  });

  final String name;
  final String subtitle;
  final TextStyle nameStyle;
  final TextStyle subtitleStyle;

  static const double _gap = Space.x2;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        // Measured in the style the Text will actually render with: without
        // the inherited font, the name measured narrower than it drew and was
        // cut while the folder had room to spare (phone emulator).
        text: TextSpan(
          text: displayName(name),
          style: DefaultTextStyle.of(context).style.merge(nameStyle),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final natural = painter.width.ceilToDouble();
      painter.dispose();
      final room = (box.maxWidth - _gap).clamp(0.0, double.infinity);
      final nameWidth = natural <= room * 0.7 ? natural : room * 0.7;
      return Row(
        children: [
          SizedBox(
            width: nameWidth,
            child: Text(
              displayName(name),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: nameStyle,
            ),
          ),
          const SizedBox(width: _gap),
          Expanded(
            child: Text(
              displayName(subtitle),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: subtitleStyle,
            ),
          ),
        ],
      );
    },
  );
}

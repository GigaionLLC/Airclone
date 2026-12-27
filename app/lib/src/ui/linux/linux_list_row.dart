import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../folder_size_cell.dart';
import '../../state/folder_sizes.dart';

import '../../state/diagnostics.dart' show redactSensitive;
import '../../state/linux_options.dart';
import '../../state/tree_state.dart';
import 'linux_grid_tile.dart' show linuxWhere;
import 'linux_icons.dart';
import 'linux_item.dart';
import 'linux_list_view.dart';
import 'linux_rows.dart';
import 'linux_style.dart';

/// How an item stands out. Being selected and having the keyboard are two things:
/// a grey ground, and a frame that shows only after a key was used.
@immutable
class LinuxItemLook {
  const LinuxItemLook({
    required this.index,
    required this.hover,
    this.selected = false,
    this.framed = false,
    this.dropTarget = false,
    this.pale = false,
  });

  final int index;

  /// The index of the item under the pointer. Only the ground follows it, so a
  /// moving pointer builds no names and pictures again.
  final ValueListenable<int?> hover;
  final bool selected;
  final bool framed;
  final bool dropTarget;

  /// A hidden item, or one that was cut.
  final bool pale;
}

/// The ground of an item, and the frame around it.
class LinuxItemGround extends StatelessWidget {
  const LinuxItemGround({
    super.key,
    required this.look,
    required this.radius,
    required this.child,
  });

  final LinuxItemLook look;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final c = s.color;
    final corners = BorderRadius.circular(radius);
    // Where colors are only two, a shade does not say that it is selected.
    final Border? frame = look.dropTarget
        ? Border.all(color: c.dropFrame, width: LinuxSizes.dropFrame)
        : look.framed
        ? Border.all(color: c.fileFrame, width: LinuxSizes.frame)
        : s.lines && look.selected
        ? Border.all(color: c.text)
        : null;
    return ValueListenableBuilder(
      valueListenable: look.hover,
      builder: (_, at, child) {
        final under = at == look.index;
        final ground = look.selected
            ? (under ? c.selectedHover : c.selected)
            : under
            ? c.hover
            : null;
        return Container(
          decoration: ground == null
              ? null
              : BoxDecoration(color: ground, borderRadius: corners),
          foregroundDecoration: frame == null
              ? null
              : BoxDecoration(borderRadius: corners, border: frame),
          child: child,
        );
      },
      child: child,
    );
  }
}

/// One row of the list: the picture, the name, and the columns that fit.
class LinuxListRow extends StatelessWidget {
  const LinuxListRow({
    super.key,
    required this.row,
    required this.name,
    required this.art,
    required this.fit,
    this.sizeAt,
    required this.look,
    this.open = false,
    this.loading = false,
    this.fullDates = false,
  });

  final LinuxRow row;
  final FolderSizeAddress? sizeAt;
  final String name;
  final Widget art;
  final LinuxListFit fit;
  final LinuxItemLook look;

  /// The folder is open in place, and its listing is on its way.
  final bool open;
  final bool loading;
  final bool fullDates;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final file = row.file!;
    String text(LinuxColumn c) => switch (c) {
      LinuxColumn.size => linuxSize(file),
      LinuxColumn.type => linuxKind(file),
      LinuxColumn.modified => linuxDate(context, file.modTime, full: fullDates),
    };
    final small = row.where != null
        ? linuxWhere(row)
        : [
            for (final c in fit.below)
              if (text(c) case final t when t.isNotEmpty) t,
          ].join(', ');
    final body = s.body.copyWith(
      height: LinuxSizes.nameLine / LinuxStyle.textSize,
    );
    return LinuxItemGround(
      look: look,
      radius: LinuxSizes.radius,
      child: Opacity(
        opacity: look.pale ? LinuxItemArt.hiddenOpacity : 1,
        child: LayoutBuilder(
          builder: (context, box) {
            // However deep it is, a name keeps some room.
            final columns = fit.columns.values.fold(0.0, (a, b) => a + b);
            final most = max(
              0.0,
              box.maxWidth - fit.menu - columns - fit.nameAt(0) - _leastName,
            );
            final deep = min(row.depth * LinuxSizes.indent, most);
            return Row(
              children: [
                SizedBox(width: LinuxSizes.listIconStart + deep),
                if (fit.arrows)
                  SizedBox(
                    width: LinuxSizes.arrow,
                    child: !row.isDir
                        ? null
                        : loading
                        ? Center(
                            child: SizedBox.square(
                              dimension: 10,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                                color: s.color.second,
                              ),
                            ),
                          )
                        // The files hear of the press; see `_down`.
                        : IgnorePointer(
                            child: LinuxFolderArrow(open: open, onTap: () {}),
                          ),
                  ),
                SizedBox.square(dimension: fit.icon, child: art),
                const SizedBox(width: LinuxSizes.listNameGap),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: LinuxSizes.pillPadding,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinuxName(name, style: body),
                        if (small.isNotEmpty)
                          Text(
                            small,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.caption,
                          ),
                      ],
                    ),
                  ),
                ),
                if (file.isDir &&
                    sizeAt != null &&
                    !fit.columns.containsKey(LinuxColumn.size))
                  FolderSizeCell(at: sizeAt!, style: s.caption),
                for (final MapEntry(key: column, value: width)
                    in fit.columns.entries)
                  Container(
                    width: width,
                    padding: EdgeInsetsDirectional.only(
                      end: column == LinuxColumn.modified
                          ? linuxDateEnd(full: fullDates)
                          : LinuxSizes.tabGap,
                    ),
                    alignment: column == LinuxColumn.modified
                        ? AlignmentDirectional.centerEnd
                        : AlignmentDirectional.centerStart,
                    child:
                        column == LinuxColumn.size &&
                            file.isDir &&
                            sizeAt != null
                        ? FolderSizeCell(
                            at: sizeAt!,
                            style: body.copyWith(color: s.color.second),
                          )
                        : Text(
                            text(column),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: body.copyWith(color: s.color.second),
                          ),
                  ),
                // The files hear of the press; see `_down`.
                if (fit.menu > 0)
                  SizedBox(
                    width: fit.menu,
                    child: Center(
                      child: LinuxIcon(Glyph.moreVertical, color: s.color.text),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  static const double _leastName = 100;
}

/// Dates end under each other.
double linuxDateEnd({required bool full}) =>
    full ? LinuxSizes.listFullDateEnd : LinuxSizes.listDateEnd;

/// Under a folder that is open in place and has no files to show: why.
class LinuxNoteRow extends StatelessWidget {
  const LinuxNoteRow({
    super.key,
    required this.note,
    required this.fit,
    required this.hidden,
  });

  final TreeRow note;
  final LinuxListFit fit;

  /// How many are there that are not shown.
  final int hidden;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final bad = note.kind == TreeRowKind.error;
    final why = redactSensitive(note.message);
    final text = Text(
      bad
          ? note.stale
                ? 'May be out of date. Could not load it again: $why'
                : 'Could not show this folder: $why'
          : hidden == 0
          ? 'Folder is empty'
          : hidden == 1
          ? '1 hidden file'
          : '$hidden hidden files',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: bad ? s.body.copyWith(color: s.color.dangerText) : s.second,
    );
    return Padding(
      padding: EdgeInsetsDirectional.only(start: fit.iconAt(note.depth)),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: bad ? Tooltip(message: why, child: text) : text,
      ),
    );
  }
}

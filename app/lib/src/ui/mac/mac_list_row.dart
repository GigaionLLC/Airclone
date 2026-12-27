import 'package:flutter/material.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart' show TreeRow, TreeRowKind;
import '../../state/diagnostics.dart' show redactSensitive;
import '../layout_kit/facts.dart' show countOf;
import 'mac_entries.dart';
import '../folder_size_cell.dart';
import '../pane_drag.dart' show joinPath;
import 'mac_item.dart';
import 'mac_list_header.dart';
import 'mac_style.dart';

/// One file or folder in the list or in the search results. The stripes are
/// drawn behind all rows by the view.
class MacListRow extends StatelessWidget {
  const MacListRow({super.key, required this.item, required this.columns});
  final MacItem item;
  final Map<MacListColumn, double> columns;

  static final _wideDate = DateTime(2020, 5, 28, 22, 48);

  /// From the start of the rows to the name of [row], and before that to its
  /// arrow.
  static double nameStart(TreeRow row) =>
      arrowStart(row) +
      MacSizes.arrowRoom +
      MacSizes.listIcon +
      MacSizes.listCellPadding;
  static double arrowStart(TreeRow row) =>
      MacSizes.listInset + row.depth * MacSizes.listIndent;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final f = item.file;
    final selected = item.selected;
    final quiet = selected ? s.onSelectionQuiet : s.detail;
    const round = Radius.circular(MacSizes.listRadius);
    final height = s.size.listRow;

    Widget cell(MacListColumn c) => switch (c) {
      MacListColumn.name => _name(s),
      MacListColumn.where => _text(item.where ?? '', s, quiet),
      MacListColumn.modified => LayoutBuilder(
        builder: (context, box) {
          // One wide date decides, so that a column has all or none in full.
          final widest = macDate(context, _wideDate, long: true);
          final fits =
              macTextWidth(context, widest, s.text(13)) <=
              box.maxWidth - 2 * MacSizes.listCellPadding;
          return _text(macDate(context, f.modTime, long: fits), s, quiet);
        },
      ),
      MacListColumn.size =>
        f.isDir
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MacSizes.listCellPadding,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FolderSizeCell(
                    at: (
                      remote: item.remote,
                      path: joinPath(item.row.parentPath, f.name),
                    ),
                    style: s.rowText.copyWith(color: quiet),
                  ),
                ),
              )
            : _text(macSize(f), s, quiet, align: TextAlign.end),
      MacListColumn.kind => _text(macKind(f), s, quiet),
    };

    return MacItemSemantics(
      item: item,
      child: Container(
        height: height,
        margin: const EdgeInsets.symmetric(horizontal: MacSizes.listInset),
        decoration: BoxDecoration(
          color: selected ? s.selection : null,
          borderRadius: BorderRadius.vertical(
            top: item.selectedAbove ? Radius.zero : round,
            bottom: item.selectedBelow ? Radius.zero : round,
          ),
        ),
        foregroundDecoration: item.ringed || item.dropTarget
            ? BoxDecoration(
                borderRadius: const BorderRadius.all(round),
                border: Border.all(color: s.accent, width: MacSizes.ring),
              )
            : null,
        child: Row(
          children: [
            for (final MapEntry(key: c, value: width) in columns.entries)
              SizedBox(width: width, child: cell(c)),
          ],
        ),
      ),
    );
  }

  Widget _name(MacStyle s) {
    final selected = item.selected;
    final color = selected ? s.onSelection : s.name;
    return Row(
      children: [
        SizedBox(width: item.row.depth * MacSizes.listIndent),
        if (item.busy)
          SizedBox(
            width: MacSizes.arrowRoom,
            child: Center(
              child: SizedBox.square(
                dimension: MacSizes.sortIcon,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: selected ? s.onSelectionQuiet : s.detail,
                ),
              ),
            ),
          )
        else if (item.open case final open?)
          MacFolderArrow(
            open: open,
            color: selected
                ? s.onSelectionQuiet
                : item.failed
                ? s.app.error
                : s.detail,
          )
        else
          const SizedBox(width: MacSizes.arrowRoom),
        Opacity(
          opacity: item.faded ? .5 : 1,
          child: MacItemArt(
            remote: item.remote,
            folder: item.row.parentPath,
            file: item.file,
            size: MacSizes.listIcon,
          ),
        ),
        const SizedBox(width: MacSizes.listCellPadding),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: MacSizes.listCellPadding),
            child:
                item.editor ??
                MacName(
                  item.name,
                  style: s.text(
                    13,
                    color: item.faded ? color.withValues(alpha: .5) : color,
                  ),
                ),
          ),
        ),
      ],
    );
  }

  static Widget _text(
    String text,
    MacStyle s,
    Color color, {
    TextAlign align = TextAlign.start,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: MacSizes.listCellPadding),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: s.text(13, color: color),
    ),
  );
}

/// In the place of the files of a folded-out folder that has none, or that could
/// not be listed.
class MacListNote extends StatelessWidget {
  const MacListNote({
    super.key,
    required this.row,
    this.leftOut = 0,
    required this.onAgain,
  });
  final TreeRow row;

  /// How many files in the folder are hidden, and not shown.
  final int leftOut;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final bad = row.kind == TreeRowKind.error;
    final folder = row.parentPath.split('/').last;
    final why = redactSensitive(row.message);
    final text = Text(
      !bad
          ? (leftOut > 0 ? countOf(leftOut, 'hidden item') : 'Empty folder')
          : row.stale
          ? 'May be out of date: $why'
          : 'Cannot show ${displayName(folder)}: $why',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: s.text(13, color: bad ? s.app.error : s.detail),
    );
    return Padding(
      padding: EdgeInsets.only(
        left: MacListRow.arrowStart(row) + MacSizes.arrowRoom,
        right: MacSizes.listInset,
      ),
      child: Row(
        children: [
          Flexible(
            child: bad ? Tooltip(message: why, child: text) : text,
          ),
          if (bad)
            Semantics(
              button: true,
              label: 'Try again to show ${displayName(folder)}',
              onTap: onAgain,
              child: ExcludeSemantics(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onAgain,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MacSizes.listCellPadding,
                    ),
                    child: Text(
                      'Try again',
                      style: s.text(
                        13,
                        color: s.accent,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

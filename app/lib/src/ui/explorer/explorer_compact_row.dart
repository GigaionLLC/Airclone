import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';

import '../../state/display_name.dart';
import '../../state/file_type_label.dart';
import '../format.dart';
import '../folder_size_cell.dart';
import '../../state/folder_sizes.dart';
import '../theme/tokens.dart';
import 'explorer_file_area_details.dart' show explorerDate;
import 'explorer_style.dart';

/// A file in the Details of the compact form: the name, and under it what a
/// wider window has in columns. Fills the box it is given.
class ExplorerCompactRow extends StatelessWidget {
  const ExplorerCompactRow({
    super.key,
    required this.file,
    required this.name,
    required this.art,
    this.editor,
    this.faded = false,
    this.where,
    this.sizeAt,
  });
  final RcloneFile file;
  final FolderSizeAddress? sizeAt;

  /// The name to show, which is the new one while a rename is under way.
  final String name;
  final Widget art;

  /// Edits the name in its place.
  final Widget? editor;
  final bool faded;

  /// The folder it is in, instead of what else is known about it: for a result
  /// of a search.
  final String? where;

  static const _name = 14.0;
  static const _facts = 12.0;
  static const artSize = 40.0;

  static double heightOf(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    return max(60, (text.scale(_name) + text.scale(_facts)) * 1.36 + 20);
  }

  @override
  Widget build(BuildContext context) {
    final c = ExplorerStyle.of(context).c;
    final facts =
        where ??
        [
          if (!file.isDir && file.size >= 0) humanSize(file.size),
          file.modTime == null
              ? fileTypeLabel(file)
              : explorerDate(context, file.modTime),
        ].join('  \u00b7  ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.x1),
      child: Row(
        children: [
          art,
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                editor ??
                    Text(
                      displayName(name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: _name,
                        height: 1.36,
                        color: faded ? c.text.withValues(alpha: .55) : c.text,
                      ),
                    ),
                Text(
                  facts,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _facts,
                    height: 1.36,
                    color: c.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (file.isDir && sizeAt != null) ...[
            const SizedBox(width: Space.x1),
            FolderSizeCell(
              at: sizeAt!,
              style: TextStyle(fontSize: _facts, color: c.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Whether an item is picked, in the corner of it while some are.
class ExplorerCompactTick extends StatelessWidget {
  const ExplorerCompactTick({super.key, required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    // Its state is said by the item itself.
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(color: s.content, shape: BoxShape.circle),
        child: Icon(
          on
              ? FluentIcons.checkmark_circle_24_filled
              : FluentIcons.circle_24_regular,
          size: 24,
          color: on ? s.c.primary : s.c.textMuted,
        ),
      ),
    );
  }
}

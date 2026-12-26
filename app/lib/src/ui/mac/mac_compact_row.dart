import 'dart:math';

import 'package:flutter/material.dart';

import '../folder_size_cell.dart';
import '../pane_drag.dart' show joinPath;
import 'mac_entries.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_style.dart';

import '../../state/display_name.dart';

/// A file in the list of the narrow form: its name, and under it what a wider
/// window has in columns. Fills the box it is given.
class MacCompactRow extends StatelessWidget {
  const MacCompactRow({super.key, required this.item, this.ticked});
  final MacItem item;

  /// Whether it is picked, while items are being picked.
  final bool? ticked;

  static const _line = 1.3;

  /// Every row is as high, so that a list knows where each one is.
  static double heightOf(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    final lines =
        text.scale(MacSizes.compactName) + text.scale(MacSizes.compactFact);
    return max(MacSizes.compactRow, lines * _line + 16);
  }

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final f = item.file;
    final facts =
        item.where ??
        [
          if (f.modTime != null) macDate(context, f.modTime),
          if (!f.isDir && f.size >= 0)
            macSize(f)
          else if (f.modTime == null || f.isDir)
            macKind(f),
        ].join(' \u00b7 ');
    final marked = item.selected || item.ringed || item.dropTarget;
    return MacItemSemantics(
      item: item,
      child: Container(
        color: marked ? s.accent.withValues(alpha: .12) : null,
        padding: const EdgeInsetsDirectional.only(start: MacSizes.compactInset),
        child: Opacity(
          opacity: item.faded ? .5 : 1,
          child: Row(
            children: [
              if (ticked case final on?) ...[
                MacTick(on: on),
                const SizedBox(width: 12),
              ],
              SizedBox.square(
                dimension: MacSizes.compactArt,
                child: Center(
                  child: MacItemArt(
                    remote: item.remote,
                    folder: item.row.parentPath,
                    file: f,
                    size: MacSizes.compactArt,
                    largestIcon: 34,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                // The line begins where the names do.
                child: Container(
                  height: double.infinity,
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: s.barLine)),
                  ),
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            item.editor ??
                                MacName(
                                  displayName(item.name),
                                  style: TextStyle(
                                    fontSize: MacSizes.compactName,
                                    height: _line,
                                    color: s.name,
                                  ),
                                ),
                            Text(
                              facts,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: MacSizes.compactFact,
                                height: _line,
                                color: s.detail,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (f.isDir)
                        FolderSizeCell(
                          at: (
                            remote: item.remote,
                            path: joinPath(item.row.parentPath, f.name),
                          ),
                          style: TextStyle(
                            color: s.detail,
                            fontSize: MacSizes.compactFact,
                          ),
                        ),
                      if (f.isDir && ticked == null) ...[
                        const SizedBox(width: 6),
                        MacIcon(
                          Glyph.chevronRight,
                          size: 16,
                          color: s.glyphOff,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Whether an item is picked. The item itself says so to a screen reader.
class MacTick extends StatelessWidget {
  const MacTick({super.key, required this.on});
  final bool on;

  static const double size = 24;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? s.accent : s.content,
          border: Border.all(color: on ? s.accent : s.detail, width: 1.5),
        ),
        child: on
            ? const MacIcon(Glyph.check, size: 15, color: Colors.white)
            : null,
      ),
    );
  }
}

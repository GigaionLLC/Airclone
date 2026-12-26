/// What every view of files here draws, whichever package it belongs to: the
/// picture of an item, its name, the arrow of a folder, and dates and sizes as
/// text.
library;

import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart' show BrowserState;
import '../../state/file_type_label.dart';
import '../explorer/explorer_item_art.dart';
import '../format.dart';
import 'mac_icons.dart';
import 'mac_style.dart';

/// The picture of [file], which was listed in [folder]: its thumbnail where
/// there may be one, or else its icon. Nothing here goes by the folder a pane
/// shows, so it is right in a column and in a folded-out row too.
class MacItemArt extends StatelessWidget {
  const MacItemArt({
    super.key,
    required this.remote,
    required this.folder,
    required this.file,
    required this.size,
    this.largestIcon = double.infinity,
    this.cloudMark = true,
  });

  final Remote remote;
  final String folder;
  final RcloneFile file;
  final double size;

  /// An icon stays smaller than a picture would be.
  final double largestIcon;

  /// Mark a file whose contents are not on this device.
  final bool cloudMark;

  @override
  Widget build(BuildContext context) => ExplorerItemArt(
    // It asks this for nothing but where the file is.
    state: BrowserState(remote: remote, path: folder),
    file: file,
    size: size,
    largestIcon: largestIcon,
    cloudMark: cloudMark,
    iconOf: (size) => MacFileIcon(file: file, size: size),
  );
}

/// A file name in the room there is. One that does not fit loses its middle, so
/// that its ending stays: `2026-0...png`. It then shows whole in a tooltip, and
/// a screen reader always hears it whole.
///
/// It needs to know its room, so it does not go into an `IntrinsicWidth`.
class MacName extends StatelessWidget {
  const MacName(
    this.name, {
    super.key,
    required this.style,
    this.lines = 1,
    this.align = TextAlign.start,
  });

  final String name;
  final TextStyle style;
  final int lines;
  final TextAlign align;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final safe = displayName(name);
      final shown = macShortName(
        context,
        safe,
        style: style,
        room: box.maxWidth,
        lines: lines,
      );
      final text = Text(
        shown,
        maxLines: lines,
        softWrap: lines > 1,
        overflow: TextOverflow.clip,
        textAlign: align,
        semanticsLabel: safe,
        style: style,
      );
      return shown == safe
          ? text
          : Tooltip(message: safe, excludeFromSemantics: true, child: text);
    },
  );
}

/// [name], or as much of its start as fits [room] with the end behind it.
String macShortName(
  BuildContext context,
  String name, {
  required TextStyle style,
  required double room,
  int lines = 1,
}) {
  if (!room.isFinite) return name;
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: lines,
  );
  final full = DefaultTextStyle.of(context).style.merge(style);
  bool fits(String text) {
    painter
      ..text = TextSpan(text: text, style: full)
      ..layout(maxWidth: lines > 1 ? max(0, room) : double.infinity);
    return !painter.didExceedMaxLines && painter.width <= room;
  }

  try {
    if (fits(name)) return name;
    final all = name.characters;
    // The ending with a few letters before it, which often tell files apart.
    final dot = name.lastIndexOf('.');
    final ending = dot <= 0 ? 0 : name.substring(dot).characters.length;
    final tail = ending == 0 || ending > 8
        ? 4
        : min(ending + 2, all.length ~/ 2);
    String cut(int head, int tail) =>
        '${all.take(head)}\u2026${all.takeLast(tail)}';
    for (final end in [tail, tail ~/ 2, 0]) {
      var (low, high) = (0, all.length - end);
      while (low < high) {
        final middle = (low + high + 1) ~/ 2;
        fits(cut(middle, end)) ? low = middle : high = middle - 1;
      }
      if (low > 0) return cut(low, end);
    }
    return '\u2026';
  } finally {
    painter.dispose();
  }
}

/// How wide [text] is on one line, for a column that is fitted to what is in it.
double macTextWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// The thin arrow of a folder. [open] is null in a column, where it only says
/// that there is something behind the row; otherwise a press on it folds.
class MacFolderArrow extends StatelessWidget {
  const MacFolderArrow({super.key, this.open, this.onTap, required this.color});
  final bool? open;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final arrow = SizedBox(
      width: MacSizes.arrowRoom,
      child: Center(
        child: MacIcon(
          open ?? false ? Glyph.chevronDown : Glyph.chevronRight,
          size: MacSizes.arrowIcon,
          color: color,
        ),
      ),
    );
    if (onTap == null) return ExcludeSemantics(child: arrow);
    return Semantics(
      button: true,
      expanded: open,
      label: open ?? false ? 'Fold in' : 'Fold out',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: arrow,
      ),
    );
  }
}

/// "Today at 4:14 PM", "Yesterday at ...", and "Jun 3, 2026" before that, with
/// the time where there is room for it: [long]. Two dashes when it is not known.
String macDate(
  BuildContext context,
  DateTime? time, {
  bool long = false,
  DateTime? now,
}) {
  if (time == null) return '--';
  final at = time.toLocal();
  final words = MaterialLocalizations.of(context);
  final clock = words.formatTimeOfDay(
    TimeOfDay.fromDateTime(at),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  final today = (now ?? DateTime.now()).toLocal();
  // By the calendar, since a day can have 23 or 25 hours.
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  return switch (days) {
    0 => 'Today at $clock',
    1 => 'Yesterday at $clock',
    _ =>
      long
          ? '${words.formatShortDate(at)} at $clock'
          : words.formatShortDate(at),
  };
}

/// Two dashes for a folder, and for a size the remote does not tell: unknown is
/// never 0.
String macSize(RcloneFile file) =>
    file.isDir || file.size < 0 ? '--' : humanSize(file.size);

String macKind(RcloneFile file) => file.isDir ? 'Folder' : fileTypeLabel(file);

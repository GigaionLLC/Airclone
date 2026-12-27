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
import '../size_total.dart';
import 'linux_icons.dart';
import 'linux_style.dart';

/// The picture of [file], which was listed in [folder]: its thumbnail where
/// there may be one, or else its icon. It goes by nothing a pane shows, so it is
/// right in a folder that is open in place too.
class LinuxItemArt extends StatelessWidget {
  const LinuxItemArt({
    super.key,
    required this.remote,
    required this.folder,
    required this.file,
    required this.size,
    this.hidden = false,
  });

  final Remote remote;
  final String folder;
  final RcloneFile file;
  final double size;

  /// Drawn paler.
  final bool hidden;

  /// How pale a hidden item is, its name too.
  static const double hiddenOpacity = .55;

  @override
  Widget build(BuildContext context) {
    final art = ExplorerItemArt(
      // It asks this for nothing but where the file is.
      state: BrowserState(remote: remote, path: folder),
      file: file,
      size: size,
      iconOf: (size) => LinuxFileIcon(file: file, size: size),
    );
    return hidden ? Opacity(opacity: hiddenOpacity, child: art) : art;
  }
}

/// A file name in the room there is, on up to [lines] lines. One that does not
/// fit loses its middle, so that its ending stays. It then shows whole in a
/// tooltip, and a screen reader always hears it whole.
///
/// It needs to know its room, so it does not go into an `IntrinsicWidth`.
class LinuxName extends StatelessWidget {
  const LinuxName(
    this.name, {
    super.key,
    required this.style,
    this.lines = 1,
    this.align = TextAlign.start,
    this.ofRemote = false,
  });

  /// Remotes often differ only at the end, so that is the last to go.
  final bool ofRemote;
  final String name;
  final TextStyle style;
  final int lines;
  final TextAlign align;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final safe = displayName(name);
      final shown = linuxShortName(
        context,
        safe,
        style: style,
        room: box.maxWidth,
        lines: lines,
        ofRemote: ofRemote,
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

/// [name], or as much of its start and its end as fits into [lines] lines of
/// [room], with a mark between them.
String linuxShortName(
  BuildContext context,
  String name, {
  required TextStyle style,
  required double room,
  int lines = 1,
  bool ofRemote = false,
}) {
  if (!room.isFinite) return name;
  final measure = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: lines,
  );
  final whole = DefaultTextStyle.of(context).style.merge(style);
  bool fits(String text) {
    measure
      ..text = TextSpan(text: text, style: whole)
      ..layout(maxWidth: lines == 1 ? double.infinity : max(0, room));
    return measure.width <= room && !measure.didExceedMaxLines;
  }

  try {
    if (fits(name)) return name;
    // Letters as people see them, so that no sign is cut in two.
    final letters = name.characters;
    // As much of the end as of the start: names often differ only there. Halves
    // of what is kept, and the ending of the file at least while that fits.
    final dot = name.lastIndexOf('.');
    final ending = dot <= 0 ? 0 : letters.length - _lettersTo(name, dot);
    String keep(int kept) {
      final least = ofRemote ? 6 : min(ending, 8);
      final end = min(kept, max(kept ~/ 2, least));
      return '${letters.take(kept - end)}\u2026${letters.takeLast(end)}';
    }

    var (least, most) = (0, letters.length - 1);
    while (least < most) {
      final middle = (least + most + 1) ~/ 2;
      fits(keep(middle)) ? least = middle : most = middle - 1;
    }
    return keep(least);
  } finally {
    measure.dispose();
  }
}

int _lettersTo(String name, int at) => name.substring(0, at).characters.length;

/// How wide [text] is on one line.
double linuxTextWidth(BuildContext context, String text, TextStyle style) =>
    linuxTextSize(context, text, style).width;

/// How large [text] is on one line.
Size linuxTextSize(BuildContext context, String text, TextStyle style) {
  final measure = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final size = measure.size;
  measure.dispose();
  return size;
}

/// The arrow of a folder that opens in place.
class LinuxFolderArrow extends StatelessWidget {
  const LinuxFolderArrow({super.key, required this.open, required this.onTap});
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    label: open ? 'Close' : 'Open in place',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: LinuxSizes.arrow,
        child: Center(
          child: LinuxIcon(
            open ? Glyph.triangleDown : Glyph.triangleRight,
            size: LinuxSizes.arrow,
            color: LinuxStyle.of(context).color.second,
          ),
        ),
      ),
    ),
  );
}

/// "Today 10:10", "Yesterday 10:10", "3 days ago", and the day before that. With
/// [full] always the day and the time. Nothing when it is not known.
String linuxDate(
  BuildContext context,
  DateTime? time, {
  bool full = false,
  DateTime? now,
}) {
  if (time == null) return '';
  final at = time.toLocal();
  final words = MaterialLocalizations.of(context);
  final clock = words.formatTimeOfDay(
    TimeOfDay.fromDateTime(at),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  if (full) return '${words.formatShortDate(at)} $clock';
  final today = (now ?? DateTime.now()).toLocal();
  // By the calendar, since a day can have 23 or 25 hours.
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  return switch (days) {
    0 => 'Today $clock',
    1 => 'Yesterday $clock',
    > 1 && < 7 => '$days days ago',
    _ => words.formatShortDate(at),
  };
}

/// Nothing for a folder, and for a file whose size the remote does not tell:
/// unknown is never 0, and counting what is in a folder would ask the remote.
String linuxSize(RcloneFile file) =>
    file.isDir || file.size < 0 ? '' : humanSize(file.size);

String linuxKind(RcloneFile file) =>
    file.isDir ? 'Folder' : fileTypeLabel(file);

/// What the pill says of [files]: `"dune.jpg" selected (3.1 MB)`, and for
/// several `2 folders selected, 3 other items selected (at least 12 MB)`.
String linuxSelectionText(List<RcloneFile> files) {
  if (files.isEmpty) return '';
  String sized(String text, Iterable<RcloneFile> of) {
    final size = SizeTotal.ofFiles(of).label;
    return size == null ? text : '$text ($size)';
  }

  if (files.length == 1) {
    return sized('"${displayName(files.single.name)}" selected', files);
  }
  final folders = files.where((f) => f.isDir).length;
  final others = files.where((f) => !f.isDir);
  final n = others.length;
  return [
    if (folders > 0) '$folders ${folders == 1 ? 'folder' : 'folders'} selected',
    if (n > 0)
      sized(
        folders > 0
            ? '$n other ${n == 1 ? 'item' : 'items'} selected'
            : '$n items selected',
        others,
      ),
  ].join(', ');
}

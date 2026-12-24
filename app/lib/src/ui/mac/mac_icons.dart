/// The icons of the macOS Style layout: our own set (`ui/icons/`), in its soft
/// style. Nothing else in `ui/mac/` picks one for a command, a place or a file.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';

import '../../rclone/models/remote.dart';
import '../../state/local_locations.dart';
import '../commands/app_commands.dart';
import '../file_icon.dart' show FileKind, kindOf;
import '../icons/app_art.dart';
import '../icons/app_glyph.dart';
import '../icons/command_glyphs.dart';
import '../layout_kit/places.dart';

export '../icons/app_glyph.dart' show Glyph;

/// A line icon. Size and color come from the [IconTheme] unless given.
class MacIcon extends StatelessWidget {
  const MacIcon(this.glyph, {super.key, this.size, this.color, this.label});
  final Glyph glyph;
  final double? size;
  final Color? color;

  /// For screen readers, where no text beside it says the same.
  final String? label;

  @override
  Widget build(BuildContext context) => AppGlyph(
    glyph,
    size: size,
    color: color,
    style: GlyphStyle.soft,
    semanticLabel: label,
  );
}

/// The icon of [c] as it stands in [s]. The places under "Copy to" are commands
/// without one of their own.
Glyph? macCommandGlyph(AppCommand c, CommandScope s) {
  if (c == AppCommands.pin && c.icon!(s) == Icons.push_pin) return Glyph.unpin;
  if (c == AppCommands.moveToOther) {
    return moveGlyph(
      s.otherIs,
      mirrored: Directionality.maybeOf(s.context) == TextDirection.rtl,
    );
  }
  if (c.id == 'mac.select') return Glyph.select;
  return kCommandGlyphs[c.id];
}

Glyph macPlaceGlyph(KitPlace place) => switch (place.kind) {
  KitPlaceKind.remote => Glyph.cloud,
  KitPlaceKind.favorite || KitPlaceKind.folder =>
    place.path.isEmpty && !place.remote.isLocal ? Glyph.cloud : Glyph.folder,
  KitPlaceKind.location || KitPlaceKind.drive => _localGlyph(place.localKind),
};

/// Of a folder by where it is, for a title or a path.
Glyph macFolderGlyph(Remote remote, String path) => path.isNotEmpty
    ? Glyph.folder
    : remote.isLocal
    ? Glyph.drive
    : Glyph.cloud;

Glyph _localGlyph(LocalKind? kind) => switch (kind) {
  LocalKind.home => Glyph.home,
  LocalKind.desktop => Glyph.desktop,
  LocalKind.documents => Glyph.document,
  LocalKind.downloads => Glyph.download,
  LocalKind.pictures => Glyph.image,
  LocalKind.videos => Glyph.video,
  LocalKind.music => Glyph.audio,
  LocalKind.drive => Glyph.drive,
  LocalKind.root => Glyph.computer,
  LocalKind.device => Glyph.phone,
  LocalKind.folder || null => Glyph.folder,
};

const _sheets = {'xlsx', 'xls', 'ods', 'csv', 'gsheet'};

/// The colored picture of [file], without looking into it.
class MacFileIcon extends StatelessWidget {
  const MacFileIcon({super.key, required this.file, required this.size});
  final RcloneFile file;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dot = file.name.lastIndexOf('.');
    final end = dot <= 0 ? '' : file.name.substring(dot + 1).toLowerCase();
    final art = switch (kindOf(file)) {
      FileKind.folder => Art.folder,
      FileKind.image => Art.image,
      FileKind.video => Art.video,
      FileKind.audio => Art.audio,
      FileKind.archive => Art.archive,
      FileKind.code => Art.code,
      FileKind.pdf ||
      FileKind.document => _sheets.contains(end) ? Art.sheet : Art.document,
      FileKind.generic => Art.unknown,
    };
    return AppArt(
      art,
      size: size,
      style: GlyphStyle.soft,
      // A longer one does not fit on the page.
      mark: art == Art.document && end.length <= 4 ? end : '',
    );
  }
}

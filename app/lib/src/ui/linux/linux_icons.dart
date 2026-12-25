/// The icons of the Linux Style layout: our own set (`ui/icons/`), with thick
/// lines. Nothing else in `ui/linux/` picks one for a command, a place or a file.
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
import 'linux_style.dart';

export '../icons/app_glyph.dart' show Glyph;

/// A line icon. Size and color come from the [IconTheme] unless given.
class LinuxIcon extends StatelessWidget {
  const LinuxIcon(
    this.glyph, {
    super.key,
    this.size = LinuxSizes.stripIcon,
    this.color,
    this.label,
  });

  /// As large as what it stands in says, for a menu.
  const LinuxIcon.fit(this.glyph, {super.key, this.color, this.label})
    : size = null;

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
    style: GlyphStyle.bold,
    semanticLabel: label,
  );
}

/// The icon of [c] as it stands in [s].
Glyph? linuxCommandGlyph(AppCommand c, CommandScope s) =>
    c == AppCommands.pin && c.icon!(s) == Icons.push_pin
    ? Glyph.unpin
    : c == AppCommands.moveToOther
    ? moveGlyph(
        s.otherIs,
        mirrored: Directionality.maybeOf(s.context) == TextDirection.rtl,
      )
    : kCommandGlyphs[c.id];

Glyph linuxPlaceGlyph(KitPlace place) => switch (place.kind) {
  KitPlaceKind.remote => Glyph.cloud,
  KitPlaceKind.favorite => linuxFolderGlyph(place.remote, place.path),
  KitPlaceKind.folder when place.localKind == null || place.path.isNotEmpty =>
    linuxFolderGlyph(place.remote, place.path),
  KitPlaceKind.location ||
  KitPlaceKind.folder ||
  KitPlaceKind.drive => switch (place.localKind) {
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
  },
};

/// Of a folder by where it is.
Glyph linuxFolderGlyph(Remote remote, String path) => path.isNotEmpty
    ? Glyph.folder
    : remote.isLocal
    ? Glyph.drive
    : Glyph.cloud;

const _sheets = {'xlsx', 'xls', 'ods', 'csv', 'gsheet'};

/// The colored picture of [file], without looking into it.
class LinuxFileIcon extends StatelessWidget {
  const LinuxFileIcon({super.key, required this.file, required this.size});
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
      style: GlyphStyle.bold,
      // A longer one does not fit on the page.
      mark: art == Art.document && end.length <= 4 ? end : '',
    );
  }
}

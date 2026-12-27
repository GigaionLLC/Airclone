import 'package:flutter/material.dart';

import '../../state/display_name.dart';
import '../../state/linux_options.dart';
import 'linux_grid_view.dart' show linuxNameLine;
import 'linux_item.dart';
import 'linux_list_row.dart' show LinuxItemGround, LinuxItemLook;
import 'linux_rows.dart';
import 'linux_style.dart';

/// One item of the grid: its picture, its name in the middle under it, and the
/// captions that are chosen. It fills the place it is given.
class LinuxGridTile extends StatelessWidget {
  const LinuxGridTile({
    super.key,
    required this.row,
    required this.name,
    required this.art,
    required this.icon,
    required this.look,
    this.captions = const [],
    this.showsFolder = false,
    this.fullDates = false,
    this.nameLines = LinuxSizes.tileRowLines,
  });

  final LinuxRow row;
  final String name;
  final Widget art;

  /// How large the picture is.
  final double icon;
  final LinuxItemLook look;
  final List<LinuxCaption> captions;

  /// Says where a result is, on top of the captions.
  final bool showsFolder;
  final bool fullDates;
  final int nameLines;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final file = row.file!;
    const side = LinuxSizes.tileGap;
    final body = s.body.copyWith(
      height: LinuxSizes.nameLine / LinuxStyle.textSize,
    );
    Widget caption(String text) => SizedBox(
      height: linuxNameLine(context),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: s.caption,
      ),
    );
    return LinuxItemGround(
      look: look,
      radius: LinuxSizes.cardRadius,
      child: Padding(
        padding: const EdgeInsets.all(side),
        child: Opacity(
          opacity: look.pale ? LinuxItemArt.hiddenOpacity : 1,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: icon,
                child: Center(child: art),
              ),
              const SizedBox(height: side),
              LinuxName(
                name,
                style: body,
                lines: nameLines,
                align: TextAlign.center,
              ),
              if (showsFolder)
                Tooltip(
                  message: displayName(row.folder),
                  excludeFromSemantics: true,
                  child: caption(linuxWhere(row)),
                ),
              for (final c in captions)
                caption(switch (c) {
                  LinuxCaption.size => linuxSize(file),
                  LinuxCaption.type => linuxKind(file),
                  LinuxCaption.modified => linuxDate(
                    context,
                    file.modTime,
                    full: fullDates,
                  ),
                }),
            ],
          ),
        ),
      ),
    );
  }
}

/// The folder of a result, as people read it.
String linuxWhere(LinuxRow row) => switch (row.where) {
  null => '',
  '' => 'In this folder',
  final path => path.split('/').join(' / '),
};

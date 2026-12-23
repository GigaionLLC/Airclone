/// Files over the side bar and over All locations: what a drop would do, and the
/// gaps where a folder becomes a bookmark.
library;

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/material.dart';

import '../../state/bookmarks_controller.dart';
import '../layout_kit/drag.dart';
import '../layout_kit/place_drop.dart';
import '../layout_kit/places.dart';
import '../native_drag.dart';
import '../pane_drag.dart';
import 'linux_icons.dart';
import 'linux_style.dart';

/// Takes files dropped on [place], by the rule and with the questions of every
/// other drop. Held here, they open it; see [LinuxStyle.hoverOpen].
class LinuxPlaceDrop extends StatelessWidget {
  const LinuxPlaceDrop({
    super.key,
    required this.place,
    this.onHold,
    this.onOver,
    this.onLeft,
    required this.child,
  });

  /// Null: nothing can be dropped here, but it still opens.
  final KitPlace? place;
  final VoidCallback? onHold;

  /// A drag is over it, of files from another app when that is null.
  final void Function(PaneDragData? files)? onOver;
  final VoidCallback? onLeft;
  final Widget child;

  @override
  Widget build(BuildContext context) => KitPlaceDropArea(
    place: place,
    onHold: onHold,
    holdFor: LinuxStyle.hoverOpen(local: place?.remote.isLocal ?? true),
    highlight: LinuxStyle.of(context).color.text,
    borderRadius: BorderRadius.circular(LinuxSizes.radius),
    label: LinuxDropLabel.new,
    child: KitDragWatch(
      onOver: (files, _, _) => onOver?.call(files),
      onLeft: () => onLeft?.call(),
      child: child,
    ),
  );
}

/// What floats at the pointer and says what letting go does.
class LinuxDropLabel extends StatelessWidget {
  LinuxDropLabel(KitDropTarget target, {super.key})
    : text = target.label,
      glyph = target.moves ? Glyph.arrowRight : Glyph.copy;

  const LinuxDropLabel.pin({super.key})
    : text = 'Add to Bookmarks',
      glyph = Glyph.pin;

  final String text;
  final Glyph glyph;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: s.color.tooltip,
        borderRadius: BorderRadius.circular(LinuxSizes.radius),
        border: s.lines ? Border.all(color: Colors.white) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinuxIcon(glyph, size: 14, color: Colors.white),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: s.text(size: LinuxStyle.smallSize, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// The folders among [files], as bookmarks and in their order. None for files
/// from another app.
List<Bookmark> linuxPinsOf(PaneDragData? files) => [
  for (final f in files?.files ?? const <RcloneFile>[])
    if (f.isDir)
      Bookmark(
        name: files!.remote.name,
        type: files.remote.type,
        fs: files.remote.fs,
        path: joinPath(files.parentPath, f.name),
        isLocal: files.remote.isLocal,
      ),
];

/// A gap between two places. Folders dropped in it become bookmarks; nothing is
/// copied or moved, and files alone do nothing here.
class LinuxPinGap extends StatefulWidget {
  const LinuxPinGap({
    super.key,
    required this.onOver,
    required this.onLeft,
    required this.onPins,
    required this.child,
  });

  final void Function(PaneDragData? files) onOver;
  final VoidCallback onLeft;
  final ValueChanged<List<Bookmark>> onPins;
  final Widget child;

  @override
  State<LinuxPinGap> createState() => LinuxPinGapState();
}

class LinuxPinGapState extends State<LinuxPinGap> {
  final _label = OverlayPortalController();
  Offset _at = Offset.zero;

  @visibleForTesting
  void over(PaneDragData? files, Offset at) {
    widget.onOver(files);
    if (linuxPinsOf(files).isEmpty) return _label.hide();
    setState(() => _at = at);
    _label.show();
  }

  void _left() {
    widget.onLeft();
    if (_label.isShowing) _label.hide();
  }

  @visibleForTesting
  void drop(PaneDragData files) {
    final pins = linuxPinsOf(files);
    if (pins.isNotEmpty) widget.onPins(pins);
  }

  @override
  Widget build(BuildContext context) => NativePaneDropRegion(
    onDrop: drop,
    highlightColor: Colors.transparent,
    child: KitDragWatch(
      onOver: (files, _, at) => over(files, at),
      onLeft: _left,
      child: OverlayPortal(
        controller: _label,
        overlayChildBuilder: (context) {
          final window = Overlay.of(context).context.findRenderObject();
          if (window is! RenderBox) return const SizedBox();
          return Positioned.fill(
            child: IgnorePointer(
              child: CustomSingleChildLayout(
                delegate: KitNearPointer(window.globalToLocal(_at)),
                child: const LinuxDropLabel.pin(),
              ),
            ),
          );
        },
        child: widget.child,
      ),
    ),
  );
}

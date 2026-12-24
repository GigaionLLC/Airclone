/// Files over the side bar and over All locations: what a drop would do.
library;

import 'package:flutter/material.dart';

import '../layout_kit/place_drop.dart';
import '../layout_kit/places.dart';
import '../pane_drag.dart';
import 'linux_drag.dart';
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

  /// A drag is over it, of files from another app when that is null; or beside
  /// it, in a gap between two places.
  final void Function(PaneDragData? files, {required bool beside})? onOver;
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
    onOver: onOver,
    onLeft: onLeft,
    child: child,
  );
}

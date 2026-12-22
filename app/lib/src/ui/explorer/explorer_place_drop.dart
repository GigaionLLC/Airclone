import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../layout_kit/place_drop.dart';
import '../layout_kit/places.dart';
import '../pane_drag.dart';
import 'explorer_file_area_drag.dart';
import 'explorer_nav_pane_tree.dart';

/// The navigation pane looks again in the folders a drop changes.
void _changesComing(WidgetRef ref, Remote remote, String path) =>
    ref.read(explorerNavTreeProvider.notifier).changesComing(remote, path);

/// [dropOnPlace], with the navigation pane following along.
Future<void> explorerDrop(
  BuildContext context,
  WidgetRef ref,
  PaneDragData files,
  KitPlace to, {
  bool? move,
}) => dropOnPlace(
  context,
  ref,
  files,
  to,
  move: move,
  changesComing: _changesComing,
);

/// Takes drops on a row of the navigation pane, a tile on This PC and a tab.
class ExplorerPlaceDropArea extends KitPlaceDropArea {
  const ExplorerPlaceDropArea({
    super.key,
    required super.place,
    super.onDrop,
    super.onHold,
    super.borderRadius,
    required super.child,
  }) : super(label: ExplorerDropLabel.new, changesComing: _changesComing);
}

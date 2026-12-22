import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';

import '../layout_kit/drag.dart';
import '../pane_drag.dart';
import '../theme/tokens.dart';
import 'explorer_icons.dart';
import 'explorer_style.dart';

/// Under the pointer while dragging, in the Explorer layout.
class ExplorerDragPicture extends StatelessWidget {
  const ExplorerDragPicture(this.data, {super.key});
  final PaneDragData data;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return KitDragPicture(
      count: data.files.length,
      icon: ExplorerFileIcon(file: data.files.first, size: 44),
      badge: c.primary,
      badgeText: c.onPrimary,
    );
  }
}

/// What letting go would do, in the look of the Explorer layout.
class ExplorerDropLabel extends StatelessWidget {
  const ExplorerDropLabel(this.target, {super.key});
  final KitDropTarget target;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return KitDropLabel(
      target,
      background: s.flyout,
      border: s.c.borderStrong,
      text: s.c.text,
      accent: s.c.primary,
      moveIcon: FluentIcons.arrow_right_16_regular,
      copyIcon: FluentIcons.add_16_regular,
    );
  }
}

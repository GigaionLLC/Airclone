import 'package:flutter/material.dart';

import '../layout_kit/drag.dart';
import '../layout_kit/place_drop.dart';
import 'mac_icons.dart';
import 'mac_style.dart';

/// Takes files dropped on something that stands for a folder: a place, a tab, a
/// part of the path.
class MacPlaceDropArea extends KitPlaceDropArea {
  const MacPlaceDropArea({
    super.key,
    required super.place,
    super.onHold,
    super.borderRadius,
    required super.child,
  }) : super(label: MacDropLabel.new, holdFor: MacStyle.hoverOpen);
}

/// What floats at the pointer and says what letting go does.
class MacDropLabel extends StatelessWidget {
  MacDropLabel(KitDropTarget target, {super.key})
    : text = target.label,
      glyph = target.moves ? Glyph.arrowRight : Glyph.add;

  const MacDropLabel.saying(this.text, {super.key}) : glyph = Glyph.pin;

  final String text;
  final Glyph glyph;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: s.menu,
        border: Border.all(color: s.menuLine),
        borderRadius: BorderRadius.circular(MacSizes.menuRowRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MacIcon(glyph, size: 12, color: s.accent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: s.text(12),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/gestures.dart';
import '../../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'mac_icons.dart';
import 'mac_style.dart';

/// The line at the end of a column, and the place around it where the column is
/// made wider or narrower: with a mouse, a finger, or the arrow keys.
class MacColumnGrip extends StatefulWidget {
  const MacColumnGrip({
    super.key,
    required this.name,
    required this.width,
    required this.onStart,
    required this.onDrag,
    required this.onEnd,
    required this.onStep,
    required this.onFit,
    required this.onMenu,
  });

  /// Of the column, for a screen reader.
  final String name;
  final double width;
  final VoidCallback onStart;

  /// How far it was dragged since [onStart], wider being more.
  final ValueChanged<double> onDrag;
  final VoidCallback onEnd;

  /// By a key: this much wider.
  final ValueChanged<double> onStep;
  final VoidCallback onFit;
  final ValueChanged<Offset> onMenu;

  /// What an arrow key does.
  static const double step = 10;

  @override
  State<MacColumnGrip> createState() => _MacColumnGripState();
}

class _MacColumnGripState extends State<MacColumnGrip> {
  double _from = 0;
  bool _focused = false;

  double _forward(double dx) =>
      Directionality.of(context) == TextDirection.rtl ? -dx : dx;

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final by = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowLeft => _forward(-MacColumnGrip.step),
      LogicalKeyboardKey.arrowRight => _forward(MacColumnGrip.step),
      _ => null,
    };
    if (by != null) {
      widget.onStep(by);
    } else if (e.logicalKey == LogicalKeyboardKey.enter ||
        e.logicalKey == LogicalKeyboardKey.space) {
      widget.onFit();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return Semantics(
      container: true,
      slider: true,
      label: 'Width of ${displayName(widget.name)}',
      value: '${widget.width.round()}',
      increasedValue: '${(widget.width + MacColumnGrip.step).round()}',
      decreasedValue: '${(widget.width - MacColumnGrip.step).round()}',
      onIncrease: () => widget.onStep(MacColumnGrip.step),
      onDecrease: () => widget.onStep(-MacColumnGrip.step),
      child: Focus(
        onKeyEvent: _key,
        onFocusChange: (on) => setState(() => _focused = on),
        includeSemantics: false,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            // The edge stays under the pointer from where it was taken.
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: (d) {
              _from = d.globalPosition.dx;
              widget.onStart();
            },
            onHorizontalDragUpdate: (d) =>
                widget.onDrag(_forward(d.globalPosition.dx - _from)),
            onHorizontalDragEnd: (_) => widget.onEnd(),
            onHorizontalDragCancel: widget.onEnd,
            onDoubleTap: widget.onFit,
            onSecondaryTapUp: (d) => widget.onMenu(d.globalPosition),
            child: SizedBox(
              width: s.size.grip,
              child: s.size.input == MacInput.touch
                  ? Center(
                      child: MacIcon(
                        Glyph.pause,
                        size: 18,
                        color: _focused ? s.accent : s.detail,
                      ),
                    )
                  : _focused
                  ? Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ColoredBox(
                        color: s.accent,
                        child: const SizedBox(
                          width: MacSizes.ring,
                          height: double.infinity,
                        ),
                      ),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

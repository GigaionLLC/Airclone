import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/widgets.dart';

import 'explorer_compact_row.dart';
import 'explorer_form.dart';
import 'explorer_style.dart';

/// At the end of an item under fingers: the button of its menu, since holding an
/// item picks it. While items are being picked it says whether this one is.
class ExplorerItemCorner extends StatelessWidget {
  const ExplorerItemCorner({
    super.key,
    required this.name,
    required this.ticked,
    required this.onDown,
    required this.onMenu,
  });

  final String name;

  /// Null while nothing is being picked.
  final bool? ticked;

  /// A press here is not one on the item, which hears of it later.
  final ValueChanged<PointerDownEvent> onDown;
  final ValueChanged<Offset> onMenu;

  static const width = ExplorerSizing.touching;

  @override
  Widget build(BuildContext context) {
    if (ticked case final on?) {
      return SizedBox.square(
        dimension: width,
        child: Center(child: ExplorerCompactTick(on: on)),
      );
    }
    void open() {
      final box = context.findRenderObject()! as RenderBox;
      onMenu(box.localToGlobal(box.size.center(Offset.zero)));
    }

    return Semantics(
      container: true,
      button: true,
      label: 'Menu of $name',
      onTap: open,
      child: ExcludeSemantics(
        child: Listener(
          onPointerDown: onDown,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: open,
            child: SizedBox.square(
              dimension: width,
              child: Icon(
                FluentIcons.more_vertical_20_regular,
                size: 20,
                color: ExplorerStyle.of(context).c.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

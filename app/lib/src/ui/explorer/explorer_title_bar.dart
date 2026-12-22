import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/title_bar.dart';
import '../window_buttons.dart';
import 'explorer_style.dart';

/// The top row of the window: the tabs, [child], and an empty rest. On Windows
/// the row IS the title bar while it is on screen, the rest moves the window
/// and [WindowButtons] stand at its end. Anywhere else, and in the forms without
/// this row, the window keeps its ordinary title bar.
class ExplorerTitleBar extends ConsumerStatefulWidget {
  const ExplorerTitleBar({super.key, required this.child});
  final Widget child;

  /// However many tabs there are, this much is left to take the window by.
  static const double leastDrag = 48;

  @override
  ConsumerState<ExplorerTitleBar> createState() => _ExplorerTitleBarState();
}

class _ExplorerTitleBarState extends ConsumerState<ExplorerTitleBar> {
  late final TitleBar _bar = ref.read(titleBarProvider.notifier);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // In a contrast theme Windows draws the bar in the colors chosen there.
    MediaQuery.highContrastOf(context) ? _bar.release(this) : _bar.hold(this);
  }

  @override
  void dispose() {
    _bar.release(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final buttons = ref.watch(titleBarProvider.select((b) => b.shown))
        ? WindowButtons.width
        : 0.0;
    return ColoredBox(
      color: ExplorerStyle.of(context).strip,
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: buttons == 0
                    ? box.maxWidth
                    : max(
                        0,
                        box.maxWidth - buttons - ExplorerTitleBar.leastDrag,
                      ),
              ),
              child: widget.child,
            ),
            Expanded(
              child: SizedBox(
                height: WindowButtons.height(context),
                child: Listener(
                  key: _bar.dragArea,
                  behavior: HitTestBehavior.opaque,
                ),
              ),
            ),
            SizedBox(width: buttons),
          ],
        ),
      ),
    );
  }
}

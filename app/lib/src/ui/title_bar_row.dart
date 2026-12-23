import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/title_bar.dart';
import 'window_buttons.dart';

/// What a row in the title bar needs to know. [buttons] is the room to leave at
/// its end for minimize, maximize and close, 0 while the bar is not ours. Put
/// [drag] around an empty part of the row that moves the window; it fills the
/// height of the row. Where there are several, each has a [part] of its own,
/// from 0.
typedef TitleBarRoom = ({
  bool shown,
  double buttons,
  Widget Function({Widget? child, int part}) drag,
});

/// The top row of a layout. On Windows it IS the title bar while it is on
/// screen, unless the user wants the ordinary one; anywhere else it is a row
/// below it. The layout says how high and which color in its `titleBar`
/// (`layouts/layout_spec.dart`), or the window's buttons do not match.
class TitleBarRow extends ConsumerStatefulWidget {
  const TitleBarRow({super.key, required this.builder});
  final Widget Function(BuildContext context, TitleBarRoom room) builder;

  @override
  ConsumerState<TitleBarRow> createState() => _TitleBarRowState();
}

class _TitleBarRowState extends ConsumerState<TitleBarRow> {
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
    final shown = ref.watch(titleBarProvider.select((b) => b.shown));
    return widget.builder(context, (
      shown: shown,
      buttons: shown ? WindowButtons.width : 0,
      drag: ({child, part = 0}) => Listener(
        key: _bar.dragAreaOf(part),
        behavior: HitTestBehavior.opaque,
        child: SizedBox.expand(child: child),
      ),
    ));
  }
}

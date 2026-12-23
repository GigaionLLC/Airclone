import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import 'linux_bottom_bar.dart';
import 'linux_content.dart';
import 'linux_fit.dart';
import 'linux_header.dart';
import 'linux_region.dart';
import 'linux_sidebar_overlay.dart';
import 'linux_style.dart';
import 'linux_touch.dart';

/// A phone, or a window up to 682 wide: the path on top, the files over the
/// whole width, and a strip at the bottom. The side bar slides over all of it.
class LinuxNarrowShell extends ConsumerStatefulWidget {
  const LinuxNarrowShell({super.key, required this.fit});
  final LinuxFit fit;

  @override
  ConsumerState<LinuxNarrowShell> createState() => _LinuxNarrowShellState();
}

class _LinuxNarrowShellState extends ConsumerState<LinuxNarrowShell>
    with WidgetsBindingObserver {
  /// The keyboard on the screen is up. Asked of the window, since the page above
  /// this takes it out of the [MediaQuery].
  bool _typing = false;
  bool get _keyboard => View.of(context).viewInsets.bottom > 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _typing = _keyboard;
  }

  @override
  void didChangeMetrics() {
    if (mounted && _keyboard != _typing) setState(() => _typing = _keyboard);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fit = widget.fit;
    final s = LinuxStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final picking =
        fit.input == LinuxInput.touch &&
        ref.watch(paneProvider(pane).select(linuxPicking));
    final safe = MediaQuery.viewPaddingOf(context).horizontal;
    final oneRow = fit.low && LinuxHeader.fitsOneRow(context, fit.width - safe);
    return Material(
      color: s.color.content,
      textStyle: DefaultTextStyle.of(context).style.merge(s.body),
      child: LinuxSidebarOverlay(
        width: fit.sidebarOver,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinuxRegion(
              child: picking
                  ? LinuxPickedHeader(pane: pane, actions: oneRow)
                  : LinuxHeader(narrow: true, oneRow: oneRow),
            ),
            const Expanded(child: LinuxContent(splits: false, narrow: true)),
            // What a keyboard on the screen leaves goes to the files.
            if (!oneRow && !_typing)
              LinuxRegion(
                child: picking
                    ? LinuxPickedBar(pane: pane)
                    : const LinuxBottomBar(),
              ),
          ],
        ),
      ),
    );
  }
}

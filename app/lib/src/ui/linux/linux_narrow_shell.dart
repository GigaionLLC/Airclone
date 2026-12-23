import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/transfers_list.dart';
import '../commands/side_panes.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/transfers_open.dart';
import '../layout_kit/transfers_strip.dart';
import 'linux_bottom_bar.dart';
import 'linux_button.dart' show linuxPlaceOf;
import 'linux_content.dart';
import 'linux_fit.dart';
import 'linux_header.dart';
import 'linux_icons.dart';
import 'linux_jobs_bubble.dart';
import 'linux_jobs_row.dart';
import 'linux_region.dart';
import 'linux_sidebar.dart' show linuxNamesWidth;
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

  /// The whole list of transfers is open.
  bool _listed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    forgetTransfersList(ref);
  }

  /// Somebody asked for the transfers: a button, a menu or the strip.
  Future<void> _showTransfers() async {
    if (_listed) return;
    _listed = true;
    ref.read(sidePanesProvider.notifier).close();
    await showLinuxJobs(context, ref, anchor: _transfersPlace());
    _listed = false;
  }

  /// Where the button for them is, or the corner it would be in.
  Rect _transfersPlace() {
    Rect? found;
    void look(Element e) {
      if (found != null) return;
      if (e.widget is LinuxJobsButton) {
        found = linuxPlaceOf(e);
      } else {
        e.visitChildren(look);
      }
    }

    context.visitChildElements(look);
    final window = MediaQuery.sizeOf(context);
    return found ??
        Rect.fromLTWH(window.width - 100, window.height - 40, 40, 34);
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
    ref.listen(transfersListProvider, (_, now) {
      if (now == TransfersShown.asked) unawaited(_showTransfers());
    });
    final fit = widget.fit;
    final s = LinuxStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final picking =
        fit.input == LinuxInput.touch && watchLinuxPicking(ref, pane);
    final safe = MediaQuery.viewPaddingOf(context).horizontal;
    final oneRow = fit.low && LinuxHeader.fitsOneRow(context, fit.width - safe);
    return Material(
      color: s.color.content,
      textStyle: DefaultTextStyle.of(context).style.merge(s.body),
      child: LinuxSidebarOverlay(
        width: fit.sidebarOver(names: linuxNamesWidth(context, ref)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinuxRegion(
              child: picking
                  ? LinuxPickedHeader(pane: pane, actions: oneRow)
                  : LinuxHeader(narrow: true, oneRow: oneRow),
            ),
            const Expanded(child: LinuxContent(splits: false, narrow: true)),
            // In a very low window it would leave none of the files, and the
            // button has the ring.
            if (!_typing &&
                MediaQuery.sizeOf(context).height >=
                    136 + 150 * textScaleOf(context))
              KitTransfersStrip(
                closeIcon: const LinuxIcon(Glyph.close, size: 14),
                touch: fit.input == LinuxInput.touch,
              ),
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

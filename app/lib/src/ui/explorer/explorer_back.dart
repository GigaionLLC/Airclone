import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/window_tabs.dart';
import '../commands/side_panes.dart';

/// What floats over the window without being a page of its own, such as a menu,
/// so that the system's Back can close it.
class ExplorerFloats extends ChangeNotifier {
  ExplorerFloats._();
  static final instance = ExplorerFloats._();

  final _close = <VoidCallback>[];
  bool get isEmpty => _close.isEmpty;

  /// [close] must lead to [remove].
  void add(VoidCallback close) {
    _close.add(close);
    notifyListeners();
  }

  void remove(VoidCallback close) {
    if (_close.remove(close)) notifyListeners();
  }

  void closeLast() => _close.lastOrNull?.call();
}

/// The Back of the system: a button or gesture on Android, a key of a remote
/// control. It closes what is open over the files, ends the selection, leaves
/// the search, goes back a folder, and only then leaves the app.
class ExplorerBack extends ConsumerStatefulWidget {
  const ExplorerBack({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<ExplorerBack> createState() => _ExplorerBackState();
}

class _ExplorerBackState extends ConsumerState<ExplorerBack> {
  @override
  void initState() {
    super.initState();
    ExplorerFloats.instance.addListener(_changed);
  }

  @override
  void dispose() {
    ExplorerFloats.instance.removeListener(_changed);
    super.dispose();
  }

  // Later, because a menu can go away while widgets are being taken down.
  void _changed() => scheduleMicrotask(() {
    if (mounted) setState(() {});
  });

  void _back() {
    if (!ExplorerFloats.instance.isEmpty) {
      return ExplorerFloats.instance.closeLast();
    }
    if (ref.read(sidePanesProvider.notifier).close()) return;
    final pane = paneProvider(ref.read(activePaneProvider));
    final ctrl = ref.read(pane.notifier);
    final s = ref.read(pane);
    if (s.activeIsConsole) {
      final tabs = ref.read(windowTabsProvider);
      return ref
          .read(windowTabsProvider.notifier)
          .close(tabs.tabs[tabs.current].id);
    }
    if (s.hasSelection) return ctrl.clearSelection();
    if (!ctrl.stepOutOfSearch()) unawaited(ctrl.back());
  }

  @override
  Widget build(BuildContext context) {
    final pane = paneProvider(ref.watch(activePaneProvider));
    final ctrl = ref.read(pane.notifier);
    final inPane = ref.watch(
      pane.select(
        (s) =>
            s.activeIsConsole ||
            s.hasSelection ||
            s.filter.isNotEmpty ||
            s.search.open ||
            s.search.inSubfolders ||
            ctrl.canBack,
      ),
    );
    final over = ref.watch(sidePanesProvider.select((s) => s.open != null));
    return PopScope(
      canPop: !inPane && !over && ExplorerFloats.instance.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: widget.child,
    );
  }
}

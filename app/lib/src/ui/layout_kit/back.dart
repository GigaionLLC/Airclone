import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/pane_layout.dart';
import '../../state/window_tabs.dart';
import '../commands/side_panes.dart';
import '../commands/split_commands.dart';

/// What floats over the window without being a page of its own, such as a menu,
/// so that the system's Back can close it.
class KitFloats extends ChangeNotifier {
  KitFloats._();
  static final instance = KitFloats._();

  final _close = <VoidCallback>[];
  bool get isEmpty => _close.isEmpty;
  int get length => _close.length;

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
/// the search and goes back a folder. At the top of a tab it goes to the start
/// page. From there it closes the side it is on, when there are two, then goes
/// to the tab that was used before this one, and only then does it leave the
/// app.
class KitBack extends ConsumerStatefulWidget {
  const KitBack({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<KitBack> createState() => _BackState();
}

class _BackState extends ConsumerState<KitBack> {
  /// The tabs that were in front, by id, the current one last. A tab that Back
  /// has left is not in it, or two tabs would lead to each other for ever.
  final _trail = <int>[];

  int _floats = KitFloats.instance.length;

  /// Something floating was closed by the event that is being handled.
  bool _closedNow = false;

  /// The finger that closed something floating by pressing beside it.
  int? _closer;

  /// That finger turned out to be the start of the system's Back gesture. What
  /// it is for has been done already.
  Timer? _spent;

  @override
  void initState() {
    super.initState();
    KitFloats.instance.addListener(_changed);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
  }

  @override
  void dispose() {
    KitFloats.instance.removeListener(_changed);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    _spent?.cancel();
    super.dispose();
  }

  void _changed() {
    final now = KitFloats.instance.length;
    if (now < _floats) _closedNow = true;
    _floats = now;
    // Later, because a menu can go away while widgets are being taken down.
    scheduleMicrotask(() {
      _closedNow = false;
      if (mounted) setState(() {});
    });
  }

  /// Hears of an event after the widgets under it have.
  void _pointer(PointerEvent e) {
    if (e is PointerDownEvent) {
      if (_closedNow && e.kind == PointerDeviceKind.touch) {
        setState(() => _closer = e.pointer);
      }
    } else if (e.pointer != _closer) {
      return;
    } else if (e is PointerUpEvent) {
      setState(() => _closer = null);
    } else if (e is PointerCancelEvent) {
      // The system took the finger over.
      setState(() {
        _closer = null;
        _spent = Timer(
          const Duration(milliseconds: 700),
          () => setState(() => _spent = null),
        );
      });
    }
  }

  void _follow(WindowTabsState s) {
    final front = s.tabs.elementAtOrNull(s.current)?.id;
    _trail.removeWhere((id) => !s.tabs.any((t) => t.id == id));
    if (front == null || _trail.lastOrNull == front) return;
    _trail
      ..remove(front)
      ..add(front);
  }

  void _back() {
    if (_closer != null || _spent != null) {
      _spent?.cancel();
      return setState(() => _closer = _spent = null);
    }
    if (!KitFloats.instance.isEmpty) {
      return KitFloats.instance.closeLast();
    }
    if (ref.read(sidePanesProvider.notifier).close()) return;
    final pane = paneProvider(ref.read(activePaneProvider));
    final ctrl = ref.read(pane.notifier);
    final s = ref.read(pane);
    final tabs = ref.read(windowTabsProvider.notifier);
    if (s.activeIsConsole) {
      final all = ref.read(windowTabsProvider);
      return tabs.close(all.tabs[all.current].id);
    }
    if (s.hasSelection) return ctrl.clearSelection();
    if (ctrl.stepOutOfSearch()) return;
    if (ctrl.canBack) return unawaited(ctrl.back());
    if (s.remote != null) return ctrl.clear();
    if (!ref.read(singlePaneProvider)) {
      return closeSplitSide(context, ref, ref.read(activePaneProvider));
    }
    if (_trail.length > 1) {
      _trail.removeLast();
      tabs.select(_trail.last);
    }
  }

  @override
  Widget build(BuildContext context) {
    _follow(ref.watch(windowTabsProvider));
    final pane = paneProvider(ref.watch(activePaneProvider));
    final ctrl = ref.read(pane.notifier);
    final inPane = ref.watch(
      pane.select(
        (s) =>
            s.activeIsConsole ||
            s.remote != null ||
            s.hasSelection ||
            s.filter.isNotEmpty ||
            s.search.open ||
            s.search.inSubfolders ||
            ctrl.canBack,
      ),
    );
    final over = ref.watch(sidePanesProvider.select((s) => s.open != null));
    return PopScope(
      canPop:
          !inPane &&
          !over &&
          ref.watch(singlePaneProvider) &&
          _trail.length < 2 &&
          _closer == null &&
          _spent == null &&
          KitFloats.instance.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: widget.child,
    );
  }
}

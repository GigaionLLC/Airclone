import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'browser_controller.dart';
import 'console/console_controller.dart';
import 'pane_layout.dart';
import 'window_tabs.dart';

/// Two sides instead of one, and back: the only place where the Split button,
/// its key, the x of a side and the system's Back do it, whatever the layout.
///
/// A layout with window tabs keeps what a closed side showed in its tab
/// ([WindowTabs.closeSide]). In the Airclone layout each pane has tabs of its
/// own and just stays out of sight, so splitting again shows them.
class SplitSides {
  SplitSides(this._ref);
  final Ref _ref;

  bool get isSplit => !_ref.read(singlePaneProvider);
  bool get _windowTabs => _ref.read(windowTabsProvider).enabled;
  WindowTabs get _tabs => _ref.read(windowTabsProvider.notifier);

  /// Splits, or closes the split again. As for [closeSide], true when a command
  /// goes on running in a console that is out of sight now.
  bool toggle() {
    if (isSplit) return _watched(_unsplit);
    if (_windowTabs) {
      _tabs.setSplit(true);
      return false;
    }
    // The one that comes is the one to go on with. What was selected in it is
    // forgotten by now, so the next Delete must not mean that.
    final shown = _ref.read(activePaneProvider);
    _ref.read(paneProvider(1 - shown).notifier).clearSelection();
    _ref.read(singlePaneProvider.notifier).state = false;
    _ref.read(activePaneProvider.notifier).state = 1 - shown;
    return false;
  }

  void _unsplit() {
    if (_windowTabs) return _tabs.setSplit(false);
    final active = _ref.read(activePaneProvider);
    _keep(_isEmpty(active) && !_isEmpty(1 - active) ? 1 - active : active);
  }

  /// Closes side [side], 0 left or on top, and keeps the other.
  bool closeSide(int side) => isSplit
      ? _watched(() => _windowTabs ? _tabs.closeSide(side) : _keep(1 - side))
      : false;

  /// Shows the side that was closed last again.
  void bringBack() => _tabs.bringBack();

  void _keep(int side) {
    _ref.read(activePaneProvider.notifier).state = side;
    _ref.read(singlePaneProvider.notifier).state = true;
  }

  bool _isEmpty(int pane) {
    final s = _ref.read(paneProvider(pane));
    return s.remote == null && !s.activeIsConsole && s.anyConsolePanel == null;
  }

  /// Does [close] and says whether that took a running command out of sight.
  bool _watched(void Function() close) {
    final running = [
      for (final pane in const [0, 1])
        if (_ref.read(paneProvider(pane)).anyConsolePanel case final id?)
          if (_ref.read(consoleControllerProvider(id)).running) id,
    ];
    close();
    final left = _ref
        .read(paneProvider(_ref.read(activePaneProvider)))
        .anyConsolePanel;
    return running.any((id) => id != left);
  }
}

final splitSidesProvider = Provider<SplitSides>(SplitSides.new);

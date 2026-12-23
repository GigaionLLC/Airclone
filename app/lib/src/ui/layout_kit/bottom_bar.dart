import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/tokens.dart';

/// How high the bar at the bottom of the window is; 0 without one.
final kitBottomBarProvider = StateProvider<double>((_) => 0);

/// Around the page that shows the messages of the window. They float above a
/// [KitBottomBar], whose buttons they may be about.
class KitMessages extends ConsumerWidget {
  const KitMessages({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bar = ref.watch(kitBottomBarProvider);
    final theme = Theme.of(context);
    return Theme(
      data: bar == 0
          ? theme
          : theme.copyWith(
              snackBarTheme: theme.snackBarTheme.copyWith(
                behavior: SnackBarBehavior.floating,
                insetPadding: EdgeInsets.fromLTRB(
                  Space.x2,
                  0,
                  Space.x2,
                  bar + Space.x2,
                ),
              ),
            ),
      child: child,
    );
  }
}

/// What stands at the bottom of a narrow window. It makes way while the keyboard
/// on the screen is up: what that leaves goes to the files.
class KitBottomBar extends ConsumerStatefulWidget {
  const KitBottomBar({super.key, required this.children});

  /// From top to bottom.
  final List<Widget> children;

  @override
  ConsumerState<KitBottomBar> createState() => _KitBottomBarState();
}

class _KitBottomBarState extends ConsumerState<KitBottomBar>
    with WidgetsBindingObserver {
  final _bar = GlobalKey(debugLabel: 'bottom bar');
  late final _covered = ref.read(kitBottomBarProvider.notifier);

  /// The on-screen keyboard is up. Asked of the window: what is above this has
  /// taken it out of [MediaQuery]. And listened for, because the last few
  /// pixels of a keyboard going away are those of the gesture bar, so they
  /// change nothing that would build this again.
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
    if (_keyboard != _typing) setState(() => _typing = _keyboard);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Not while widgets are being taken down.
    final covered = _covered;
    scheduleMicrotask(() {
      if (covered.mounted) covered.state = 0;
    });
    super.dispose();
  }

  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final height = _bar.currentContext?.size?.height ?? 0;
    if (_covered.state != height) _covered.state = height;
  });

  @override
  Widget build(BuildContext context) {
    _measure();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _measure();
        return true;
      },
      child: SizeChangedLayoutNotifier(
        child: Column(
          key: _bar,
          mainAxisSize: MainAxisSize.min,
          children: _typing ? const [] : widget.children,
        ),
      ),
    );
  }
}

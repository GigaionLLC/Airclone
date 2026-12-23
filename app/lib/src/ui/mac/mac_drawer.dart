import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/shell_layout.dart';
import '../commands/side_panes.dart';
import '../theme/motion.dart';
import 'mac_region.dart';
import 'mac_sidebar.dart';
import 'mac_style.dart';

/// The side bar over the files, in a window too narrow to have it beside them.
/// `sidePanesProvider` says when. It closes on a press beside it, on Esc, and
/// once a place was opened. Put it in a [Stack] that fills the window.
class MacDrawer extends ConsumerWidget {
  const MacDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(
      sidePanesProvider.select((s) => s.open == SidePane.navigation),
    );
    return open ? const _Drawer() : const SizedBox.shrink();
  }
}

class _Drawer extends ConsumerStatefulWidget {
  const _Drawer();

  @override
  ConsumerState<_Drawer> createState() => _DrawerState();
}

class _DrawerState extends ConsumerState<_Drawer> {
  final _scope = FocusScopeNode(debugLabel: 'drawer');

  /// Had the keyboard before, and gets it back.
  final _before = FocusManager.instance.primaryFocus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scope
        ..requestFocus()
        ..nextFocus();
    });
  }

  @override
  void dispose() {
    if (_scope.hasFocus && (_before?.context?.mounted ?? false)) {
      _before!.requestFocus();
    }
    _scope.dispose();
    super.dispose();
  }

  void _close() => ref.read(sidePanesProvider.notifier).close();

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final most = max(0.0, MediaQuery.sizeOf(context).width - MacSizes.beside);
    final width = min(ref.watch(sidebarWidthProvider), most);
    final way = Directionality.of(context) == TextDirection.rtl ? 1.0 : -1.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motionDuration(context, MacStyle.slide),
      curve: Curves.easeOutCubic,
      builder: (context, shown, drawer) => Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            button: true,
            label: 'Close the sidebar',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              onSecondaryTap: _close,
              child: ColoredBox(
                color: Colors.black.withValues(alpha: .25 * shown),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Transform.translate(
              offset: Offset(way * width * (1 - shown), 0),
              child: drawer,
            ),
          ),
        ],
      ),
      child: FocusScope(
        node: _scope,
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) {
            return KeyEventResult.ignored;
          }
          _close();
          return KeyEventResult.handled;
        },
        child: Material(
          color: s.sidebar,
          elevation: 12,
          child: MacRegion(child: MacSidebar(most: most, floats: true)),
        ),
      ),
    );
  }
}

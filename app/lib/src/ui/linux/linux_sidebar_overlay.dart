import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/side_panes.dart';
import '../layout_kit/touch.dart';
import '../theme/motion.dart';
import 'linux_sidebar.dart';
import 'linux_style.dart';

/// [child] with the side bar over it, while `sidePanesProvider` has it open. The
/// rest is darkened, and a press there closes it, as do Escape, the system's
/// Back, a place that was opened, and a finger that pushes it out again. A finger
/// can pull it in from the edge as well.
class LinuxSidebarOverlay extends ConsumerStatefulWidget {
  const LinuxSidebarOverlay({
    super.key,
    required this.width,
    required this.child,
  });

  /// As `LinuxFit.sidebarOver` says.
  final double width;
  final Widget child;

  @override
  ConsumerState<LinuxSidebarOverlay> createState() =>
      _LinuxSidebarOverlayState();
}

class _LinuxSidebarOverlayState extends ConsumerState<LinuxSidebarOverlay>
    with SingleTickerProviderStateMixin {
  late final _in = AnimationController(vsync: this, value: _open ? 1 : 0)
    ..addStatusListener((_) => setState(() {}));
  final _scope = FocusScopeNode(debugLabel: 'side bar over the files');

  /// What had the keyboard before.
  FocusNode? _before;

  /// A finger holds it.
  bool _pulled = false;

  bool get _open => ref.read(sidePanesProvider).open == SidePane.navigation;
  void _show(bool on) =>
      ref.read(sidePanesProvider.notifier).show(SidePane.navigation, on);

  @override
  void dispose() {
    _in.dispose();
    _scope.dispose();
    super.dispose();
  }

  void _settle() {
    final open = _open;
    _pulled = false;
    _in.animateTo(
      open ? 1 : 0,
      duration: motionDuration(context, LinuxStyle.fade),
      curve: Curves.easeOut,
    );
    if (open) {
      if (_scope.hasFocus) return;
      _before = FocusManager.instance.primaryFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_open) return;
        _scope
          ..requestFocus()
          ..nextFocus();
      });
    } else if (_scope.hasFocus) {
      (_before?.context?.mounted ?? false)
          ? _before!.requestFocus()
          : _scope.unfocus();
    }
  }

  double _by(DragUpdateDetails d) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return (rtl ? -d.delta.dx : d.delta.dx) / widget.width;
  }

  void _pull(DragUpdateDetails d) {
    _pulled = true;
    _in.value += _by(d);
  }

  void _letGo(DragEndDetails d) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final speed = (d.primaryVelocity ?? 0) * (rtl ? -1 : 1);
    final open = speed.abs() > 300 ? speed > 0 : _in.value > .5;
    // Nothing tells of a side bar that stays as it was.
    if (open == _open) return _settle();
    _show(open);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      sidePanesProvider.select((p) => p.open == SidePane.navigation),
      (_, _) => _settle(),
    );
    final s = LinuxStyle.of(context);
    final scope = LinuxScope.of(context);
    // Not its status: a run to 0 ends as completed.
    final there = _pulled || _in.value > 0 || _open;
    final open = ref.watch(
      sidePanesProvider.select((p) => p.open == SidePane.navigation),
    );
    Widget pulls(Widget child, {HitTestBehavior? behavior}) => GestureDetector(
      behavior: behavior,
      excludeFromSemantics: true,
      supportedDevices: touchDevices,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragUpdate: _pull,
      onHorizontalDragEnd: _letGo,
      onHorizontalDragCancel: _pulled ? _settle : null,
      child: child,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        // It is behind something: no key and no reader goes there.
        ExcludeFocus(
          excluding: open,
          child: ExcludeSemantics(excluding: open, child: widget.child),
        ),
        if (scope.input == LinuxInput.touch && !there)
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: LinuxSizes.swipeEdge,
            child: pulls(
              const SizedBox.expand(),
              behavior: HitTestBehavior.translucent,
            ),
          ),
        if (there) ...[
          Semantics(
            button: true,
            label: 'Close the sidebar',
            onTap: () => _show(false),
            child: pulls(
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: () => _show(false),
                onSecondaryTap: () => _show(false),
                child: FadeTransition(
                  opacity: _in,
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: s.isDark ? .5 : .25),
                  ),
                ),
              ),
              behavior: HitTestBehavior.opaque,
            ),
          ),
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: widget.width,
            child: SlideTransition(
              position: _in.drive(
                Tween(begin: const Offset(-1, 0), end: Offset.zero),
              ),
              textDirection: Directionality.of(context),
              child: DecoratedBox(
                decoration: BoxDecoration(boxShadow: s.shadow),
                child: pulls(
                  FocusScope(
                    node: _scope,
                    canRequestFocus: open,
                    onKeyEvent: (_, e) {
                      if (e.logicalKey != LogicalKeyboardKey.escape) {
                        return KeyEventResult.ignored;
                      }
                      if (e is KeyDownEvent) _show(false);
                      return KeyEventResult.handled;
                    },
                    child: LinuxScope(
                      windowActive: scope.windowActive,
                      sidebarFloats: true,
                      input: scope.input,
                      narrow: scope.narrow,
                      sheets: scope.sheets,
                      child: LinuxSidebar(
                        width: widget.width,
                        onOpened: () => _show(false),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

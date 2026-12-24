import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/side_panes.dart';
import '../theme/motion.dart';
import 'explorer_content.dart';
import 'explorer_form.dart';
import 'explorer_nav_pane.dart';
import 'explorer_style.dart';

/// [child] with the navigation pane over it while [sidePanesProvider] has it
/// open: a drawer, which dims the files and closes on a press beside it, on
/// Escape and once a place was opened.
class ExplorerSideOverlay extends ConsumerWidget {
  const ExplorerSideOverlay({super.key, required this.child});
  final Widget child;

  /// What a drawer always leaves in sight of the files, to press on.
  static const double _beside = 56;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(sidePanesProvider.select((s) => s.open));
    final panes = ref.read(sidePanesProvider.notifier);
    final menus = explorerMenus(context, ref);
    final fingers = ExplorerSizing.of(context).touch;
    return LayoutBuilder(
      builder: (context, box) {
        final most = max(0.0, box.maxWidth - _beside);
        final nav = min(
          max(ref.watch(explorerNavWidthProvider), fingers ? 320.0 : 280.0),
          most,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (open == SidePane.navigation)
              _Dim(onTap: panes.close, label: 'Close navigation pane'),
            _Slide(
              shown: open == SidePane.navigation,
              width: nav,
              onClose: panes.close,
              builder: () => ExplorerNavPane(
                fixedWidth: nav,
                onMenu: menus.place,
                onDrop: menus.drop,
                onOpened: panes.close,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Dim extends StatelessWidget {
  const _Dim({required this.onTap, required this.label});
  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: .32),
      duration: motionDuration(context, _slide),
      builder: (_, dark, _) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onSecondaryTap: onTap,
        child: ColoredBox(color: Colors.black.withValues(alpha: dark)),
      ),
    ),
  );
}

const _slide = Duration(milliseconds: 167);

/// Slides a pane in from the left, and drops it once it is out again. It takes
/// the keyboard, and gives it back when it closes.
class _Slide extends StatefulWidget {
  const _Slide({
    required this.shown,
    required this.width,
    required this.onClose,
    required this.builder,
  });

  final bool shown;
  final double width;
  final VoidCallback onClose;
  final Widget Function() builder;

  @override
  State<_Slide> createState() => _SlideState();
}

class _SlideState extends State<_Slide> with SingleTickerProviderStateMixin {
  late final _in = AnimationController(
    vsync: this,
    value: widget.shown ? 1 : 0,
  );
  late final _at = CurvedAnimation(parent: _in, curve: Curves.easeOutCubic);
  final _scope = FocusScopeNode(debugLabel: 'Side pane');
  FocusNode? _before;

  @override
  void didUpdateWidget(_Slide old) {
    super.didUpdateWidget(old);
    if (widget.shown == old.shown) return;
    final time = motionDuration(context, _slide);
    _in.duration = time;
    // Zero without animations, which a controller does at once.
    (widget.shown ? _in.forward() : _in.reverse()).whenCompleteOrCancel(() {
      if (mounted) setState(() {});
    });
    if (widget.shown) {
      _before = FocusManager.instance.primaryFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.shown) return;
        _scope
          ..requestFocus()
          ..nextFocus();
      });
    } else if (_scope.hasFocus && (_before?.context?.mounted ?? false)) {
      _before!.requestFocus();
    }
  }

  @override
  void dispose() {
    _at.dispose();
    _in.dispose();
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.shown && _in.isDismissed) return const SizedBox.shrink();
    final s = ExplorerStyle.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: ClipRect(
        // Room for the shadow on the side that faces the files.
        clipper: const _Beside(),
        child: SlideTransition(
          position: Tween(
            begin: const Offset(-1, 0),
            end: Offset.zero,
          ).animate(_at),
          child: IgnorePointer(
            ignoring: !widget.shown,
            child: FocusScope(
              node: _scope,
              canRequestFocus: widget.shown,
              onKeyEvent: (_, e) {
                if (e is! KeyDownEvent ||
                    e.logicalKey != LogicalKeyboardKey.escape) {
                  return KeyEventResult.ignored;
                }
                widget.onClose();
                return KeyEventResult.handled;
              },
              child: Material(
                color: s.nav,
                elevation: 12,
                child: SizedBox(
                  width: widget.width,
                  height: double.infinity,
                  child: widget.builder(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Beside extends CustomClipper<Rect> {
  const _Beside();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, 0, size.width + 32, size.height);

  @override
  bool shouldReclip(_Beside old) => false;
}

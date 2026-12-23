import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/side_panes.dart';
import '../theme/motion.dart';
import 'explorer_content.dart';
import 'explorer_details_pane.dart';
import 'explorer_form.dart';
import 'explorer_nav_pane.dart';
import 'explorer_style.dart';

/// [child] with the side pane over it that [sidePanesProvider] has open.
///
/// The navigation pane is a drawer: it dims the files and closes on a press
/// beside it, on Escape and once a place was opened. The details leave the files
/// in use, because one looks at one file after another with them open.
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
        final details = min(ref.watch(explorerDetailsWidthProvider), most);
        return Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (open == SidePane.navigation)
              _Dim(onTap: panes.close, label: 'Close navigation pane'),
            _Slide(
              shown: open == SidePane.navigation,
              left: true,
              width: nav,
              onClose: panes.close,
              takesKeyboard: true,
              builder: () => ExplorerNavPane(
                fixedWidth: nav,
                onMenu: menus.place,
                onDrop: menus.drop,
                onOpened: panes.close,
              ),
            ),
            _Slide(
              shown: open == SidePane.details,
              left: false,
              width: details,
              onClose: panes.close,
              builder: () =>
                  ExplorerDetailsPane(width: details, resizable: false),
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

/// Slides a pane in from a side, and drops it once it is out again.
class _Slide extends StatefulWidget {
  const _Slide({
    required this.shown,
    required this.left,
    required this.width,
    required this.onClose,
    required this.builder,
    this.takesKeyboard = false,
  });

  final bool shown;
  final bool left;
  final double width;
  final VoidCallback onClose;
  final Widget Function() builder;

  /// Moves the keyboard into the pane, and back when it closes.
  final bool takesKeyboard;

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
    if (!widget.takesKeyboard) return;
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
      alignment: widget.left ? Alignment.centerLeft : Alignment.centerRight,
      child: ClipRect(
        // Room for the shadow on the side that faces the files.
        clipper: _Beside(left: widget.left),
        child: SlideTransition(
          position: Tween(
            begin: Offset(widget.left ? -1 : 1, 0),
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
                color: widget.left ? s.nav : s.content,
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
  const _Beside({required this.left});
  final bool left;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    left ? 0 : -32,
    0,
    size.width + (left ? 32 : 0),
    size.height,
  );

  @override
  bool shouldReclip(_Beside old) => old.left != left;
}

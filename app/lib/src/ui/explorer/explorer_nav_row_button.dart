import 'package:flutter/material.dart';

import '../layout_kit/text_size.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_style.dart';

/// The flat button of the tab strip and the navigation row.
class ExplorerChromeButton extends StatefulWidget {
  const ExplorerChromeButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    this.icon,
    this.child,
    this.onMenu,
    this.width,
    this.height,
    this.iconSize = 16,
    this.muted = false,
    this.toggled = false,
    this.on,
    this.label,
    this.skipTab = false,
  }) : assert(icon != null || child != null);

  final String tooltip;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Shown instead of [icon], for a crumb's text.
  final Widget? child;

  /// Right-click or long-press. The context is the button's own.
  final void Function(BuildContext context)? onMenu;

  /// Null for a button of a bar, which is as large as the input needs.
  final double? width;
  final double? height;
  final double iconSize;
  final bool muted;
  final bool toggled;

  /// For a switch: whether it is on, for a screen reader.
  final bool? on;

  /// What a screen reader says first; the [tooltip] otherwise.
  final String? label;

  /// Leaves the button out of the Tab key order.
  final bool skipTab;

  @override
  State<ExplorerChromeButton> createState() => _ExplorerChromeButtonState();
}

class _ExplorerChromeButtonState extends State<ExplorerChromeButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final enabled = widget.onPressed != null;
    final radius = BorderRadius.circular(Radii.sm);
    final menu = enabled && widget.onMenu != null
        ? () => widget.onMenu!(context)
        : null;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      // Its long-press would compete with the menu's.
      triggerMode: menu == null ? null : TooltipTriggerMode.manual,
      child: Semantics(
        button: true,
        enabled: enabled,
        toggled: widget.on,
        label: widget.label,
        child: SizedBox(
          width: widget.width ?? ExplorerSizing.of(context).button,
          height: widget.height ?? ExplorerSizing.of(context).button,
          child: Material(
            color: widget.toggled ? s.toggled : Colors.transparent,
            borderRadius: radius,
            child: InkWell(
              onTap: widget.onPressed,
              onSecondaryTap: menu,
              onLongPress: menu,
              onFocusChange: (on) => setState(() => _focused = on),
              canRequestFocus: enabled && !widget.skipTab,
              mouseCursor: SystemMouseCursors.basic,
              borderRadius: radius,
              hoverColor: s.hover,
              hoverDuration: motionDuration(
                context,
                const Duration(milliseconds: 83),
              ),
              focusColor: Colors.transparent,
              highlightColor: s.c.border,
              splashFactory: NoSplash.splashFactory,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: _focused && enabled
                      ? Border.all(color: s.c.text, width: 2)
                      : null,
                ),
                child: Center(
                  child:
                      widget.child ??
                      Icon(
                        widget.icon,
                        size: widget.iconSize,
                        color: !enabled
                            ? s.c.textFaint.withValues(alpha: .55)
                            : widget.muted
                            ? s.c.textMuted
                            : s.c.text,
                      ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The box around the address and around the search.
class ExplorerFieldBox extends StatelessWidget {
  const ExplorerFieldBox({
    super.key,
    required this.focused,
    required this.child,
    this.error = false,
    this.bare = false,
    this.line,
  });
  final bool focused;
  final bool error;

  /// No box at all, for the search folded down to its icon.
  final bool bare;
  final Widget child;

  /// Drawn along the bottom instead of the plain edge.
  final Widget? line;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final radius = BorderRadius.circular(Radii.sm);
    return Container(
      height: scaledHeight(context, ExplorerSizing.of(context).field),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: bare ? null : s.field,
              borderRadius: radius,
              border: bare ? null : Border.all(color: s.c.border),
            ),
          ),
          child,
          if (!bare)
            Align(
              alignment: Alignment.bottomCenter,
              child: IgnorePointer(
                child:
                    line ??
                    Container(
                      height: focused || error ? 2 : 1,
                      color: error
                          ? s.c.error
                          : focused
                          ? s.c.primary
                          : s.c.borderStrong,
                    ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The thin line that creeps along while a folder is slow to answer. It slows
/// down and never arrives, because nobody knows how long is left.
class ExplorerCreepingLine extends StatelessWidget {
  const ExplorerCreepingLine({super.key});

  @override
  Widget build(BuildContext context) {
    final color = ExplorerStyle.of(context).c.primary;
    Widget line(double part) => FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: part,
      child: ColoredBox(color: color),
    );
    return SizedBox(
      width: double.infinity,
      height: 2,
      child: MediaQuery.disableAnimationsOf(context)
          ? line(1 / 3)
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: .92),
              duration: const Duration(seconds: 12),
              curve: Curves.easeOutQuart,
              builder: (_, part, _) => line(part),
            ),
    );
  }
}

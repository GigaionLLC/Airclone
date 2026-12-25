import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';

import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'explorer_style.dart';

/// A button of the command bar: an icon, words when there is room, and a tip
/// that says why when it is off.
class ExplorerCommandButton extends StatefulWidget {
  const ExplorerCommandButton({
    super.key,
    required this.width,
    this.height = 34,
    required this.text,
    required this.icon,
    required this.name,
    this.detail,
    this.label,
    this.points,
    this.shortcut,
    this.blocked,
    this.on,
    this.press,
    this.menu,
    this.focusNode,
    this.note,
    this.framed = false,
  });

  final double width;
  final double height;
  final TextStyle text;
  final Widget icon;
  final String name;

  /// One more line for the tooltip.
  final String? detail;
  final String? label;

  /// Adds an arrow towards the side this sends to.
  final AxisDirection? points;
  final String? shortcut;

  /// Why it is off, or null when it works.
  final String? blocked;

  /// For a switch: whether it is on.
  final bool? on;
  final VoidCallback? press;

  /// Opens a menu under the button's rectangle.
  final Future<void> Function(Rect button)? menu;

  final FocusNode? focusNode;

  /// Behind the [label], such as how far something is.
  final Widget? note;

  /// Has an outline, so that an icon alone looks like a button.
  final bool framed;

  @override
  State<ExplorerCommandButton> createState() => _ButtonState();
}

class _ButtonState extends State<ExplorerCommandButton> {
  bool _hover = false;
  bool _focus = false;
  bool _pressed = false;
  bool _open = false;
  bool _closing = false;

  void _run() {
    if (widget.blocked != null) return;
    final menu = widget.menu;
    if (menu == null) return widget.press?.call();
    final box = context.findRenderObject()! as RenderBox;
    _open = true;
    unawaited(
      menu(
        box.localToGlobal(Offset.zero) & box.size,
      ).whenComplete(() => _open = false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final enabled = widget.blocked == null;
    final on = widget.on ?? false;
    final faint = !enabled || _pressed;
    final fill = enabled && (_hover || _pressed)
        ? s.hover
        : on
        ? s.toggled
        : s.hover.withValues(alpha: 0);
    final name = [
      widget.name,
      if (widget.shortcut != null) ' (${widget.shortcut})',
    ].join();
    // A button with words needs a tip only when there is more to say.
    final more = [?widget.detail, ?widget.blocked];
    final tip = [
      if (widget.label == null || widget.shortcut != null || more.isNotEmpty)
        name,
      ...more,
    ].join('\n');
    final arrow = switch (widget.points) {
      null => null,
      final way => SizedBox(
        width: 22,
        child: Icon(
          switch (way) {
            AxisDirection.left => FluentIcons.arrow_left_16_regular,
            AxisDirection.right => FluentIcons.arrow_right_16_regular,
            AxisDirection.up => FluentIcons.arrow_up_16_regular,
            AxisDirection.down => FluentIcons.arrow_down_16_regular,
          },
          size: 16,
          color: enabled ? s.c.primary : s.c.textFaint,
        ),
      ),
    };
    // At the end it points to, and an upright one behind the words.
    final arrowFirst =
        widget.points ==
        (Directionality.of(context) == TextDirection.rtl
            ? AxisDirection.right
            : AxisDirection.left);
    Widget button = FocusableActionDetector(
      enabled: enabled,
      focusNode: widget.focusNode,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _run();
            return null;
          },
        ),
      },
      child: Listener(
        // The press that lands here has just closed this button's own menu;
        // the click that follows must not open it again.
        onPointerDown: (_) => _closing = _open,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: () {
            if (!_closing) _run();
          },
          child: SizedBox(
            width: widget.width,
            height: widget.height,
            child: AnimatedContainer(
              duration: motionDuration(
                context,
                const Duration(milliseconds: 83),
              ),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(Radii.sm),
                border: widget.framed
                    ? Border.all(color: s.c.borderStrong)
                    : null,
              ),
              foregroundDecoration: _focus
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(Radii.sm),
                      border: Border.all(color: s.c.text, width: 2),
                    )
                  : null,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  // An outline takes its own room.
                  horizontal:
                      (widget.label == null ? 0 : 11) -
                      (widget.framed && widget.label != null ? 1 : 0),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (arrowFirst) ?arrow,
                    widget.icon,
                    if (widget.label case final label?) ...[
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: widget.text.copyWith(
                            color: !enabled
                                ? s.c.textFaint
                                : faint
                                ? s.c.textMuted
                                : null,
                          ),
                        ),
                      ),
                      ?widget.note,
                      if (widget.menu != null) ...[
                        const SizedBox(width: Space.x1),
                        Icon(
                          FluentIcons.chevron_down_12_regular,
                          size: 12,
                          color: enabled ? s.c.textMuted : s.c.textFaint,
                        ),
                      ],
                    ],
                    if (!arrowFirst) ?arrow,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (tip.isNotEmpty) {
      button = Tooltip(
        message: tip,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 500),
        child: button,
      );
    }
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      toggled: widget.on,
      label: widget.name,
      hint: widget.blocked,
      onTap: enabled ? _run : null,
      excludeSemantics: true,
      child: button,
    );
  }
}

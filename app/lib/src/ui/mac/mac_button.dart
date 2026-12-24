import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/app_commands.dart';
import 'mac_icons.dart';
import 'mac_style.dart';

/// The rounded group that buttons of the toolbar stand in.
class MacCapsule extends StatelessWidget {
  const MacCapsule({super.key, this.width, required this.children});

  /// Shared by the [children] in equal parts; null is what they need.
  final double? width;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final height = s.size.capsule;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: s.capsule,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: s.capsuleEdge),
        boxShadow: [
          if (s.capsuleFloats)
            const BoxShadow(
              color: Color(0x0F000000),
              blurRadius: 6,
              offset: Offset(0, 1),
            ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final child in children)
            if (width == null) child else Expanded(child: child),
        ],
      ),
    );
  }
}

/// A button of the toolbar for [command]: grey when it cannot run now, and its
/// tooltip then says why.
class MacCommandButton extends ConsumerWidget {
  const MacCommandButton(
    this.command, {
    super.key,
    this.glyph,
    this.name,
    this.marks = true,
    this.onMenu,
  });
  final AppCommand command;

  /// Instead of the label of [command].
  final String Function(CommandScope s)? name;

  /// It shows whether [command] is on.
  final bool marks;

  /// Instead of the one of [command].
  final Glyph? glyph;

  /// See [MacToolbarButton.onMenu].
  final void Function(BuildContext context, Rect button)? onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final scope = CommandScope(context, ref);
    final why = command.blocked(scope);
    final name = (this.name ?? command.label)(scope);
    final keys = scope.shortcutOf(command);
    return MacToolbarButton(
      glyph: glyph ?? macCommandGlyph(command, scope) ?? Glyph.more,
      label: name,
      tooltip:
          why ??
          [
            keys == null ? name : '$name ($keys)',
            ?command.detail?.call(scope),
          ].join('\n'),
      on: marks ? command.isOn?.call(scope) : null,
      onPressed: why == null
          ? () => command.call(CommandScope(context, ref))
          : null,
      onMenu: onMenu,
    );
  }
}

/// A button that is an icon. [on] is for one of several, such as the views.
class MacToolbarButton extends StatelessWidget {
  const MacToolbarButton({
    super.key,
    required this.glyph,
    required this.label,
    String? tooltip,
    this.on,
    required this.onPressed,
    this.onMenu,
    this.size,
    this.iconSize,
  }) : tooltip = tooltip ?? label;

  final Glyph glyph;
  final String label;
  final String tooltip;
  final bool? on;
  final VoidCallback? onPressed;

  /// Right-click, a long press or the menu key, with where the button is on the
  /// screen. Also while the button itself is grey.
  final void Function(BuildContext context, Rect button)? onMenu;

  /// Of a smaller, round button inside something else, such as a tab.
  final double? size;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final height = size ?? s.size.selectedView;
    return MacPressable(
      label: label,
      tooltip: tooltip,
      selected: on,
      onPressed: onPressed,
      onMenu: onMenu,
      radius: height / 2,
      child: Container(
        constraints: BoxConstraints(
          minWidth:
              size ??
              (s.size.input == MacInput.touch
                  ? MacSizes.finger
                  : MacSizes.selectedViewWidth),
        ),
        height: height,
        decoration: BoxDecoration(
          color: on ?? false ? s.selectedView : null,
          borderRadius: BorderRadius.circular(height / 2),
        ),
        child: Center(
          widthFactor: 1,
          child: MacIcon(
            glyph,
            size:
                iconSize ??
                min(size == null ? 100 : size! * .6, MacSizes.toolbarIcon),
            color: onPressed == null ? s.glyphOff : s.glyph,
          ),
        ),
      ),
    );
  }
}

/// Something in the bars that can be pressed: with the mouse, a finger or the
/// keyboard, which is shown by a ring. A press does not take the keyboard along.
class MacPressable extends StatefulWidget {
  const MacPressable({
    super.key,
    required this.label,
    this.tooltip,
    this.selected,
    this.toggled,
    required this.onPressed,
    this.onMenu,
    this.radius = MacSizes.pillRadius,
    required this.child,
  });

  /// For screen readers, which do not hear [child].
  final String label;
  final String? tooltip;
  final bool? selected;

  /// For a switch.
  final bool? toggled;
  final VoidCallback? onPressed;
  final void Function(BuildContext context, Rect button)? onMenu;
  final double radius;
  final Widget child;

  @override
  State<MacPressable> createState() => _MacPressableState();
}

class _MacPressableState extends State<MacPressable> {
  bool _hover = false;
  bool _ring = false;

  void _menu() {
    final box = context.findRenderObject()! as RenderBox;
    widget.onMenu!(context, box.localToGlobal(Offset.zero) & box.size);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || widget.onMenu == null || !macIsMenuKey(e)) {
      return KeyEventResult.ignored;
    }
    _menu();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final can = widget.onPressed != null;
    final corner = BorderRadius.circular(widget.radius);
    final button = Semantics(
      container: true,
      button: true,
      enabled: can,
      selected: widget.selected,
      toggled: widget.toggled,
      label: widget.label,
      hint: widget.tooltip == widget.label ? null : widget.tooltip,
      onTap: widget.onPressed,
      onLongPress: widget.onMenu == null ? null : _menu,
      excludeSemantics: true,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        child: FocusableActionDetector(
          enabled: can,
          onShowFocusHighlight: (on) => setState(() => _ring = on),
          onShowHoverHighlight: (on) => setState(() => _hover = on),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => widget.onPressed?.call(),
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            onSecondaryTap: widget.onMenu == null ? null : _menu,
            onLongPress: widget.onMenu == null ? null : _menu,
            child: Container(
              foregroundDecoration: BoxDecoration(
                borderRadius: corner,
                border: _ring
                    ? Border.all(color: s.accent, width: MacSizes.ring)
                    : null,
              ),
              decoration: BoxDecoration(
                borderRadius: corner,
                color: _hover && can
                    ? s.selectedView.withValues(alpha: .6)
                    : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
    final said = widget.tooltip;
    return said == null
        ? button
        : Tooltip(
            message: said,
            excludeFromSemantics: true,
            waitDuration: const Duration(milliseconds: 500),
            // A long press opens the menu instead.
            triggerMode: widget.onMenu == null
                ? null
                : TooltipTriggerMode.manual,
            child: button,
          );
  }
}

/// The menu key, or Shift+F10 on a keyboard without one.
bool macIsMenuKey(KeyEvent e) =>
    e.logicalKey == LogicalKeyboardKey.contextMenu ||
    e.logicalKey == LogicalKeyboardKey.f10 &&
        HardwareKeyboard.instance.isShiftPressed;

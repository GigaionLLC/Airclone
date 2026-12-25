import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/app_commands.dart';
import 'linux_icons.dart';
import 'linux_style.dart';

/// Where [context] is on the screen, for what opens at a button.
Rect linuxPlaceOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The frame around what has the keyboard, inside its edge. It takes no room, so
/// nothing moves when it comes.
Decoration? linuxFrame(
  LinuxStyle s,
  bool on, {
  double radius = LinuxSizes.radius,
  Color? color,
}) => !on
    ? null
    : BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: color ?? s.color.frame,
          width: LinuxSizes.frame,
        ),
      );

/// A flat button of a strip: an icon that gets a grey ground under the pointer.
/// Grey itself without [onPressed].
class LinuxButton extends StatefulWidget {
  const LinuxButton({
    super.key,
    required this.glyph,
    required this.label,
    String? tooltip,
    this.width,
    this.height,
    this.on = false,
    this.toggled,
    this.iconSize = LinuxSizes.stripIcon,
    this.word,
    this.dim = false,
    required this.onPressed,
    this.onMenu,
  }) : tooltip = tooltip ?? label;

  final Glyph glyph;
  final String label;
  final String tooltip;

  /// Null is as wide as it is high. A finger gets at least that.
  final double? width;

  /// Null is that of a button of a strip.
  final double? height;

  /// Its menu or what it switches is open.
  final bool on;

  /// The same for a screen reader, on a button that switches something.
  final bool? toggled;
  final double iconSize;

  /// Beside the icon, on a button that is wider for it.
  final String? word;

  /// Looks as if it could not be pressed. Pressing it says why.
  final bool dim;
  final VoidCallback? onPressed;

  static const _beside = 10.0;
  static const _between = 6.0;

  /// How much wider than without one it is with a word of [width].
  static double wordWidth(double width) =>
      LinuxSizes.stripIcon +
      _between +
      width +
      2 * _beside -
      LinuxSizes.searchWidth;

  /// Right-click or a long press, at a point of the screen.
  final ValueChanged<Offset>? onMenu;

  @override
  State<LinuxButton> createState() => _LinuxButtonState();
}

class _LinuxButtonState extends State<LinuxButton> {
  bool _keys = false;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final height = widget.height ?? s.size.button;
    final wide = widget.width;
    final menu = widget.onMenu;
    final off = widget.onPressed == null;
    final icon = LinuxIcon(
      widget.glyph,
      size: widget.iconSize,
      color: off || widget.dim ? s.color.offIcon : s.color.text,
    );
    return Tooltip(
      message: widget.tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        // Its own place for a screen reader, not that of the strip around it.
        container: true,
        button: true,
        enabled: !off,
        toggled: widget.toggled,
        label: widget.label,
        hint: widget.tooltip == widget.label ? null : widget.tooltip,
        excludeSemantics: true,
        onTap: widget.onPressed,
        child: GestureDetector(
          onSecondaryTapUp: menu == null ? null : (d) => menu(d.globalPosition),
          onLongPressStart: menu == null ? null : (d) => menu(d.globalPosition),
          child: InkWell(
            onTap: widget.onPressed,
            onFocusChange: (has) => setState(
              () => _keys =
                  has &&
                  FocusManager.instance.highlightMode ==
                      FocusHighlightMode.traditional,
            ),
            borderRadius: BorderRadius.circular(LinuxSizes.radius),
            splashFactory: NoSplash.splashFactory,
            hoverColor: s.color.menuHover,
            highlightColor: s.color.pressed,
            focusColor: Colors.transparent,
            child: Ink(
              // Large text makes a strip higher, and not its icons.
              padding: widget.word == null
                  ? null
                  : const EdgeInsets.symmetric(horizontal: LinuxButton._beside),
              width: widget.word != null
                  ? null
                  : wide == null
                  ? height
                  : s.size.input == LinuxInput.mouse
                  ? wide
                  : max(LinuxSizes.finger, wide),
              height: height,
              decoration: BoxDecoration(
                color: widget.on ? s.color.pressed : null,
                borderRadius: BorderRadius.circular(LinuxSizes.radius),
              ),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: linuxFrame(s, _keys) ?? const BoxDecoration(),
                child: widget.word == null
                    ? Center(child: icon)
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          icon,
                          const SizedBox(width: LinuxButton._between),
                          Text(
                            widget.word!,
                            maxLines: 1,
                            softWrap: false,
                            style: off || widget.dim
                                ? s.body.copyWith(color: s.color.off)
                                : s.body,
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A [LinuxButton] for [command]: grey when it cannot run now, and its tooltip
/// then says why.
class LinuxCommandButton extends ConsumerWidget {
  const LinuxCommandButton(this.command, {super.key, this.width, this.onMenu});
  final AppCommand command;
  final double? width;
  final ValueChanged<Offset>? onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final scope = CommandScope(context, ref);
    final why = command.blocked(scope);
    final name = command.label(scope);
    final keys = scope.shortcutOf(command);
    return LinuxButton(
      glyph: linuxCommandGlyph(command, scope) ?? Glyph.more,
      label: name,
      tooltip:
          why ??
          [
            keys == null ? name : '$name ($keys)',
            ?command.detail?.call(scope),
          ].join('\n'),
      width: width,
      on: command.isOn?.call(scope) ?? false,
      toggled: command.isOn?.call(scope),
      onPressed: why == null
          ? () => command.call(CommandScope(context, ref))
          : null,
      onMenu: onMenu,
    );
  }
}

/// What a button with words does.
enum LinuxAction { main, other, delete }

/// A button with words, for dialogs, bubbles and messages.
class LinuxTextButton extends StatelessWidget {
  const LinuxTextButton({
    super.key,
    required this.label,
    this.action = LinuxAction.other,
    this.autofocus = false,
    this.height,
    this.padding = LinuxSizes.dialogInset,
    required this.onPressed,
  });

  final String label;
  final LinuxAction action;
  final bool autofocus;

  /// Null is as high as in a dialog.
  final double? height;

  /// Beside the word.
  final double padding;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final c = s.color;
    final (ground, groundOff, ink) = switch (action) {
      LinuxAction.main => (c.accentButton, c.accentButtonOff, Colors.white),
      LinuxAction.other => (c.button, c.button, c.text),
      LinuxAction.delete => (c.danger, c.danger, c.dangerText),
    };
    return TextButton(
      autofocus: autofocus,
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(
          Size(64, height ?? s.size.dialogButton),
        ),
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: padding),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (on) => on.contains(WidgetState.disabled) ? groundOff : ground,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (on) => on.contains(WidgetState.disabled) && ink != Colors.white
              ? c.off
              : ink,
        ),
        overlayColor: WidgetStateProperty.resolveWith(
          (on) => on.contains(WidgetState.focused)
              ? Colors.transparent
              : ink.withValues(alpha: .08),
        ),
        side: WidgetStateProperty.resolveWith(
          (on) => on.contains(WidgetState.focused)
              ? BorderSide(
                  color: action == LinuxAction.main ? c.text : c.frame,
                  width: LinuxSizes.frame,
                )
              : s.lines
              ? BorderSide(color: c.text)
              : BorderSide.none,
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LinuxSizes.cardRadius),
          ),
        ),
        textStyle: WidgetStatePropertyAll(
          DefaultTextStyle.of(context).style.merge(s.title),
        ),
        splashFactory: NoSplash.splashFactory,
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

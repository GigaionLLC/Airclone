import 'package:flutter/material.dart';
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
  const MacCommandButton(this.command, {super.key});
  final AppCommand command;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final scope = CommandScope(context, ref);
    final why = command.blocked(scope);
    final name = command.label(scope);
    final keys = scope.shortcutOf(command);
    return MacToolbarButton(
      glyph: macCommandGlyph(command, scope) ?? Glyph.more,
      label: name,
      tooltip: why ?? (keys == null ? name : '$name ($keys)'),
      on: command.isOn?.call(scope),
      onPressed: why == null
          ? () => command.call(CommandScope(context, ref))
          : null,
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
  }) : tooltip = tooltip ?? label;

  final Glyph glyph;
  final String label;
  final String tooltip;
  final bool? on;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final height = s.size.selectedView;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        selected: on,
        label: label,
        hint: tooltip == label ? null : tooltip,
        child: InkWell(
          onTap: onPressed,
          customBorder: const StadiumBorder(),
          child: Container(
            constraints: const BoxConstraints(
              minWidth: MacSizes.selectedViewWidth,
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
                size: MacSizes.toolbarIcon,
                color: onPressed == null ? s.glyphOff : s.glyph,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

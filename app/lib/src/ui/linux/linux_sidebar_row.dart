import 'package:flutter/material.dart';

import 'linux_button.dart' show linuxFrame;
import 'linux_icons.dart';
import 'linux_item.dart';
import 'linux_style.dart';

/// A place of the side bar.
class LinuxSidebarRow extends StatefulWidget {
  const LinuxSidebarRow({
    super.key,
    required this.glyph,
    required this.label,
    this.open = false,
    required this.onTap,
    this.onMenu,
  });

  final Glyph glyph;
  final String label;

  /// It is the open folder, or the nearest place above it.
  final bool open;
  final VoidCallback onTap;

  /// Right-click or a long press, at a point of the screen.
  final ValueChanged<Offset>? onMenu;

  @override
  State<LinuxSidebarRow> createState() => _LinuxSidebarRowState();
}

class _LinuxSidebarRowState extends State<LinuxSidebarRow> {
  bool _keys = false;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final radius = BorderRadius.circular(LinuxSizes.radius);
    final menu = widget.onMenu;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LinuxSizes.sidebarInset,
        vertical: LinuxSizes.sidebarRowGap / 2,
      ),
      child: Semantics(
        button: true,
        selected: widget.open,
        child: GestureDetector(
          onSecondaryTapUp: menu == null ? null : (d) => menu(d.globalPosition),
          onLongPressStart: menu == null ? null : (d) => menu(d.globalPosition),
          child: InkWell(
            onTap: widget.onTap,
            onFocusChange: (has) => setState(
              () => _keys =
                  has &&
                  FocusManager.instance.highlightMode ==
                      FocusHighlightMode.traditional,
            ),
            borderRadius: radius,
            splashFactory: NoSplash.splashFactory,
            hoverColor: widget.open ? Colors.transparent : s.color.sidebarHover,
            focusColor: Colors.transparent,
            child: Ink(
              height: s.size.sidebarRow,
              decoration: BoxDecoration(
                color: widget.open ? s.color.sidebarOpen : null,
                borderRadius: radius,
              ),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: linuxFrame(s, _keys) ?? const BoxDecoration(),
                child: Row(
                  children: [
                    const SizedBox(
                      width:
                          LinuxSizes.sidebarIconStart - LinuxSizes.sidebarInset,
                    ),
                    LinuxIcon(
                      widget.glyph,
                      size: LinuxSizes.sidebarIcon,
                      color: s.color.sidebarText,
                    ),
                    const SizedBox(
                      width:
                          LinuxSizes.sidebarText -
                          LinuxSizes.sidebarIconStart -
                          LinuxSizes.sidebarIcon,
                    ),
                    Expanded(
                      child: LinuxName(
                        widget.label,
                        style: s.text(color: s.color.sidebarText),
                      ),
                    ),
                    const SizedBox(width: LinuxSizes.sidebarInset),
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

/// Between two groups.
class LinuxSidebarLine extends StatelessWidget {
  const LinuxSidebarLine({super.key});

  @override
  Widget build(BuildContext context) => Divider(
    height: 2 * LinuxSizes.groupGap + 1,
    thickness: 1,
    indent: LinuxSizes.sidebarInset,
    endIndent: LinuxSizes.sidebarInset,
    color: LinuxStyle.of(context).color.groupLine,
  );
}

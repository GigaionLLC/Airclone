import 'package:flutter/material.dart';

import 'mac_icons.dart';
import 'mac_style.dart';

/// A row of the side bar. [selected] is always grey here, never blue.
class MacSidebarRow extends StatelessWidget {
  const MacSidebarRow({
    super.key,
    required this.glyph,
    required this.label,
    this.selected = false,
    required this.accent,
    required this.onTap,
    this.onMenu,
  });

  final Glyph glyph;
  final String label;
  final bool selected;

  /// Its icon has the accent color; that of a disk is grey.
  final bool accent;
  final VoidCallback onTap;
  final void Function(Offset at)? onMenu;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    const iconStart =
        MacSizes.sidebarIconCenter -
        MacSizes.sidebarIcon / 2 -
        MacSizes.sidebarInset;
    const textStart =
        MacSizes.sidebarText -
        MacSizes.sidebarIconCenter -
        MacSizes.sidebarIcon / 2;
    final corner = BorderRadius.circular(MacSizes.sidebarRadius);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MacSizes.sidebarInset),
      child: Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          onSecondaryTapUp: onMenu == null
              ? null
              : (d) => onMenu!(d.globalPosition),
          child: InkWell(
            onTap: onTap,
            borderRadius: corner,
            child: Container(
              height: s.size.sidebarRow,
              padding: const EdgeInsetsDirectional.only(
                start: iconStart,
                end: MacSizes.sidebarInset,
              ),
              decoration: BoxDecoration(
                color: selected ? s.sidebarSelection : null,
                borderRadius: corner,
              ),
              child: Row(
                children: [
                  MacIcon(
                    glyph,
                    size: MacSizes.sidebarIcon,
                    color: accent ? s.favoriteIcon : s.locationIcon,
                  ),
                  const SizedBox(width: textStart),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.text(
                        13,
                        color: selected ? s.sidebarSelectedText : s.sidebarText,
                        weight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MacSidebarTitle extends StatelessWidget {
  const MacSidebarTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return Container(
      height: s.size.sidebarRow,
      alignment: AlignmentDirectional.bottomStart,
      padding: const EdgeInsetsDirectional.only(
        start: MacSizes.sectionText,
        bottom: 2,
      ),
      child: Semantics(header: true, child: Text(text, style: s.sectionText)),
    );
  }
}

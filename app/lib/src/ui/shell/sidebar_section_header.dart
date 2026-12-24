import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/local_locations.dart';
import '../theme/tokens.dart';

/// A collapsible sidebar section header: a chevron + label that toggles the
/// section's visibility, with an optional trailing action (e.g. an add button).
class SidebarSectionHeader extends ConsumerWidget {
  const SidebarSectionHeader({
    super.key,
    required this.label,
    required this.sectionKey,
    this.onMenu,
    this.trailing,
  });
  final String label;
  final String sectionKey;

  /// Right-click, at a point of the screen.
  final ValueChanged<Offset>? onMenu;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final titleCase =
        AircloneTheme.chromeOf(context).sectionHeaderStyle ==
        SectionHeaderStyle.titleCase;
    final collapsed = ref.watch(
      collapsedSectionsProvider.select((s) => s.contains(sectionKey)),
    );
    // Title Case (OS skins: "Locations") vs ALL-CAPS (Airclone: "LOCATIONS").
    final shown = titleCase
        ? '${label[0]}${label.substring(1).toLowerCase()}'
        : label;
    return Padding(
      padding: const EdgeInsets.only(top: Space.x3, bottom: Space.x1),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.sm),
              onTap: () => ref
                  .read(collapsedSectionsProvider.notifier)
                  .toggle(sectionKey),
              onSecondaryTapUp: onMenu == null
                  ? null
                  : (d) => onMenu!(d.globalPosition),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
                child: Row(
                  children: [
                    Icon(
                      collapsed
                          ? Icons.chevron_right
                          : Icons.keyboard_arrow_down,
                      size: 16,
                      color: c.textFaint,
                    ),
                    const SizedBox(width: 2),
                    Flexible(
                      child: Text(
                        shown,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: titleCase ? c.textMuted : c.textFaint,
                          fontSize: titleCase ? 12 : 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: titleCase ? 0 : 0.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

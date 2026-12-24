/// The side bar of Airclone Style, for what all layouts share: its groups, how it
/// looks while something is dragged, and the menus in the look of this style.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/android_native.dart' show androidIsTelevision;
import '../../state/browser_controller.dart';
import '../../state/local_locations.dart' show localStorageSectionTitle;
import '../../state/side_bar_order.dart';
import '../../state/window_tabs.dart';
import '../home_view.dart' show localKindIcon;
import '../layout_kit/drag.dart';
import '../layout_kit/menu_panel.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/side_order.dart';
import '../theme/tokens.dart';

const _pinTo = 'Pin to the sidebar';

const aircloneSide = KitSide(
  groups: {
    SideBarGroup.pins: 'Locations',
    SideBarGroup.computer: 'Disks',
    SideBarGroup.clouds: 'Cloud',
  },
  pinTo: _pinTo,
  addFolder: 'the + beside “Locations”',
  locationsFirst: true,
);

/// On a phone the first page stands for it, and has the storage of the phone on
/// top. The names are its titles.
KitSide get aircloneCompactSide => KitSide(
  groups: {
    SideBarGroup.computer: localStorageSectionTitle(
      isTelevision: androidIsTelevision,
      phoneShell: true,
    ),
    SideBarGroup.pins: 'Locations',
    SideBarGroup.clouds: 'Cloud',
  },
  pinTo: _pinTo,
  locationsFirst: true,
  emptyPins: false,
);

KitSideLook aircloneSideLook(BuildContext context) => KitSideLook(
  line: AircloneTheme.of(context).primary,
  inset: const EdgeInsets.symmetric(horizontal: Space.x2),
  label: (text, {required no}) => _Says(
    text,
    sentence: no,
    icon: no ? Icons.block : Icons.push_pin_outlined,
  ),
  picture: (place, name) => _Says(
    name,
    icon: place == null ? Icons.drag_handle : airclonePlaceIcon(place),
  ),
);

/// What letting files go on a row does.
Widget aircloneDropLabel(KitDropTarget target) => _Says(
  target.label,
  icon: target.moves ? Icons.arrow_forward : Icons.copy_outlined,
);

IconData airclonePlaceIcon(KitPlace place) => switch (place.localKind) {
  final kind? => localKindIcon(kind),
  null when place.path.isEmpty && !place.remote.isLocal => Icons.cloud_outlined,
  null => Icons.push_pin_outlined,
};

class _Says extends StatelessWidget {
  const _Says(this.text, {this.sentence = false, required this.icon});
  final String text;
  final bool sentence;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return KitDropLabel.saying(
      text,
      sentence: sentence,
      leading: Icon(icon, size: 14, color: c.primary),
      background: c.surfaceRaised,
      border: c.borderStrong,
      textColor: c.text,
    );
  }
}

/// Opens [place] in the active pane.
void openSidePlace(WidgetRef ref, KitPlace place) {
  final pane = ref.read(paneProvider(ref.read(activePaneProvider)).notifier);
  // With window tabs every place is a step that Back returns from.
  ref.read(windowTabsProvider).enabled
      ? pane.goTo(place.remote, place.path)
      : pane.open(place.remote, path: place.path);
}

/// [rows] in a menu of this style, for a `PopupMenuButton` and [showSideMenu].
List<PopupMenuEntry<KitMenuItem>> sideMenuItems(List<KitMenuEntry> rows) => [
  for (final row in rows)
    switch (row) {
      KitMenuSeparator() => const PopupMenuDivider(),
      final KitMenuItem item => PopupMenuItem(
        value: item,
        enabled: item.enabled,
        child: Tooltip(
          message: item.blocked ?? item.tooltip ?? '',
          child: item.children == null
              ? Text(item.label)
              : Row(
                  children: [
                    Expanded(child: Text(item.label)),
                    const Icon(Icons.chevron_right, size: 18),
                  ],
                ),
        ),
      ),
    },
];

/// Does what [item] is for. One with rows of its own opens them at [at], in the
/// place of the menu it was in.
void runSideMenuItem(BuildContext context, KitMenuItem item, Offset at) {
  final rows = item.children;
  rows == null ? item.onSelected?.call() : showSideMenu(context, rows(), at);
}

Future<void> showSideMenu(
  BuildContext context,
  List<KitMenuEntry> rows,
  Offset at,
) async {
  if (rows.isEmpty) return;
  final window = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final chosen = await showMenu<KitMenuItem>(
    context: context,
    position: RelativeRect.fromRect(
      window.globalToLocal(at) & Size.zero,
      Offset.zero & window.size,
    ),
    items: sideMenuItems(rows),
  );
  if (chosen != null && context.mounted) runSideMenuItem(context, chosen, at);
}

import 'package:flutter/material.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../layout_kit/cloud_tree.dart';
import '../layout_kit/menu_panel.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/service_name.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'sidebar_side.dart';

/// One sidebar row: a location, a disk or a cloud remote, with its menu.
class SidebarRemoteTile extends StatelessWidget {
  const SidebarRemoteTile({
    super.key,
    required this.remote,
    required this.selected,
    required this.onTap,
    this.label,
    this.path = '',
    this.rows,
    this.leadingIcon,
    this.leadingIconColor,
  });
  final Remote remote;
  final bool selected;
  final VoidCallback onTap;

  /// Of a folder in it; null is the name of [remote].
  final String? label;

  /// Of that folder. Only the top of a remote has the logo of its service.
  final String path;

  /// Its menu, at a button and with a right click. Asked for when it opens.
  final List<KitMenuEntry> Function()? rows;

  /// Overrides the default cloud/computer icon (used for local locations).
  final IconData? leadingIcon;

  /// Tints the icon (Explorer/Finder coloured known-folder icons).
  final Color? leadingIconColor;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final chrome = AircloneTheme.chromeOf(context);
    // Finder fills the whole pill with the accent and flips text to white.
    final filled =
        selected && chrome.sidebarSelection == SidebarSelection.accentFillPill;
    final leftBar = chrome.sidebarSelection == SidebarSelection.leftAccentBar;
    final fg = filled ? Colors.white : c.text;
    final subFg = filled ? Colors.white.withValues(alpha: 0.85) : c.textFaint;
    final icoColor =
        leadingIconColor ??
        (filled ? Colors.white : (selected ? c.primary : c.textMuted));

    return InkWell(
      onTap: onTap,
      onSecondaryTapUp: rows == null
          ? null
          : (d) => showSideMenu(context, rows!(), d.globalPosition),
      borderRadius: BorderRadius.circular(Radii.md),
      child: Container(
        padding: EdgeInsets.only(
          left: leftBar ? Space.x2 : Space.x3,
          top: 2,
          bottom: 2,
        ),
        margin: EdgeInsets.symmetric(
          horizontal: chrome.sidebarItemInset,
          vertical: 1,
        ),
        decoration: BoxDecoration(
          color: selected
              ? (filled ? c.primary : c.primary.withValues(alpha: 0.12))
              : null,
          borderRadius: BorderRadius.circular(Radii.md),
          border: leftBar
              ? Border(
                  left: BorderSide(
                    color: selected ? c.primary : Colors.transparent,
                    width: 2,
                  ),
                )
              : null,
        ),
        child: Row(
          children: [
            ServiceLogo(
              remote,
              path: path,
              child: Icon(
                leadingIcon ??
                    (remote.isLocal
                        ? Icons.computer_outlined
                        : Icons.cloud_outlined),
                size: 18,
                color: icoColor,
              ),
            ),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OverflowName(
                    label ?? remote.name,
                    style: TextStyle(
                      color: fg,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    overflowStyle: TextStyle(
                      color: fg,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (chrome.tileShowsSubtitle)
                    Text(
                      label == null || label == remote.name
                          ? serviceName(remote.type)
                          : displayName(remote.name),
                      style: TextStyle(color: subFg, fontSize: 11),
                    ),
                ],
              ),
            ),
            if (rows case final rows?)
              Builder(
                builder: (context) => PopupMenuButton<KitMenuItem>(
                  icon: Icon(Icons.more_vert, size: 16, color: c.textFaint),
                  tooltip: 'Actions',
                  padding: EdgeInsets.zero,
                  itemBuilder: (_) => sideMenuItems(rows()),
                  onSelected: (item) => runSideMenuItem(
                    context,
                    item,
                    (context.findRenderObject()! as RenderBox).localToGlobal(
                      Offset.zero,
                    ),
                  ),
                ),
              )
            else
              const SizedBox(width: Space.x2),
          ],
        ),
      ),
    );
  }
}

/// A folder of clouds. It has no page of its own: a click folds it.
class SidebarFolderTile extends StatelessWidget {
  const SidebarFolderTile({
    super.key,
    required this.row,
    required this.selected,
    required this.onTap,
    required this.rows,
  });
  final CloudRow row;

  /// What is open is in it, and it is folded.
  final bool selected;
  final VoidCallback onTap;
  final List<KitMenuEntry> Function() rows;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final style = TextStyle(
      color: selected ? c.primary : c.text,
      fontSize: 13,
      fontWeight: FontWeight.w600,
    );
    return Semantics(
      button: true,
      expanded: row.empty ? null : row.open,
      child: InkWell(
        onTap: onTap,
        onSecondaryTapUp: (d) =>
            showSideMenu(context, rows(), d.globalPosition),
        borderRadius: BorderRadius.circular(Radii.md),
        child: Padding(
          padding: const EdgeInsets.only(left: Space.x3, top: 2, bottom: 2),
          child: Row(
            children: [
              Icon(
                row.open && !row.empty
                    ? Icons.folder_open_outlined
                    : Icons.folder_outlined,
                size: 18,
                color: selected ? c.primary : c.textMuted,
              ),
              const SizedBox(width: Space.x2),
              Expanded(child: OverflowName(row.name, style: style)),
              if (!row.empty)
                Icon(
                  row.open ? Icons.expand_more : Icons.chevron_right,
                  size: 16,
                  color: c.textFaint,
                ),
              Builder(
                builder: (context) => PopupMenuButton<KitMenuItem>(
                  icon: Icon(Icons.more_vert, size: 16, color: c.textFaint),
                  tooltip: 'Actions',
                  padding: EdgeInsets.zero,
                  itemBuilder: (_) => sideMenuItems(rows()),
                  onSelected: (item) => runSideMenuItem(
                    context,
                    item,
                    (context.findRenderObject()! as RenderBox).localToGlobal(
                      Offset.zero,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

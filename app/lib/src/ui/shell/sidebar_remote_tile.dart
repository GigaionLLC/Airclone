import 'package:flutter/material.dart';

import '../../rclone/models/remote.dart';
import '../layout_kit/service_name.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';

/// One sidebar row: a location, a disk or a cloud remote, with its menu.
class SidebarRemoteTile extends StatelessWidget {
  const SidebarRemoteTile({
    super.key,
    required this.remote,
    required this.selected,
    required this.onTap,
    this.onDelete,
    this.onEdit,
    this.onDuplicate,
    this.onReconnect,
    this.onTest,
    this.leadingIcon,
    this.leadingIconColor,
    this.deleteLabel = 'Delete remote',
  });
  final Remote remote;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;
  final VoidCallback? onDuplicate;

  /// "Sign in again" — set only for a remote whose backend uses a sign-in.
  final VoidCallback? onReconnect;
  final VoidCallback? onTest;

  /// Overrides the default cloud/computer icon (used for local locations).
  final IconData? leadingIcon;

  /// Tints the icon (Explorer/Finder coloured known-folder icons).
  final Color? leadingIconColor;

  /// Label for the tile's delete/remove menu item.
  final String deleteLabel;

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
            Icon(
              leadingIcon ??
                  (remote.isLocal
                      ? Icons.computer_outlined
                      : Icons.cloud_outlined),
              size: 18,
              color: icoColor,
            ),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OverflowName(
                    remote.name,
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
                      serviceName(remote.type),
                      style: TextStyle(color: subFg, fontSize: 11),
                    ),
                ],
              ),
            ),
            if (onDelete != null ||
                onEdit != null ||
                onDuplicate != null ||
                onTest != null)
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert, size: 16, color: c.textFaint),
                tooltip: 'Actions',
                padding: EdgeInsets.zero,
                itemBuilder: (_) => [
                  if (onTest != null)
                    const PopupMenuItem(
                      value: 'test',
                      child: Text('Test connection'),
                    ),
                  if (onEdit != null)
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Edit remote…'),
                    ),
                  if (onReconnect != null)
                    const PopupMenuItem(
                      value: 'reconnect',
                      child: Text('Sign in again…'),
                    ),
                  if (onDuplicate != null)
                    const PopupMenuItem(
                      value: 'duplicate',
                      child: Text('Duplicate remote…'),
                    ),
                  if ((onEdit != null ||
                          onDuplicate != null ||
                          onTest != null) &&
                      onDelete != null)
                    const PopupMenuDivider(),
                  if (onDelete != null)
                    PopupMenuItem(value: 'delete', child: Text(deleteLabel)),
                ],
                onSelected: (v) {
                  if (v == 'test') onTest?.call();
                  if (v == 'edit') onEdit?.call();
                  if (v == 'reconnect') onReconnect?.call();
                  if (v == 'duplicate') onDuplicate?.call();
                  if (v == 'delete') onDelete?.call();
                },
              )
            else
              const SizedBox(width: Space.x2),
          ],
        ),
      ),
    );
  }
}

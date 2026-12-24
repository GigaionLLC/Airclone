import 'package:flutter/material.dart';

import '../../rclone/models/remote.dart';
import '../layout_kit/service_name.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';

/// One sidebar row: a location, a disk or a cloud remote, with its menu.
class SidebarRemoteTile extends StatefulWidget {
  const SidebarRemoteTile({
    super.key,
    required this.remote,
    required this.selected,
    required this.onTap,
    this.onOpenOther,
    this.openTerminal,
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

  /// "Open on the other side". Null without room for two sides.
  final VoidCallback? onOpenOther;

  /// Gives what opens the system's terminal there, or null when it cannot. Asked
  /// again when the menu opens: a remote can have been mounted by then.
  final VoidCallback? Function()? openTerminal;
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
  State<SidebarRemoteTile> createState() => _SidebarRemoteTileState();
}

class _SidebarRemoteTileState extends State<SidebarRemoteTile> {
  final _menu = GlobalKey<PopupMenuButtonState<String>>();

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final chrome = AircloneTheme.chromeOf(context);
    // Finder fills the whole pill with the accent and flips text to white.
    final filled =
        widget.selected &&
        chrome.sidebarSelection == SidebarSelection.accentFillPill;
    final leftBar = chrome.sidebarSelection == SidebarSelection.leftAccentBar;
    final fg = filled ? Colors.white : c.text;
    final subFg = filled ? Colors.white.withValues(alpha: 0.85) : c.textFaint;
    final icoColor =
        widget.leadingIconColor ??
        (filled ? Colors.white : (widget.selected ? c.primary : c.textMuted));

    return InkWell(
      onTap: widget.onTap,
      onSecondaryTap: () => _menu.currentState?.showButtonMenu(),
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
          color: widget.selected
              ? (filled ? c.primary : c.primary.withValues(alpha: 0.12))
              : null,
          borderRadius: BorderRadius.circular(Radii.md),
          border: leftBar
              ? Border(
                  left: BorderSide(
                    color: widget.selected ? c.primary : Colors.transparent,
                    width: 2,
                  ),
                )
              : null,
        ),
        child: Row(
          children: [
            Icon(
              widget.leadingIcon ??
                  (widget.remote.isLocal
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
                    widget.remote.name,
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
                      serviceName(widget.remote.type),
                      style: TextStyle(color: subFg, fontSize: 11),
                    ),
                ],
              ),
            ),
            if (widget.onOpenOther != null ||
                widget.openTerminal?.call() != null ||
                widget.onDelete != null ||
                widget.onEdit != null ||
                widget.onDuplicate != null ||
                widget.onTest != null)
              PopupMenuButton<String>(
                key: _menu,
                icon: Icon(Icons.more_vert, size: 16, color: c.textFaint),
                tooltip: 'Actions',
                padding: EdgeInsets.zero,
                itemBuilder: (_) => [
                  if (widget.onOpenOther != null)
                    const PopupMenuItem(
                      value: 'other',
                      child: Text('Open on the other side'),
                    ),
                  if (widget.openTerminal?.call() != null)
                    const PopupMenuItem(
                      value: 'terminal',
                      child: Text('Open in Terminal'),
                    ),
                  if (widget.onTest != null)
                    const PopupMenuItem(
                      value: 'test',
                      child: Text('Test connection'),
                    ),
                  if (widget.onEdit != null)
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Edit remote…'),
                    ),
                  if (widget.onReconnect != null)
                    const PopupMenuItem(
                      value: 'reconnect',
                      child: Text('Sign in again…'),
                    ),
                  if (widget.onDuplicate != null)
                    const PopupMenuItem(
                      value: 'duplicate',
                      child: Text('Duplicate remote…'),
                    ),
                  if ((widget.onEdit != null ||
                          widget.onDuplicate != null ||
                          widget.onTest != null) &&
                      widget.onDelete != null)
                    const PopupMenuDivider(),
                  if (widget.onDelete != null)
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(widget.deleteLabel),
                    ),
                ],
                onSelected: (v) {
                  if (v == 'other') widget.onOpenOther?.call();
                  if (v == 'terminal') widget.openTerminal?.call()?.call();
                  if (v == 'test') widget.onTest?.call();
                  if (v == 'edit') widget.onEdit?.call();
                  if (v == 'reconnect') widget.onReconnect?.call();
                  if (v == 'duplicate') widget.onDuplicate?.call();
                  if (v == 'delete') widget.onDelete?.call();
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

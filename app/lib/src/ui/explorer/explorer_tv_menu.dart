/// The menu of the television form: a panel at the side, with rows large enough
/// to read from across the room.
library;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../commands/command.dart' show CommandMark;
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../tv.dart' show tvOverscan;
import '../layout_kit/menu_panel.dart' show ExplorerMenuEntry, ExplorerMenuItem;
import '../layout_kit/menu_panel.dart' as menu show ExplorerMenuSeparator;
import 'explorer_style.dart';
import 'explorer_tv_parts.dart';

/// Opens a menu. Completes when it has closed and what was chosen has been
/// started.
///
/// Each level is a page of its own, so the Back key closes one at a time and the
/// focus returns to where it was without anyone looking after it. Rows that
/// cannot be used now are left out: with a remote control every row is a press
/// on the way to the next.
Future<void> showExplorerTvMenu(
  BuildContext context, {
  required String title,
  required List<ExplorerMenuEntry> rows,
}) async {
  final action = await _open(context, title, rows, first: true);
  action?.call();
}

/// [rows] without those that cannot be used, or open a menu with nothing in it.
List<ExplorerMenuEntry> explorerTvRows(List<ExplorerMenuEntry> rows) {
  final out = <ExplorerMenuEntry>[];
  for (final row in rows) {
    if (row is ExplorerMenuItem) {
      if (!row.enabled) continue;
      if (row.children != null && explorerTvRows(row.children!()).isEmpty) {
        continue;
      }
    } else if (out.isEmpty || out.last is menu.ExplorerMenuSeparator) {
      continue;
    }
    out.add(row);
  }
  if (out.lastOrNull is menu.ExplorerMenuSeparator) out.removeLast();
  return out;
}

Future<VoidCallback?> _open(
  BuildContext context,
  String title,
  List<ExplorerMenuEntry> all, {
  bool first = false,
}) async {
  final rows = explorerTvRows(all);
  if (rows.isEmpty) return null;
  final time = motionDuration(context, const Duration(milliseconds: 167));
  return showGeneralDialog<VoidCallback>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close menu',
    barrierColor: first ? Colors.black45 : Colors.transparent,
    transitionDuration: time,
    transitionBuilder: (_, at, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(.12, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: at, curve: Curves.easeOutCubic)),
      child: FadeTransition(opacity: at, child: child),
    ),
    pageBuilder: (_, _, _) => Align(
      alignment: Alignment.centerRight,
      child: ExplorerTvMenuPanel(title: title, rows: rows),
    ),
  );
}

class ExplorerTvMenuPanel extends StatelessWidget {
  const ExplorerTvMenuPanel({
    super.key,
    required this.title,
    required this.rows,
  });
  final String title;
  final List<ExplorerMenuEntry> rows;

  static const _width = 340.0;

  Future<void> _choose(BuildContext context, ExplorerMenuItem item) async {
    if (item.children == null) {
      return Navigator.pop(context, item.onSelected ?? () {});
    }
    final chosen = await _open(context, item.label, item.children!());
    if (chosen != null && context.mounted) Navigator.pop(context, chosen);
  }

  /// Left closes, as it leads back to where the menu came from.
  KeyEventResult _key(BuildContext context, KeyEvent e) {
    if (e.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    if (e is KeyDownEvent) Navigator.pop(context);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    // On the one that is chosen now, in a list of choices.
    final on = rows.indexWhere(
      (r) => r is ExplorerMenuItem && r.mark == CommandMark.radio && r.on,
    );
    final first = on < 0 ? 0 : on;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) => _key(context, e),
      child: Material(
        color: s.flyout,
        child: Container(
          width: _width + tvOverscan.right,
          height: double.infinity,
          padding: EdgeInsets.fromLTRB(
            Space.x4,
            tvOverscan.top,
            tvOverscan.right,
            tvOverscan.bottom,
          ),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: s.c.borderStrong)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.x3,
                  0,
                  Space.x3,
                  Space.x3,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ExplorerTvText.of(s, 18, strong: true),
                  ),
                ),
              ),
              // Not built lazily: Up from a row must find the one before it.
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, row) in rows.indexed)
                        row is ExplorerMenuItem
                            ? _row(context, s, row, i == first)
                            : Divider(height: 9, color: s.c.borderStrong),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    ExplorerStyle s,
    ExplorerMenuItem item,
    bool first,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: explorerTvHeight(context, 48)),
      child: ExplorerTvItem(
        label: item.mark != null && item.on ? '${item.label}, on' : item.label,
        autofocus: first,
        onOpen: () => _choose(context, item),
        onMenu: item.children == null ? null : () => _choose(context, item),
        menuOnRight: item.children != null,
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: item.mark == null
                  ? Icon(item.icon, size: 22, color: s.c.textMuted)
                  : item.on
                  ? Icon(
                      FluentIcons.checkmark_24_filled,
                      size: 22,
                      color: s.c.primary,
                    )
                  : null,
            ),
            const SizedBox(width: Space.x3),
            Expanded(
              child: Text(
                item.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ExplorerTvText.of(s, 16),
              ),
            ),
            if (item.children != null)
              Icon(
                FluentIcons.chevron_right_20_regular,
                size: 20,
                color: s.c.textMuted,
              ),
          ],
        ),
      ),
    ),
  );
}

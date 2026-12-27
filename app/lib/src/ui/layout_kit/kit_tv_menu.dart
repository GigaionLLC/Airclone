/// The menu of the television form: a panel at the side, with rows large enough
/// to read from across the room.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/display_name.dart';
import '../commands/command.dart' show CommandMark;
import 'menu_panel.dart' show KitMenuEntry, KitMenuItem, KitMenuSeparator;
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../tv.dart' show tvOverscan;
import 'kit_tv_look.dart';
import 'kit_tv_parts.dart';

/// Opens a menu. Completes when it has closed and what was chosen has been
/// started.
///
/// Each level is a page of its own, so the Back key closes one at a time and the
/// focus returns to where it was without anyone looking after it. Rows that
/// cannot be used now are left out: with a remote control every row is a press
/// on the way to the next.
Future<void> showKitTvMenu(
  BuildContext context, {
  required String title,
  required List<KitMenuEntry> rows,
}) async {
  final action = await _open(context, title, rows, first: true);
  action?.call();
}

/// [rows] without those that cannot be used, or open a menu with nothing in it.
List<KitMenuEntry> kitTvRows(List<KitMenuEntry> rows) {
  final out = <KitMenuEntry>[];
  for (final row in rows) {
    if (row is KitMenuItem) {
      if (!row.enabled) continue;
      if (row.children != null && kitTvRows(row.children!()).isEmpty) {
        continue;
      }
    } else if (out.isEmpty || out.last is KitMenuSeparator) {
      continue;
    }
    out.add(row);
  }
  if (out.lastOrNull is KitMenuSeparator) out.removeLast();
  return out;
}

Future<VoidCallback?> _open(
  BuildContext context,
  String title,
  List<KitMenuEntry> all, {
  bool first = false,
}) async {
  final rows = kitTvRows(all);
  if (rows.isEmpty) return null;
  final tv = KitTvTheme.read(context);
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
    pageBuilder: (_, _, _) => KitTvTheme(
      style: tv,
      child: Align(
        alignment: Alignment.centerRight,
        child: KitTvMenuPanel(title: title, rows: rows),
      ),
    ),
  );
}

class KitTvMenuPanel extends StatelessWidget {
  const KitTvMenuPanel({super.key, required this.title, required this.rows});
  final String title;
  final List<KitMenuEntry> rows;

  static const _width = 340.0;

  Future<void> _choose(BuildContext context, KitMenuItem item) async {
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
    final s = KitTvLook.of(context);
    // On the one that is chosen now, in a list of choices.
    final on = rows.indexWhere(
      (r) => r is KitMenuItem && r.mark == CommandMark.radio && r.on,
    );
    final first = on < 0 ? 0 : on;
    // Without icons only the rows of a list of choices need room before them.
    final lead =
        s.menuIcons || rows.any((r) => r is KitMenuItem && r.mark != null);
    final floats = s.menuRadius > 0;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) => _key(context, e),
      child: Container(
        width: floats ? _width : _width + tvOverscan.right,
        height: double.infinity,
        margin: floats ? tvOverscan : null,
        decoration: BoxDecoration(
          color: s.menu,
          borderRadius: floats ? BorderRadius.circular(s.menuRadius) : null,
          boxShadow: s.menuShadow,
          border: floats
              ? Border.all(color: s.strongLine)
              : Border(left: BorderSide(color: s.strongLine)),
        ),
        padding: floats
            ? const EdgeInsets.fromLTRB(Space.x3, Space.x4, Space.x3, Space.x3)
            : EdgeInsets.fromLTRB(
                Space.x4,
                tvOverscan.top,
                tvOverscan.right,
                tvOverscan.bottom,
              ),
        child: Material(
          type: MaterialType.transparency,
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
                  child: KitTvName(
                    title,
                    look: s,
                    style: s.font(s.menuTitle, strong: true),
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
                        row is KitMenuItem
                            ? _row(context, row, i == first, lead: lead)
                            : Divider(height: 9, color: s.strongLine),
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
    KitMenuItem item,
    bool first, {
    required bool lead,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: kitTvHeight(context, 48)),
      child: KitTvItem(
        label: displayName(
          item.mark != null && item.on ? '${item.label}, on' : item.label,
        ),
        autofocus: first,
        onOpen: () => _choose(context, item),
        onMenu: item.children == null ? null : () => _choose(context, item),
        menuOnRight: item.children != null,
        builder: (s) => Row(
          children: [
            if (lead) ...[
              SizedBox(
                width: 22,
                child: item.mark == null
                    ? s.menuIcons
                          ? IconTheme.merge(
                              data: IconThemeData(size: 22, color: s.muted),
                              child: item.art ?? Icon(item.icon),
                            )
                          : null
                    : item.on
                    ? KitTvTheme.of(
                        context,
                      ).icon(KitTvIcon.chosen, size: 22, color: s.accent)
                    : null,
              ),
              const SizedBox(width: Space.x3),
            ],
            Expanded(
              child: KitTvName(item.label, look: s, style: s.font(s.body)),
            ),
            if (item.children != null)
              KitTvTheme.of(
                context,
              ).icon(KitTvIcon.submenu, size: 20, color: s.muted),
          ],
        ),
      ),
    ),
  );
}

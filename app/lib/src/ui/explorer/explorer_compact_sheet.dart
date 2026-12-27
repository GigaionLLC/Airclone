/// Menus of the compact form: sheets that come up from the bottom, within reach
/// of a thumb.
library;

import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/layout_options.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/window_scope.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/menu_panel.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_order.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'explorer_compact_commands.dart';
import 'explorer_form.dart';
import 'explorer_menu_commands.dart';
import 'explorer_side.dart';
import 'explorer_style.dart';

/// Opens [child] as a sheet at the bottom of the window. It is a page, so the
/// system's Back closes it. Completes with what it was popped with.
Future<T?> showExplorerCompactPage<T>(
  BuildContext context,
  Widget child, {
  ExplorerFit? fit,
}) {
  final form = fit ?? ExplorerFormScope.read(context);
  const widest = 640.0;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: ExplorerStyle.of(context).flyout,
    constraints: const BoxConstraints(maxWidth: widest),
    // A sheet is drawn over the window rather than in it.
    builder: (context) => ExplorerFormScope(
      fit: form,
      child: LayoutBuilder(
        builder: (context, box) {
          // Something beside it to press, for not every phone has a Back. In a
          // low window that is what there is at its sides, or a strip above.
          final beside = MediaQuery.sizeOf(context).width - widest >= 64;
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: form.short
                  ? max(0, box.maxHeight - (beside ? 0 : 40))
                  : max(box.maxHeight * .75, min(box.maxHeight - 40, 420)),
            ),
            child: SafeArea(top: false, child: child),
          );
        },
      ),
    ),
  );
}

/// Opens a menu as a sheet. [rows] and [strip], the buttons on top, are asked
/// again whenever something changes: a choice such as the view leaves the sheet
/// open, so that one can look and choose again.
Future<void> showExplorerCompactSheet(
  BuildContext context, {
  required String title,
  required List<KitMenuEntry> Function() rows,
  List<KitMenuItem> Function()? strip,
  ExplorerFit? fit,
}) async {
  final form = fit ?? ExplorerFormScope.read(context);
  final chosen = await showExplorerCompactPage<KitMenuItem>(
    context,
    ExplorerCompactMenu(title: title, rows: rows, strip: strip),
    fit: form,
  );
  if (chosen?.children case final children? when context.mounted) {
    return showExplorerCompactSheet(
      context,
      title: chosen!.label,
      rows: children,
      fit: form,
    );
  }
  chosen?.onSelected?.call();
}

/// The sheet of [groups], about what is selected or open in the window.
Future<void> showExplorerCompactCommands(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required CommandScope Function(WindowScope window) scope,
  required List<List<AppCommand>> Function(CommandScope s) groups,
  List<AppCommand> Function(CommandScope s)? strip,
  List<KitMenuEntry> Function(WindowScope window)? more,
}) {
  // The bar or row that asked can be gone before the sheet is.
  final fit = ExplorerFormScope.read(context);
  final w = windowOf(context, ref);
  return showExplorerCompactSheet(
    w.context,
    title: title,
    fit: fit,
    rows: () {
      final s = scope(w);
      return [...explorerMenuRows(s, groups(s)), ...?more?.call(w)];
    },
    strip: strip == null
        ? null
        : () {
            final s = scope(w);
            return [
              ...explorerMenuRows(s, [strip(s)]).whereType<KitMenuItem>(),
            ];
          },
  );
}

/// The menu of an entry of [pane] that is not selected, such as a result of a
/// search through the subfolders.
Future<void> showExplorerCompactItemMenu(
  BuildContext context,
  WidgetRef ref, {
  required int pane,
  required EntryLoc item,
}) => showExplorerCompactCommands(
  context,
  ref,
  title: displayName(shownName(item.file, ref.read(layoutOptionsProvider))),
  scope: (w) => CommandScope(w.context, w.ref, pane: pane, clicked: item),
  groups: ExplorerCompactCommands.item,
  strip: (_) => ExplorerCompactCommands.itemStrip,
);

/// The menu of a place on This PC or in the navigation pane. [side] has the names
/// that the groups have there.
Future<void> showExplorerCompactPlaceMenu(
  BuildContext context,
  WidgetRef ref,
  KitPlace place, {
  KitSide side = explorerSide,
}) => showExplorerCompactCommands(
  context,
  ref,
  title: place.label,
  scope: (w) =>
      CommandScope(w.context, w.ref, place: explorerCommandPlace(place)),
  groups: ExplorerCompactCommands.place,
  more: (w) => kitPlaceMoveRows(w.ref, side, place),
);

/// Rows that are no commands.
Future<void> showExplorerCompactRows(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required List<KitMenuEntry> Function(WindowScope window) rows,
}) {
  final w = windowOf(context, ref);
  return showExplorerCompactSheet(
    w.context,
    title: title,
    fit: ExplorerFormScope.read(context),
    rows: () => rows(w),
  );
}

/// The name of a sheet, over a line.
class ExplorerCompactTitle extends StatelessWidget {
  const ExplorerCompactTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x2),
    child: Semantics(
      header: true,
      child: OverflowName(
        text,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: ExplorerStyle.of(context).c.text,
        ),
      ),
    ),
  );
}

/// What [showExplorerCompactSheet] shows. A row that opens something or acts is
/// returned to whoever opened the sheet, to be run once it is out of the way.
class ExplorerCompactMenu extends ConsumerWidget {
  const ExplorerCompactMenu({
    super.key,
    required this.title,
    required this.rows,
    this.strip,
  });
  final String title;
  final List<KitMenuEntry> Function() rows;
  final List<KitMenuItem> Function()? strip;

  static void _choose(BuildContext context, KitMenuItem item) =>
      item.mark == null
      ? Navigator.of(context).pop(item)
      : item.onSelected?.call();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final s = ExplorerStyle.of(context);
    final line = Divider(height: 9, thickness: 1, color: s.c.border);
    final buttons = strip?.call() ?? const [];
    final entries = rows();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExplorerCompactTitle(title),
        Flexible(
          // Together, or large text in a low window leaves nothing for the rows.
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: Space.x2),
            children: [
              if (buttons.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.x2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final b in buttons) Expanded(child: _StripButton(b)),
                    ],
                  ),
                ),
                line,
              ],
              for (final e in entries)
                switch (e) {
                  KitMenuSeparator() => line,
                  KitMenuItem() => ExplorerCompactMenuRow(e),
                },
            ],
          ),
        ),
      ],
    );
  }
}

class ExplorerCompactMenuRow extends StatelessWidget {
  const ExplorerCompactMenuRow(this.item, {super.key});
  final KitMenuItem item;

  @override
  Widget build(BuildContext context) {
    final c = ExplorerStyle.of(context).c;
    final on = item.enabled;
    // Nothing hovers here, so the reason or the full path is a line of its own.
    final more = item.blocked ?? item.tooltip;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: on,
        checked: item.mark == null ? null : item.on,
        inMutuallyExclusiveGroup: item.mark == CommandMark.radio,
        child: InkWell(
          onTap: on ? () => ExplorerCompactMenu._choose(context, item) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.x4,
                vertical: Space.x2,
              ),
              child: Row(
                children: [
                  Icon(
                    item.icon,
                    size: 22,
                    color: on ? c.textMuted : c.textFaint,
                  ),
                  const SizedBox(width: Space.x4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OverflowName(
                          item.label,
                          style: TextStyle(
                            fontSize: 15,
                            color: on ? c.text : c.textMuted,
                          ),
                        ),
                        if (more != null)
                          Text(
                            more,
                            style: TextStyle(fontSize: 12, color: c.textMuted),
                          ),
                      ],
                    ),
                  ),
                  if (item.on || item.children != null) ...[
                    const SizedBox(width: Space.x2),
                    Icon(
                      item.on
                          ? FluentIcons.checkmark_20_filled
                          : FluentIcons.chevron_right_20_regular,
                      size: 20,
                      color: item.on ? c.primary : c.textMuted,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StripButton extends StatelessWidget {
  const _StripButton(this.item);
  final KitMenuItem item;

  @override
  Widget build(BuildContext context) {
    final c = ExplorerStyle.of(context).c;
    final on = item.enabled;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: on,
        hint: item.blocked,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.sm),
          onTap: on ? () => ExplorerCompactMenu._choose(context, item) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: Space.x1),
                Icon(item.icon, size: 22, color: on ? c.text : c.textFaint),
                const SizedBox(height: Space.x1),
                ExplorerCompactCaption(
                  item.label,
                  color: on ? c.text : c.textMuted,
                ),
                const SizedBox(height: Space.x1),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The word under an icon. As in the bars of the system itself it grows only a
/// little with the text size, and gets narrower rather than being cut off.
class ExplorerCompactCaption extends StatelessWidget {
  const ExplorerCompactCaption(this.text, {super.key, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(fontSize: 12, color: color),
      ),
    ),
  );
}

/// The regions that all forms share write as small as a desktop does. Held in a
/// hand that is too small, so here their text is at least [_least] high.
class ExplorerCompactText extends StatelessWidget {
  const ExplorerCompactText({super.key, required this.child});
  final Widget child;

  static const _least = 14.0;

  @override
  Widget build(BuildContext context) =>
      ExplorerSizing.of(context).touch &&
          MediaQuery.textScalerOf(context).scale(12) < _least
      ? MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(_least / 12)),
          child: child,
        )
      : child;
}

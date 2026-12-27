/// The sheets of the narrow form: menus, Get Info, tabs. They come up from the
/// bottom, within reach of a thumb, and the system's Back closes them.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart' show PaneKind;
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../commands/window_scope.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/service_logo.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_info.dart';
import 'mac_menus.dart';
import 'mac_style.dart';
import 'mac_compact_browse.dart' show macBrowse;
import 'mac_touch_form.dart';
import 'mac_touch_select.dart' show MacBarWord;

/// Opens [child] as a sheet. Completes with what it was popped with.
Future<T?> showMacSheet<T>(BuildContext context, Widget child) {
  // Not of the scope: it can be the window as a whole that asks.
  final touch = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(macFitProvider)?.touch;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: MacStyle.of(context).menu,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(MacSizes.sheetRadius),
      ),
    ),
    clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints(maxWidth: MacSizes.sheetWidth),
    builder: (context) => MacScope(
      input: touch ?? false ? MacInput.touch : MacInput.mouse,
      compact: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final window = MediaQuery.sizeOf(context);
          // Something beside it to press, for not every phone has a Back: at
          // its sides in a low window, or above it.
          final beside = window.width - MacSizes.sheetWidth >= 64;
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: max(
                0,
                beside ? box.maxHeight : min(box.maxHeight - 40, 640),
              ),
            ),
            child: SafeArea(top: false, child: child),
          );
        },
      ),
    ),
  );
}

/// The name of a sheet, with a button that closes it.
class MacSheetTitle extends StatelessWidget {
  const MacSheetTitle(this.text, {super.key, this.onBack});
  final String text;

  /// To the rows before these.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.x1),
      child: Row(
        children: [
          if (onBack case final back?)
            MacToolbarButton(
              glyph: Glyph.chevronLeft,
              label: 'Back',
              onPressed: back,
            )
          else
            const SizedBox(width: MacSizes.compactInset),
          Expanded(
            child: Semantics(
              header: true,
              child: OverflowName(
                text,
                style: s.text(15, weight: FontWeight.w600),
              ),
            ),
          ),
          MacToolbarButton(
            glyph: Glyph.close,
            label: 'Close',
            onPressed: () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: Space.x1),
        ],
      ),
    );
  }
}

/// A menu as a sheet. What was chosen runs once the sheet is out of the way.
Future<void> showMacSheetMenu(
  BuildContext context, {
  required String title,
  required List<KitMenuEntry> rows,
}) async {
  if (rows.isEmpty) return;
  final chosen = await showMacSheet<KitMenuItem>(
    context,
    MacSheetMenu(title: title, rows: rows),
  );
  chosen?.onSelected?.call();
}

class MacSheetMenu extends StatefulWidget {
  const MacSheetMenu({super.key, required this.title, required this.rows});
  final String title;
  final List<KitMenuEntry> rows;

  @override
  State<MacSheetMenu> createState() => _MacSheetMenuState();
}

class _MacSheetMenuState extends State<MacSheetMenu> {
  late final _levels = [(title: widget.title, rows: widget.rows)];

  void _back() => setState(_levels.removeLast);

  void _choose(KitMenuItem item) {
    if (item.children case final children?) {
      setState(() => _levels.add((title: item.label, rows: children())));
    } else {
      Navigator.of(context).pop(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final level = _levels.last;
    return PopScope(
      canPop: _levels.length == 1,
      onPopInvokedWithResult: (popped, _) => popped ? null : _back(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MacSheetTitle(
            level.title,
            onBack: _levels.length == 1 ? null : _back,
          ),
          Flexible(
            child: ListView(
              // Each level starts at its top.
              key: ValueKey(_levels.length),
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: Space.x2),
              children: [
                for (final row in level.rows)
                  switch (row) {
                    KitMenuSeparator() => Container(
                      height: 6,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: s.menuLine,
                    ),
                    KitMenuItem() => _Row(row, onTap: () => _choose(row)),
                  },
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.item, {required this.onTap});
  final KitMenuItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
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
          onTap: on ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MacSizes.compactInset,
                vertical: Space.x1,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 36,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: IconTheme.merge(
                        data: IconThemeData(
                          size: 21,
                          color: on ? s.accent : s.glyphOff,
                        ),
                        child:
                            item.art ??
                            (item.icon == null
                                ? const SizedBox()
                                : Icon(item.icon)),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OverflowName(
                          item.label,
                          style: TextStyle(
                            fontSize: MacSizes.compactName,
                            color: on ? s.name : s.detail,
                          ),
                        ),
                        if (more != null)
                          Text(
                            more,
                            style: TextStyle(
                              fontSize: MacSizes.compactFact,
                              color: s.detail,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (item.on || item.children != null) ...[
                    const SizedBox(width: Space.x2),
                    MacIcon(
                      item.on ? Glyph.check : Glyph.chevronRight,
                      size: 18,
                      color: item.on ? s.accent : s.detail,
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

/// Get Info on a phone.
Future<void> showMacInfoSheet(BuildContext context, MacInfoTarget target) =>
    showMacSheet<void>(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const MacSheetTitle('Info'),
          Flexible(child: MacInfoPanel(info: target, place: 0, room: null)),
        ],
      ),
    );

/// Every open tab: press one to go there, close it, or hold it for its menu.
Future<void> showMacTabsSheet(BuildContext context, WidgetRef ref) =>
    showMacSheet<void>(context, _Tabs(window: windowOf(context, ref)));

class _Tabs extends ConsumerWidget {
  const _Tabs({required this.window});

  /// For the commands, which can outlive the sheet.
  final WindowScope window;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final all = ref.watch(windowTabsProvider);
    final tabs = ref.read(windowTabsProvider.notifier);
    final n = all.tabs.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MacSheetTitle(n == 1 ? '1 tab' : '$n tabs'),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: n,
            itemBuilder: (_, i) {
              final tab = all.tabs[i];
              return _TabRow(
                key: ValueKey(tab.id),
                tab: tab,
                front: i == all.current,
                onTap: () {
                  Navigator.of(context).pop();
                  tabs.select(tab.id);
                },
                onClose: () => tabs.close(tab.id),
                onMenu: () => unawaited(
                  showMacMenu(
                    context,
                    MacMenu.tab,
                    CommandScope(
                      window.context,
                      window.ref,
                      clickedTab: tab.id,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Divider(height: 1, thickness: 1, color: s.menuLine),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: MacBarWord(
            'New Tab',
            onPressed: () {
              Navigator.of(context).pop();
              AppCommands.newTab.call(CommandScope(window.context, window.ref));
            },
          ),
        ),
      ],
    );
  }
}

class _TabRow extends StatelessWidget {
  const _TabRow({
    super.key,
    required this.tab,
    required this.front,
    required this.onTap,
    required this.onClose,
    required this.onMenu,
  });
  final WindowTab tab;
  final bool front;
  final VoidCallback onTap;
  final VoidCallback onClose;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final side = tab.front;
    final label = side.isHome ? macBrowse : displayName(tab.label);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            selected: front,
            child: InkWell(
              onTap: onTap,
              onLongPress: onMenu,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: s.size.compactPlace),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: MacSizes.compactInset,
                    top: Space.x1,
                    bottom: Space.x1,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 36,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: ServiceLogo(
                            side.remote,
                            child: MacIcon(
                              tab.kind == PaneKind.console
                                  ? Glyph.console
                                  : side.isHome
                                  ? Glyph.phone
                                  : Glyph.folder,
                              size: 21,
                              color: front ? s.accent : s.detail,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            OverflowName(
                              label,
                              style: TextStyle(
                                fontSize: MacSizes.compactName,
                                color: s.name,
                                fontWeight: front ? FontWeight.w600 : null,
                              ),
                            ),
                            if (!side.isHome &&
                                displayName(tab.location) != label)
                              OverflowName(
                                displayName(tab.location),
                                style: TextStyle(
                                  fontSize: MacSizes.compactFact,
                                  color: s.detail,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (front)
                        MacIcon(Glyph.check, size: 18, color: s.accent),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        MacToolbarButton(
          glyph: Glyph.close,
          label: 'Close $label',
          onPressed: onClose,
        ),
        const SizedBox(width: Space.x1),
      ],
    );
  }
}

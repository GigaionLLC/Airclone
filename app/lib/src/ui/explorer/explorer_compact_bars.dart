import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/explorer_view.dart';
import '../../state/layout_options.dart';
import '../commands/app_commands.dart';
import '../commands/split_commands.dart';
import '../commands/window_scope.dart';
import '../icons/app_glyph.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/menu_panel.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/transfers.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'explorer_command_icons.dart';
import 'explorer_compact_commands.dart';
import 'explorer_compact_search.dart';
import 'explorer_compact_sheet.dart';
import 'explorer_compact_tabs.dart';
import 'explorer_form.dart';
import 'explorer_frame.dart';
import 'explorer_home.dart';
import 'explorer_menu_commands.dart';
import 'explorer_nav_pane_label.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_split_button.dart';
import 'explorer_style.dart';
import 'explorer_tabs_button.dart';

/// Whether something is selected that the bars are about. Results from the
/// subfolders are not: they are taken one at a time.
bool _picking(BrowserState s) => s.hasSelection && !s.search.inSubfolders;

/// The row at the top: the navigation pane, a way back, the folder with those
/// above it, the search and the tabs. With a selection it counts that instead.
///
/// With [commands] it also holds what is otherwise in [ExplorerCompactBottomBar].
class ExplorerCompactTopBar extends ConsumerStatefulWidget {
  const ExplorerCompactTopBar({
    super.key,
    required this.pane,
    required this.commands,
  });
  final int pane;
  final bool commands;

  /// How wide a window has to be for [commands], with some of the name left.
  static double leastWidth(BuildContext context) =>
      10 * ExplorerSizing.of(context).button + 110;

  /// Whether this row is all there is besides the files: in a low window that
  /// is wide enough.
  static bool takesAll(BuildContext context) {
    final media = MediaQuery.of(context);
    return ExplorerFormScope.of(context).short &&
        media.size.width - media.viewPadding.horizontal >= leastWidth(context);
  }

  @override
  ConsumerState<ExplorerCompactTopBar> createState() =>
      _ExplorerCompactTopBarState();
}

class _ExplorerCompactTopBarState extends ConsumerState<ExplorerCompactTopBar> {
  late final FocusNode _search = ref.read(paneFilterFocusProvider(widget.pane));
  static const _scopeWidth = 250.0;
  BrowserController get _ctrl => ref.read(paneProvider(widget.pane).notifier);

  @override
  void initState() {
    super.initState();
    _search.addListener(_searchFocused);
  }

  @override
  void dispose() {
    _search.removeListener(_searchFocused);
    super.dispose();
  }

  /// The search stays open when the on-screen keyboard goes away, until it is
  /// closed or stepped out of.
  void _searchFocused() {
    final s = ref.read(paneProvider(widget.pane));
    if (_search.hasFocus && !s.activeIsConsole && !s.search.open) {
      _ctrl.openSearchBox();
    }
    setState(() {});
  }

  /// To the files; with the keyboard also onto the first of them. Under a
  /// finger that would start a selection.
  void _leaveSearch({required bool first}) => askExplorerFiles(
    ref,
    widget.pane,
    first && !ExplorerFormScope.read(context).touch
        ? ExplorerFileAsk.focusFirst
        : ExplorerFileAsk.focus,
  );

  /// Where it is, and the way to every folder above it.
  void _showWay() {
    final w = windowOf(context, ref);
    final pane = paneProvider(widget.pane);
    showExplorerCompactSheet(
      context,
      title: 'Go to',
      strip: () => [
        ...explorerMenuRows(CommandScope(w.context, w.ref), [
          [
            AppCommands.back,
            AppCommands.forward,
            AppCommands.up,
            AppCommands.refresh,
          ],
        ]).whereType<KitMenuItem>(),
      ],
      rows: () {
        final s = w.ref.read(pane);
        final ctrl = w.ref.read(pane.notifier);
        final remote = s.remote;
        final names = s.segments;
        return [
          if (remote != null) ...[
            for (var i = names.length - 1; i >= 0; i--)
              KitMenuItem(
                label: names[i],
                icon: i == names.length - 1
                    ? FluentIcons.folder_open_20_regular
                    : FluentIcons.folder_20_regular,
                on: i == names.length - 1,
                onSelected: () => ctrl.goToSegment(i),
              ),
            KitMenuItem(
              label: displayName(remote.name),
              icon: remote.isLocal ? FluentIcons.hard_drive_20_regular : null,
              art: remote.isLocal
                  ? null
                  : ServiceLogo(
                      remote,
                      child: const Icon(FluentIcons.cloud_20_regular, size: 18),
                    ),
              on: names.isEmpty,
              onSelected: () => ctrl.goToSegment(-1),
            ),
          ],
          KitMenuItem(
            label: ref.read(deviceFormProvider).thisOneTitle,
            icon: explorerHomeIcon(ref.read(deviceFormProvider)),
            on: remote == null,
            onSelected: ctrl.goHome,
          ),
        ];
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = paneProvider(widget.pane);
    final st = ref.watch(provider);
    // Back closed the search with the cursor still in it.
    ref.listen(provider.select((s) => s.search.open), (was, open) {
      if ((was ?? false) && !open) _search.unfocus();
    });
    final s = ExplorerStyle.of(context);
    final sizing = ExplorerSizing.of(context);
    final height = max(
      scaledHeight(context, sizing.navRow),
      _Title.heightOf(context) + 4,
    );
    final edge = Border(bottom: BorderSide(color: s.c.border));
    // Not with a mouse, where every click selects.
    if (sizing.touch && _picking(st)) {
      return Container(
        height: height,
        decoration: BoxDecoration(color: s.toggled, border: edge),
        padding: const EdgeInsets.symmetric(horizontal: Space.x1),
        child: _selection(s, st),
      );
    }

    final remote = st.remote;
    final open = remote != null && !st.activeIsConsole;
    final searchable = !st.activeIsConsole;
    final searching =
        searchable &&
        (_search.hasFocus ||
            st.search.open ||
            st.filter.isNotEmpty ||
            st.search.inSubfolders);
    final scope = widget.commands ? _scopeWidth : 0.0;
    final title = st.activeIsConsole
        ? 'Console'
        : st.segments.lastOrNull ?? remote?.name ?? explorerHomeName(ref);
    return Container(
      // Higher where the name of a remote takes more lines.
      constraints: BoxConstraints(minHeight: height),
      decoration: BoxDecoration(color: s.chrome, border: edge),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x1),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  if (searching)
                    ExplorerChromeButton(
                      icon: FluentIcons.arrow_left_20_regular,
                      tooltip: 'Close search',
                      onPressed: _ctrl.closeSearch,
                    )
                  else ...[
                    const ExplorerNavButton(),
                    if (st.activeIsConsole || remote != null || _ctrl.canBack)
                      ExplorerChromeButton(
                        icon: FluentIcons.arrow_left_20_regular,
                        tooltip: st.activeIsConsole ? 'Close console' : 'Back',
                        // As the system's: to This PC at the top of a tab.
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    Expanded(
                      child: _Title(
                        title,
                        whole: open && st.path.isEmpty,
                        above: open && st.path.isNotEmpty ? remote.name : null,
                        onPressed: st.activeIsConsole ? null : _showWay,
                      ),
                    ),
                  ],
                  if (searchable)
                    SizedBox(
                      key: const ValueKey('search'),
                      width: searching
                          ? max(0, box.maxWidth - 2 * sizing.button - scope)
                          : sizing.button,
                      child: ExplorerCompactSearch(
                        pane: widget.pane,
                        title: title,
                        collapsed: !searching,
                        onLeave: _leaveSearch,
                      ),
                    ),
                  if (searching && widget.commands && remote != null)
                    SizedBox(
                      width: scope,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ExplorerCompactScope(pane: widget.pane),
                      ),
                    ),
                  if (!searching) ...[
                    if (widget.commands) ...[
                      ExplorerCompactCommandButtons(
                        pane: widget.pane,
                        words: false,
                      ),
                      ExplorerSplitButton(
                        // Beside ten buttons, with room for the title.
                        word:
                            box.maxWidth -
                                9 * sizing.button -
                                ExplorerSplitButton.widthOf(
                                  context,
                                  word: true,
                                ) >=
                            200 * textScaleOf(context),
                      ),
                    ],
                    ExplorerTabsButton(
                      onPressed: () => showExplorerCompactTabs(context, ref),
                    ),
                  ],
                  const ExplorerCompactMoreButton(),
                ],
              ),
            ),
          ),
          if (st.loading)
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ExplorerCreepingLine(),
            ),
        ],
      ),
    );
  }

  Widget _selection(ExplorerStyle s, BrowserState st) {
    final n = st.selectionCount;
    final all = n >= st.visibleEntries.length;
    return Row(
      children: [
        ExplorerChromeButton(
          icon: FluentIcons.dismiss_20_regular,
          tooltip: 'Clear selection',
          onPressed: _ctrl.clearSelection,
        ),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: ExplorerPlaceLabel(
              '$n selected',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: s.c.text,
              ),
            ),
          ),
        ),
        ExplorerChromeButton(
          icon: all
              ? FluentIcons.select_all_off_20_regular
              : FluentIcons.select_all_on_20_regular,
          tooltip: all ? 'Select none' : 'Select all',
          iconSize: 20,
          onPressed: all ? _ctrl.clearSelection : _ctrl.selectAll,
        ),
        if (widget.commands)
          ExplorerCompactCommandButtons(pane: widget.pane, words: false),
        const ExplorerCompactMoreButton(),
      ],
    );
  }
}

/// The open folder, under the name of its remote. Opens the way to it.
class _Title extends StatelessWidget {
  const _Title(
    this.text, {
    required this.whole,
    required this.above,
    required this.onPressed,
  });
  final String text;

  /// It is the name of a remote, as [above] always is, and never cut.
  final bool whole;
  final String? above;
  final VoidCallback? onPressed;

  static double heightOf(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    return (text.scale(15) + text.scale(11)) * 1.2;
  }

  @override
  Widget build(BuildContext context) {
    final c = ExplorerStyle.of(context).c;
    final title = TextStyle(
      fontSize: 15,
      height: 1.2,
      fontWeight: FontWeight.w600,
      color: c.text,
    );
    return MergeSemantics(
      child: Semantics(
        button: onPressed != null,
        header: true,
        hint: onPressed == null ? null : 'Shows the folders above it',
        child: InkWell(
          key: const ValueKey('title'),
          borderRadius: BorderRadius.circular(Radii.sm),
          onTap: onPressed,
          child: Container(
            constraints: BoxConstraints(
              minHeight: ExplorerSizing.of(context).button,
            ),
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            child: Row(
              children: [
                Flexible(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      whole
                          ? OverflowName(text, style: title)
                          : ExplorerPlaceLabel(text, style: title),
                      if (above case final above?)
                        OverflowName(
                          above,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.2,
                            color: c.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                if (onPressed != null) ...[
                  const SizedBox(width: Space.x1),
                  Icon(
                    FluentIcons.chevron_down_12_regular,
                    size: 12,
                    color: c.textMuted,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The commands, where a thumb is.
class ExplorerCompactBottomBar extends StatelessWidget {
  const ExplorerCompactBottomBar({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.chrome,
        border: Border(top: BorderSide(color: s.c.border)),
      ),
      child: ExplorerCompactCommandButtons(pane: pane, words: true),
    );
  }
}

/// New, Sort, View, Split, Settings and Transfers; with a selection Copy, Move, Delete,
/// Share and Transfers.
class ExplorerCompactCommandButtons extends ConsumerWidget {
  const ExplorerCompactCommandButtons({
    super.key,
    required this.pane,
    required this.words,
  });
  final int pane;

  /// With the word under each icon, sharing the whole width.
  final bool words;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final touch = ExplorerFormScope.of(context).touch;
    final scope = explorerScope(context, ref);
    final picking = _picking(scope.state);

    void open(
      String title,
      List<List<AppCommand>> Function(CommandScope s) groups,
    ) => showExplorerCompactCommands(
      context,
      ref,
      title: title,
      // Not [scope]: it is what was so when the bar was drawn.
      scope: (w) => explorerScope(w.context, w.ref),
      groups: groups,
    );
    Widget button(
      AppCommand c,
      String word, {
      VoidCallback? onPressed,
      String? blocked,
    }) => _CompactButton(
      key: ValueKey('compact ${c.id}'),
      icon: explorerCommandArt(c, scope, size: 22)!,
      label: word,
      tooltip: c.label(scope),
      words: words,
      blocked: blocked ?? c.blocked(scope),
      onPressed: onPressed ?? () => c.call(explorerScope(context, ref)),
    );
    Widget send(AppCommand c, String word) => button(
      c,
      word,
      onPressed: () => open(
        c.label(scope).replaceFirst(' to…', ' ${_countOf(scope)} to'),
        (s) => ExplorerCompactCommands.send(s, c),
      ),
    );
    final home = scope.remote == null ? 'Open a folder first' : null;
    final buttons = picking
        ? [
            send(AppCommands.copyTo, 'Copy'),
            send(AppCommands.moveTo, 'Move'),
            button(AppCommands.delete, 'Delete'),
            button(AppCommands.share, 'Share'),
            if (words) const _SplitButton(),
            _TransfersButton(words: words),
          ]
        : [
            button(
              AppCommands.newMenu,
              'New',
              onPressed: () => open('New', ExplorerCompactCommands.create),
            ),
            button(
              AppCommands.sort,
              'Sort',
              onPressed: () =>
                  open('Sort by', (_) => ExplorerCompactCommands.sort),
            ),
            button(
              AppCommands.view,
              'View',
              blocked: home,
              onPressed: () => open(
                'View',
                (s) => ExplorerCompactCommands.view(s, touch: touch),
              ),
            ),
            // In one row it is in "More", right beside.
            if (words) button(ExplorerCompactCommands.settings, 'Settings'),
            // In one row it is beside the tabs.
            if (words) const _SplitButton(),
            // These two are last with a selection too: they stay where they are.
            _TransfersButton(words: words),
          ];
    return Row(
      mainAxisSize: words ? MainAxisSize.max : MainAxisSize.min,
      children: [for (final b in buttons) words ? Expanded(child: b) : b],
    );
  }
}

class _SplitButton extends ConsumerWidget {
  const _SplitButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = SplitButtonLook.watch(context, ref);
    return _CompactButton(
      key: const ValueKey('split-button'),
      icon: const AppGlyph(
        Glyph.splitView,
        size: 22,
        style: kExplorerGlyphStyle,
      ),
      label: SplitButtonLook.label,
      tooltip: look.on ? 'Close the split' : SplitButtonLook.label,
      words: true,
      isOn: look.on,
      color: look.on ? ExplorerStyle.of(context).c.primary : null,
      blocked: look.why,
      onPressed: () => toggleSplit(CommandScope(context, ref)),
    );
  }
}

String _countOf(CommandScope s) => switch (s.files) {
  [final one] => displayName(
    shownName(one, s.ref.watch(layoutOptionsProvider)),
  ),
  final many => '${many.length} items',
};

/// Everything that has no button of its own, at the end of the row at the top:
/// that is where people look for it.
class ExplorerCompactMoreButton extends ConsumerWidget {
  const ExplorerCompactMoreButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final scope = explorerScope(context, ref);
    return _CompactButton(
      key: const ValueKey('compact more'),
      icon: const Icon(FluentIcons.more_horizontal_20_filled, size: 22),
      label: 'More',
      tooltip: 'More',
      words: false,
      onPressed: () => showExplorerCompactCommands(
        context,
        ref,
        title: _picking(scope.state)
            ? _countOf(scope)
            : scope.place != null || scope.remote == null
            ? 'More'
            : scope.state.segments.lastOrNull ?? scope.remote!.name,
        scope: (w) => explorerScope(w.context, w.ref),
        groups: ExplorerCompactCommands.more,
        strip: ExplorerCompactCommands.moreStrip,
      ),
    );
  }
}

/// Always under its own name. Beside the icon is what is on its way.
class _TransfersButton extends ConsumerWidget {
  const _TransfersButton({required this.words});
  final bool words;

  /// With the [note] only where the button has a width of its own.
  Widget _noted(String note, AircloneColors c, Widget icon) =>
      !words || note.isEmpty
      ? icon
      : FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 3),
              Text(
                displayText(note),
                style: TextStyle(fontSize: 11, color: c.text),
              ),
            ],
          ),
        );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ExplorerStyle.of(context).c;
    final sum = ref.watch(transferSummaryProvider);
    final (icon, color) = switch (sum.mood) {
      TransferMood.failed => (FluentIcons.warning_20_filled, c.error),
      TransferMood.done => (FluentIcons.checkmark_circle_20_regular, c.success),
      TransferMood.paused => (FluentIcons.pause_20_regular, c.warning),
      TransferMood.busy => (
        FluentIcons.arrow_bidirectional_up_down_20_regular,
        c.primary,
      ),
      _ => (FluentIcons.arrow_bidirectional_up_down_20_regular, null),
    };
    final part = sum.progress;
    return Semantics(
      // Not for every percent on the way.
      liveRegion:
          sum.mood == TransferMood.failed || sum.mood == TransferMood.done,
      child: _CompactButton(
        key: const ValueKey('compact transfers'),
        icon: _noted(
          sum.note,
          c,
          part == null
              ? Icon(icon, size: 22, color: color)
              : Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(icon, size: 12, color: color),
                    SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(
                        value: part,
                        strokeWidth: 2.5,
                        color: color,
                        backgroundColor: c.border,
                      ),
                    ),
                  ],
                ),
        ),
        label: 'Transfers',
        tooltip: sum.text.isEmpty ? 'Transfers' : 'Transfers: ${sum.text}',
        words: words,
        color: sum.mood == TransferMood.failed ? c.error : null,
        onPressed: ref.read(transfersListProvider.notifier).open,
      ),
    );
  }
}

class _CompactButton extends StatelessWidget {
  const _CompactButton({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.words,
    required this.onPressed,
    this.blocked,
    this.color,
    this.isOn,
  });

  final Widget icon;
  final String label;
  final String tooltip;
  final bool words;
  final VoidCallback onPressed;
  final Color? color;

  /// For a switch.
  final bool? isOn;

  /// Why it cannot be used now. Pressing it says so; a switch does that itself.
  final String? blocked;

  void _sayWhy(BuildContext context) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(blocked!)));

  @override
  Widget build(BuildContext context) {
    final c = ExplorerStyle.of(context).c;
    final on = blocked == null;
    final usable = on || isOn != null;
    final size = ExplorerSizing.of(context).button;
    final color = on ? this.color ?? c.text : c.textFaint;
    final body = IconTheme.merge(
      data: IconThemeData(color: color),
      child: words
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(height: 24, child: Center(child: icon)),
                  const SizedBox(height: 2),
                  ExplorerCompactCaption(label, color: color),
                ],
              ),
            )
          : SizedBox.square(
              dimension: size,
              child: Center(child: icon),
            ),
    );
    return Tooltip(
      // A switch keeps its name beside the reason.
      message: isOn == null || blocked == null
          ? blocked ?? tooltip
          : '$label\n$blocked',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: usable,
        // A switch is called the same on and off.
        label: isOn == null ? tooltip : label,
        toggled: isOn,
        hint: blocked,
        onTap: usable ? onPressed : null,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.sm),
          onTap: usable ? onPressed : () => _sayWhy(context),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: size),
            child: body,
          ),
        ),
      ),
    );
  }
}

import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/shell_layout.dart';
import '../commands/app_commands.dart';
import '../commands/command_menus.dart';
import '../layout_kit/home_pick.dart';
import 'explorer_command_bar_button.dart';
import 'explorer_command_icons.dart';
import 'explorer_form.dart';
import 'explorer_menu.dart';
import 'explorer_menu_commands.dart';
import 'explorer_style.dart';
import 'explorer_transfers.dart';

/// New, the clipboard, sort, view and transfers of the active pane. What does
/// not fit moves into "See more", which also has everything the app can do that
/// has no button here.
class ExplorerCommandBar extends ConsumerWidget {
  const ExplorerCommandBar({
    super.key,
    this.dense = false,
    this.onlyMore = false,
  });

  /// Shares its row with the address, which then may leave out buttons: those
  /// are in "See more" too.
  final bool dense;

  /// Nothing but "See more", with every command in it.
  final bool onlyMore;

  static const double _denseSide = 4;

  /// The least a [dense] bar needs: New, "See more", Transfers and Details.
  static double leastWidth(BuildContext context) =>
      4 * ExplorerSizing.of(context).commandWidth + 2 * _denseSide + 16;

  /// What it needs with [onlyMore].
  static double moreWidth(BuildContext context) =>
      ExplorerSizing.of(context).commandWidth + 2 * _denseSide;

  /// What the row of the address has, and may have no room for.
  static final _steps = [
    [
      AppCommands.forward,
      AppCommands.up,
      AppCommands.refresh,
      AppCommands.editAddress,
      AppCommands.search,
    ],
  ];

  /// What moves to "See more" first when there is no room. Transfer stays long,
  /// because copying and syncing is what this app is for, and in split view the
  /// buttons that send across stay longest. The first [_beforeWords] go before
  /// those two lose their words.
  static final _leaving = [
    AppCommands.share,
    AppCommands.rename,
    AppCommands.transfer,
    AppCommands.sort,
    AppCommands.view,
    AppCommands.paste,
    AppCommands.pasteInto,
    AppCommands.cut,
    AppCommands.copy,
    AppCommands.delete,
    AppCommands.moveToOther,
    AppCommands.copyToOther,
  ];
  static const _beforeWords = 3;

  /// So many of them go before the console does, which was asked for in plain
  /// sight. All four are in "See more" and in the menu of a file or a folder. The
  /// first [_beforeNames] go before it and Details lose their names.
  static const _beforeConsole = 4;
  static const _beforeNames = 2;

  /// What the right-click menu of an entry has and neither the bar nor the rest
  /// of "See more" does, so that nothing needs a right-click.
  static final _selectedOnly = () {
    final elsewhere = {
      for (final g in CommandMenus.bar) ...g,
      for (final g in CommandMenus.overflow) ...g,
    };
    return [
      for (final g in CommandMenus.item)
        [
          for (final c in g)
            if (!elsewhere.contains(c)) c,
        ],
    ];
  }();
  static final _selected = AppCommand(
    id: 'selected',
    label: (s) => s.files.length == 1 ? 'Selected item' : 'Selected items',
    icon: (_) => FluentIcons.checkbox_checked_20_regular,
    applies: (s) =>
        s.files.isNotEmpty && menuGroups(s, _selectedOnly).isNotEmpty,
    children: (s) => explorerOpening(s, _selectedOnly),
  );

  /// The same for a place selected on This PC.
  static final _selectedPlace = AppCommand(
    id: 'selected',
    label: (_) => 'Selected item',
    icon: (_) => FluentIcons.checkbox_checked_20_regular,
    applies: (s) => s.place != null,
    children: (_) => CommandMenus.place,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    for (final pane in const [0, 1]) {
      ref.watch(homePickedProvider(pane));
    }
    return LayoutBuilder(builder: (_, box) => _bar(context, ref, box.maxWidth));
  }

  Widget _bar(BuildContext context, WidgetRef ref, double room) {
    final sizing = ExplorerSizing.of(context);
    final style = ExplorerStyle.of(context);
    final s = explorerScope(context, ref);
    final text = DefaultTextStyle.of(
      context,
    ).style.copyWith(fontSize: 12, color: style.c.text);
    final wide = room > 1190;
    final gap = wide ? 4.0 : 1.0;
    final side = dense || onlyMore
        ? _denseSide
        : wide
        ? 15.0
        : 10.0;
    final line = wide ? 21.0 : 13.0;

    final measured = <String, double>{};
    double widthOf(AppCommand c, String? label) {
      final arrow = c.points == null ? 0.0 : 22.0;
      if (label == null) return sizing.commandWidth + arrow;
      final words = measured.putIfAbsent(label, () {
        final painter = TextPainter(
          text: TextSpan(text: label, style: text),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        // A folder with a long name must not push everything else out.
        final width = min(painter.width.ceilToDouble() + 1, 220.0);
        painter.dispose();
        return width;
      });
      return 11 + 18 + 9 + words + arrow + (c.children == null ? 0 : 16) + 11;
    }

    final newLabel = dense && room < 400 ? null : AppCommands.newMenu.label(s);
    final hasConsole = AppCommands.console.applies(s) && !onlyMore;
    // What is shown at the right end beside the transfers.
    const detailsName = 'Details';
    final consoleName = AppCommands.console.label(s);
    double endWith({required bool names, required bool console}) =>
        (console
            ? widthOf(AppCommands.console, names ? consoleName : null) + gap
            : 0) +
        widthOf(AppCommands.details, names ? detailsName : null);
    double transfersWith(bool named) => widthOf(
      AppCommands.showTransfers,
      named ? ExplorerTransfersButton.label : null,
    );
    double fixedWith(bool named) =>
        2 * side +
        widthOf(AppCommands.newMenu, newLabel) +
        gap +
        sizing.commandWidth + // See more
        1 + // for a screen reader
        transfersWith(named) +
        (named && !dense
            ? ExplorerTransfersButton.noteWidth(context, text)
            : 0) +
        gap;
    // A bar of its own has the name of these two in it, unless large text in a
    // small window leaves no room for that.
    final named = dense
        ? room > 520
        : fixedWith(true) + endWith(names: room > 860, console: false) <= room;
    final transfersWidth = transfersWith(named);
    final fixed = fixedWith(named);
    // With a place selected on This PC, Paste goes into it.
    final into = s.place != null && AppCommands.pasteInto.applies(s);
    final groups = menuGroups(s, [
      for (final g in CommandMenus.bar)
        [
          for (final c in g)
            c == AppCommands.paste && into ? AppCommands.pasteInto : c,
        ],
    ]);
    final commands = [for (final g in groups) ...g];

    String? labelOf(AppCommand c, _Words words) {
      if (c.children != null) return c.label(s);
      if (c.points == null) return null;
      return switch (words) {
        _Words.all => explorerCommandLabel(c, s),
        _Words.short => c.short,
        _Words.none => null,
      };
    }

    final leaving = [
      for (final c in _leaving)
        if (commands.contains(c)) c,
    ];
    assert(leaving.length == commands.length, 'each has to be able to leave');
    double widthWith(_Plan plan) {
      final (:gone, :words, :names, :console) = plan;
      final out = leaving.take(gone).toSet();
      var width = fixed + endWith(names: names, console: console);
      for (final g in groups) {
        final here = g.where((c) => !out.contains(c));
        if (here.isNotEmpty) width += line;
        for (final c in here) {
          width += widthOf(c, labelOf(c, words)) + gap;
        }
      }
      return width;
    }

    final across = commands.any((c) => c.points != null);
    final first = [
      (0, _Words.all),
      if (across)
        for (var n = 0; n <= _beforeWords; n++) (n, _Words.short),
      for (var n = 0; n < leaving.length; n++) (n, _Words.none),
      (leaving.length, _Words.none),
    ];
    // The buttons that send across keep their words longer than the console
    // stays.
    Iterable<(int, _Words)> between(int from, int to) => first.where(
      (p) => p.$1 >= from && p.$1 <= to && (!across || p.$2 != _Words.none),
    );
    final wideNames = room > 860;
    final plans = <_Plan>[
      if (hasConsole) ...[
        if (wideNames)
          for (final (gone, words) in between(0, _beforeNames))
            (gone: gone, words: words, names: true, console: true),
        for (final (gone, words) in between(
          wideNames ? _beforeNames : 0,
          _beforeConsole,
        ))
          (gone: gone, words: words, names: false, console: true),
      ],
      // Without their words the buttons that send across are still in sight, and
      // so are Sort and the console.
      if (hasConsole && across)
        for (var gone = 0; gone <= _beforeConsole; gone++)
          (gone: gone, words: _Words.none, names: false, console: true),
      for (final (gone, words) in first)
        if (!hasConsole || gone >= _beforeConsole || gone == leaving.length)
          (
            gone: gone,
            words: words,
            names: wideNames && !hasConsole,
            console: false,
          ),
    ];
    final plan = plans.firstWhere(
      (plan) => widthWith(plan) <= room,
      orElse: () => plans.last,
    );
    final (:gone, :words, :names, console: showsConsole) = plan;
    // Its name takes no place from another button. Without it the outline shows
    // that it is one.
    final moreWidth = widthOf(AppCommands.newMenu, 'More');
    final moreNamed =
        !onlyMore &&
        !dense &&
        widthWith(plan) - sizing.commandWidth + moreWidth <= room;
    final out = (onlyMore ? leaving : leaving.take(gone)).toSet();
    final hidden = commands.where(out.contains).toList();

    // A press reads everything again: this build may be a while old.
    CommandScope now() => explorerScope(context, ref);

    Widget button(AppCommand c, {String? label, Color? accent}) {
      final blocked = c.blocked(s);
      return ExplorerCommandButton(
        key: ValueKey(c.id),
        width: widthOf(c, label),
        height: sizing.commandButton,
        text: text,
        icon:
            explorerCommandArt(
              c,
              s,
              size: 18,
              color: blocked != null
                  ? style.c.textFaint
                  : accent ?? style.c.text,
            ) ??
            const SizedBox(width: 18),
        points: c.points?.call(s),
        name: explorerCommandLabel(c, s),
        detail: c.detail?.call(s),
        label: label,
        shortcut: s.shortcutOf(c),
        blocked: blocked,
        on: c.isOn?.call(s),
        press: c.children != null ? null : () => c.call(now()),
        menu: c.children == null
            ? null
            : (rect) {
                final s = now();
                return showExplorerMenuBelow(
                  context,
                  rect,
                  explorerMenuRows(s, c.children!(s)),
                );
              },
      );
    }

    return Container(
      height: sizing.commandBar,
      color: style.chrome,
      padding: EdgeInsets.symmetric(horizontal: side),
      child: Row(
        children: [
          if (!onlyMore) ...[
            button(
              AppCommands.newMenu,
              label: newLabel,
              accent: style.c.primary,
            ),
            SizedBox(width: gap),
          ],
          for (final g in groups)
            if (!g.every(out.contains)) ...[
              SizedBox(
                width: line,
                child: Center(
                  child: Container(width: 1, height: 20, color: style.c.border),
                ),
              ),
              for (final c in g)
                if (!out.contains(c)) ...[
                  button(c, label: labelOf(c, words)),
                  SizedBox(width: gap),
                ],
            ],
          ExplorerCommandButton(
            key: const ValueKey('more'),
            width: moreNamed ? moreWidth : sizing.commandWidth,
            height: sizing.commandButton,
            text: text,
            label: moreNamed ? 'More' : null,
            framed: true,
            icon: ExplorerCommandGlyph(
              FluentIcons.more_horizontal_20_regular,
              color: style.c.text,
            ),
            name: 'See more',
            menu: (rect) => showExplorerMenuBelow(
              context,
              rect,
              explorerMenuRows(now(), [
                if (onlyMore) [AppCommands.newMenu],
                hidden,
                if (dense || onlyMore) ..._steps,
                [_selected, _selectedPlace],
                for (final group in CommandMenus.overflow)
                  [
                    for (final c in group)
                      if (c != AppCommands.console || !showsConsole) c,
                  ],
              ]),
            ),
          ),
          if (!onlyMore) ...[
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: ExplorerTransfersButton(
                  key: const ValueKey('transfers-button'),
                  width: transfersWidth,
                  height: sizing.commandButton,
                  text: text,
                  named: named,
                  onShowAll: () =>
                      ref.read(jobsDockExpandedProvider.notifier).state = true,
                ),
              ),
            ),
            SizedBox(width: gap),
            if (showsConsole) ...[
              button(AppCommands.console, label: names ? consoleName : null),
              SizedBox(width: gap),
            ],
            button(AppCommands.details, label: names ? detailsName : null),
          ],
        ],
      ),
    );
  }
}

/// How much the buttons that send across say: "Copy to 2026", else "Copy", and
/// only in a very small window nothing.
enum _Words { all, short, none }

/// What is shown: without the first [gone] of what can leave, and with or
/// without the console and the names at the right end.
typedef _Plan = ({int gone, _Words words, bool names, bool console});

import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../engine_gate.dart' show StorageAccessHint;
import '../commands/home_folder.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/service_logo.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'mac_button.dart';
import 'mac_compact_browse.dart';
import 'mac_compact_head.dart';
import 'mac_compact_menus.dart';
import 'mac_content.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_menu.dart';
import 'mac_search_field.dart';
import 'mac_split_button.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart';
import 'mac_touch_select.dart';

/// A folder in the narrow form: a bar with the way back, a large title and the
/// search, which scroll away with the files, and the files. A console has the
/// bar only.
class MacCompactFolder extends ConsumerStatefulWidget {
  const MacCompactFolder({
    super.key,
    required this.pane,
    required this.low,
    required this.content,
  });
  final int pane;

  /// The files of [pane], which go on as they are when a split starts.
  final Widget content;

  /// The window is too low for more than a row above the files.
  final bool low;

  @override
  ConsumerState<MacCompactFolder> createState() => _MacCompactFolderState();
}

/// The search of a page about the files of [pane], and the folders above them.
mixin _Finds<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  int get pane;
  late final FocusNode _search = ref.read(paneFilterFocusProvider(pane));

  BrowserController get _ctrl => ref.read(paneProvider(pane).notifier);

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

  /// In build. Back closed the search with the cursor still in it.
  void _followSearch() =>
      ref.listen(paneProvider(pane).select((s) => s.search.open), (was, open) {
        if ((was ?? false) && !open) _search.unfocus();
      });

  /// The search stays open when the keyboard on the screen goes away, until it
  /// is closed or stepped out of.
  void _searchFocused() {
    final s = ref.read(paneProvider(pane));
    if (_search.hasFocus && s.remote != null && !s.search.open) {
      _ctrl.openSearchBox();
    }
    setState(() {});
  }

  void _cancelSearch() {
    _ctrl.closeSearch();
    _search.unfocus();
  }

  /// Every folder above this one.
  void _showWay() {
    final s = ref.read(paneProvider(pane));
    final remote = s.remote;
    if (remote == null) return;
    final ctrl = _ctrl;
    final tab = ctrl.currentTab;
    final names = s.segments;
    void go(int to) {
      // Another tab can come to the front meanwhile.
      if (identical(ctrl.currentTab, tab)) unawaited(ctrl.goToSegment(to));
    }

    unawaited(
      showMacMenuRows(context, [
        for (var i = names.length - 1; i >= 0; i--)
          KitMenuItem(
            label: names[i],
            art: const MacIcon(Glyph.folder),
            on: i == names.length - 1,
            mark: CommandMark.radio,
            onSelected: () => go(i),
          ),
        KitMenuItem(
          label: displayName(remote.name),
          art: ServiceLogo(remote, child: MacIcon(macFolderGlyph(remote, ''))),
          on: names.isEmpty,
          mark: CommandMark.radio,
          onSelected: () => go(-1),
        ),
        KitMenuItem(
          label: macBrowse,
          art: const MacIcon(Glyph.phone),
          mark: CommandMark.radio,
          onSelected: () {
            if (identical(ctrl.currentTab, tab)) ctrl.goHome();
          },
        ),
      ], title: 'Go to'),
    );
  }

  /// The search in a row of its own. It stays in the tree while it is not
  /// [shown], so that the keyboard can come to it.
  Widget _searchRow(
    BuildContext context, {
    required bool shown,
    required bool searching,
  }) => Offstage(
    key: const ValueKey('search'),
    offstage: !shown,
    // Always a color: with none a Container is built another way, and the field
    // would be a new one that has no keyboard.
    child: Container(
      color: searching ? MacStyle.of(context).content : Colors.transparent,
      padding: const EdgeInsetsDirectional.only(
        start: MacSizes.compactInset,
        end: MacSizes.compactInset - 8,
        top: Space.x2,
        bottom: Space.x2,
      ),
      child: Row(
        children: [
          Expanded(
            child: MacSearchField(key: ValueKey(pane), pane: pane),
          ),
          if (searching)
            MacBarWord('Cancel', onPressed: _cancelSearch)
          else
            const SizedBox(width: 8),
        ],
      ),
    ),
  );
}

class _MacCompactFolderState extends ConsumerState<MacCompactFolder>
    with _Finds {
  @override
  int get pane => widget.pane;
  late final _names = OverflowNameSizer(onFonts: () => setState(() {}));
  final _scrolled = ValueNotifier(0.0);

  @override
  void dispose() {
    _names.dispose();
    _scrolled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = paneProvider(pane);
    _followSearch();
    final (remote, path, console, searches) = ref.watch(
      provider.select(
        (s) => (
          s.remote,
          s.openFolder,
          s.activeIsConsole,
          macSearching(s) || s.search.open,
        ),
      ),
    );
    if (console || remote == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Bar(pane: pane, title: 'Console', whole: false, onTitle: null),
          Expanded(child: widget.content),
        ],
      );
    }
    final searching = searches || _search.hasFocus;
    final low = widget.low;
    final folded = low || searching;
    final title = macFolderName(remote, path);
    final s = MacStyle.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final large = MacLargeTitle.styleOf(context);
        final width = box.maxWidth - 2 * MacSizes.compactInset;
        final titles = folded
            ? 0.0
            : _titlesHeight(context, remote, path, title, large, width);
        final field = low && !searching ? 0.0 : s.size.capsule + 2 * Space.x2;
        final head = titles + field;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // With the keyboard on the screen a low window has room for one row.
            if (!(low && searching))
              _Bar(
                pane: pane,
                title: title,
                whole: path.isEmpty,
                scrolled: folded ? null : _scrolled,
                room: titles - 8,
                search: low,
                onTitle: _showWay,
              ),
            StorageAccessHint(pane: pane),
            Expanded(
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MacHead(
                      height: head,
                      scrolled: _scrolled,
                      onTap: folded ? null : _showWay,
                      child: widget.content,
                    ),
                    ValueListenableBuilder(
                      valueListenable: _scrolled,
                      builder: (context, at, child) => Positioned(
                        // What is found goes by under the search.
                        top: searching ? 0 : -at,
                        left: 0,
                        right: 0,
                        child: child!,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!folded)
                            IgnorePointer(
                              child: SizedBox(
                                height: titles,
                                child: _Titles(
                                  remote: path.isEmpty ? null : remote.name,
                                  title: title,
                                  style: large,
                                ),
                              ),
                            ),
                          _searchRow(
                            context,
                            shown: field > 0,
                            searching: searching,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static const _remoteStyle = TextStyle(
    fontSize: MacSizes.compactFact,
    height: 1.2,
  );

  /// Known before they are drawn, as the files leave this much room.
  double _titlesHeight(
    BuildContext context,
    Remote remote,
    String path,
    String title,
    TextStyle large,
    double width,
  ) {
    double line(TextStyle style) =>
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    double name(String text, TextStyle style) =>
        line(style) + _names.extra(context, text, width, style: style);
    final height = path.isEmpty
        ? name(title, large)
        : name(remote.name, _remoteStyle) +
              line(large) *
                  (macTextWidth(context, title, large) > width ? 2 : 1);
    _names.sweep();
    return (height + Space.x1).ceilToDouble();
  }
}

/// Two sides on a phone: one bar on top, which is about the side in use, and
/// under it both with a small head each. There is no room for large titles.
class MacCompactSplit extends ConsumerWidget {
  const MacCompactSplit({super.key, required this.content});
  final Widget Function(int pane) content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pane = ref.watch(activePaneProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SplitTop(key: ValueKey(pane), pane: pane),
        StorageAccessHint(pane: pane),
        Expanded(
          key: const ValueKey('sides'),
          child: MacSides(content: content),
        ),
      ],
    );
  }
}

class _SplitTop extends ConsumerStatefulWidget {
  const _SplitTop({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<_SplitTop> createState() => _SplitTopState();
}

class _SplitTopState extends ConsumerState<_SplitTop> with _Finds {
  @override
  int get pane => widget.pane;

  @override
  Widget build(BuildContext context) {
    _followSearch();
    final (remote, path, searches) = ref.watch(
      paneProvider(pane).select(
        (s) => (s.remote, s.openFolder, macSearching(s) || s.search.open),
      ),
    );
    final searching = remote != null && (searches || _search.hasFocus);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The rest of the room is for the files.
        if (!searching || watchMacPicks(ref, pane))
          _Bar(
            pane: pane,
            title: remote == null ? 'Browse' : macFolderName(remote, path),
            whole: path.isEmpty,
            search: remote != null,
            onTitle: remote == null ? null : _showWay,
          ),
        if (remote != null)
          _searchRow(context, shown: searching, searching: searching),
      ],
    );
  }
}

/// The folder in large letters, below the name of its remote.
class _Titles extends StatelessWidget {
  const _Titles({
    required this.remote,
    required this.title,
    required this.style,
  });

  /// Null at the top of one, whose name the title is.
  final String? remote;
  final String title;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: MacSizes.compactInset),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (remote case final remote?)
          OverflowName(
            remote,
            style: _MacCompactFolderState._remoteStyle.copyWith(
              color: MacStyle.of(context).detail,
            ),
          ),
        Flexible(
          child: Semantics(
            header: true,
            child: remote == null
                ? OverflowName(title, style: style)
                : MacName(title, lines: 2, style: style),
          ),
        ),
      ],
    ),
  );
}

/// The row at the top: the way back and the buttons, or what is being picked.
class _Bar extends ConsumerWidget {
  const _Bar({
    required this.pane,
    required this.title,
    required this.whole,
    this.scrolled,
    this.room = 0,
    this.search = false,
    required this.onTitle,
  });
  final int pane;
  final String title;

  /// It is the name of a remote.
  final bool whole;

  /// How far the large title has gone. It is in here instead once that is more
  /// than [room], and always when there is none.
  final ValueNotifier<double>? scrolled;
  final double room;

  /// With a button for the search, which has no row of its own.
  final bool search;
  final VoidCallback? onTitle;

  static final _none = ValueNotifier(0.0);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final picks = watchMacPicks(ref, pane);
    return ConstrainedBox(
      // Higher where the name of a remote takes more lines.
      constraints: BoxConstraints(minHeight: s.size.compactBar),
      // As in the bars of the system, words grow only a little here.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: MacSizes.compactTitleScale,
        child: Builder(
          builder: (context) =>
              picks ? _picking(ref) : _normal(context, ref, s),
        ),
      ),
    );
  }

  Widget _picking(WidgetRef ref) => LayoutBuilder(
    builder: (context, box) {
      // Of what the words may take, where large text leaves too little.
      final words = box.maxWidth - 12;
      return Row(
        children: [
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: words * .6),
            child: MacPickAll(pane: pane),
          ),
          Expanded(
            child: Center(child: MacPickedCount(pane: pane)),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: words * .4),
            child: MacBarWord(
              'Done',
              strong: true,
              onPressed: () => macStopPicking(ref, pane),
            ),
          ),
          const SizedBox(width: 6),
        ],
      );
    },
  );

  Widget _normal(BuildContext context, WidgetRef ref, MacStyle s) {
    final (remote, path, console) = ref.watch(
      paneProvider(
        pane,
      ).select((p) => (p.remote, p.openFolder, p.activeIsConsole)),
    );
    // The folder that this one is in, although it is a place of its own.
    final around = ref.watch(
      paneProvider(pane).select((p) => folderAround(ref, p)),
    );
    final above = path.contains('/')
        ? path.substring(0, path.lastIndexOf('/'))
        : path.isEmpty
        ? null
        : '';
    final parent = console || remote == null
        ? 'Back'
        : above == null
        ? (around == null ? macBrowse : macFolderName(around.$1, around.$2))
        : macFolderName(remote, above);
    final style = s.text(14, color: s.accent);
    final tabs = ref.watch(windowTabsProvider.select((t) => t.tabs.length > 1));
    // What stands there with the large title, and what without it.
    final names = max(
      MacSizes.finger + macTextWidth(context, title, s.titleText) + Space.x4,
      24 + 2 + macTextWidth(context, parent, style) + 8 + Space.x2,
    );
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          const SizedBox(width: Space.x1),
          Expanded(
            child: ListenableBuilder(
              listenable: scrolled ?? _none,
              builder: (context, _) {
                final titled = (scrolled?.value ?? double.infinity) > room;
                final back = MacPressable(
                  label: console
                      ? 'Close the console'
                      : 'Back to ${displayName(parent)}',
                  radius: s.size.capsule / 2,
                  onPressed: () => console
                      ? unawaited(Navigator.of(context).maybePop())
                      : AppCommands.up.call(
                          CommandScope(context, ref, pane: pane),
                        ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: s.size.capsule,
                      minWidth: MacSizes.finger,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        MacIcon(Glyph.chevronLeft, size: 24, color: s.accent),
                        if (!titled)
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(
                                start: 2,
                                end: 8,
                              ),
                              // It can be the name of a remote.
                              child: above == ''
                                  ? OverflowName(parent, style: style)
                                  : MacName(parent, style: style),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
                if (!titled) {
                  return Align(
                    alignment: AlignmentDirectional.centerStart,
                    heightFactor: 1,
                    child: back,
                  );
                }
                final name = whole
                    ? OverflowName(
                        title,
                        align: console || remote != null
                            ? TextAlign.center
                            : TextAlign.start,
                        style: s.titleText,
                      )
                    : MacName(
                        title,
                        align: TextAlign.center,
                        style: s.titleText,
                      );
                return Row(
                  children: [
                    // On the list of places there is nothing to go back to.
                    if (console || remote != null)
                      back
                    else
                      const SizedBox(width: MacSizes.compactInset),
                    Expanded(
                      child: Semantics(
                        header: true,
                        button: onTitle != null,
                        hint: onTitle == null
                            ? null
                            : 'Shows the folders above',
                        child: InkWell(
                          key: const ValueKey('title'),
                          onTap: onTitle,
                          borderRadius: BorderRadius.circular(8),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: s.size.capsule,
                            ),
                            child: Align(
                              alignment: console || remote != null
                                  ? Alignment.center
                                  : AlignmentDirectional.centerStart,
                              heightFactor: 1,
                              child: name,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          MacStopButton(key: ValueKey('stop-$pane'), pane: pane),
          if (search)
            MacCompactButton(
              glyph: Glyph.search,
              label: 'Search',
              words: false,
              onPressed: (_) =>
                  AppCommands.search.call(CommandScope(context, ref)),
            ),
          MacSplitButton(
            plain: true,
            word:
                box.maxWidth -
                    2 * Space.x1 -
                    (2 + (search ? 1 : 0) + (tabs ? 1 : 0)) * MacSizes.finger -
                    MacSplitButton.wordWidth(context, plain: true) >=
                names,
          ),
          const MacTabsButton(),
          MacCompactMore(title: title),
          const SizedBox(width: Space.x1),
        ],
      ),
    );
  }
}

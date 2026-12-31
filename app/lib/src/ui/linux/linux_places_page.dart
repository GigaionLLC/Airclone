import 'dart:async';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart' show MountInfo;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/engine_controller.dart';
import '../../state/quick/quick_connections.dart';
import '../quick_connect_dialog.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/explorer_view.dart'
    show ExplorerFileAsk, explorerFileAskProvider;
import '../../state/remote_about.dart';
import '../../state/remotes_provider.dart';
import '../commands/app_commands.dart';
import '../commands/primary_key.dart';
import '../commands/unmount_action.dart' show mountsAmong;
import '../format.dart';
import '../layout_kit/address.dart';
import '../layout_kit/home_pick.dart';
import '../layout_kit/places.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/service_name.dart';
import '../layout_kit/sides.dart' show KitSideScope;
import '../layout_kit/storage.dart';
import '../layout_kit/text_size.dart';
import '../overflow_name.dart';
import '../touch.dart' show textEditingHasFocus;
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_item.dart';
import 'linux_menus.dart';
import 'linux_message.dart';
import 'linux_remote_state.dart';
import 'linux_side.dart';
import 'linux_sidebar_drop.dart';
import 'linux_sidebar_places.dart' show linuxIsMenuKey;
import 'linux_style.dart';

/// How much of [about] is free, or null where the remote does not say.
int? linuxFree(RemoteAbout? about) => switch (about) {
  RemoteAbout(:final free?) => max(0, free),
  RemoteAbout(:final total?, :final used?) => max(0, total - used),
  _ => null,
};

/// The place [typed] leads to: the first whose name starts with it, or else has
/// it somewhere.
KitPlace? linuxPlaceNamed(List<KitPlace> places, String typed) {
  final t = typed.toLowerCase();
  return places.where((p) => p.name.toLowerCase().startsWith(t)).firstOrNull ??
      places.where((p) => p.name.toLowerCase().contains(t)).firstOrNull;
}

/// What stands on the page: a title, a card, or something said about a group.
typedef _Row = ({
  double height,
  KitPlace? place,
  Widget Function(BuildContext context) build,
});

/// What [pane] shows without a folder: the remotes and the disks of this
/// computer, each with what it is and what is free on it, and a bar at the
/// bottom to add one.
///
/// It is there at once. What is free comes when a remote has said it, and is only
/// asked for what is on the screen.
class LinuxPlacesPage extends ConsumerStatefulWidget {
  const LinuxPlacesPage({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<LinuxPlacesPage> createState() => _LinuxPlacesPageState();
}

class _LinuxPlacesPageState extends ConsumerState<LinuxPlacesPage> {
  final _focus = FocusNode(debugLabel: 'All locations');
  final _scroll = ScrollController();
  late final _names = OverflowNameSizer(onFonts: () => setState(() {}));
  List<_Row> _rows = const [];
  bool _keys = false;

  /// The letters typed just now.
  String _typed = '';
  Timer? _typing;

  List<KitPlace> get _places => [for (final r in _rows) ?r.place];

  /// Kept per tab, so Back finds the place that was opened from here.
  KitPlace? get _at => ref.read(homePickedProvider(widget.pane));

  @override
  void initState() {
    super.initState();
    // A new tab asks for the keyboard before its page is there.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          ref.read(activePaneProvider) != widget.pane ||
          textEditingHasFocus()) {
        return;
      }
      if (ModalRoute.of(context)?.isCurrent ?? true) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _typing?.cancel();
    _names.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  CommandScope _scope(KitPlace p) =>
      CommandScope(context, ref, pane: widget.pane, place: linuxPlace(p));

  void _pick(KitPlace p) =>
      ref.read(homeSelectedProvider(widget.pane).notifier).select(p);

  void _open(KitPlace p) {
    _pick(p);
    if (primaryPressed()) return _openTab(p);
    unawaited(
      ref.read(paneProvider(widget.pane).notifier).goTo(p.remote, p.path),
    );
  }

  void _openTab(KitPlace p) =>
      unawaited(Future.sync(() => AppCommands.openNewTab.call(_scope(p))));

  void _menu(KitPlace p, Offset at) {
    _pick(p);
    showLinuxPlaceMenu(context, ref, p, pane: widget.pane, at: at);
  }

  // -- The keyboard -----------------------------------------------------------

  double _topOf(KitPlace place) {
    var top = 0.0;
    for (final r in _rows) {
      if (r.place == place) break;
      top += r.height;
    }
    return top;
  }

  void _go(KitPlace p) {
    _pick(p);
    setState(() => _keys = true);
    if (!_scroll.hasClients) return;
    final view = _scroll.position;
    // With its group's title for the first one.
    final top = p == _places.first ? 0.0 : _topOf(p);
    final bottom =
        _topOf(p) +
        (_rows.where((r) => r.place == p).firstOrNull?.height ?? 0) +
        2 * LinuxSizes.listInset;
    if (top < view.pixels) {
      _scroll.jumpTo(top);
    } else if (bottom > view.pixels + view.viewportDimension) {
      _scroll.jumpTo(
        min(bottom - view.viewportDimension, view.maxScrollExtent),
      );
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    final places = _places;
    final held = HardwareKeyboard.instance;
    if (e is KeyUpEvent || !node.hasPrimaryFocus || places.isEmpty) {
      return KeyEventResult.ignored;
    }
    final now = _at;
    final at = now == null ? -1 : places.indexOf(now);
    if (linuxIsMenuKey(e)) {
      if (at < 0) return KeyEventResult.ignored;
      final box = context.findRenderObject()! as RenderBox;
      final y = LinuxSizes.gridTop + _topOf(now!) - _scroll.offset;
      if (e is KeyDownEvent) {
        _menu(
          now,
          box.localToGlobal(
            Offset(80, y + LinuxStyle.of(context).size.cardRow),
          ),
        );
      }
      return KeyEventResult.handled;
    }
    final key = e.logicalKey;
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (enter && !held.isAltPressed && !held.isShiftPressed) {
      if (at < 0) return KeyEventResult.ignored;
      if (e is KeyDownEvent) _open(now!);
      return KeyEventResult.handled;
    }
    if (held.isControlPressed || held.isMetaPressed || held.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final to = switch (key) {
      LogicalKeyboardKey.arrowDown => at + 1,
      LogicalKeyboardKey.arrowUp => at < 0 ? 0 : at - 1,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => places.length - 1,
      _ => null,
    };
    if (to != null) {
      _go(places[to.clamp(0, places.length - 1)]);
      return KeyEventResult.handled;
    }
    return _type(e.character, places);
  }

  /// Letters go to a name. A sign that starts a path is for the path field.
  KeyEventResult _type(String? sign, List<KitPlace> places) {
    if (sign == null || sign.isEmpty || sign.codeUnitAt(0) < 0x20) {
      return KeyEventResult.ignored;
    }
    if (_typed.isEmpty && const {' ', '/', '~', '\x7f'}.contains(sign)) {
      return KeyEventResult.ignored;
    }
    _typing?.cancel();
    _typing = Timer(const Duration(seconds: 1), () => _typed = '');
    _typed += sign;
    if (linuxPlaceNamed(places, _typed) case final p?) _go(p);
    return KeyEventResult.handled;
  }

  // -- What is shown ----------------------------------------------------------

  /// With a little more room than was counted on, the first line of a broken name
  /// is a larger one.
  static double _moreFor(LinuxStyle s, double extra) =>
      extra == 0 ? 0 : extra + .25 * s.size.tileNameLine;

  Widget _title(BuildContext context, String text) => Align(
    alignment: AlignmentDirectional.bottomStart,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LinuxSizes.listInset,
        vertical: 8,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: LinuxStyle.of(context).title,
        ),
      ),
    ),
  );

  Widget _card(
    KitPlace p,
    List<MountInfo> mounts,
    KitPlace? at, {
    required bool tight,
  }) => KitSideDraggable(
    key: ValueKey(p),
    place: p,
    name: p.label,
    picture: linuxSidePicture,
    onHold: LinuxScope.of(context).sheets ? null : (at) => _menu(p, at),
    child: _Card(
      tight: tight,
      place: p,
      mounts: mounts,
      keys: _keys && _focus.hasPrimaryFocus && p == at,
      onOpen: () => _open(p),
      onNewTab: () => _openTab(p),
      onMenu: (at) => _menu(p, at),
      onHold: () => unawaited(
        ref.read(paneProvider(widget.pane).notifier).goTo(p.remote, p.path),
      ),
    ),
  );

  void _add() => unawaited(
    Future.sync(
      () => AppCommands.addRemote.call(
        CommandScope(context, ref, pane: widget.pane),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(explorerFileAskProvider(widget.pane), (_, ask) {
      if (ask != null && ask.$1 != ExplorerFileAsk.rename) {
        _focus.requestFocus();
      }
    });
    final s = LinuxStyle.of(context);
    final filter = ref.watch(paneProvider(widget.pane).select((p) => p.filter));
    final filtering = filter.trim().isNotEmpty;
    List<KitPlace> shown(List<KitPlace> places) => filtering
        ? [
            for (final p in places)
              if (matchesName(p.label, filter)) p,
          ]
        : places;
    final remotes = ref.watch(remotePlacesProvider);
    final mounts = watchMounts(context, ref);
    final at = ref.watch(homePickedProvider(widget.pane));
    final mounted = <KitPlace>[], others = <KitPlace>[];
    for (final p in shown(remotes.valueOrNull ?? const <KitPlace>[])) {
      (mountsAmong(mounts, p.remote).isEmpty ? others : mounted).add(p);
    }
    final disks = shown(ref.watch(drivePlacesProvider));
    final failed = remotes.hasError && !remotes.hasValue;
    final note = ref.watch(cloudsNoteProvider);
    final ready = ref.watch(engineControllerProvider.select((e) => e.isReady));
    final none =
        !filtering &&
        others.isEmpty &&
        mounted.isEmpty &&
        !remotes.isLoading &&
        (ready || failed || note != null);
    final groups = [
      ('Mounted', mounted),
      ('Remotes', others),
      (ref.watch(deviceFormProvider).thisOneTitle, disks),
    ];
    final heading = s.size.listTop;
    // The sentence over an empty side belongs to what is right below it.
    final below = KitSideScope.of(context) == null
        ? null
        : groups.firstWhere((g) => g.$2.isNotEmpty || g.$1 == 'Remotes').$1;
    // Inside of the page, where the text is as it is drawn.
    List<_Row> rows(BuildContext context, double width, double card) => [
      for (final (title, places) in groups)
        if (places.isNotEmpty || title == 'Remotes' && none) ...[
          (
            height: title == below
                ? min(
                    heading,
                    max(
                      LinuxSizes.underNote,
                      16 + linuxTextSize(context, 'Ag', s.title).height,
                    ),
                  )
                : heading,
            place: null,
            build: (context) => _title(context, title),
          ),
          for (final p in places)
            (
              height:
                  card +
                  2 * _Card.gap +
                  _moreFor(
                    s,
                    _names.extra(
                      context,
                      p.label,
                      _Card.nameRoom(
                        context,
                        width,
                        signIn:
                            !p.remote.isLocal &&
                            watchNeedsSignIn(ref, p.remote),
                        mounted: mountsAmong(mounts, p.remote).isNotEmpty,
                      ),
                      style: s.body,
                    ),
                  ),
              place: p,
              build: (_) => _card(
                p,
                mountsAmong(mounts, p.remote),
                at,
                tight: _Card._isTight(context, width),
              ),
            ),
          if (places.isEmpty)
            (
              height: s.size.cardRow,
              place: null,
              build: (_) => _Said(
                note ??
                    (failed
                        ? 'The remotes could not be read.'
                        : 'No remotes yet. Add one to see its files here.'),
                action: failed && note == null ? 'Try again' : null,
                onAction: () => ref.invalidate(remotesProvider),
              ),
            ),
        ],
    ];
    final noMatches =
        filtering && mounted.isEmpty && others.isEmpty && disks.isEmpty;
    final Widget page;
    if (noMatches) {
      _rows = const [];
      page = LinuxMessage(
        glyph: Glyph.search,
        title: 'No places match "$filter"',
      );
    } else if (none && disks.isEmpty) {
      _rows = const [];
      page = note != null
          ? LinuxMessage(glyph: Glyph.cloud, title: note)
          : failed
          ? LinuxMessage(
              glyph: Glyph.warning,
              title: 'The remotes could not be read',
              actions: [('Try again', () => ref.invalidate(remotesProvider))],
            )
          : const LinuxMessage(
              glyph: Glyph.cloud,
              title: 'No remotes yet',
              text: 'Add a cloud or a server to see its files here.',
            );
    } else {
      page = LayoutBuilder(
        builder: (context, box) {
          double line(TextStyle style) =>
              linuxTextSize(context, 'Ag', style).height;
          final card = max(s.size.cardRow, line(s.body) + line(s.caption) + 4);
          _rows = rows(context, box.maxWidth, card);
          _names.sweep();
          return ListView.builder(
            controller: _scroll,
            primary: false,
            // Not below the sentence that is over an empty side.
            padding: KitSideScope.of(context) == null
                ? const EdgeInsets.symmetric(vertical: LinuxSizes.gridTop)
                : const EdgeInsets.only(bottom: LinuxSizes.gridTop),
            itemCount: _rows.length,
            itemExtentBuilder: (i, _) =>
                i < _rows.length ? _rows[i].height : null,
            itemBuilder: (context, i) => _rows[i].build(context),
          );
        },
      );
    }
    return Material(
      color: s.color.content,
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _key,
        onFocusChange: (_) => setState(
          () => _keys =
              _focus.hasPrimaryFocus &&
              FocusManager.instance.highlightMode ==
                  FocusHighlightMode.traditional,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) {
                  _focus.requestFocus();
                  if (_keys) setState(() => _keys = false);
                },
                child: page,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(LinuxSizes.sidebarInset),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    LinuxTextButton(
                      label: 'Add a remote\u2026',
                      height: s.size.button,
                      action: none ? LinuxAction.main : LinuxAction.other,
                      onPressed: ref.watch(engineControllerProvider).isReady
                          ? _add
                          : null,
                    ),
                    if (ref.watch(quickConnectAllowedProvider))
                      LinuxTextButton(
                        label: 'Quick Connect\u2026',
                        height: s.size.button,
                        onPressed: ref.watch(engineControllerProvider).isReady
                            ? () => showQuickConnect(context)
                            : null,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Something said in the place of cards.
class _Said extends StatelessWidget {
  const _Said(this.text, {this.action, required this.onAction});
  final String text;
  final String? action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: LinuxSizes.listInset),
      child: Row(
        children: [
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: s.second,
            ),
          ),
          if (action case final action?) ...[
            const SizedBox(width: 12),
            LinuxTextButton(
              label: action,
              height: s.size.button,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

/// A place with a round icon, its name, what it is and what is free on it. A
/// click opens it.
class _Card extends ConsumerWidget {
  const _Card({
    required this.place,
    required this.mounts,
    required this.tight,
    required this.keys,
    required this.onOpen,
    required this.onNewTab,
    required this.onMenu,
    required this.onHold,
  });

  final KitPlace place;
  final List<MountInfo> mounts;

  /// See [_isTight].
  final bool tight;

  /// The keyboard is on it.
  final bool keys;
  final VoidCallback onOpen;
  final VoidCallback onNewTab;
  final ValueChanged<Offset> onMenu;
  final VoidCallback onHold;

  /// Above and below it.
  static const double gap = 1;

  /// Whether there is no room beside a name for what is free: that is said below
  /// it then.
  static bool _isTight(BuildContext context, double width) =>
      width < 460 * textScaleOf(context);

  /// What a name has in a page [width] wide. Whether something is said about the
  /// room on it is only known later, so that always counts.
  static double nameRoom(
    BuildContext context,
    double width, {
    required bool signIn,
    required bool mounted,
  }) {
    final s = LinuxStyle.of(context);
    return width -
        2 * (LinuxSizes.listInset - LinuxSizes.sidebarInset) -
        2 * 8 -
        (s.size.cardRow - 18) -
        12 -
        (_isTight(context, width)
            ? 0
            : widestName(context, const ['1000.0 GB free'], style: s.caption) +
                  16) -
        (signIn ? 26 : 0) -
        (mounted ? s.size.sidebarRow : 0);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final remote = place.remote;
    final free = linuxFree(ref.watch(placeStorageProvider(remote)).valueOrNull);
    final signIn = !remote.isLocal && watchNeedsSignIn(ref, remote);
    final left = free == null ? null : '${humanSize(free)} free';
    final facts = [
      if (remote.isLocal)
        addressOf(remote, place.path)
      else
        serviceName(remote.type),
      if (mounts.isNotEmpty)
        'mounted at ${mounts.map((m) => m.mountPoint).join(', ')}',
      if (signIn) LinuxSignInMark.text.toLowerCase(),
    ].join(', ');
    final radius = BorderRadius.circular(LinuxSizes.cardRadius);
    final round = s.size.cardRow - 18;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LinuxSizes.listInset - LinuxSizes.sidebarInset,
        vertical: gap,
      ),
      child: LinuxPlaceDrop(
        place: place,
        onHold: onHold,
        child: Semantics(
          container: true,
          button: true,
          selected: keys,
          label: [place.label, facts, ?left].map(displayName).join(', '),
          onTap: onOpen,
          child: GestureDetector(
            // It would be a second button in this one, with no name.
            excludeFromSemantics: true,
            onTertiaryTapUp: (_) => onNewTab(),
            onSecondaryTapUp: (d) => onMenu(d.globalPosition),
            onLongPressStart: (d) => onMenu(d.globalPosition),
            child: InkWell(
              // The page has the keyboard for all of them.
              canRequestFocus: false,
              excludeFromSemantics: true,
              onTap: onOpen,
              borderRadius: radius,
              splashFactory: NoSplash.splashFactory,
              hoverColor: s.color.hover,
              highlightColor: s.color.selected,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration:
                    linuxFrame(s, keys, radius: LinuxSizes.cardRadius) ??
                    const BoxDecoration(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Container(
                        width: round,
                        height: round,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: s.color.field,
                          shape: BoxShape.circle,
                        ),
                        child: ServiceLogo(
                          place.remote,
                          path: place.path,
                          child: LinuxIcon(linuxPlaceGlyph(place)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ExcludeSemantics(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              OverflowName(place.label, style: s.body),
                              Row(
                                children: [
                                  Flexible(
                                    child: LinuxName(facts, style: s.caption),
                                  ),
                                  // Never cut: a part of a number is another one.
                                  if (tight && left != null)
                                    Text(
                                      ', $left',
                                      maxLines: 1,
                                      style: s.caption,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (left != null && !tight)
                        ExcludeSemantics(
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: 12,
                              end: 4,
                            ),
                            child: Text(left, style: s.caption),
                          ),
                        ),
                      if (signIn) const LinuxSignInMark(),
                      if (mounts.isNotEmpty)
                        LinuxUnmountButton(place: place, mounts: mounts),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

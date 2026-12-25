import 'dart:async';
import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/window_tabs.dart';
import '../layout_kit/places.dart';
import '../layout_kit/text_size.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_keys.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_place_drop.dart';
import 'explorer_regions.dart';
import 'explorer_split_button.dart';
import 'explorer_style.dart';
import 'explorer_tabs_tab.dart';

const double _widest = 215;
const double _arrow = 28;

/// A tab with some of its name left.
const double _named = 120;

/// The window's tabs, above everything else. The tabs take only the width they
/// need; the rest of the strip is empty.
///
/// Shows [windowTabsProvider], which must have been entered.
class ExplorerTabStrip extends ConsumerStatefulWidget {
  const ExplorerTabStrip({super.key, this.onMenu});

  /// A tab was right-clicked: its [WindowTab.id] and where on the screen. The
  /// tab is not brought to the front for it.
  final void Function(int id, Offset globalPosition)? onMenu;

  @override
  ConsumerState<ExplorerTabStrip> createState() => _ExplorerTabStripState();
}

class _ExplorerTabStripState extends ConsumerState<ExplorerTabStrip> {
  final _scroll = ScrollController();
  final _viewKey = GlobalKey();

  /// Tabs are named by their id here, because the values change all the time.
  int? _hover;
  int? _drag;
  double _dragX = 0;
  double _grab = 0;
  double _pointerX = 0;
  Timer? _edgeScroll;

  /// The dropped tab is still sliding into its slot.
  bool _settling = false;

  double _tabWidth = _widest;
  double _view = 0;
  Object? _revealed;
  ExplorerSizing _sizing = ExplorerSizing.mouse;
  double get _height => scaledHeight(context, _sizing.tabStrip);

  WindowTabs get _win => ref.read(windowTabsProvider.notifier);
  WindowTabsState get _state => ref.read(windowTabsProvider);

  @override
  void dispose() {
    _edgeScroll?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  double get _offset => _scroll.hasClients ? _scroll.offset : 0;
  double get _end =>
      max(0, _state.tabs.length * _tabWidth + 2 * explorerTabFlare - _view);

  void _scrollTo(double to) {
    to = to.clamp(0.0, _end);
    if (!_scroll.hasClients || to == _offset) return;
    _scroll.glideTo(context, to, duration: const Duration(milliseconds: 150));
  }

  void _step(int by) =>
      _scrollTo(((_offset / _tabWidth).round() + by) * _tabWidth);

  void _revealCurrent() {
    if (!mounted || _drag != null) return;
    final start = _state.current * _tabWidth;
    final end = start + _tabWidth + 2 * explorerTabFlare;
    if (start < _offset) {
      _scrollTo(start);
    } else if (end > _offset + _view) {
      _scrollTo(end - _view);
    }
  }

  void _dragStart(int id, DragStartDetails d) {
    _drag = id;
    _grab = d.localPosition.dx;
    _follow(d.globalPosition);
  }

  void _follow(Offset global) {
    final view = _viewKey.currentContext?.findRenderObject();
    if (view is! RenderBox || _drag == null) return;
    _pointerX = view.globalToLocal(global).dx;
    _placeDragged();
  }

  void _placeDragged() {
    final tabs = _state.tabs;
    final from = tabs.indexWhere((t) => t.id == _drag);
    // Closed by a key while it was being dragged.
    if (from < 0) return _dragEnd();
    final last = tabs.length - 1;
    setState(() {
      _dragX = (_pointerX + _offset - explorerTabFlare - _grab).clamp(
        0,
        last * _tabWidth,
      );
    });
    // A little past halfway, so two tabs do not flicker back and forth.
    var to = from;
    while (to < last && _dragX > (to + .5) * _tabWidth + 8) {
      to++;
    }
    while (to > 0 && _dragX < (to - .5) * _tabWidth - 8) {
      to--;
    }
    if (to != from) _win.move(_drag!, to);

    final next = (_offset + _edgeSpeed).clamp(0.0, _end);
    if (next == _offset) {
      _edgeScroll?.cancel();
      _edgeScroll = null;
    } else {
      _edgeScroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
        _scroll.jumpTo((_offset + _edgeSpeed).clamp(0.0, _end));
        _placeDragged();
      });
    }
  }

  /// A tab held at either end of the strip scrolls it.
  double get _edgeSpeed => _pointerX < 24
      ? -6
      : _pointerX > _view - 24
      ? 6
      : 0;

  void _dragEnd() {
    _edgeScroll?.cancel();
    _edgeScroll = null;
    if (_drag == null) return;
    setState(() {
      _drag = null;
      _settling = true;
    });
  }

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || _end == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      final by = e.scrollDelta.dy + e.scrollDelta.dx;
      _scroll.jumpTo((_offset + by).clamp(0.0, _end));
    });
  }

  /// The folder of the tab in front, or null for This PC and a console.
  KitPlace? get _here {
    final at = ref.read(paneProvider(ref.read(activePaneProvider)));
    final remote = at.remote;
    if (remote == null || at.activeIsConsole) return null;
    return KitPlace(
      kind: KitPlaceKind.folder,
      remote: remote,
      path: at.path,
      label: '',
    );
  }

  Widget _tab(WindowTabsState state, int i) {
    final tabs = state.tabs;
    final tab = tabs[i];
    final dragged = tab.id == _drag;
    bool stands(int j) =>
        j < tabs.length && (j == state.current || tabs[j].id == _hover);
    final slides = (_drag != null || _settling) && !dragged;
    return AnimatedPositioned(
      key: ValueKey(tab.id),
      duration: motionDuration(
        context,
        Duration(milliseconds: slides ? 200 : 0),
      ),
      curve: Curves.easeOut,
      onEnd: () {
        if (_drag == null && _settling) setState(() => _settling = false);
      },
      left: explorerTabFlare + (dragged ? _dragX : i * _tabWidth),
      top: 0,
      width: _tabWidth,
      height: _height,
      child: ExplorerPlaceDropArea(
        // Files go into the folder of a tab once it is in front, which holding
        // them over it does.
        place: i == state.current ? _here : null,
        onHold: () => _win.select(tab.id),
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Radii.md),
        ),
        child: ExplorerRegionStart(
          on: i == state.current,
          child: ExplorerTabChip(
            tab: tab,
            width: _tabWidth,
            current: i == state.current,
            // Closing the last tab leaves one on Home, so there it does nothing.
            closable: tabs.length > 1 || !tab.sides.every((s) => s.isHome),
            hovered: tab.id == _hover,
            lifted: dragged,
            separator: !stands(i) && !stands(i + 1),
            onSelect: () => _win.select(tab.id),
            onClose: () => _win.close(tab.id),
            onMenu: widget.onMenu == null
                ? null
                : (position) => widget.onMenu!(tab.id, position),
            onHover: (on) => setState(() {
              if (on) {
                _hover = tab.id;
              } else if (_hover == tab.id) {
                _hover = null;
              }
            }),
            onDragStart: (d) => _dragStart(tab.id, d),
            onDragUpdate: (d) => _follow(d.globalPosition),
            onDragEnd: _dragEnd,
          ),
        ),
      ),
    );
  }

  Widget _arrowButton(int by) => ListenableBuilder(
    listenable: _scroll,
    builder: (context, _) => _level(
      ExplorerChromeButton(
        icon: by < 0
            ? FluentIcons.chevron_left_12_regular
            : FluentIcons.chevron_right_12_regular,
        tooltip: by < 0 ? 'Show earlier tabs' : 'Show later tabs',
        width: _arrow,
        height: 28,
        iconSize: 12,
        onPressed: (by < 0 ? _offset > .5 : _offset < _end - .5)
            ? () => _step(by)
            : null,
      ),
    ),
  );

  /// In line with the tabs, which hang from the bottom of the strip.
  Widget _level(Widget button) => Padding(
    padding: const EdgeInsets.only(top: explorerTabTop),
    child: button,
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(windowTabsProvider);
    // For [_here].
    ref.watch(
      paneProvider(
        ref.watch(activePaneProvider),
      ).select((s) => (s.remote, s.path, s.activeIsConsole)),
    );
    final count = state.tabs.length;
    final sizing = _sizing = ExplorerSizing.of(context);
    // The bare strip above belongs to a tab, but not to a button.
    final button = sizing.tabStrip - explorerTabTop - 4;
    return Container(
      height: _height,
      color: ExplorerStyle.of(context).strip,
      child: count == 0
          ? null
          : LayoutBuilder(
              builder: (context, box) {
                // Left margin, "+", Split and their margins.
                double roomWith({required bool word}) => max(
                  0.0,
                  box.maxWidth -
                      2 -
                      sizing.button -
                      ExplorerSplitButton.widthOf(context, word: word) -
                      3 * Space.x1,
                );
                const flares = 2 * explorerTabFlare;
                // The word goes before the names of the tabs do.
                final word =
                    roomWith(word: true) - flares >=
                    count * _named * textScaleOf(context);
                final room = roomWith(word: word);
                // More tabs than this scroll, except that one always shows.
                final narrowest = min(
                  sizing.narrowestTab,
                  max(1.0, room - flares),
                );
                final widest = state.tabs.fold(
                  max(_widest, narrowest),
                  (w, tab) => max(w, explorerTabWish(context, tab)),
                );
                final fits = count * narrowest + flares <= room;
                final width = ((room - flares) / count)
                    .clamp(narrowest, widest)
                    .floorToDouble();
                // Too narrow for arrows as well: the wheel still works. A finger
                // moves the tabs themselves.
                final arrows =
                    !fits && !sizing.touch && room >= 2 * _arrow + 48;
                if (width != _tabWidth) _settling = false;
                _tabWidth = width;
                _view = fits
                    ? count * width + flares
                    : room - (arrows ? 2 * _arrow : 0);
                final shown = (
                  state.tabs[state.current].id,
                  state.current,
                  count,
                  _tabWidth,
                  _view,
                );
                if (shown != _revealed) {
                  _revealed = shown;
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _revealCurrent(),
                  );
                }
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(width: 2),
                    if (arrows) _arrowButton(-1),
                    SizedBox(
                      key: _viewKey,
                      width: _view,
                      child: Listener(
                        onPointerSignal: _wheel,
                        child: SingleChildScrollView(
                          controller: _scroll,
                          scrollDirection: Axis.horizontal,
                          physics: sizing.touch
                              ? null
                              : const NeverScrollableScrollPhysics(),
                          child: SizedBox(
                            width: count * width + flares,
                            height: _height,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // The current tab goes last: its foot curves
                                // over both neighbours.
                                for (var i = 0; i < count; i++)
                                  if (i != state.current) _tab(state, i),
                                _tab(state, state.current),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (arrows) _arrowButton(1),
                    const SizedBox(width: Space.x1),
                    _level(
                      ExplorerChromeButton(
                        icon: FluentIcons.add_20_regular,
                        tooltip: explorerTip('New tab', 'newTab'),
                        height: sizing.touch ? button + 4 : button,
                        onPressed: _win.openNew,
                      ),
                    ),
                    const SizedBox(width: Space.x1),
                    _level(
                      ExplorerSplitButton(
                        word: word,
                        // The word grows with the text, and the strip too.
                        height: scaledHeight(
                          context,
                          sizing.touch ? button + 4 : button,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}

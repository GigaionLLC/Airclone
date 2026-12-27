import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../layout_kit/place_drop.dart';
import '../layout_kit/places.dart';
import '../theme/motion.dart';
import 'linux_button.dart';
import 'linux_drag.dart';
import 'linux_header.dart' show linuxPlaces;
import 'linux_icons.dart';
import 'linux_item.dart' show linuxShortName;
import 'linux_menus.dart';
import 'linux_style.dart';

/// The tabs of the window, all equally wide. Nothing while there is only one.
///
/// Files that are held over a tab bring it to the front, and dropped on one they
/// go into the folder that is open in it.
class LinuxTabs extends ConsumerStatefulWidget {
  const LinuxTabs({super.key});

  @override
  ConsumerState<LinuxTabs> createState() => _LinuxTabsState();
}

class _LinuxTabsState extends ConsumerState<LinuxTabs> {
  final _scroll = ScrollController();
  final _view = GlobalKey();

  /// Tabs by their id, because where they stand changes all the time.
  int? _hover;
  int? _drag;

  /// The dropped tab is still sliding to its place.
  bool _settling = false;

  /// From the start of the row: the dragged tab, and the pointer in it.
  double _dragAt = 0;
  double _grab = 0;

  double _width = LinuxSizes.tabLeast;
  Object? _revealed;

  WindowTabs get _win => ref.read(windowTabsProvider.notifier);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Where [global] is in the row of tabs, from its start in reading order.
  double _along(Offset global) {
    final box = _view.currentContext!.findRenderObject()! as RenderBox;
    final x = box.globalToLocal(global).dx;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return (rtl ? box.size.width - x : x) +
        (_scroll.hasClients ? _scroll.offset : 0);
  }

  void _dragStart(int id, Offset global) {
    final at = ref.read(windowTabsProvider).tabs.indexWhere((t) => t.id == id);
    if (at < 0) return;
    setState(() {
      _drag = id;
      _grab = _along(global) - at * _width;
      _dragAt = at * _width;
    });
  }

  void _dragTo(Offset global) {
    final tabs = ref.read(windowTabsProvider).tabs;
    final from = tabs.indexWhere((t) => t.id == _drag);
    // Closed by a key while it was being dragged.
    if (from < 0) return _dragEnd();
    final last = tabs.length - 1;
    setState(() {
      _dragAt = (_along(global) - _grab).clamp(0.0, last * _width);
    });
    // Somewhat past the middle, or two tabs would flicker back and forth.
    const margin = 8;
    var to = from;
    while (to < last && _dragAt > (to + .5) * _width + margin) {
      to++;
    }
    while (to > 0 && _dragAt < (to - .5) * _width - margin) {
      to--;
    }
    if (to != from) _win.move(_drag!, to);
    _reveal(_dragAt);
  }

  void _dragEnd() {
    if (_drag == null) return;
    setState(() {
      _drag = null;
      _settling = true;
    });
  }

  /// Scrolls so that the tab that starts at [start] is in sight.
  void _reveal(double start) {
    if (!mounted || !_scroll.hasClients) return;
    final p = _scroll.position;
    final to = start < p.pixels
        ? start
        : start + _width > p.pixels + p.viewportDimension
        ? start + _width - p.viewportDimension
        : p.pixels;
    if (to == p.pixels) return;
    _scroll.jumpTo(to.clamp(0.0, p.maxScrollExtent));
  }

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_scroll.hasClients) return;
    final most = _scroll.position.maxScrollExtent;
    if (most <= 0) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      final by = e.scrollDelta.dy + e.scrollDelta.dx;
      _scroll.jumpTo((_scroll.offset + by).clamp(0.0, most));
    });
  }

  /// The folder that is open in the tab at [i], on its active side. Null for a
  /// console and for the page with all locations, which take no files.
  KitPlace? _placeOf(WindowTab tab, int i) {
    if (tab.kind == PaneKind.console) return null;
    final open = ref.read(paneProvider(tab.side).notifier).openTabs;
    final s = open.elementAtOrNull(i)?.view;
    final remote = s?.remote;
    if (s == null || remote == null) return null;
    return KitPlace(
      kind: KitPlaceKind.folder,
      remote: remote,
      path: s.openFolder,
      label: tab.label,
    );
  }

  Widget _tab(LinuxStyle s, WindowTabsState state, int i) {
    final tab = state.tabs[i];
    final front = i == state.current;
    final dragged = tab.id == _drag;
    final place = _placeOf(tab, i);
    bool filled(int j) =>
        j < 0 ||
        j >= state.tabs.length ||
        j == state.current ||
        state.tabs[j].id == _hover;
    return AnimatedPositionedDirectional(
      key: ValueKey(tab.id),
      duration: motionDuration(
        context,
        (_drag != null || _settling) && !dragged
            ? LinuxStyle.fade
            : Duration.zero,
      ),
      onEnd: () {
        if (_drag == null && _settling) setState(() => _settling = false);
      },
      start: dragged ? _dragAt : i * _width,
      top: 0,
      bottom: 0,
      width: _width,
      child: Center(
        child: Stack(
          children: [
            // Between two tabs without a ground of their own.
            if (!filled(i) && !filled(i + 1))
              PositionedDirectional(
                end: 0,
                top: LinuxSizes.stripInset,
                bottom: LinuxSizes.stripInset,
                width: 1,
                child: ColoredBox(color: s.color.groupLine),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: LinuxSizes.tabGap / 2,
              ),
              child: KitPlaceDropArea(
                place: place,
                holdFor: LinuxStyle.hoverOpen(
                  local: place?.remote.isLocal ?? true,
                ),
                onHold: front ? null : () => _win.select(tab.id),
                borderRadius: BorderRadius.circular(LinuxSizes.radius),
                highlight: s.color.dropFrame,
                label: LinuxDropLabel.new,
                child: _Tab(
                  tab: tab,
                  front: front,
                  hovered: tab.id == _hover,
                  onHover: (on) => setState(() {
                    if (on) {
                      _hover = tab.id;
                    } else if (_hover == tab.id) {
                      _hover = null;
                    }
                  }),
                  onStep: (by) => _step(state, i, by),
                  onDragStart: (at) => _dragStart(tab.id, at),
                  onDragUpdate: _dragTo,
                  onDragEnd: _dragEnd,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _step(WindowTabsState state, int from, int by) {
    final to = from + by;
    if (to >= 0 && to < state.tabs.length) _win.select(state.tabs[to].id);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(windowTabsProvider);
    final count = state.tabs.length;
    if (count < 2) return const SizedBox.shrink();
    final s = LinuxStyle.of(context);
    return Container(
      height: s.size.tabStrip,
      color: s.strip,
      padding: const EdgeInsets.symmetric(
        horizontal: LinuxSizes.tabInset - LinuxSizes.tabGap / 2,
      ),
      child: Opacity(
        opacity: s.windowActive || s.lines ? 1 : LinuxSizes.stripOff,
        child: LayoutBuilder(
          builder: (context, box) {
            _width = max(LinuxSizes.tabLeast, box.maxWidth / count);
            final shown = (state.tabs[state.current].id, count, _width);
            if (shown != _revealed && _drag == null) {
              _revealed = shown;
              final start = state.current * _width;
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _reveal(start),
              );
            }
            final front = state.tabs.indexWhere((t) => t.id == _drag);
            return Listener(
              key: _view,
              onPointerSignal: _wheel,
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                primary: false,
                child: SizedBox(
                  width: count * _width,
                  height: s.size.tabStrip,
                  child: Stack(
                    children: [
                      for (var i = 0; i < count; i++)
                        if (i != front) _tab(s, state, i),
                      // Over the ones it is dragged across.
                      if (front >= 0) _tab(s, state, front),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Tab extends ConsumerStatefulWidget {
  const _Tab({
    required this.tab,
    required this.front,
    required this.hovered,
    required this.onHover,
    required this.onStep,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });
  final WindowTab tab;
  final bool front;
  final bool hovered;
  final ValueChanged<bool> onHover;

  /// To the tab after this one, or before it.
  final ValueChanged<int> onStep;
  final ValueChanged<Offset> onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  ConsumerState<_Tab> createState() => _TabState();
}

class _TabState extends ConsumerState<_Tab> {
  bool _keys = false;

  void _select() => ref.read(windowTabsProvider.notifier).select(widget.tab.id);
  void _close() => ref.read(windowTabsProvider.notifier).close(widget.tab.id);

  void _menu(Offset at) => showLinuxMenu(
    context,
    LinuxMenu.tab,
    CommandScope(context, ref, clickedTab: widget.tab.id),
    at: at,
  );

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final on = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowRight:
        widget.onStep(on);
      case LogicalKeyboardKey.arrowLeft:
        widget.onStep(-on);
      case LogicalKeyboardKey.contextMenu:
        _menu(linuxPlaceOf(context).bottomLeft);
      case LogicalKeyboardKey.f10 when keys.isShiftPressed:
        _menu(linuxPlaceOf(context).bottomLeft);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final tab = widget.tab;
    final touch = s.size.input == LinuxInput.touch;
    final name = tab.front.isHome ? linuxPlaces : displayName(tab.label);
    final closes = widget.front || widget.hovered || _keys;
    return MouseRegion(
      onEnter: (_) => widget.onHover(true),
      onExit: (_) => widget.onHover(false),
      child: SizedBox(
        height: s.size.tab,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _key,
              child: Tooltip(
                message: [
                  for (final side in tab.sides)
                    side.isHome ? linuxPlaces : displayName(side.location),
                ].join('\n'),
                // The long press of a finger opens the menu.
                triggerMode: touch ? TooltipTriggerMode.manual : null,
                excludeFromSemantics: true,
                child: Semantics(
                  button: true,
                  selected: widget.front,
                  label: [
                    name,
                    if (tab.split) 'two sides',
                    if (tab.loading) 'loading',
                    if (tab.error != null) 'could not be listed',
                  ].join(', '),
                  excludeSemantics: true,
                  onTap: _select,
                  child: FocusableActionDetector(
                    onShowFocusHighlight: (on) => setState(() => _keys = on),
                    actions: {
                      ActivateIntent: CallbackAction<ActivateIntent>(
                        onInvoke: (_) => _select(),
                      ),
                    },
                    child: Listener(
                      // When it is pressed, so that a drag takes it along. A
                      // finger may only be moving the row.
                      onPointerDown: (e) {
                        if (e.buttons == kPrimaryButton &&
                            e.kind != PointerDeviceKind.touch) {
                          _select();
                        }
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        dragStartBehavior: DragStartBehavior.down,
                        supportedDevices: {
                          for (final d in PointerDeviceKind.values)
                            if (d != PointerDeviceKind.touch) d,
                        },
                        onTertiaryTapUp: (_) => _close(),
                        onSecondaryTapUp: (d) => _menu(d.globalPosition),
                        onHorizontalDragStart: (d) =>
                            widget.onDragStart(d.globalPosition),
                        onHorizontalDragUpdate: (d) =>
                            widget.onDragUpdate(d.globalPosition),
                        onHorizontalDragEnd: (_) => widget.onDragEnd(),
                        onHorizontalDragCancel: widget.onDragEnd,
                        child: GestureDetector(
                          excludeFromSemantics: true,
                          supportedDevices: const {PointerDeviceKind.touch},
                          onTap: _select,
                          onLongPressStart: (d) => _menu(d.globalPosition),
                          child: Container(
                            alignment: Alignment.center,
                            padding: EdgeInsets.symmetric(
                              horizontal: closes ? LinuxSizes.searchWidth : 8,
                            ),
                            decoration: BoxDecoration(
                              color: widget.front
                                  ? s.field
                                  : widget.hovered
                                  ? s.color.tabHover
                                  : s.strip,
                              borderRadius: BorderRadius.circular(
                                LinuxSizes.radius,
                              ),
                              border: s.lines && widget.front
                                  ? Border.all(color: s.color.text)
                                  : null,
                            ),
                            foregroundDecoration: linuxFrame(s, _keys),
                            // The tab says the whole place in its tooltip.
                            child: LayoutBuilder(
                              builder: (context, box) => Text(
                                linuxShortName(
                                  context,
                                  name,
                                  style: s.body,
                                  room: box.maxWidth,
                                  ofRemote: tab.location.endsWith(':'),
                                ),
                                maxLines: 1,
                                softWrap: false,
                                textAlign: TextAlign.center,
                                style: s.body,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (closes)
              PositionedDirectional(
                end: 0,
                top: 0,
                bottom: 0,
                // On top of the ground of the tab, for its own.
                child: Material(
                  type: MaterialType.transparency,
                  child: Center(
                    child: LinuxButton(
                      glyph: Glyph.close,
                      label: 'Close tab',
                      tooltip: 'Close ${displayName(name)}',
                      iconSize: 12,
                      width: LinuxSizes.searchWidth,
                      onPressed: _close,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

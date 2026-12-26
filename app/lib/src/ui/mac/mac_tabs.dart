import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../layout_kit/places.dart';
import '../layout_kit/text_size.dart';
import '../theme/motion.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_item.dart' show MacName;
import 'mac_menus.dart';
import 'mac_place_drop.dart';
import 'mac_region.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart' show macHomeName;

/// The tabs of the window, all equally wide. Nothing while there is only one.
class MacTabs extends ConsumerStatefulWidget {
  const MacTabs({super.key});

  @override
  ConsumerState<MacTabs> createState() => _MacTabsState();
}

class _MacTabsState extends ConsumerState<MacTabs> {
  final _scroll = ScrollController();
  final _track = GlobalKey();

  /// The tab that is being dragged, by id, and where in it it was taken.
  int? _drag;
  double _grab = 0;
  double _at = 0;
  double _width = 0;
  double _room = 0;
  Object? _revealed;

  /// Below this they scroll.
  static const double _least = 96;

  WindowTabs get _tabs => ref.read(windowTabsProvider.notifier);
  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The folder of tab [i], also of one behind that was never shown. Files that
  /// are dropped on the tab go there.
  KitPlace? _placeOf(WindowTabsState all, int i) {
    final tab = all.tabs[i];
    if (tab.kind == PaneKind.console) return null;
    final pane = paneProvider(tab.side);
    final open = ref.read(pane.notifier).openTabs;
    if (i >= open.length) return null;
    final s = i == all.current ? ref.read(pane) : open[i].view;
    final remote = s.remote;
    return remote == null
        ? null
        : KitPlace(
            kind: KitPlaceKind.folder,
            remote: remote,
            path: s.openFolder,
            label: '',
          );
  }

  void _follow(Offset global) {
    final box = _track.currentContext?.findRenderObject();
    if (box is! RenderBox || _drag == null) return;
    final x = box.globalToLocal(global).dx;
    final tabs = ref.read(windowTabsProvider).tabs;
    final from = tabs.indexWhere((t) => t.id == _drag);
    // Closed by a key while it was being dragged.
    if (from < 0) return setState(() => _drag = null);
    final last = tabs.length - 1;
    setState(
      () => _at = ((_rtl ? box.size.width - x : x) - _grab).clamp(
        0,
        last * _width,
      ),
    );
    // A little past the middle, so that two tabs do not flicker.
    var to = from;
    while (to < last && _at > (to + .5) * _width + 8) {
      to++;
    }
    while (to > 0 && _at < (to - .5) * _width - 8) {
      to--;
    }
    if (to != from) _tabs.move(_drag!, to);
  }

  void _reveal(int current) {
    if (!mounted || !_scroll.hasClients) return;
    final start = current * _width;
    final to = start < _scroll.offset
        ? start
        : max(_scroll.offset, start + _width - _room);
    if (to != _scroll.offset) {
      _scroll.jumpTo(to.clamp(0, _scroll.position.maxScrollExtent));
    }
  }

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_scroll.hasClients) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      _scroll.jumpTo(
        (_scroll.offset + e.scrollDelta.dy + e.scrollDelta.dx).clamp(
          0,
          _scroll.position.maxScrollExtent,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(windowTabsProvider);
    // For [_placeOf]: in columns the folder of a tab changes without the tab.
    ref.watch(
      paneProvider(
        ref.watch(activePaneProvider),
      ).select((s) => (s.remote, s.openFolder)),
    );
    final count = all.tabs.length;
    if (count < 2) return const SizedBox.shrink();
    final s = MacStyle.of(context);
    final height = s.size.tabTrack;
    return Padding(
      padding: const EdgeInsets.all(MacSizes.toolbarGap / 2),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: height,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: s.tabTrack,
                borderRadius: BorderRadius.circular(height / 2),
              ),
              child: LayoutBuilder(
                builder: (context, box) {
                  _room = box.maxWidth;
                  _width = max(_least * textScaleOf(context), _room / count);
                  final shown = (all.tabs[all.current].id, count, _width);
                  if (shown != _revealed) {
                    _revealed = shown;
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => _reveal(all.current),
                    );
                  }
                  return Listener(
                    onPointerSignal: _wheel,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        key: _track,
                        width: count * _width,
                        height: height,
                        child: Stack(
                          children: [
                            // The dragged one goes over the others.
                            for (var i = 0; i < count; i++)
                              if (all.tabs[i].id != _drag) _tab(s, all, i),
                            for (var i = 0; i < count; i++)
                              if (all.tabs[i].id == _drag) _tab(s, all, i),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: MacSizes.toolbarGap / 2),
          MacCommandButton(AppCommands.newTab, glyph: Glyph.add),
        ],
      ),
    );
  }

  Widget _tab(MacStyle s, WindowTabsState all, int i) {
    final tab = all.tabs[i];
    final dragged = tab.id == _drag;
    final corner = BorderRadius.circular(s.size.tabTrack / 2);
    // No line beside the one in front, which has an edge of its own.
    final line = i > 0 && i != all.current && i - 1 != all.current;
    return AnimatedPositionedDirectional(
      key: ValueKey(tab.id),
      duration: motionDuration(
        context,
        Duration(milliseconds: _drag == null || dragged ? 0 : 150),
      ),
      start: dragged ? _at : i * _width,
      top: 0,
      width: _width,
      height: s.size.tabTrack,
      child: MacPlaceDropArea(
        place: _placeOf(all, i),
        borderRadius: corner,
        onHold: () {
          // The keyboard stays where it is while files are being dragged.
          ref.read(macKeepsKeyboardProvider.notifier).state = true;
          _tabs.select(tab.id);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ref.read(macKeepsKeyboardProvider.notifier).state = false;
          });
        },
        child: _Tab(
          tab: tab,
          front: i == all.current,
          line: line && !dragged,
          onSelect: () => _tabs.select(tab.id),
          onClose: () => _tabs.close(tab.id),
          onDragStart: (d) {
            _tabs.select(tab.id);
            _drag = tab.id;
            _grab = _rtl ? _width - d.localPosition.dx : d.localPosition.dx;
            _follow(d.globalPosition);
          },
          onDragUpdate: (d) => _follow(d.globalPosition),
          onDragEnd: () {
            if (_drag != null) setState(() => _drag = null);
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
    required this.line,
    required this.onSelect,
    required this.onClose,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });
  final WindowTab tab;
  final bool front;

  /// Between it and the one before.
  final bool line;
  final VoidCallback onSelect;
  final VoidCallback onClose;
  final GestureDragStartCallback onDragStart;
  final GestureDragUpdateCallback onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  ConsumerState<_Tab> createState() => _TabState();
}

class _TabState extends ConsumerState<_Tab> {
  bool _hover = false;
  bool _ring = false;

  void _menu(Offset at) => unawaited(
    showMacMenu(
      context,
      MacMenu.tab,
      CommandScope(context, ref, clickedTab: widget.tab.id),
      at: at,
    ),
  );

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || !macIsMenuKey(e)) return KeyEventResult.ignored;
    final box = context.findRenderObject()! as RenderBox;
    _menu(box.localToGlobal(Offset(12, box.size.height)));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final tab = widget.tab;
    final front = widget.front;
    final home = macHomeName(ref);
    final label = tab.front.isHome ? home : displayName(tab.label);
    final touch = s.size.input != MacInput.mouse;
    final close = s.size.tabPill - 4;
    final closes = _hover || _ring || touch && front;
    final pill = Container(
      margin: EdgeInsets.all((s.size.tabTrack - s.size.tabPill) / 2),
      decoration: ShapeDecoration(
        color: front
            ? s.tabPill
            : _hover
            ? s.selectedView.withValues(alpha: .5)
            : null,
        shape: StadiumBorder(
          side: _ring
              ? BorderSide(color: s.accent, width: MacSizes.ring)
              : BorderSide.none,
        ),
      ),
      // The name stays in the middle of the tab, whatever is beside it.
      padding: EdgeInsets.symmetric(horizontal: close + 6),
      alignment: Alignment.center,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tab.error != null) ...[
            MacIcon(Glyph.warning, size: 12, color: s.app.error),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: MacName(
              label,
              style: s.text(
                11,
                color: front ? s.sidebarSelectedText : s.barText,
                weight: FontWeight.w500,
              ),
            ),
          ),
          if (tab.split) ...[
            const SizedBox(width: 4),
            MacIcon(Glyph.splitView, size: 12, color: s.barText),
          ],
        ],
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.line)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                width: 1,
                height: s.size.tabTrack / 2,
                color: s.barLine,
              ),
            ),
          Semantics(
            container: true,
            button: true,
            selected: front,
            label: [
              label,
              if (tab.split) 'two sides',
              if (tab.loading) 'loading',
              if (tab.error != null) 'could not be listed',
            ].join(', '),
            onTap: widget.onSelect,
            excludeSemantics: true,
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _key,
              child: FocusableActionDetector(
                onShowFocusHighlight: (on) => setState(() => _ring = on),
                actions: {
                  ActivateIntent: CallbackAction<ActivateIntent>(
                    onInvoke: (_) => widget.onSelect(),
                  ),
                },
                child: Tooltip(
                  message: [
                    for (final side in tab.sides)
                      side.isHome ? home : displayName(side.location),
                  ].join('\n'),
                  excludeFromSemantics: true,
                  waitDuration: const Duration(milliseconds: 700),
                  triggerMode: TooltipTriggerMode.manual,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onSelect,
                    onTertiaryTapUp: (_) => widget.onClose(),
                    onSecondaryTapUp: (d) => _menu(d.globalPosition),
                    onLongPressStart: touch
                        ? (d) => _menu(d.globalPosition)
                        : null,
                    child: RawGestureDetector(
                      // Only for a mouse: fingers scroll the tabs.
                      gestures: {
                        HorizontalDragGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              HorizontalDragGestureRecognizer
                            >(
                              () => HorizontalDragGestureRecognizer(
                                supportedDevices: const {
                                  PointerDeviceKind.mouse,
                                  PointerDeviceKind.trackpad,
                                },
                              ),
                              (r) => r
                                ..dragStartBehavior = DragStartBehavior.down
                                ..onStart = widget.onDragStart
                                ..onUpdate = widget.onDragUpdate
                                ..onEnd = ((_) => widget.onDragEnd())
                                ..onCancel = widget.onDragEnd,
                            ),
                      },
                      child: pill,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (closes)
            PositionedDirectional(
              start: (s.size.tabTrack - close) / 2,
              top: 0,
              bottom: 0,
              child: Center(
                child: MacToolbarButton(
                  glyph: Glyph.close,
                  label: 'Close tab',
                  size: close,
                  onPressed: widget.onClose,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

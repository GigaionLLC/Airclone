/// The menu of every layout, in the look it is given: submenus, a mouse that may cut corners on
/// its way to one, the whole keyboard, and rows that say why they are off.
library;

import 'dart:async';
import 'dart:math';
import 'dart:ui' show FlutterView;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../touch.dart';
import 'back.dart';
import 'menu_panel.dart';
import 'touch.dart';

export 'menu_panel.dart'
    show KitMenuEntry, KitMenuItem, KitMenuSeparator, KitMenuStyle;

/// Opens a menu at a point of the screen, such as the pointer. [strip] is the
/// row of labelled icon buttons on top. Completes when the menu has closed and
/// what was chosen has been started.
///
/// [style] is asked for on every build of the menu, with a context inside it.
/// [touch]: fingers are what the window is used with, so a press beside the menu
/// only closes it.
Future<void> showKitMenu(
  BuildContext context,
  Offset globalPosition,
  List<KitMenuEntry> items, {
  required KitMenuStyle Function(BuildContext context) style,
  List<KitMenuItem> strip = const [],
  bool touch = false,
}) => _show(
  context,
  globalPosition & Size.zero,
  KitMenuSide.point,
  items,
  strip,
  style,
  touch,
);

/// Opens a menu under a button: [button] is its place on the screen.
Future<void> showKitMenuBelow(
  BuildContext context,
  Rect button,
  List<KitMenuEntry> items, {
  required KitMenuStyle Function(BuildContext context) style,
  List<KitMenuItem> strip = const [],
  bool touch = false,
}) => _show(context, button, KitMenuSide.below, items, strip, style, touch);

const _hoverDelay = Duration(milliseconds: 400);

void Function()? _closeOpenMenu;

Future<void> _show(
  BuildContext context,
  Rect anchor,
  KitMenuSide side,
  List<KitMenuEntry> items,
  List<KitMenuItem> strip,
  KitMenuStyle Function(BuildContext context) style,
  bool touch,
) async {
  _closeOpenMenu?.call();
  if (items.isEmpty && strip.isEmpty) return;
  final overlay = Overlay.of(context, rootOverlay: true);
  final box = overlay.context.findRenderObject()! as RenderBox;
  final before = FocusManager.instance.primaryFocus;
  // Opened with a key: start on the first row. With the mouse: on none.
  final byKeyboard = HardwareKeyboard.instance.logicalKeysPressed.any(
    {
      LogicalKeyboardKey.contextMenu,
      LogicalKeyboardKey.f10,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.numpadEnter,
      LogicalKeyboardKey.space,
    }.contains,
  );
  final done = Completer<VoidCallback?>();
  var removed = false;
  late final OverlayEntry entry;
  void close([VoidCallback? action]) {
    if (done.isCompleted) return;
    _closeOpenMenu = null;
    KitFloats.instance.remove(close);
    removed = true;
    entry.remove();
    if (before?.context?.mounted ?? false) before!.requestFocus();
    done.complete(action);
  }

  entry = OverlayEntry(
    builder: (_) => _MenuHost(
      anchor: box.globalToLocal(anchor.topLeft) & anchor.size,
      window: box.size,
      side: side,
      items: items,
      strip: strip,
      style: style,
      touch: touch,
      byKeyboard: byKeyboard,
      close: close,
      // The whole app went away with the menu open.
      gone: () {
        if (done.isCompleted) return;
        _closeOpenMenu = null;
        KitFloats.instance.remove(close);
        done.complete(null);
      },
    ),
  );
  overlay.insert(entry);
  _closeOpenMenu = close;
  KitFloats.instance.add(close);
  final action = await done.future;
  if (!removed) entry.remove();
  entry.dispose();
  action?.call();
}

class _MenuHost extends StatefulWidget {
  const _MenuHost({
    required this.anchor,
    required this.window,
    required this.side,
    required this.items,
    required this.strip,
    required this.style,
    required this.touch,
    required this.byKeyboard,
    required this.close,
    required this.gone,
  });

  final Rect anchor;
  final Size window;
  final KitMenuSide side;
  final List<KitMenuEntry> items;
  final List<KitMenuItem> strip;
  final KitMenuStyle Function(BuildContext context) style;
  final bool touch;
  final bool byKeyboard;
  final void Function([VoidCallback? action]) close;
  final VoidCallback gone;

  @override
  State<_MenuHost> createState() => _MenuHostState();
}

class _MenuHostState extends State<_MenuHost> with WidgetsBindingObserver {
  final _focus = FocusNode(debugLabel: 'menu');
  late final List<KitMenuLevel> _levels = [
    KitMenuLevel(
      anchor: widget.anchor,
      side: widget.side,
      items: widget.items,
      strip: widget.strip,
    ),
  ];

  /// The level the keyboard acts on.
  int _active = 0;
  Offset? _pointer;
  Timer? _timer;
  (int, int)? _timerRow;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.byKeyboard) _levels[0].cursor = _levels[0].firstRow;
    _focus.requestFocus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _focus.dispose();
    widget.gone();
    super.dispose();
  }

  /// The window the menu was placed in, and the keyboard over its lower edge.
  FlutterView? _view;
  Size _size = Size.zero;
  double _ratio = 1;
  double _keyboard = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_view != null) return;
    final view = _view = View.of(context);
    _size = view.physicalSize;
    _ratio = view.devicePixelRatio;
    _keyboard = view.viewInsets.bottom;
  }

  /// The place of the menu is only right for the window it opened in. A tablet
  /// also tells of things that leave the window alone, some right after a tap:
  /// the bars of the system, the edges to keep free, a keyboard that goes away.
  @override
  void didChangeMetrics() {
    final view = _view!;
    if (view.physicalSize != _size || view.devicePixelRatio != _ratio) {
      return widget.close();
    }
    final before = _keyboard;
    _keyboard = view.viewInsets.bottom;
    if (_keyboard > before && _isBehindKeyboard()) widget.close();
  }

  bool _isBehindKeyboard() {
    final top = (_size.height - _keyboard) / _ratio;
    return _levels.any((level) {
      final box = level.panelKey.currentContext?.findRenderObject();
      return box is RenderBox &&
          box.hasSize &&
          box.localToGlobal(Offset(0, box.size.height)).dy > top;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) widget.close();
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timerRow = null;
  }

  Rect _rectOf(GlobalKey key) {
    final box = key.currentContext!.findRenderObject()! as RenderBox;
    final own = context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset.zero, ancestor: own) & box.size;
  }

  void _closeBelow(int level) => _levels.length = level + 1;

  /// Whether a submenu stands where its menu was. Only the last level is then on
  /// the screen.
  late final bool _inPlace = widget.style(context).submenusInPlace;

  void _activate(int level, int i, {bool byKeyboard = false}) {
    final item = _levels[level].item(i);
    if (item == null || !item.enabled) return;
    if (item.isBack) {
      _back(byKeyboard: byKeyboard);
    } else if (item.children != null) {
      setState(() => _openSubmenu(level, i, byKeyboard: byKeyboard));
    } else {
      widget.close(item.onSelected);
    }
  }

  /// Back to the menu this submenu belongs to.
  void _back({bool byKeyboard = false}) {
    _cancelTimer();
    setState(() {
      _closeBelow(_levels.length - 2);
      _active = min(_active, _levels.length - 1);
      // It opens under a resting mouse, which highlights nothing by itself.
      if (_inPlace && !byKeyboard) _levels[_active].cursor = null;
    });
  }

  void _openSubmenu(int level, int i, {bool byKeyboard = false}) {
    _cancelTimer();
    final parent = _levels[level]..cursor = i;
    if (_inPlace) {
      final item = parent.item(i)!;
      _levels.add(
        KitMenuLevel(
          anchor: parent.anchor,
          side: parent.side,
          items: [
            KitMenuItem.back(item.label),
            const KitMenuSeparator(),
            ...item.children!(),
          ],
          owner: i,
        ),
      );
      _active = _levels.length - 1;
      if (byKeyboard) {
        final rows = _levels[_active].usable;
        // Past the way back.
        _levels[_active].cursor = rows.length > 1 ? rows[1] : rows.first;
      }
      return;
    }
    if (_levels.length <= level + 1 || _levels[level + 1].owner != i) {
      _closeBelow(level);
      final row = _rectOf(parent.rowKeys[i]);
      final panel = _rectOf(parent.panelKey);
      _levels.add(
        KitMenuLevel(
          anchor: Rect.fromLTRB(panel.left, row.top, panel.right, row.bottom),
          side: KitMenuSide.beside,
          items: parent.item(i)!.children!(),
          owner: i,
        ),
      );
    }
    _active = level;
    if (byKeyboard) {
      _active = level + 1;
      _levels[_active].cursor = _levels[_active].firstRow;
    }
  }

  // Mouse. Only real pointer movement counts, so a menu that opens or scrolls
  // under a resting pointer does not steal the highlight from the keyboard.

  void _hover(int level, int i, Offset globalPosition) {
    final own = context.findRenderObject()! as RenderBox;
    final at = own.globalToLocal(globalPosition);
    final from = _pointer;
    _pointer = at;
    for (var k = 0; k < level; k++) {
      _levels[k].cursor = _levels[k + 1].owner;
    }
    final here = _levels[level];
    final open = level + 1 < _levels.length ? _levels[level + 1] : null;
    if (open?.owner == i) {
      _cancelTimer();
      setState(() {
        here.cursor = i;
        _active = level;
      });
      return;
    }
    final aiming =
        open != null &&
        from != null &&
        _headsFor(_rectOf(open.panelKey), from, at);
    if (!aiming && (_active != level || here.cursor != i)) {
      setState(() {
        here.cursor = here.canUse(i) ? i : null;
        _active = level;
      });
    }
    if (_timerRow == (level, i) && !aiming) return;
    _cancelTimer();
    if (_inPlace) return;
    if (open == null && here.item(i)?.children == null) return;
    _timerRow = (level, i);
    _timer = Timer(_hoverDelay, () {
      setState(() {
        _closeBelow(level);
        _active = level;
        here.cursor = here.canUse(i) ? i : null;
        if (here.canUse(i) && here.item(i)!.children != null) {
          _openSubmenu(level, i);
        }
      });
    });
  }

  void _leave(int level, int i) {
    if (_timerRow == (level, i)) _cancelTimer();
    if (level >= _levels.length || _levels[level].cursor != i) return;
    final open = level + 1 < _levels.length && _levels[level + 1].owner == i;
    if (!open) setState(() => _levels[level].cursor = null);
  }

  /// Whether a move from [a] to [p] is on its way to [target]: inside the
  /// triangle between the old point and the near edge of the submenu.
  static bool _headsFor(Rect target, Offset a, Offset p) {
    final x = target.center.dx > a.dx ? target.left : target.right;
    final b = Offset(x, target.top - kKitMenuEdge);
    final c = Offset(x, target.bottom + kKitMenuEdge);
    double cross(Offset u, Offset v) =>
        (v.dx - u.dx) * (p.dy - u.dy) - (v.dy - u.dy) * (p.dx - u.dx);
    final sides = [cross(a, b), cross(b, c), cross(c, a)];
    return a != p && (sides.every((s) => s >= 0) || sides.every((s) => s <= 0));
  }

  // Keyboard.

  void _moveTo(int? i) {
    if (i == null) return;
    _cancelTimer();
    final level = _levels[_active];
    setState(() {
      _closeBelow(_active);
      level.cursor = i;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = level.rowKeys[i].currentContext;
      if (row == null || i < level.stripCount) return;
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(row, alignmentPolicy: policy);
      }
    });
  }

  void _step(List<int> among, int by) {
    if (among.isEmpty) return;
    final at = among.indexOf(_levels[_active].cursor ?? -1);
    _moveTo(
      at < 0
          ? (by > 0 ? among.first : among.last)
          : among[(at + by) % among.length],
    );
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    // The Back of the system is a key too, which it does not act on when told
    // that the key was used here.
    if (e.logicalKey == LogicalKeyboardKey.goBack) {
      return KeyEventResult.ignored;
    }
    // The menu is modal for the keyboard: nothing leaks to what is behind it.
    if (e is KeyUpEvent) return KeyEventResult.handled;
    final level = _levels[_active];
    final cursor = level.cursor;
    final inStrip = cursor != null && cursor < level.stripCount;
    final usable = level.usable;
    final strip = [...usable.where((i) => i < level.stripCount)];
    final list = [...usable.where((i) => i >= level.stripCount)];
    // For Up and Down the strip counts as one row.
    final column = [
      if (inStrip) cursor else if (strip.isNotEmpty) strip.first,
      ...list,
    ];
    final key = e.logicalKey;
    switch (key) {
      case LogicalKeyboardKey.arrowDown:
        // With nothing highlighted yet, start in the list.
        _step(cursor == null && list.isNotEmpty ? list : column, 1);
      case LogicalKeyboardKey.arrowUp:
        _step(column, -1);
      case LogicalKeyboardKey.home:
        _moveTo(column.firstOrNull);
      case LogicalKeyboardKey.end:
        _moveTo(column.lastOrNull);
      case LogicalKeyboardKey.tab:
        _step(usable, HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
      case LogicalKeyboardKey.arrowRight when inStrip:
        _step(strip, 1);
      case LogicalKeyboardKey.arrowLeft when inStrip:
        _step(strip, -1);
      case LogicalKeyboardKey.arrowRight:
        if (cursor != null && level.item(cursor)?.children != null) {
          _activate(_active, cursor, byKeyboard: true);
        }
      case LogicalKeyboardKey.arrowLeft when _levels.length > 1:
      case LogicalKeyboardKey.escape when _levels.length > 1:
        _back(byKeyboard: true);
      case LogicalKeyboardKey.escape:
        widget.close();
      case LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.numpadEnter ||
          LogicalKeyboardKey.space:
        // Not on repeat: the key that opened the menu may still be down.
        if (cursor != null && e is KeyDownEvent) {
          _activate(_active, cursor, byKeyboard: true);
        }
      default:
        final letter = key.keyLabel.toLowerCase();
        if (letter.length != 1) break;
        final hits = [
          ...usable.where(
            (i) => level.item(i)!.label.toLowerCase().startsWith(letter),
          ),
        ];
        final next = hits.where((i) => i > (cursor ?? -1)).firstOrNull;
        _moveTo(next ?? hits.firstOrNull);
    }
    return KeyEventResult.handled;
  }

  /// A finger that went down outside. It closes the menu when it is lifted: one
  /// that comes in from the edge of the screen turns into the Back of the
  /// system, which would find no menu any more and do something else as well.
  int? _finger;

  void _outside(PointerDownEvent e) {
    final fingers = widget.touch || isTouchPrimary;
    if (!fingers || !touchesScreen(e.kind)) return widget.close();
    _finger = e.pointer;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    onKeyEvent: _onKey,
    child: Stack(
      children: [
        // Sees a press outside, closes, and lets the press through, so one
        // click both closes the menu and acts on what was clicked. Not under
        // fingers, which cannot help touching something.
        Positioned.fill(
          child: Listener(
            behavior: widget.touch
                ? HitTestBehavior.opaque
                : HitTestBehavior.translucent,
            onPointerDown: _outside,
            onPointerUp: (e) => e.pointer == _finger ? widget.close() : null,
            onPointerCancel: (_) => _finger = null,
            onPointerSignal: (_) => widget.close(),
          ),
        ),
        for (final (n, level) in _levels.indexed)
          if (!_inPlace || n == _levels.length - 1)
            Positioned.fill(
              key: ValueKey(level),
              child: KitMenuPanel(
                level: level,
                style: widget.style(context),
                window: widget.window,
                active: n == _active,
                openRow: n + 1 < _levels.length ? _levels[n + 1].owner : null,
                onHover: (i, at) => _hover(n, i, at),
                onLeave: (i) => _leave(n, i),
                onActivate: (i) => _activate(n, i),
              ),
            ),
      ],
    ),
  );
}

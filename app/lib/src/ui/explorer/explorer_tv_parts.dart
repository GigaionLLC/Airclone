/// What everything in the television form is made of: one thing to stand on with
/// a remote control, the keys it hears, and never losing the place.
///
/// The ring around whatever has the focus is not drawn here. `TvFocusOverlay`
/// draws one for the whole app, dialogs too; a second one would only compete.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'explorer_nav_pane_label.dart';
import 'explorer_style.dart';

/// Letters for someone on a couch. Nothing on a television is smaller than
/// [small].
abstract final class ExplorerTvText {
  static const title = 24.0;
  static const name = 17.0;
  static const small = 14.0;

  static TextStyle of(
    ExplorerStyle s,
    double size, {
    bool strong = false,
    bool muted = false,
  }) => TextStyle(
    fontSize: size,
    fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
    color: muted ? s.c.textMuted : s.c.text,
  );
}

/// The height of something that is [base] high at the normal text size and has
/// [lines] lines of text in it.
double explorerTvHeight(BuildContext context, double base, {int lines = 1}) {
  final more = MediaQuery.textScalerOf(context).scale(ExplorerTvText.name);
  return base + max(0, more - ExplorerTvText.name) * 1.35 * lines;
}

/// A row, tile or button. OK opens it when the key comes up; holding OK, or the
/// Menu key, opens its menu.
///
/// On the way up, because whatever opens takes the focus: a key that is still
/// down would go on repeating there and press the first button of a question.
class ExplorerTvItem extends StatefulWidget {
  const ExplorerTvItem({
    super.key,
    required this.label,
    required this.onOpen,
    required this.child,
    this.onMenu,
    this.menuOnRight = false,
    this.onPlay,
    this.focusNode,
    this.onFocus,
    this.autofocus = false,
    this.selected = false,
    this.padding = const EdgeInsets.symmetric(horizontal: Space.x3),
  });

  /// For a screen reader.
  final String label;
  final VoidCallback onOpen;
  final VoidCallback? onMenu;

  /// Right opens the menu too, for a row with nothing beside it.
  final bool menuOnRight;

  /// The Play key.
  final VoidCallback? onPlay;
  final FocusNode? focusNode;
  final VoidCallback? onFocus;
  final bool autofocus;
  final bool selected;
  final EdgeInsets padding;
  final Widget child;

  /// How long OK is held for the menu.
  static const hold = Duration(milliseconds: 500);

  @override
  State<ExplorerTvItem> createState() => _ExplorerTvItemState();
}

class _ExplorerTvItemState extends State<ExplorerTvItem> {
  bool _focused = false;
  bool _pressed = false;
  Timer? _hold;

  static final _ok = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.gameButtonA,
  };
  static final _play = {
    LogicalKeyboardKey.mediaPlay,
    LogicalKeyboardKey.mediaPlayPause,
  };

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  void _release() {
    _hold?.cancel();
    _pressed = false;
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (_ok.contains(e.logicalKey)) {
      // A release or a repeat without a press began somewhere else.
      if (e is KeyDownEvent) {
        _release();
        _pressed = true;
        if (widget.onMenu != null) {
          _hold = Timer(ExplorerTvItem.hold, () {
            _release();
            widget.onMenu?.call();
          });
        }
      } else if (e is KeyUpEvent && _pressed) {
        _release();
        widget.onOpen();
      }
      return KeyEventResult.handled;
    }
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    final run = _play.contains(key)
        ? widget.onPlay
        : key == LogicalKeyboardKey.contextMenu ||
              key == LogicalKeyboardKey.arrowRight && widget.menuOnRight
        ? widget.onMenu
        : null;
    run?.call();
    return run == null ? KeyEventResult.ignored : KeyEventResult.handled;
  }

  void _focusChanged(bool has) {
    if (!has) _release();
    setState(() => _focused = has);
    if (!has) return;
    widget.onFocus?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focused) explorerTvReveal(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return Semantics(
      container: true,
      button: true,
      selected: widget.selected,
      label: widget.label,
      onTap: widget.onOpen,
      onLongPress: widget.onMenu,
      child: Focus(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        onKeyEvent: _key,
        onFocusChange: _focusChanged,
        child: GestureDetector(
          // Some remotes move a pointer.
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: widget.onOpen,
          onLongPress: widget.onMenu,
          onSecondaryTap: widget.onMenu,
          child: AnimatedContainer(
            duration: motionDuration(context, const Duration(milliseconds: 83)),
            padding: widget.padding,
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.md),
              color: widget.selected
                  ? s.itemSelected
                  : _focused
                  ? s.itemHover
                  : s.itemHover.withValues(alpha: 0),
            ),
            child: ExcludeSemantics(child: widget.child),
          ),
        ),
      ),
    );
  }
}

/// Scrolls just enough to show all of [context]'s widget.
void explorerTvReveal(BuildContext context) {
  for (final policy in const [
    ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ScrollPositionAlignmentPolicy.keepVisibleAtStart,
  ]) {
    Scrollable.ensureVisible(context, alignmentPolicy: policy);
  }
}

/// Up and Down among the things in [scope]: to the nearest line, and on it to
/// what is nearest. By itself Flutter prefers what is straight below, however
/// far, and so passes over a line that is shorter. False for other keys.
bool explorerTvLine(FocusScopeNode scope, LogicalKeyboardKey key) {
  final down = key == LogicalKeyboardKey.arrowDown;
  final at = FocusManager.instance.primaryFocus;
  if (!down && key != LogicalKeyboardKey.arrowUp || at == null) return false;
  if (at is FocusScopeNode) return false;
  final here = at.rect;
  double gap(FocusNode n) =>
      down ? n.rect.top - here.bottom : here.top - n.rect.bottom;
  double aside(FocusNode n) => (n.rect.center.dx - here.center.dx).abs();
  final ahead = [
    for (final n in scope.traversalDescendants)
      if (n != at && gap(n) > -4) n,
  ];
  if (ahead.isEmpty) {
    explorerTvScroll(down: down);
    return true;
  }
  final least = ahead.map(gap).reduce(min);
  final next = ahead
      .where((n) => gap(n) < least + 16)
      .reduce((a, b) => aside(b) < aside(a) ? b : a);
  next.requestFocus();
  if (next.context case final context?) explorerTvReveal(context);
  return true;
}

/// Scrolls the page of what has the focus on by a few lines, for words that have
/// nothing below or above them for the focus to go to.
void explorerTvScroll({required bool down}) {
  final context = FocusManager.instance.primaryFocus?.context;
  final p = context == null
      ? null
      : Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
  if (p == null) return;
  p.jumpTo(
    (p.pixels + (down ? 120 : -120)).clamp(
      p.minScrollExtent,
      p.maxScrollExtent,
    ),
  );
}

/// A button with its name on it: on a television nothing explains an icon.
class ExplorerTvButton extends StatelessWidget {
  const ExplorerTvButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.focusNode,
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: Space.x2),
      child: SizedBox(
        height: explorerTvHeight(context, 48),
        child: IntrinsicWidth(
          child: ExplorerTvItem(
            label: label,
            focusNode: focusNode,
            onOpen: onPressed,
            child: Row(
              children: [
                Icon(icon, size: 22, color: s.c.text),
                const SizedBox(width: Space.x2),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: ExplorerTvText.of(s, 15),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The top of every page: where it is, and its buttons.
class ExplorerTvHeader extends StatelessWidget {
  const ExplorerTvHeader({
    super.key,
    required this.title,
    this.detail,
    this.buttons = const [],
  });
  final String title;
  final String? detail;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.x3, 0, 0, Space.x2),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExplorerPlaceLabel(
                      title,
                      style: ExplorerTvText.of(
                        s,
                        ExplorerTvText.title,
                        strong: true,
                      ),
                    ),
                    if (detail case final detail?)
                      ExplorerPlaceLabel(
                        detail,
                        style: ExplorerTvText.of(
                          s,
                          ExplorerTvText.small,
                          muted: true,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Very large text: the buttons scroll sideways with the focus
            // rather than leave no room for the title.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .72),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: buttons),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Looks after the focus of a page, after every frame that changed the page and
/// after every move of the focus.
///
/// With no pointer, focus that is nowhere is a dead end: an arrow key asks what
/// is next to the thing that has it. That happens whenever that thing goes away:
/// a folder opens, a file is deleted, a question closes.
class ExplorerTvKeeper extends StatefulWidget {
  const ExplorerTvKeeper({super.key, required this.child, this.onCheck});

  /// [lost]: nothing in the page or around it has the focus. Without this the
  /// first thing on the page gets it.
  final void Function(bool lost)? onCheck;
  final Widget child;

  @override
  State<ExplorerTvKeeper> createState() => _ExplorerTvKeeperState();
}

class _ExplorerTvKeeperState extends State<ExplorerTvKeeper> {
  bool _waiting = false;

  /// Under a question or a menu the focus is not this page's to move.
  bool _inFront = true;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_later);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_later);
    super.dispose();
  }

  void _later() {
    if (_waiting) return;
    _waiting = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _waiting = false;
        if (mounted && _inFront) _check();
      })
      ..scheduleFrame();
  }

  void _check() {
    final scope = FocusScope.of(context, createDependency: false);
    final at = FocusManager.instance.primaryFocus;
    final lost =
        at == null ||
        at is FocusScopeNode && (at == scope || scope.ancestors.contains(at));
    if (widget.onCheck case final check?) return check(lost);
    if (lost) scope.nextFocus();
  }

  @override
  Widget build(BuildContext context) {
    _inFront = ModalRoute.isCurrentOf(context) ?? true;
    _later();
    return widget.child;
  }
}

/// Whether a remote control has been used since the form came on screen. Until
/// then the focus starts on the page, not on the rail.
class ExplorerTvFresh extends InheritedWidget {
  const ExplorerTvFresh({super.key, required this.fresh, required super.child});
  final bool Function() fresh;

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ExplorerTvFresh>()?.fresh() ??
      false;

  @override
  bool updateShouldNotify(ExplorerTvFresh old) => false;
}

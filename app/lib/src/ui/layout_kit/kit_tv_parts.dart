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

import '../../state/display_name.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'kit_tv_look.dart';

/// The height of something that is [base] high at the normal text size and has
/// [lines] lines of text in it.
double kitTvHeight(BuildContext context, double base, {int lines = 1}) {
  const letters = 17.0;
  final more = MediaQuery.textScalerOf(context).scale(letters) - letters;
  return base + max(0, more) * 1.35 * lines;
}

/// A row, tile or button. OK opens it when the key comes up; holding OK, or the
/// Menu key, opens its menu.
///
/// On the way up, because whatever opens takes the focus: a key that is still
/// down would go on repeating there and press the first button of a question.
class KitTvItem extends StatefulWidget {
  const KitTvItem({
    super.key,
    required this.label,
    required this.onOpen,
    required this.builder,
    this.subject,
    this.card = false,
    this.quiet = false,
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

  /// What is in it, in the colors for a focus or without.
  final Widget Function(KitTvLook s) builder;

  /// What [onOpen] acts on. When it becomes another while OK is down, because a
  /// listing came in late, that press does nothing: it was not for this one.
  final Object? subject;

  /// A tile of the start page, which a layout can draw as a card.
  final bool card;

  /// A picture, which keeps its colors: the focus shows only around and behind it.
  final bool quiet;

  /// How long OK is held for the menu.
  static const hold = Duration(milliseconds: 500);

  @override
  State<KitTvItem> createState() => _KitTvItemState();
}

class _KitTvItemState extends State<KitTvItem> {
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
  void didUpdateWidget(KitTvItem old) {
    super.didUpdateWidget(old);
    if (old.subject != widget.subject) _release();
  }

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
          _hold = Timer(KitTvItem.hold, () {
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
      if (mounted && _focused) kitTvReveal(context);
    });
  }

  Color _behind(KitTvLook s) {
    // Where one is stays marked, unless the focus has a strong color of its own.
    if (_focused && s.onFocus != null && !widget.quiet) return s.focus;
    if (widget.selected) return s.selected;
    if (_focused) return widget.quiet ? s.quietFocus : s.focus;
    return (widget.card ? s.card : null) ?? s.quietFocus.withValues(alpha: 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = KitTvLook.of(context);
    return Semantics(
      container: true,
      button: true,
      selected: widget.selected,
      label: displayName(widget.label),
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
              borderRadius: BorderRadius.circular(
                widget.card ? s.cardRadius : s.radius,
              ),
              color: _behind(s),
              border: widget.card && s.cardLine != null
                  ? Border.all(color: s.cardLine!)
                  : null,
              boxShadow: widget.card ? s.cardShadow : null,
            ),
            child: ExcludeSemantics(
              child: widget.builder(_focused && !widget.quiet ? s.focused : s),
            ),
          ),
        ),
      ),
    );
  }
}

/// Scrolls just enough to show all of [context]'s widget.
void kitTvReveal(BuildContext context) {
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
bool kitTvLine(FocusNode scope, LogicalKeyboardKey key) {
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
    kitTvScroll(down: down);
    return true;
  }
  final least = ahead.map(gap).reduce(min);
  final next = ahead
      .where((n) => gap(n) < least + 16)
      .reduce((a, b) => aside(b) < aside(a) ? b : a);
  next.requestFocus();
  if (next.context case final context?) kitTvReveal(context);
  return true;
}

/// Scrolls the page of what has the focus on by a few lines, for words that have
/// nothing below or above them for the focus to go to.
void kitTvScroll({required bool down}) {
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
class KitTvButton extends StatelessWidget {
  const KitTvButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.focusNode,
    this.shown,
  });
  final KitTvIcon icon;
  final String label;

  /// Instead of a [label] that is too long to show.
  final String? shown;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: Space.x2),
      child: SizedBox(
        height: kitTvHeight(context, 48),
        child: IntrinsicWidth(
          child: KitTvItem(
            subject: label,
            label: label,
            focusNode: focusNode,
            onOpen: onPressed,
            builder: (s) => Row(
              children: [
                KitTvTheme.of(context).icon(icon, size: 22, color: s.text),
                const SizedBox(width: Space.x2),
                Text(
                  shown ?? label,
                  maxLines: 1,
                  softWrap: false,
                  style: s.font(s.button),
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
class KitTvHeader extends StatelessWidget {
  const KitTvHeader({
    super.key,
    required this.title,
    this.detail,
    this.buttons = const [],
    this.sides,
  });
  final String title;
  final String? detail;
  final List<Widget> buttons;

  /// In a split, the row for its two sides. Beside the others there is no room
  /// for the name of a folder.
  final Widget? sides;

  @override
  Widget build(BuildContext context) {
    final s = KitTvLook.of(context);
    final top = Padding(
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
                    KitTvName(
                      displayName(title),
                      look: s,
                      style: s.font(s.title, strong: true),
                    ),
                    if (detail case final detail?)
                      KitTvName(
                        displayName(detail),
                        look: s,
                        style: s.font(s.small, muted: true),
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
    if (sides == null) return top;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [top, sides!],
    );
  }
}

/// Looks after the focus of a page, after every frame that changed the page and
/// after every move of the focus.
///
/// With no pointer, focus that is nowhere is a dead end: an arrow key asks what
/// is next to the thing that has it. That happens whenever that thing goes away:
/// a folder opens, a file is deleted, a question closes.
class KitTvKeeper extends StatefulWidget {
  const KitTvKeeper({super.key, required this.child, this.onCheck});

  /// [lost]: nothing in the page or around it has the focus. Without this the
  /// first thing on the page gets it.
  final void Function(bool lost)? onCheck;
  final Widget child;

  @override
  State<KitTvKeeper> createState() => _KitTvKeeperState();
}

class _KitTvKeeperState extends State<KitTvKeeper> {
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
class KitTvFresh extends InheritedWidget {
  const KitTvFresh({super.key, required this.fresh, required super.child});
  final bool Function() fresh;

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<KitTvFresh>()?.fresh() ?? false;

  @override
  bool updateShouldNotify(KitTvFresh old) => false;
}

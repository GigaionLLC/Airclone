/// The two sides of a split window, for every layout.
library;

import '../../state/display_name.dart';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/pane_layout.dart';
import '../../state/window_tabs.dart';
import '../commands/side_panes.dart';
import '../commands/split_commands.dart';
import '../theme/tokens.dart';
import 'drag.dart';
import 'place_drop.dart';
import 'places.dart';
import 'sides_fit.dart';
import 'text_size.dart';

/// What a layout gives [KitSides] of its own.
@immutable
class KitSidesLook {
  const KitSidesLook({
    required this.heights,
    required this.touch,
    required this.grip,
    required this.line,
    required this.accent,
    required this.note,
    required this.noteFill,
    required this.link,
    required this.dropLabel,
    this.notePadding = const EdgeInsets.symmetric(horizontal: Space.x3),
  });

  /// For the text as large as it is.
  final SideHeights heights;
  final bool touch;

  /// How wide the line between the sides is to the pointer.
  final double grip;
  final Color line;
  final Color accent;

  /// The sentence on a side that has nothing open yet, and what is pressed in
  /// it.
  final TextStyle note;
  final Color noteFill;
  final TextStyle link;
  final EdgeInsetsGeometry notePadding;

  /// What a drop on one of the two names would do.
  final Widget Function(KitDropTarget target) dropLabel;
}

/// Tells the [KitSides] below how wide the files can get when the panes beside
/// them give up what they can.
class KitSidesRoom extends InheritedWidget {
  const KitSidesRoom({super.key, required this.width, required super.child});
  final double width;

  /// Null where nothing beside the files can give up anything.
  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KitSidesRoom>()?.width;

  @override
  bool updateShouldNotify(KitSidesRoom old) => old.width != width;
}

/// Tells the [KitSides] below how high the files can get when the transfers
/// under them are closed.
class KitSidesFold extends InheritedWidget {
  const KitSidesFold({super.key, required this.height, required super.child});
  final double height;

  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KitSidesFold>()?.height;

  @override
  bool updateShouldNotify(KitSidesFold old) => old.height != height;
}

/// The least the files need with two sides, for the panes beside them.
double leastSplitWidth(BuildContext context, {required bool touch}) =>
    2 * leastSideWidth(touch: touch, textScale: textScaleOf(context)) +
    kSidesLine;

/// The head of a side: the name of its folder and the x that closes it. With
/// [onShow] it is one of two names above a single side, and shows its own.
typedef KitSideHead =
    Widget Function(BuildContext context, int pane, {VoidCallback? onShow});

/// What a side needs to know of the [KitSides] it is in.
class KitSideScope extends InheritedWidget {
  const KitSideScope({super.key, required this.fit, required super.child});

  /// How the two sides are shown, or null while there is one.
  final SidesFit? fit;

  static SidesFit? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KitSideScope>()?.fit;

  @override
  bool updateShouldNotify(KitSideScope old) => old.fit != fit;
}

/// One side, or two with a line between them that can be dragged: beside each
/// other, one above the other, or one at a time with both names on top,
/// whatever there is room for. It measures that itself and tells the commands.
///
/// The side that was there before stays the same widget when a split starts,
/// ends or turns, and with it the scroll position, the keyboard and a name that
/// is being typed.
class KitSides extends ConsumerStatefulWidget {
  const KitSides({
    super.key,
    required this.look,
    required this.head,
    required this.side,
    this.noted = true,
    this.orientation = PaneSplitOrientation.adaptive,
  });

  final KitSidesLook look;
  final KitSideHead head;

  /// What side [pane] shows below its head.
  final Widget Function(BuildContext context, int pane) side;

  /// The sentence stands under the head. Otherwise [side] has a [KitSideNote].
  final bool noted;

  /// What the user chose instead of the best fit.
  final PaneSplitOrientation orientation;

  @override
  ConsumerState<KitSides> createState() => _KitSidesState();
}

class _KitSidesState extends ConsumerState<KitSides> with _Measures {
  @override
  KitSidesLook get look => widget.look;

  @override
  Widget build(BuildContext context) {
    final split = !ref.watch(singlePaneProvider);
    final active = ref.watch(activePaneProvider);
    final ratio = ref.watch(paneSplitRatioProvider);
    return LayoutBuilder(
      builder: (context, box) {
        final area = box.biggest;
        var fit = _measure(context, area, split);
        final orientation = ref.watch(paneSplitOrientationProvider);
        if (split && !_typing && orientation != PaneSplitOrientation.adaptive) {
          fit = orientation == PaneSplitOrientation.sideBySide
              ? SidesFit.beside
              : SidesFit.stacked;
        }
        final both = split && fit.both;
        final across = fit == SidesFit.beside;
        final room = max(0.0, (across ? area.width : area.height) - kSidesLine);
        final first = both ? _first(context, room, ratio, across) : 0.0;
        final names = split && !both && !_typing;

        Widget at(int pane) {
          final side = _Side(
            pane: pane,
            split: split,
            look: widget.look,
            noted: widget.noted,
            head: both ? widget.head(context, pane) : null,
            child: widget.side(context, pane),
          );
          final from = !both || pane == 0 ? 0.0 : first + kSidesLine;
          final to = !both || pane == 1 ? 0.0 : room - first + kSidesLine;
          return PositionedDirectional(
            key: ValueKey(pane),
            start: across ? from : 0,
            end: across ? to : 0,
            top: across ? 0 : from,
            bottom: across ? 0 : to,
            child: side,
          );
        }

        final grip = widget.look.grip;
        final from = first - grip ~/ 2;
        return KitSideScope(
          fit: split ? fit : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (names)
                Row(
                  key: const ValueKey('names'),
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final pane in const [0, 1])
                      Expanded(
                        child: _Name(
                          pane: pane,
                          look: widget.look,
                          onShow: () =>
                              ref.read(activePaneProvider.notifier).state =
                                  pane,
                          head: widget.head,
                        ),
                      ),
                  ],
                ),
              Expanded(
                key: const ValueKey('sides'),
                child: Stack(
                  children: [
                    // One that is not shown is not built, or it would load its
                    // thumbnails.
                    if (both) ...[at(0), at(1)] else at(active),
                    if (both)
                      PositionedDirectional(
                        key: const ValueKey('grip'),
                        start: across ? from : 0,
                        end: across ? null : 0,
                        top: across ? 0 : from,
                        bottom: across ? 0 : null,
                        width: across ? grip : null,
                        height: across ? null : grip,
                        child: _Grip(
                          across: across,
                          room: room,
                          first: first,
                          look: widget.look,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Of [room] for the first side, so that each keeps what it needs.
  double _first(BuildContext context, double room, double ratio, bool across) {
    final scale = textScaleOf(context);
    final h = widget.look.heights;
    // One row is enough for a side that is made small by hand, but a console
    // keeps what the answer counted on.
    double least(bool console) => across
        ? leastSideWidth(touch: widget.look.touch, textScale: scale)
        : console
        ? leastSideHeight(h, console: true, textScale: scale)
        : h.head + h.titles + h.row;
    final a = least(_consoles.$1);
    final b = least(_consoles.$2);
    final wanted = room * clampSplitRatio(ratio);
    return a + b >= room
        ? room * a / (a + b)
        : wanted.clamp(a, room - b).toDouble();
  }
}

/// Finds out how two sides fit and tells the commands.
mixin _Measures<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  KitSidesLook get look;

  SidesFit? _fit;
  (SidesFit, bool, bool)? _told;

  /// Whether each side has a console below its files.
  (bool, bool) _consoles = (false, false);

  /// The keyboard on the screen leaves room for the side that is typed in, and
  /// not for the names of both.
  bool _typing = false;

  /// How two sides stand in [area]. While the keyboard is on the screen there is
  /// only the side that is typed in, unless both have room all the same.
  SidesFit _measure(BuildContext context, Size area, bool split) {
    final device = ref.watch(deviceFormProvider);
    bool console(int pane) =>
        ref.watch(paneProvider(pane).select((s) => s.consolePanel != null));
    final consoles = _consoles = (console(0), console(1));
    SidesFit fit(Size area, {SidesFit? last, double spare = 0}) => sidesFit(
      area: area,
      textScale: textScaleOf(context),
      touch: look.touch,
      tv: device == DeviceForm.tv,
      split: split,
      heights: look.heights,
      consoleA: consoles.$1,
      consoleB: consoles.$2,
      spareWidth: spare,
      last: last,
    );

    final now = fit(
      area,
      last: _fit,
      spare: max(0, (KitSidesRoom.maybeOf(context) ?? 0) - area.width),
    );
    _typing = look.touch && View.of(context).viewInsets.bottom > 0;
    if (_typing) {
      return now == SidesFit.beside || !split ? now : SidesFit.oneAtATime;
    }
    // A window that is not laid out yet is no measurement.
    if (area.isEmpty) return now;
    _fit = now;
    final window = MediaQuery.sizeOf(context);
    final turned = Size(
      window.height - (window.width - area.width),
      window.width - (window.height - area.height),
    );
    final whole = max(area.height, KitSidesFold.maybeOf(context) ?? 0);
    _tell(
      now,
      !now.splits && fit(turned).splits,
      !now.splits && fit(Size(area.width, whole)).splits,
    );
    return now;
  }

  void _tell(SidesFit fit, bool turned, bool folded) {
    if (_told == (fit, turned, folded)) return;
    _told = (fit, turned, folded);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _told == (fit, turned, folded)) {
        ref
            .read(sidePanesProvider.notifier)
            .fitSides(fit, turned: turned, folded: folded);
      }
    });
  }
}

/// Only measures, where a layout shows a single side in another way than a side
/// of a split. [top] is what a split has above it.
class KitSidesMeasure extends ConsumerStatefulWidget {
  const KitSidesMeasure({
    super.key,
    required this.look,
    required this.top,
    required this.child,
  });
  final KitSidesLook look;
  final double top;
  final Widget child;

  @override
  ConsumerState<KitSidesMeasure> createState() => _KitSidesMeasureState();
}

class _KitSidesMeasureState extends ConsumerState<KitSidesMeasure>
    with _Measures {
  @override
  KitSidesLook get look => widget.look;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final area = box.biggest;
      _measure(
        context,
        Size(area.width, max(0, area.height - widget.top)),
        false,
      );
      return widget.child;
    },
  );
}

/// One of the two names over a single side. Files can be dropped on it, and held
/// over it they show that side.
class _Name extends ConsumerWidget {
  const _Name({
    required this.pane,
    required this.look,
    required this.onShow,
    required this.head,
  });
  final int pane;
  final KitSidesLook look;
  final VoidCallback onShow;
  final KitSideHead head;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (remote, path) = ref.watch(
      paneProvider(pane).select((s) => (s.remote, s.openFolder)),
    );
    return KitPlaceDropArea(
      place: remote == null
          ? null
          : KitPlace(
              kind: KitPlaceKind.folder,
              remote: remote,
              path: path,
              label: '',
            ),
      onHold: ref.watch(activePaneProvider) == pane ? null : onShow,
      highlight: look.accent,
      label: look.dropLabel,
      child: head(context, pane, onShow: onShow),
    );
  }
}

/// One side: its head while there are two, the sentence while nothing is open in
/// it, and what it shows.
class _Side extends ConsumerWidget {
  const _Side({
    required this.pane,
    required this.split,
    required this.look,
    required this.noted,
    required this.head,
    required this.child,
  });
  final int pane;
  final bool split;
  final KitSidesLook look;
  final bool noted;
  final Widget? head;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final empty =
        split &&
        ref.watch(
          paneProvider(
            pane,
          ).select((s) => s.remote == null && !s.activeIsConsole),
        );
    // Commands act on the active side, so it is always the one that was pressed.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        final active = ref.read(activePaneProvider.notifier);
        if (split && active.state != pane) active.state = pane;
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?head,
          if (empty && noted) KitSideNote(pane: pane, look: look),
          Expanded(key: const ValueKey('content'), child: child),
        ],
      ),
    );
  }
}

/// "Choose what to show on this side", and the way back to the side that was
/// closed before.
class KitSideNote extends ConsumerWidget {
  const KitSideNote({super.key, required this.pane, required this.look});
  final int pane;
  final KitSidesLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aside = ref.watch(
      windowTabsProvider.select((w) {
        final tab = w.tabs.elementAtOrNull(w.current);
        // On the side it would go to.
        return tab != null && (tab.side == pane || !tab.sides[tab.side].isHome)
            ? tab.aside
            : null;
      }),
    );
    final name = aside == null
        ? null
        : aside.isHome
        ? 'the console'
        : '"${aside.label}"';
    return ColoredBox(
      color: look.noteFill,
      child: Padding(
        // The link has room of its own around it. In line with the sentence are
        // its words, also below it.
        padding: look.notePadding
            .subtract(const EdgeInsetsDirectional.only(start: _Link.around))
            .resolve(Directionality.of(context)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: scaledHeight(context, look.touch ? 40 : 32),
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            heightFactor: 1,
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _Link.around,
                    vertical: Space.x1,
                  ),
                  child: Text(kChooseForSide, style: look.note),
                ),
                if (name != null)
                  _Link(
                    'Open ${displayName(name)} again',
                    look: look,
                    tooltip: aside!.isHome ? null : aside.location,
                    onPressed: () => bringSideBack(ref),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Link extends StatefulWidget {
  const _Link(
    this.text, {
    required this.look,
    required this.tooltip,
    required this.onPressed,
  });
  final String text;
  final KitSidesLook look;
  final String? tooltip;
  final VoidCallback onPressed;

  /// What is beside the words: an edge of [_edge] and some room.
  static const around = Space.x2 + _edge;
  static const _edge = 2.0;

  @override
  State<_Link> createState() => _LinkState();
}

class _LinkState extends State<_Link> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final radius = BorderRadius.circular(Radii.sm);
    final button = Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onPressed,
          onFocusChange: (on) => setState(() => _focused = on),
          borderRadius: radius,
          splashFactory: NoSplash.splashFactory,
          hoverColor: look.link.color!.withValues(alpha: .1),
          focusColor: Colors.transparent,
          child: Container(
            constraints: BoxConstraints(
              minHeight: look.touch ? kMinInteractiveDimension : 24,
            ),
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                width: _Link._edge,
                color: _focused ? look.link.color! : Colors.transparent,
              ),
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1,
              heightFactor: 1,
              child: Text(widget.text, style: look.link),
            ),
          ),
        ),
      ),
    );
    final tip = widget.tooltip;
    return tip == null
        ? button
        : Tooltip(
            message: tip,
            waitDuration: const Duration(milliseconds: 500),
            child: button,
          );
  }
}

/// The line between the sides. Double-clicked, both are the same size.
class _Grip extends ConsumerStatefulWidget {
  const _Grip({
    required this.across,
    required this.room,
    required this.first,
    required this.look,
  });

  /// The sides are beside each other.
  final bool across;
  final double room;
  final double first;
  final KitSidesLook look;

  @override
  ConsumerState<_Grip> createState() => _GripState();
}

class _GripState extends ConsumerState<_Grip> {
  bool _hover = false;
  double? _from;
  double _start = 0;

  PaneSplitRatio get _ratio => ref.read(paneSplitRatioProvider.notifier);
  void _end() => setState(() => _from = null);

  void _begin(DragStartDetails d) => setState(() {
    // Where it is, which a small window can have moved from the chosen place.
    _from = widget.first / max(1, widget.room);
    _start = _along(d.globalPosition);
  });

  double _along(Offset at) => widget.across ? at.dx : at.dy;

  /// From where the drag began, so the line stays under the pointer after it
  /// was pushed past a limit.
  void _move(DragUpdateDetails d) {
    final back =
        widget.across && Directionality.of(context) == TextDirection.rtl;
    final by = (_along(d.globalPosition) - _start) / max(1, widget.room);
    _ratio.set(_from! + (back ? -by : by));
  }

  @override
  Widget build(BuildContext context) {
    final across = widget.across;
    final lit = _hover || _from != null;
    final width = lit ? 3.0 : kSidesLine;
    return MouseRegion(
      cursor: across
          ? SystemMouseCursors.resizeLeftRight
          : SystemMouseCursors.resizeUpDown,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        dragStartBehavior: DragStartBehavior.down,
        onDoubleTap: () => _ratio.set(.5),
        onHorizontalDragStart: across ? _begin : null,
        onHorizontalDragUpdate: across ? _move : null,
        onHorizontalDragEnd: across ? (_) => _end() : null,
        onHorizontalDragCancel: across ? _end : null,
        onVerticalDragStart: across ? null : _begin,
        onVerticalDragUpdate: across ? null : _move,
        onVerticalDragEnd: across ? null : (_) => _end(),
        onVerticalDragCancel: across ? null : _end,
        child: Center(
          child: Container(
            width: across ? width : null,
            height: across ? null : width,
            color: lit ? widget.look.accent : widget.look.line,
          ),
        ),
      ),
    );
  }
}

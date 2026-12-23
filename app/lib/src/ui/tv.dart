import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/android_native.dart' show androidIsTelevision;
import 'theme/motion.dart';
import 'theme/tokens.dart';
import 'touch.dart' show textEditingHasFocus;

/// Everything specific to running on a television.
///
/// It lives in one file on purpose: the TV affordances are then a single thing
/// to read and to audit against Google's TV quality requirements, rather than a
/// scatter of `if (tv)` branches across the shell.
///
/// The rule for this file: nothing here may run off a TV. Every caller gates on
/// `androidIsTelevision`, which is false on every other platform and on every
/// phone, so nothing below can regress a device that was already shipping.

/// Inset applied to the whole TV frame.
///
/// Televisions crop the edge of the picture ("overscan") by an amount an app
/// cannot query and that differs per set. Google's guidance is a 5% margin,
/// which at 1080p/xhdpi is 48dp across and 27dp down. Without it the wordmark
/// and the settings button sit hard against the bezel - the first TV capture
/// showed exactly that.
const EdgeInsets tvOverscan = EdgeInsets.symmetric(
  horizontal: 48,
  vertical: 27,
);

/// The letters of a page or a question made for a desk, large enough for a couch:
/// [user] is what the system asks for, and [by] what they grow to at least.
///
/// `AircloneApp` puts it around everything for a layout that says so
/// (`LayoutSpec.tvText`). A form whose sizes are for a television already takes
/// [user] instead.
@immutable
class TvTextScaler extends TextScaler {
  const TvTextScaler(this.user, this.by);
  final TextScaler user;
  final double by;

  @override
  double scale(double fontSize) => max(user.scale(fontSize), fontSize * by);

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => max(user.textScaleFactor, by);

  @override
  bool operator ==(Object other) =>
      other is TvTextScaler && other.user == user && other.by == by;

  @override
  int get hashCode => Object.hash(user, by);
}

/// Around a page whose letters are made for a television already: they are as
/// large as the system asks for, whatever the layout wants for the others.
class TvOwnText extends StatelessWidget {
  const TvOwnText({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      switch (MediaQuery.textScalerOf(context)) {
        TvTextScaler(:final user) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: user),
          child: child,
        ),
        _ => child,
      };
}

/// The tab bar, moved to the side for a remote.
///
/// A bottom bar is the wrong shape for a D-pad: reaching it means pressing DOWN
/// through every row of the file list first. From a side rail, one LEFT press
/// from anywhere in the list lands on it.
///
/// Hand-built rather than Material's NavigationRail because that widget draws
/// its own focus overlay and ignores ThemeData.focusColor. Focus traversed it
/// correctly and was INVISIBLE - screenshots before and after two D-pad presses
/// were byte-identical, while the press after them activated a different tab.
///
/// The focus RING comes from [TvFocusOverlay], which draws one for whatever
/// holds focus anywhere in the app; this only brightens its icon and label so a
/// focused item reads clearly inside the ring.
class TvNavRail extends StatelessWidget {
  const TvNavRail({super.key, required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;

  static const _items = <(IconData, IconData, String)>[
    (Icons.folder_outlined, Icons.folder, 'Files'),
    (Icons.swap_vert, Icons.swap_vert, 'Transfers'),
    (Icons.settings_outlined, Icons.settings, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 132,
      child: Column(
        children: [
          for (var i = 0; i < _items.length; i++)
            _TvRailItem(
              icon: selected == i ? _items[i].$2 : _items[i].$1,
              label: _items[i].$3,
              selected: selected == i,
              onSelect: () => onSelect(i),
            ),
        ],
      ),
    );
  }
}

class _TvRailItem extends StatefulWidget {
  const _TvRailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onSelect,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onSelect;

  @override
  State<_TvRailItem> createState() => _TvRailItemState();
}

class _TvRailItemState extends State<_TvRailItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: widget.onSelect,
        onFocusChange: (f) => setState(() => _focused = f),
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: motionDuration(context, const Duration(milliseconds: 120)),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: widget.selected
                ? c.primary.withValues(alpha: 0.18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Icon(
                widget.icon,
                size: 26,
                color: widget.selected || _focused ? c.primary : c.textMuted,
              ),
              const SizedBox(height: 6),
              Text(
                widget.label,
                style: TextStyle(
                  color: widget.selected || _focused ? c.text : c.textMuted,
                  fontSize: 14,
                  fontWeight: widget.selected
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Makes focus impossible to lose track of.
///
/// This is the single most important TV change and the one a review fails on:
/// with no pointer, the focus ring IS the cursor. Material's default focus
/// overlay is a ~10% wash designed to be noticed by someone already looking at
/// the button under their finger, which is far too quiet across a room.
///
/// Applied as a wrapper around the TV subtree rather than as an edit to the
/// app's ThemeData, so that no other platform's theme changes at all.
class TvFocusTheme extends StatelessWidget {
  const TvFocusTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The app's palette lives in AircloneTheme, not in colorScheme - reading the
    // latter gave the focus ring Material's default purple, which belongs to no
    // part of this app.
    final accent = AircloneTheme.of(context).primary;
    return Theme(
      data: theme.copyWith(
        // ListTile, InkWell and the rail all read their focus wash from here,
        // so this one value covers the whole subtree.
        focusColor: accent.withValues(alpha: 0.34),
      ),
      child: child,
    );
  }
}

/// Keeps focus from ever being nowhere.
///
/// Flutter moves focus by DIRECTIONAL traversal: an arrow key asks "what is
/// nearest, in this direction, to whatever holds focus now?". With nothing
/// focused there is no origin, so every arrow press is a no-op. That is not a
/// theory - a D-pad filmstrip caught it as seven consecutive byte-identical
/// frames, with dumpsys confirming the app window did hold key focus the whole
/// time. The keys arrive; there is simply nowhere for them to move from.
///
/// Touch and mouse never meet this, because the tap itself is the origin. A
/// remote has no equivalent, so something has to seed the first focus and
/// re-seed it whenever focus is lost - a dialog closing, a route popping, a
/// rebuild disposing the focused widget. On a TV "focus is nowhere" is a dead
/// end the user cannot escape, not a cosmetic glitch, so this re-checks on
/// every build rather than only once at startup.
class TvInitialFocus extends StatefulWidget {
  const TvInitialFocus({super.key, required this.child});

  final Widget child;

  @override
  State<TvInitialFocus> createState() => _TvInitialFocusState();
}

class _TvInitialFocusState extends State<TvInitialFocus> {
  // Owning the scope rather than looking one up with FocusScope.of(context):
  // the ambient scope at this point in the tree is the route's, whose
  // focusedChild can already be non-null for reasons that have nothing to do
  // with the file list - so the "is anything focused?" guard read as YES and
  // the seed never ran.
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'tv');

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Post-frame, because at build time the subtree to focus into does not
    // exist yet: the engine gate is still up on the first frames and there is
    // nothing focusable behind it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scope.focusedChild != null) return;
      _scope.nextFocus();
    });
    return FocusScope(node: _scope, child: widget.child);
  }
}

/// Draws the focus ring for the entire TV UI, once, from the outside.
///
/// Material widgets each decide their own focus appearance and several of the
/// ones this app is built from decline to show one: `NavigationRail` ignores
/// `ThemeData.focusColor` outright, and the file rows rendered nothing at all
/// while focus was demonstrably travelling through them - proven by pressing
/// the centre button after two arrow presses and watching a different tab
/// activate. Setting a theme colour and assuming looks identical to success.
///
/// Chasing it widget by widget re-opens the question on every screen added
/// later, so instead this tracks [FocusManager] and paints one ring over
/// whatever currently holds focus. Rows, buttons, dialogs and anything added
/// in future are covered without knowing this exists.
///
/// Two rules, both learned from a Google TV user watching a film:
///
///  * **The ring follows the widget, not just the focus.** Focus is not the
///    only thing that moves a ring: the focused widget can be laid out again
///    without any focus change, and a ring measured once is then a ring around
///    where the widget USED to be. media_kit's video controls wrap the surface
///    in a `Focus(autofocus: true)` that takes focus the instant a film opens,
///    while the surface was still a 36px box under the loading spinner (see
///    `VideoSurfaceFrame`); it grew to fill the screen with the first frame,
///    and the ring stayed a "small blue rectangle in the middle of the screen"
///    for two hours. So while anything holds focus this re-measures after
///    every frame. A post-frame callback does not request a frame, so an idle
///    screen costs nothing, and any relayout is by definition inside a frame.
///  * **A target that covers the whole shell gets no ring.** That is the page,
///    or a route's bare scope, or the video surface — not a control. Its ring
///    would be off-screen but for four stray arcs in the corners, and it tells
///    the user nothing about where the D-pad is. A film therefore plays with no
///    ring at all; the ring returns the moment focus moves to a real control.
class TvFocusOverlay extends StatefulWidget {
  const TvFocusOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<TvFocusOverlay> createState() => _TvFocusOverlayState();
}

class _TvFocusOverlayState extends State<TvFocusOverlay> {
  Rect? _rect;
  bool _measureScheduled = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_scheduleMeasure);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_scheduleMeasure);
    super.dispose();
  }

  // Post-frame: on a focus change the newly focused widget may not have been
  // laid out yet, and measuring it now would place the ring at its old size.
  // Coalesced, because a focus change, a scroll and the per-frame re-arm can
  // all ask within one frame and one measurement answers all of them.
  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      _measure();
    });
  }

  void _measure() {
    if (!mounted) return;
    final focused = FocusManager.instance.primaryFocus?.context;
    final self = context.findRenderObject();
    Rect? next;
    if (focused != null && focused.mounted && self is RenderBox) {
      final box = focused.findRenderObject();
      if (box is RenderBox && box.hasSize && box.attached) {
        next = box.localToGlobal(Offset.zero, ancestor: self) & box.size;
        if (_coversShell(next, self.size)) next = null;
      }
    }
    if (next != _rect) setState(() => _rect = next);
    // Keep watching while something holds focus: the widget under the ring
    // can move or resize with no focus change to tell us (class doc, rule 1).
    if (focused != null) _scheduleMeasure();
  }

  /// True when [target] spans the entire overlay (class doc, rule 2).
  static bool _coversShell(Rect target, Size shell) =>
      target.left <= 0 &&
      target.top <= 0 &&
      target.right >= shell.width &&
      target.bottom >= shell.height;

  @override
  Widget build(BuildContext context) {
    final accent = AircloneTheme.of(context).primary;
    return NotificationListener<ScrollNotification>(
      // A list scrolling under a static ring leaves it pointing at the wrong
      // row, which is worse than no ring at all.
      onNotification: (_) {
        _scheduleMeasure();
        return false;
      },
      child: Stack(
        // Expand, not the default loose fit: this now wraps the NAVIGATOR, and
        // a loosely-constrained Navigator would size itself to its children
        // instead of the window.
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_rect != null)
            Positioned.fromRect(
              rect: _rect!.inflate(3),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: accent, width: 3),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Everything a television needs, wrapped around the **whole app**.
///
/// This is installed from `MaterialApp.builder`, which sits ABOVE the Navigator
/// — and that placement is the fix, not a detail. The TV affordances used to
/// wrap the home screen's `Scaffold` body, so every `showDialog` route (a
/// separate entry in the Navigator's overlay, a SIBLING of the home screen, not
/// a descendant) got none of them: no focus ring, no seeded focus, and the
/// default Material focus wash that is invisible across a room. A user reported
/// exactly that outcome — "I can select the config file and add passphrase but
/// cannot navigate to click on the button Unlock ... same if I try to add a
/// remote manually" — and both of those are dialogs.
class TvShell extends StatelessWidget {
  const TvShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TvFocusTheme(
    child: TvFocusOverlay(
      child: TvDpadEscape(
        child: TvFocusSeed(child: TvKeyboardRoom(child: child)),
      ),
    ),
  );
}

/// Lets the D-pad LEAVE a text field.
///
/// Flutter binds a bare ArrowUp/ArrowDown to a text-editing intent on Android
/// (`DefaultTextEditingShortcuts`), and `EditableText` enables that action
/// whenever the selection is valid — which is always. So the key is CONSUMED to
/// move the caret (on a single-line field, to the start or end of the text) and
/// never reaches focus traversal. With a mouse or a touchscreen nobody notices;
/// with a remote it is a trap with no exit, and it is why the passphrase field
/// in "Import config" could be typed into but never escaped.
///
/// The escape hatch is [DirectionalFocusIntent.ignoreTextFields]: the text
/// field's own `DirectionalFocusAction.forTextField()` honours a directional
/// move when the intent explicitly says text fields are not exempt. Binding it
/// here — inside `MaterialApp.builder`, therefore BELOW the app-level
/// `DefaultTextEditingShortcuts` — wins the lookup, because key events bubble
/// from the focused node outwards and the innermost binding matches first.
///
/// Vertical only, deliberately. LEFT/RIGHT stay with the caret so a typo in a
/// passphrase is still fixable; UP/DOWN are what a remote uses to walk a form,
/// and every dialog in this app stacks its fields and its buttons vertically.
class TvDpadEscape extends StatelessWidget {
  const TvDpadEscape({super.key, required this.child});

  final Widget child;

  static const Map<ShortcutActivator, Intent> _shortcuts =
      <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
          TraversalDirection.up,
          ignoreTextFields: false,
        ),
        SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
          TraversalDirection.down,
          ignoreTextFields: false,
        ),
      };

  @override
  Widget build(BuildContext context) =>
      Shortcuts(shortcuts: _shortcuts, child: child);
}

/// Seeds focus into whatever route just took it — dialogs included.
///
/// [TvInitialFocus] solves this for the home shell by owning a scope and
/// re-checking on every build. A pushed route needs the same thing and cannot
/// use that: `ModalRoute.didPush` makes the route's own [FocusScopeNode] the
/// focused child, and a scope with no focused child of its own IS the primary
/// focus. Directional traversal asks "what is nearest to the focused widget?",
/// so with only a scope focused there is no origin and every arrow press is a
/// no-op — a dialog that cannot be navigated at all, which is what a remote
/// meets on any dialog whose first control isn't autofocused.
///
/// Watching [FocusManager] rather than the Navigator keeps this independent of
/// how a route got on screen (dialog, bottom sheet, menu, push), and it settles
/// on its own: seeding moves focus to a real widget, and a real widget is not a
/// scope, so the next notification does nothing.
class TvFocusSeed extends StatefulWidget {
  const TvFocusSeed({super.key, required this.child});

  final Widget child;

  @override
  State<TvFocusSeed> createState() => _TvFocusSeedState();
}

class _TvFocusSeedState extends State<TvFocusSeed> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_schedule);
    _schedule();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_schedule);
    super.dispose();
  }

  // Post-frame: on the frame a route is pushed, the widgets to focus into have
  // not been laid out yet, and traversal over a zero-size subtree finds nothing.
  // And a microtask later: what asked for the focus itself, with autofocus,
  // only gets it after the frame.
  void _schedule() => WidgetsBinding.instance.addPostFrameCallback(
    (_) => scheduleMicrotask(_seed),
  );

  void _seed() {
    if (!mounted) return;
    final focused = FocusManager.instance.primaryFocus;
    // A real widget already holds focus — leave it alone. Only a bare scope
    // (or nothing at all) is the dead end this exists to break.
    if (focused is! FocusScopeNode) return;
    // The root of everything, for a moment while a route comes up.
    if (focused.context == null) return _schedule();
    // The page has asked for something in it, which takes effect in a moment. One
    // further would be the second result of a search, after Enter.
    if (focused.focusedChild != null) return;
    if (_firstIn(focused) case final first?) return first.requestFocus();
    focused.nextFocus();
    final went = focused.focusedChild;
    if (went == null || !_isText(went)) return;
    // Not into a text field: the keyboard would open over the page before
    // anything on it has been read, and take the arrows for itself.
    final other = focused.traversalDescendants
        .where((n) => !_isText(n))
        .firstOrNull;
    if (other != null) return other.requestFocus();
    // Only the field is there yet, such as over a list that still loads.
    went.unfocus();
    _schedule();
  }

  static bool _isText(FocusNode n) {
    final context = n.context;
    return context != null &&
        (context.widget is EditableText ||
            context.findAncestorStateOfType<EditableTextState>() != null);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The uppermost thing inside a [TvFirst] that can have the focus. By place,
/// because a button on a row comes before the row in the tree.
FocusNode? _firstIn(FocusScopeNode scope) {
  FocusNode? first;
  for (final n in scope.traversalDescendants) {
    final mark = n.context?.getInheritedWidgetOfExactType<TvFirst>();
    if (mark == null || !mark.when) continue;
    if (first == null ||
        n.rect.top < first.rect.top ||
        n.rect.top == first.rect.top && n.rect.left < first.rect.left) {
      first = n;
    }
  }
  return first;
}

/// Marks where a remote control starts on a page: the focus goes to the first
/// thing in here rather than to the first thing on the page, which is mostly a
/// back arrow. Means nothing on other devices.
class TvFirst extends InheritedWidget {
  const TvFirst({super.key, this.when = true, required super.child});
  final bool when;

  @override
  bool updateShouldNotify(TvFirst old) => false;
}

/// Puts the focus on the [TvFirst] of a dialog each time its [step] changes.
///
/// [TvFocusSeed] only helps when the focus is nowhere. When a step goes away
/// Flutter gives the focus back to what had it before, and in a dialog of
/// several steps that is again the back arrow.
class TvStep extends StatefulWidget {
  const TvStep({super.key, required this.step, required this.child});
  final Object? step;
  final Widget child;

  @override
  State<TvStep> createState() => _TvStepState();
}

class _TvStepState extends State<TvStep> {
  @override
  void didUpdateWidget(TvStep old) {
    super.didUpdateWidget(old);
    if (!androidIsTelevision || old.step == widget.step) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      _firstIn(FocusScope.of(context, createDependency: false))?.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Moves the whole picture up while the field being typed in would be behind
/// the on-screen keyboard.
///
/// The keyboard of a television floats over the app and does not say that it is
/// there: the insets that make a dialog move up on a phone stay zero. So its
/// height is taken as known ([share]), and only a field that is lower than that
/// moves anything.
class TvKeyboardRoom extends StatefulWidget {
  const TvKeyboardRoom({super.key, required this.child});
  final Widget child;

  /// How much of the height the keyboard takes, with a little to spare. It was
  /// 45% on the TV emulator (2026-12-22).
  static const share = .48;

  @override
  State<TvKeyboardRoom> createState() => _TvKeyboardRoomState();
}

class _TvKeyboardRoomState extends State<TvKeyboardRoom> {
  double _up = 0;
  bool _waiting = false;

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _waiting = false;
      if (mounted) _measure();
    });
  }

  void _measure() {
    var up = 0.0;
    final self = context.findRenderObject();
    if (textEditingHasFocus() && self is RenderBox && self.hasSize) {
      final field = FocusManager.instance.primaryFocus?.context
          ?.findRenderObject();
      if (field is RenderBox && field.attached && field.hasSize) {
        final at =
            field.localToGlobal(Offset(0, _up), ancestor: self) & field.size;
        final insets = MediaQuery.viewInsetsOf(context).bottom;
        final keyboard = insets > 0
            ? insets
            : self.size.height * TvKeyboardRoom.share;
        // The frame of the field, and a word of help under it.
        up = (at.bottom + Space.x5 - (self.size.height - keyboard)).clamp(
          0,
          at.top < Space.x5 ? 0 : at.top - Space.x5,
        );
      }
      // It can be laid out anew without the focus moving.
      _later();
    }
    if ((up - _up).abs() > .5) setState(() => _up = up);
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Transform.translate(offset: Offset(0, -_up), child: widget.child),
  );
}

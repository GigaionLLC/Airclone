import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart' show PaneKind;
import '../../state/window_tabs.dart';
import '../icons/app_glyph.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/text_size.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'explorer_command_icons.dart';
import 'explorer_form.dart';
import 'explorer_home.dart';
import 'explorer_keys.dart';
import 'explorer_nav_pane_label.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_nav_row_menu.dart' show ExplorerLocalIcon;
import 'explorer_style.dart';

/// How far the current tab's foot curves out on each side.
const double explorerTabFlare = 6;

/// Bare strip above a tab. It belongs to the tab, so in a maximized window the
/// very edge of the screen still hits one.
const double explorerTabTop = 8;

/// The tab is at the top of a remote, whose name must not lose its end.
bool _isRemote(WindowTab tab) =>
    tab.kind != PaneKind.console && tab.location == '${tab.label}:';

/// How wide [tab] has to be to show the whole name of a remote, within reason. 0
/// for any other tab.
double explorerTabWish(BuildContext context, WindowTab tab) {
  if (!_isRemote(tab)) return 0;
  final name = TextPainter(
    text: TextSpan(
      text: tab.label,
      style: DefaultTextStyle.of(
        context,
      ).style.merge(const TextStyle(fontSize: 12)),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  // Beside it are the icon, the button that closes the tab and maybe the mark of
  // a split.
  final beside =
      10 +
      16 +
      Space.x2 +
      (tab.split ? 14 + Space.x1 : 0) +
      ExplorerSizing.of(context).smallButton +
      8;
  final width = min(name.width + beside + 1, 360 * textScaleOf(context));
  name.dispose();
  return width;
}

/// One tab of the strip.
class ExplorerTabChip extends StatefulWidget {
  const ExplorerTabChip({
    super.key,
    required this.tab,
    required this.width,
    required this.current,
    required this.closable,
    required this.hovered,
    required this.lifted,
    required this.separator,
    required this.onSelect,
    required this.onClose,
    required this.onMenu,
    required this.onHover,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final WindowTab tab;
  final double width;
  final bool current;
  final bool closable;
  final bool hovered;

  /// Being dragged along the strip.
  final bool lifted;

  /// The line after this tab.
  final bool separator;
  final VoidCallback onSelect;
  final VoidCallback onClose;
  final ValueChanged<Offset>? onMenu;
  final ValueChanged<bool> onHover;
  final GestureDragStartCallback onDragStart;
  final GestureDragUpdateCallback onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  State<ExplorerTabChip> createState() => _ExplorerTabChipState();
}

class _ExplorerTabChipState extends State<ExplorerTabChip> {
  bool _focused = false;

  Widget _icon(ExplorerStyle s) {
    final tab = widget.tab;
    if (tab.loading) {
      return SizedBox.square(
        dimension: 14,
        child: CircularProgressIndicator(strokeWidth: 2, color: s.c.primary),
      );
    }
    Widget icon(IconData data, Color color) =>
        Icon(data, size: 16, color: color);
    if (tab.kind == PaneKind.console) {
      return icon(FluentIcons.window_console_20_regular, s.c.text);
    }
    if (tab.error != null) {
      return icon(FluentIcons.error_circle_20_regular, s.c.error);
    }
    final side = tab.front;
    if (side.isHome) return const ExplorerHomeIcon();
    // The top level of a remote is "name:" and of a disk ends in "/".
    if (side.location == '${side.label}:') {
      return ServiceLogo(
        side.remote,
        child: icon(FluentIcons.cloud_20_filled, s.c.info),
      );
    }
    return side.location.endsWith('/')
        ? ExplorerLocalIcon(side.location)
        : icon(FluentIcons.folder_20_filled, s.folder);
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final sizing = ExplorerSizing.of(context);
    final close = sizing.smallButton;
    // The larger one goes up to the edges of the tab.
    final closeEdge = sizing.touch ? 0.0 : 6.0;
    final tab = widget.tab;
    final current = widget.current;
    final showClose =
        widget.closable &&
        (current || ((widget.hovered || _focused) && widget.width >= 120));

    final style = TextStyle(
      fontSize: 12,
      color: current || widget.hovered ? s.c.text : s.c.textMuted,
    );
    final body = Listener(
      // On press, as people expect of tabs, rather than on release.
      onPointerDown: (e) {
        // Where fingers move the strip along, one selects when lifted.
        if (e.buttons == kPrimaryButton &&
            !(sizing.touch && e.kind == PointerDeviceKind.touch)) {
          widget.onSelect();
        }
      },
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.basic,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onSelect(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          dragStartBehavior: DragStartBehavior.down,
          // Then they also cannot take a tab along by accident.
          supportedDevices: sizing.touch
              ? const {
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.stylus,
                  PointerDeviceKind.trackpad,
                }
              : null,
          onHorizontalDragStart: widget.onDragStart,
          onHorizontalDragUpdate: widget.onDragUpdate,
          onHorizontalDragEnd: (_) => widget.onDragEnd(),
          onHorizontalDragCancel: widget.onDragEnd,
          child: Padding(
            padding: EdgeInsets.only(
              left: 10,
              top: explorerTabTop,
              right: showClose ? close + closeEdge + 2 : 10,
            ),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 16,
                    child: Center(child: _icon(s)),
                  ),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: _isRemote(tab)
                        ? ExplorerPlaceLabel(tab.label, style: style)
                        : Text(
                            displayName(tab.label),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                            style: style,
                          ),
                  ),
                  // Its two sides are in sight below the tab in front, and a
                  // narrow tab needs the room for its name.
                  if (tab.split && !widget.current && widget.width >= 150)
                    Padding(
                      padding: const EdgeInsets.only(left: Space.x1),
                      child: AppGlyph(
                        Glyph.splitView,
                        size: 14,
                        color: s.c.textMuted,
                        style: kExplorerGlyphStyle,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return MouseRegion(
      onEnter: (_) => widget.onHover(true),
      onExit: (_) => widget.onHover(false),
      child: GestureDetector(
        // To a screen reader the middle click would be a tap that does nothing.
        excludeFromSemantics: true,
        onTertiaryTapUp: widget.closable ? (_) => widget.onClose() : null,
        onSecondaryTapUp: widget.onMenu == null
            ? null
            : (d) => widget.onMenu!(d.globalPosition),
        child: GestureDetector(
          excludeFromSemantics: true,
          supportedDevices: const {PointerDeviceKind.touch},
          onTap: sizing.touch ? widget.onSelect : null,
          onLongPressStart: widget.onMenu == null
              ? null
              : (d) => widget.onMenu!(d.globalPosition),
          child: Semantics(
            container: true,
            selected: current,
            button: true,
            label: [
              displayName(tab.label),
              if (tab.split) 'two sides',
              if (tab.loading) 'loading',
              if (tab.error != null) 'could not be listed',
            ].join(', '),
            onTap: widget.onSelect,
            child: TweenAnimationBuilder<double>(
              duration: motionDuration(
                context,
                const Duration(milliseconds: 83),
              ),
              tween: Tween(end: widget.hovered ? .05 : 0),
              builder: (context, hover, child) => CustomPaint(
                painter: _TabPainter(
                  color: current ? s.chrome : s.c.text.withValues(alpha: hover),
                  joined: current,
                  lifted: widget.lifted,
                  ring: _focused ? s.c.text : null,
                  separator: widget.separator ? s.c.borderStrong : null,
                ),
                child: child,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Tooltip(
                    // On a finger's long press the menu opens instead.
                    triggerMode: sizing.touch
                        ? TooltipTriggerMode.manual
                        : null,
                    message: [
                      for (final side in tab.sides) displayName(side.location),
                      if (tab.error != null) 'This folder could not be listed',
                    ].join('\n'),
                    waitDuration: const Duration(milliseconds: 700),
                    child: body,
                  ),
                  if (showClose)
                    Positioned(
                      right: closeEdge,
                      top: explorerTabTop,
                      bottom: 0,
                      child: Center(
                        child: ExplorerChromeButton(
                          icon: FluentIcons.dismiss_12_regular,
                          tooltip: explorerTip('Close tab', 'closeTab'),
                          width: close,
                          height: close,
                          iconSize: 12,
                          onPressed: widget.onClose,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabPainter extends CustomPainter {
  const _TabPainter({
    required this.color,
    required this.joined,
    required this.lifted,
    required this.ring,
    required this.separator,
  });

  final Color color;

  /// Curves out into the row below.
  final bool joined;
  final bool lifted;

  /// Has the keyboard.
  final Color? ring;
  final Color? separator;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height - explorerTabTop;
    canvas.translate(0, explorerTabTop);
    const r = Radius.circular(Radii.md);
    const f = explorerTabFlare;
    const foot = Radius.circular(f);
    final Path shape;
    if (joined) {
      shape = Path()
        ..moveTo(-f, h)
        ..arcToPoint(Offset(0, h - f), radius: foot, clockwise: false)
        ..lineTo(0, Radii.md)
        ..arcToPoint(const Offset(Radii.md, 0), radius: r)
        ..lineTo(w - Radii.md, 0)
        ..arcToPoint(Offset(w, Radii.md), radius: r)
        ..lineTo(w, h - f)
        ..arcToPoint(Offset(w + f, h), radius: foot, clockwise: false)
        ..close();
    } else {
      // Clear of its neighbours, so hover never touches the current tab.
      shape = Path()
        ..addRRect(
          RRect.fromLTRBR(2, 0, w - 2, h - 4, const Radius.circular(6)),
        );
    }
    if (lifted) canvas.drawShadow(shape, Colors.black, 4, false);
    canvas.drawPath(shape, Paint()..color = color);
    if (ring case final ring?) {
      canvas.drawRRect(
        RRect.fromLTRBR(3, 2, w - 3, h - 5, const Radius.circular(6)),
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    if (separator case final line?) {
      canvas.drawRect(
        Rect.fromLTWH(w - .5, 7, 1, h - 16),
        Paint()..color = line,
      );
    }
  }

  @override
  bool shouldRepaint(_TabPainter old) =>
      old.color != color ||
      old.joined != joined ||
      old.lifted != lifted ||
      old.ring != ring ||
      old.separator != separator;
}

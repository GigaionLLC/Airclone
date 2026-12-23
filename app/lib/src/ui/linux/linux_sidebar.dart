import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/shell_layout.dart';
import '../commands/app_commands.dart';
import '../title_bar_row.dart';
import 'linux_button.dart';
import 'linux_fit.dart';
import 'linux_header.dart' show LinuxDrag;
import 'linux_icons.dart';
import 'linux_jobs_row.dart';
import 'linux_menus.dart';
import 'linux_sidebar_places.dart';
import 'linux_style.dart';

/// The places on the left, over the whole height of the window: a strip on top
/// with the main menu, three groups of places, and the running jobs at the
/// bottom. Only the places scroll.
///
/// `LinuxShell` looks for this widget to know that the keyboard is on a place,
/// and then keeps the keys that are for files away from them.
class LinuxSidebar extends ConsumerWidget {
  const LinuxSidebar({super.key, required this.width, this.onOpened});

  /// As `LinuxFit` says.
  final double width;

  /// A place was opened, for a side bar that then goes away.
  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    return SizedBox(
      width: width,
      child: Stack(
        children: [
          Positioned.fill(
            child: Material(
              color: s.sidebar,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Strip(),
                  Expanded(child: LinuxSidebarPlaces(onOpened: onOpened)),
                  const LinuxJobsRow(),
                ],
              ),
            ),
          ),
          if (!LinuxScope.of(context).sidebarFloats)
            PositionedDirectional(
              end: 0,
              // The menu button is not under it.
              top: s.size.strip,
              bottom: 0,
              width: s.size.grip,
              child: _Edge(width: width),
            ),
        ],
      ),
    );
  }
}

/// (q), the name of the app, and the main menu. It moves the window.
class _Strip extends ConsumerStatefulWidget {
  const _Strip();

  @override
  ConsumerState<_Strip> createState() => _StripState();
}

class _StripState extends ConsumerState<_Strip> {
  bool _open = false;

  Future<void> _menu(BuildContext button) async {
    setState(() => _open = true);
    await showLinuxMenu(
      context,
      LinuxMenu.main,
      CommandScope(context, ref),
      below: linuxPlaceOf(button),
    );
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return TitleBarRow(
      builder: (context, bar) => SizedBox(
        height: s.size.strip,
        child: Row(
          children: [
            const SizedBox(width: LinuxSizes.stripInset),
            LinuxButton(
              glyph: Glyph.search,
              label: 'Go to a place or command',
              onPressed: () =>
                  AppCommands.palette.call(CommandScope(context, ref)),
            ),
            Expanded(
              child: bar.drag(
                part: LinuxDrag.sidebar,
                child: Center(
                  child: Text(
                    'Airclone',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: s.text(color: s.color.sidebarText, bold: true),
                  ),
                ),
              ),
            ),
            Builder(
              builder: (context) => LinuxButton(
                glyph: Glyph.menu,
                label: 'Main menu',
                on: _open,
                onPressed: () => unawaited(_menu(context)),
              ),
            ),
            const SizedBox(width: LinuxSizes.stripInset),
          ],
        ),
      ),
    );
  }
}

/// The edge that makes the side bar wider. Left and Right work on it too, and a
/// double click makes it a fifth of the window again.
class _Edge extends ConsumerStatefulWidget {
  const _Edge({required this.width});
  final double width;

  @override
  ConsumerState<_Edge> createState() => _EdgeState();
}

class _EdgeState extends ConsumerState<_Edge> {
  static const _step = 10.0;
  bool _keys = false;
  double _from = 0;
  double _width = 0;

  double get _way => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void _set(double width) =>
      ref.read(sidebarWidthProvider.notifier).state = width;

  void _to(double width) =>
      _set(width.clamp(LinuxFit.sidebarLeast, LinuxFit.sidebarMost).toDouble());

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _to(widget.width - _step * _way);
      case LogicalKeyboardKey.arrowRight:
        _to(widget.width + _step * _way);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Width of the sidebar',
    slider: true,
    value: '${widget.width.round()}',
    increasedValue: '${(widget.width + _step).round()}',
    decreasedValue: '${(widget.width - _step).round()}',
    onIncrease: () => _to(widget.width + _step),
    onDecrease: () => _to(widget.width - _step),
    child: Focus(
      onFocusChange: (has) => setState(() => _keys = has),
      onKeyEvent: _key,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          // From where it was pressed, so that the edge stays at the pointer.
          dragStartBehavior: DragStartBehavior.down,
          onDoubleTap: () => _set(0),
          onHorizontalDragStart: (d) {
            _from = d.globalPosition.dx;
            _width = widget.width;
          },
          onHorizontalDragUpdate: (d) =>
              _to(_width + (d.globalPosition.dx - _from) * _way),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Container(
              width: LinuxSizes.frame,
              color: _keys ? LinuxStyle.of(context).color.frame : null,
            ),
          ),
        ),
      ),
    ),
  );
}

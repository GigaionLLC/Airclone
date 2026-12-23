import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/remote_about.dart';
import '../format.dart';
import '../layout_kit/places.dart';
import '../layout_kit/service_name.dart';
import '../layout_kit/storage.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'explorer_file_area_touch.dart';
import 'explorer_nav_pane_label.dart';
import 'explorer_nav_pane_row.dart';
import 'explorer_place_drop.dart';
import 'explorer_style.dart';

const _iconSize = 48.0;

/// Which remote or service a place is on, under its name.
String? _serviceOf(KitPlace p) => switch (p.kind) {
  KitPlaceKind.remote => serviceName(p.remote.type),
  // Says which remote a pinned folder is on.
  KitPlaceKind.favorite when !p.remote.isLocal => p.remote.name,
  _ => null,
};

/// Rows of tiles for [places] and then [extra], in [columns] that are [width]
/// wide. A row is [height] high, and more where the name of a place in it needs
/// more lines.
class ExplorerTileRows {
  ExplorerTileRows(
    BuildContext context,
    OverflowNameSizer names, {
    required this.places,
    this.extra = const [],
    required this.columns,
    required this.width,
    required double height,

    /// What stands in a cell beside the text and the icon.
    double beside = 0,
  }) {
    final room = width - _ExplorerPlaceTileState._around - beside;
    for (var i = 0; i < count; i += columns) {
      var more = 0.0;
      for (final p in places.skip(i).take(columns)) {
        final below = _serviceOf(p);
        final lines =
            names.extra(context, p.label, room, style: _name) +
            (below == null
                ? 0
                : names.extra(context, below, room, style: _name));
        more = max(more, lines);
      }
      heights.add(height + more);
    }
  }

  static const _name = TextStyle(fontSize: ExplorerPlaceTile.nameSize);

  final List<KitPlace> places;
  final List<Widget> extra;
  final int columns;
  final double width;
  final List<double> heights = [];

  int get count => places.length + extra.length;

  double get height => heights.fold(0, (all, h) => all + h);

  /// How far below the first row the row of tile [i] is.
  double topOf(int i) =>
      heights.take(i ~/ columns).fold(0, (all, h) => all + h);
  double heightOf(int i) => heights[i ~/ columns];

  Widget sliver(Widget Function(KitPlace place) tile) =>
      SliverVariedExtentList.builder(
        itemCount: heights.length,
        itemExtentBuilder: (row, _) =>
            row < heights.length ? heights[row] : null,
        itemBuilder: (_, row) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (
              var i = row * columns;
              i < min(count, (row + 1) * columns);
              i++
            )
              SizedBox(
                width: width,
                child: i < places.length
                    ? tile(places[i])
                    : extra[i - places.length],
              ),
          ],
        ),
      );
}

/// A folder, disk or remote on This PC.
class ExplorerPlaceTile extends ConsumerStatefulWidget {
  const ExplorerPlaceTile({
    super.key,
    required this.place,
    required this.selected,
    required this.ring,
    required this.paneActive,
    required this.onPress,
    required this.onOpen,
    required this.onNewTab,
    required this.onMenu,
    required this.onDrop,
    this.menuButton = false,
  });

  final KitPlace place;
  final bool selected;

  /// The keyboard is on this tile.
  final bool ring;
  final bool paneActive;
  final VoidCallback onPress;
  final VoidCallback onOpen;
  final VoidCallback onNewTab;
  final ValueChanged<Offset> onMenu;

  /// Null does what the label under the pointer says.
  final KitPlaceDrop? onDrop;

  /// Shows a button for the menu, for fingers.
  final bool menuButton;

  static const nameSize = 12.0;

  @override
  ConsumerState<ExplorerPlaceTile> createState() => _ExplorerPlaceTileState();
}

class _ExplorerPlaceTileState extends ConsumerState<ExplorerPlaceTile> {
  bool _hover = false;

  static const _margin = 2.0;

  /// What the text does not get of the width.
  static const _around = 2 * (_margin + Space.x2) + _iconSize + Space.x2;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final p = widget.place;
    final remote = p.remote;
    final storage =
        p.kind == KitPlaceKind.drive || p.kind == KitPlaceKind.remote
        ? ref.watch(placeStorageProvider(remote)).valueOrNull
        : null;
    final service = _serviceOf(p);
    final faint = TextStyle(fontSize: 12, color: s.c.textMuted);
    return ExplorerPlaceDropArea(
      place: p,
      onDrop: widget.onDrop,
      borderRadius: BorderRadius.circular(Radii.sm),
      child: Semantics(
        button: true,
        selected: widget.selected,
        onTap: widget.onOpen,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            // A finger may be about to scroll, so it counts when lifted.
            onTapDown: (d) {
              if (d.kind != PointerDeviceKind.touch) widget.onPress();
            },
            onTapUp: (d) {
              if (d.kind == PointerDeviceKind.touch) widget.onPress();
            },
            // Takes the tap, so that the page does not clear the selection.
            onTap: () {},
            onLongPressStart: (d) => widget.onMenu(d.globalPosition),
            onTertiaryTapUp: (_) => widget.onNewTab(),
            onSecondaryTapUp: (d) => widget.onMenu(d.globalPosition),
            child: AnimatedContainer(
              duration: explorerHoverTime(context),
              margin: const EdgeInsets.symmetric(
                horizontal: _margin,
                vertical: 1,
              ),
              padding: const EdgeInsets.symmetric(horizontal: Space.x2),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Radii.sm),
                border: widget.ring
                    ? Border.all(color: s.c.text, width: 1.5)
                    : null,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Radii.sm),
                color: widget.selected
                    ? (widget.paneActive ? s.itemSelected : s.hover)
                    : _hover
                    ? s.itemHover
                    : s.itemHover.withValues(alpha: 0),
              ),
              child: Row(
                children: [
                  explorerIconOf(p, _iconSize),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OverflowName(
                          p.label,
                          style: TextStyle(
                            fontSize: ExplorerPlaceTile.nameSize,
                            color: s.c.text,
                          ),
                        ),
                        if (service != null)
                          OverflowName(service, style: faint),
                        if (storage != null) ..._storage(s, storage, faint),
                      ],
                    ),
                  ),
                  if (widget.menuButton)
                    ExplorerItemCorner(
                      name: p.label,
                      ticked: null,
                      onDown: (_) {},
                      onMenu: widget.onMenu,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A bar only when the size is known; some services tell only what is used.
  List<Widget> _storage(ExplorerStyle s, RemoteAbout about, TextStyle faint) {
    final total = about.total ?? 0;
    final free =
        about.free ?? (about.used == null ? null : total - about.used!);
    if (total > 0 && free != null) {
      final left = free.clamp(0, total);
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: ExplorerStorageBar(share: 1 - left / total),
        ),
        ExplorerPlaceLabel(
          '${humanSize(left)} free of ${humanSize(total)}',
          style: faint,
        ),
      ];
    }
    final used = about.used;
    return [
      if (used != null)
        ExplorerPlaceLabel('${humanSize(used)} used', style: faint),
    ];
  }
}

/// How full something is, from 0 to 1. Red when it is nearly full; the text
/// beside it says the same in numbers.
class ExplorerStorageBar extends StatelessWidget {
  const ExplorerStorageBar({super.key, required this.share});
  final double share;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    // The dark palette's error color is a text pink; a bar needs a real red.
    final error = HSLColor.fromColor(s.c.error);
    final full = error.withLightness(min(error.lightness, .6)).toColor();
    return Container(
      height: 10,
      decoration: BoxDecoration(
        color: s.hover,
        border: Border.all(color: s.c.borderStrong),
      ),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: share.clamp(0, 1).toDouble(),
        child: ColoredBox(
          color: share >= .9 ? full : s.c.primary,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// The last tile under Cloud: add a remote, or try the list again.
class ExplorerActionTile extends StatefulWidget {
  const ExplorerActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  /// "Add a remote". Off while the engine is not running ([onTap] is null).
  const ExplorerActionTile.add({super.key, required this.onTap})
    : icon = FluentIcons.add_circle_32_regular,
      label = 'Add a remote';

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  State<ExplorerActionTile> createState() => _ExplorerActionTileState();
}

class _ExplorerActionTileState extends State<ExplorerActionTile> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final on = widget.onTap != null;
    final color = on ? s.c.textMuted : s.c.textFaint;
    return Semantics(
      button: true,
      enabled: on,
      child: FocusableActionDetector(
        enabled: on,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap?.call(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: explorerHoverTime(context),
            margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.sm),
              border: _focused ? Border.all(color: s.c.text, width: 1.5) : null,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.sm),
              color: _hover && on
                  ? s.itemHover
                  : s.itemHover.withValues(alpha: 0),
            ),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: _iconSize,
                  child: Icon(widget.icon, size: 32, color: color),
                ),
                const SizedBox(width: Space.x2),
                Expanded(
                  child: ExplorerPlaceLabel(
                    widget.label,
                    style: TextStyle(fontSize: 12, color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

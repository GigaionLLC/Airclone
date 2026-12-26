import 'dart:async';
import '../../state/display_name.dart';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart' show MountInfo;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/quick/quick_connections.dart';
import '../../state/browser_controller.dart';
import '../../state/build_flavor.dart' show kInMacAppStore;
import '../../state/local_locations.dart' show foldersNeedGrantProvider;
import '../../state/mount_controller.dart';
import '../../state/remotes_provider.dart';
import '../../state/shell_layout.dart';
import '../../state/side_bar_order.dart';
import '../../state/title_bar.dart';
import '../commands/app_commands.dart';
import '../commands/primary_key.dart';
import '../commands/side_panes.dart';
import '../layout_kit/cloud_tree.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/side_order.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart' show Space;
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_menu.dart';
import 'mac_place_drop.dart';
import 'mac_region.dart';
import 'mac_side.dart';
import 'mac_sidebar_row.dart';
import 'mac_sidebar_sections.dart';
import 'mac_style.dart';

/// What the user dragged it to. Until then as wide as the longest name needs on
/// one line, within reason.
double macSidebarWidth(BuildContext context, WidgetRef ref) {
  final chosen = ref.watch(sidebarWidthProvider);
  if (chosen != MacSizes.sidebarWidth) return chosen;
  final remotes = ref.watch(remotesProvider).valueOrNull ?? const [];
  final names = widestName(
    context,
    [
      for (final r in remotes)
        if (!r.isLocal) r.name,
    ],
    // As the selected one is.
    style: MacStyle.of(context).text(13, weight: FontWeight.w600),
  );
  return max(
    chosen,
    min(
      MacSizes.sidebarMostByItself,
      names + MacSizes.sidebarText + 2 * MacSizes.sidebarInset,
    ),
  );
}

/// The places on the left, over the whole height of the window: Favorites, Cloud
/// and Locations, in the order the user gave them. Without a disk there are no
/// Locations; the others say how something gets there.
///
/// `MacShell` looks for this widget to know that the keyboard is on a place, and
/// then keeps the keys that are for files away from them.
class MacSidebar extends ConsumerWidget {
  const MacSidebar({super.key, required this.most, this.floats = false});

  /// The widest it can be in this window.
  final double most;

  /// It is over the files and the toolbar, which then has the only empty room
  /// that moves the window.
  final bool floats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final width = macSidebarWidth(context, ref).clamp(
      MacSizes.sidebarMinWidth,
      max<double>(MacSizes.sidebarMinWidth, most),
    );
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
                  SizedBox(
                    height: s.size.toolbar,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (!floats) const _Top(),
                        // The Mac App Store version says here whose window it
                        // is.
                        if (kInMacAppStore)
                          const IgnorePointer(child: MacSidebarBrand()),
                      ],
                    ),
                  ),
                  const Expanded(child: _Places()),
                ],
              ),
            ),
          ),
          // As wide as its names need: a finger would hit this by mistake.
          if (s.size.input == MacInput.mouse)
            PositionedDirectional(
              end: 0,
              top: 0,
              bottom: 0,
              width: s.size.grip,
              child: _Edge(width: width),
            ),
        ],
      ),
    );
  }
}

/// The empty room beside the toolbar. In our own title bar it moves the window.
class _Top extends ConsumerWidget {
  const _Top();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ours = ref.watch(titleBarProvider.select((b) => b.shown));
    if (!ours) return const SizedBox.expand();
    final here = ref.watch(macSideMovesWindowProvider);
    return MouseRegion(
      onEnter: (_) =>
          ref.read(macSideMovesWindowProvider.notifier).state = true,
      child: here
          ? Listener(
              key: ref.read(titleBarProvider.notifier).dragArea,
              behavior: HitTestBehavior.opaque,
              child: const SizedBox.expand(),
            )
          : const SizedBox.expand(),
    );
  }
}

/// The edge that makes the side bar wider. Left and Right work on it too, and a
/// double click brings the first width back.
class _Edge extends ConsumerStatefulWidget {
  const _Edge({required this.width});
  final double width;

  @override
  ConsumerState<_Edge> createState() => _EdgeState();
}

class _EdgeState extends ConsumerState<_Edge> {
  bool _ring = false;
  double _from = 0;
  double _width = 0;

  double get _way => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void _to(double width) => ref.read(sidebarWidthProvider.notifier).state =
      width.clamp(MacSizes.sidebarMinWidth, MacSizes.sidebarMaxWidth);

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _to(widget.width - 10 * _way);
      case LogicalKeyboardKey.arrowRight:
        _to(widget.width + 10 * _way);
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
    increasedValue: '${widget.width.round() + 10}',
    decreasedValue: '${widget.width.round() - 10}',
    onIncrease: () => _to(widget.width + 10),
    onDecrease: () => _to(widget.width - 10),
    child: Focus(
      onFocusChange: (has) => setState(() => _ring = has),
      onKeyEvent: _key,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          // From where it was pressed, so that the edge stays at the pointer.
          dragStartBehavior: DragStartBehavior.down,
          onDoubleTap: () => _to(MacSizes.sidebarWidth),
          onHorizontalDragStart: (d) {
            _from = d.globalPosition.dx;
            _width = widget.width;
          },
          onHorizontalDragUpdate: (d) =>
              _to(_width + (d.globalPosition.dx - _from) * _way),
          child: _ring
              ? Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Container(
                    width: MacSizes.ring,
                    color: MacStyle.of(context).accent,
                  ),
                )
              : const SizedBox.expand(),
        ),
      ),
    ),
  );
}

/// The mount manager is where a mount is made, and only from then on does
/// anything ask for them. It is a dialog, and closing one builds this again.
List<MountInfo> macMountsOf(BuildContext context, WidgetRef ref) {
  ModalRoute.isCurrentOf(context);
  return ref.exists(mountControllerProvider)
      ? ref.watch(mountControllerProvider)
      : const [];
}

/// One line that the arrow keys go to.
typedef _Line = ({
  String id,
  String section,
  SideBarGroup group,
  KitPlace? place,
  CloudRow? folder,

  /// The folder of clouds it is in; empty for none.
  String inside,
});

class _Places extends ConsumerStatefulWidget {
  const _Places();

  @override
  ConsumerState<_Places> createState() => _PlacesState();
}

class _PlacesState extends ConsumerState<_Places> {
  final _scroll = ScrollController();
  final _nodes = <String, FocusNode>{};
  List<_Line> _lines = const [];

  /// The line the keyboard was on last.
  String? _cursor;

  @override
  void dispose() {
    for (final n in _nodes.values) {
      n.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  FocusNode _node(String id) => _nodes.putIfAbsent(id, () {
    final node = FocusNode(debugLabel: 'place $id');
    node.addListener(() {
      if (!node.hasPrimaryFocus || _cursor == id) return;
      _cursor = id;
      // Not while the focus is telling everyone about its change.
      scheduleMicrotask(() {
        if (mounted && _cursor == id) _onlyStop(id);
      });
    });
    return node;
  });

  /// Tab and F6 stop at one line; the arrows go to the others.
  void _onlyStop(String? id) {
    for (final e in _nodes.entries) {
      e.value.skipTraversal = e.key != id;
    }
  }

  // -- What a line does -------------------------------------------------------

  void _open(KitPlace place) {
    final inTab = primaryPressed();
    // Over the files it has done its work.
    ref.read(sidePanesProvider.notifier).close();
    if (inTab) return openPlaceInTab(ref, place);
    openPlace(ref, place);
    macFocusFiles(ref);
  }

  void _menu(KitPlace place, Offset at) =>
      showMacPlaceMenu(context, ref, place, at: at);

  void _folderMenu(CloudRow row, Offset at) => unawaited(
    showMacMenuRows(
      context,
      kitCloudFolderRows(ref, macSide, row.folder),
      at: at,
      title: displayName(row.name),
    ),
  );

  void _fold(String section, bool folded) {
    ref
        .read(macFoldedProvider.notifier)
        .fold(
          section,
          folded,
          shown: ref.read(macFoldedProvider) ?? MacFolded.atFirst,
        );
    if (folded && _lineAt(_focused)?.section == section) {
      _go('title $section');
    }
  }

  // -- The keyboard -----------------------------------------------------------

  String? get _focused =>
      _nodes.entries.where((e) => e.value.hasPrimaryFocus).firstOrNull?.key;

  _Line? _lineAt(String? id) => _lines.where((l) => l.id == id).firstOrNull;

  void _go(String id) {
    final node = _nodes[id];
    if (node == null) return;
    node.requestFocus();
    final at = node.context;
    if (at == null) return;
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      unawaited(Scrollable.ensureVisible(at, alignmentPolicy: policy));
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final id = _focused;
    final at = _lines.indexWhere((l) => l.id == id);
    final keys = HardwareKeyboard.instance;
    if (e is KeyUpEvent || at < 0 || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final line = _lines[at];
    final title = line.id.startsWith('title ');
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      // Holding it down must not list a folder over and over.
      if (e is KeyDownEvent) {
        Actions.maybeInvoke(_nodes[id]!.context!, const ActivateIntent());
      }
      return KeyEventResult.handled;
    }
    if (macIsMenuKey(e)) {
      final box = _nodes[id]!.context!.findRenderObject()! as RenderBox;
      final under = box.localToGlobal(Offset(24, box.size.height));
      if (e is! KeyDownEvent) return KeyEventResult.handled;
      if (title) {
        showMacGroupMenu(context, ref, line.group, at: under);
      } else if (line.place case final place?) {
        _menu(place, under);
      } else if (line.folder case final folder?) {
        _folderMenu(folder, under);
      }
      return KeyEventResult.handled;
    }
    if (keys.isControlPressed || keys.isMetaPressed || keys.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final left = rtl
        ? LogicalKeyboardKey.arrowRight
        : LogicalKeyboardKey.arrowLeft;
    final right = rtl
        ? LogicalKeyboardKey.arrowLeft
        : LogicalKeyboardKey.arrowRight;
    if (key == LogicalKeyboardKey.arrowDown) {
      if (at + 1 < _lines.length) _go(_lines[at + 1].id);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      if (at > 0) _go(_lines[at - 1].id);
    } else if (key == LogicalKeyboardKey.home) {
      _go(_lines.first.id);
    } else if (key == LogicalKeyboardKey.end) {
      _go(_lines.last.id);
    } else if (key == left) {
      final folder = line.folder;
      if (title) {
        _fold(line.section, true);
      } else if (folder != null && folder.open && !folder.empty) {
        foldCloudRow(ref, folder, open: false);
      } else {
        // To the folder it is in, or the title.
        final up = folder?.parent ?? line.inside;
        _go(up.isEmpty ? 'title ${line.section}' : 'folder $up');
      }
    } else if (key == right) {
      if (title) _fold(line.section, false);
      if (line.folder case final folder? when !folder.empty) {
        foldCloudRow(ref, folder, open: true);
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // -- What is shown ----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final here = ref.watch(
      paneProvider(ref.watch(activePaneProvider)).select(
        (p) => p.remote == null ? null : placeKey(p.remote!, p.openFolder),
      ),
    );
    final remotes = ref.watch(remotePlacesProvider);
    final clouds = ref.watch(cloudRowsProvider).valueOrNull ?? const [];
    final folded = ref.watch(macFoldedProvider) ?? MacFolded.atFirst;
    final mounts = macMountsOf(context, ref);
    final needsGrant = ref.watch(foldersNeedGrantProvider);
    final sections = [
      for (final g in macSide.watchGroups(ref))
        (
          g,
          macSide.nameOf(g)!,
          switch (g) {
            SideBarGroup.pins => macSide.watchPins(ref),
            SideBarGroup.clouds => [for (final r in clouds) ?r.place],
            SideBarGroup.explorer => ref.watch(explorerPlacesOnceProvider),
            SideBarGroup.computer => ref.watch(drivePlacesProvider),
          },
        ),
    ];
    // The deepest place that holds the open folder.
    KitPlace? current;
    for (final p in [for (final (_, _, places) in sections) ...places]) {
      if (here == null || !placeIsWithin(here, p.address)) continue;
      if (p.address.length > (current?.address.length ?? 0)) current = p;
    }

    final lines = <_Line>[];
    final rows = <Widget>[];
    for (final (group, title, places) in sections) {
      final cloud = group == SideBarGroup.clouds;
      final pins = group == SideBarGroup.pins;
      // Where a folder of this computer is only there once it was added, the
      // way to do that is on the page and not only in a menu.
      final addsFolder = pins && needsGrant;
      if (places.isEmpty && !pins && !cloud) continue;
      final closed = folded.contains(title);
      // The gaps between its places, which those of a disk have not.
      KitGap? gap(int at) => switch (group) {
        SideBarGroup.pins => kitGapAt(SideBarList.pins, places, at),
        SideBarGroup.clouds => kitGapAt(SideBarList.clouds, places, at),
        SideBarGroup.explorer || SideBarGroup.computer => null,
      };
      final last = gap(places.length);
      void add(
        String id,
        Widget row, {
        KitPlace? place,
        CloudRow? cloudRow,
        bool heading = false,
        KitGap? above,
        KitGap? below,
        KitGap? whole,
        void Function(Offset at)? onMenu,
      }) {
        final folder = cloudRow?.isFolder ?? false ? cloudRow : null;
        lines.add((
          id: id,
          section: title,
          group: group,
          place: place,
          folder: folder,
          inside: cloudRow?.parent ?? '',
        ));
        rows.add(
          KitSideRow(
            key: ValueKey(id),
            place: place,
            heading: heading,
            folder: heading && cloud ? '' : folder?.folder,
            group: group,
            above: above,
            below: below,
            whole: whole,
            onMenu: onMenu,
            child: row,
          ),
        );
      }

      void groupMenu(Offset at) =>
          showMacGroupMenu(context, ref, group, at: at);
      add(
        'title $title',
        MacSidebarTitle(
          title,
          folded: closed,
          onFold: () => _fold(title, !closed),
          onMenu: groupMenu,
          focusNode: _node('title $title'),
        ),
        heading: true,
        whole: !pins
            ? null
            : closed
            ? last
            : gap(0),
        below: pins && closed ? last : null,
        onMenu: groupMenu,
      );
      if (closed) continue;
      // Nothing from another program can be dropped where a folder has to be
      // added first, so there the row for that stands alone.
      if (pins && places.isEmpty && !addsFolder) {
        rows.add(
          KitSideRow(
            key: const ValueKey('no favorites'),
            group: group,
            whole: last,
            below: last,
            child: const MacSidebarHint('Drag a folder here to pin it'),
          ),
        );
      }
      final inRows = cloud
          ? clouds
          : placeRowsOf(pins ? SideBarList.pins : null, places);
      for (final line in inRows) {
        final p = line.place;
        if (p == null) {
          final id = 'folder ${line.folder}';
          add(
            id,
            MacSidebarRow(
              glyph: line.open && !line.empty ? Glyph.folderOpen : Glyph.folder,
              label: displayName(line.name),
              depth: line.depth,
              expanded: line.empty ? null : line.open,
              selected: current == null && here != null && line.hides(here),
              accent: false,
              focusNode: _node(id),
              onTap: () => foldCloudRow(ref, line),
              onMenu: (at) => _folderMenu(line, at),
            ),
            cloudRow: line,
            above: line.above,
            below: line.below,
            onMenu: (at) => _folderMenu(line, at),
          );
          continue;
        }
        final mount = !p.remote.isLocal && p.path.isEmpty
            ? mounts.where((m) => m.fs == p.remote.fs).firstOrNull
            : null;
        final id = '$title ${p.address}';
        final row = MacPlaceDropArea(
          place: p,
          borderRadius: BorderRadius.circular(MacSizes.sidebarRadius),
          child: MacSidebarRow(
            glyph: macPlaceGlyph(p),
            remote: p.path.isEmpty ? p.remote : null,
            label: p.label,
            depth: line.depth,
            // Only one of them, where a favorite and a remote are the same.
            selected: identical(p, current),
            accent: group != SideBarGroup.computer,
            focusNode: _node(id),
            tooltip: p.path.isEmpty || p.remote.isLocal
                ? null
                : '${displayName(p.remote.name)}:${displayName(p.path)}',
            onTap: () => _open(p),
            onNewTab: () => openPlaceInTab(ref, p),
            onMenu: (at) => _menu(p, at),
            trailing: p.path.isNotEmpty
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MacTransferRing(remote: p.remote),
                      if (mount != null)
                        ExcludeFocus(
                          child: MacToolbarButton(
                            glyph: Glyph.eject,
                            label: 'Eject ${mount.mountPoint}',
                            size: 22,
                            onPressed: () => macEject(context, ref, mount),
                          ),
                        ),
                    ],
                  ),
          ),
        );
        add(
          id,
          row,
          place: p,
          cloudRow: line,
          above: line.above,
          below: line.below,
          onMenu: (at) => _menu(p, at),
        );
      }
      if (addsFolder) {
        add(
          'addFolder',
          above: last,
          whole: last,
          MacSidebarRow(
            glyph: Glyph.add,
            label: kMacAddFolder,
            accent: false,
            focusNode: _node('addFolder'),
            onTap: () =>
                AppCommands.addLocation.call(CommandScope(context, ref)),
          ),
        );
      }
      if (!cloud) continue;
      if (ref.watch(cloudsNoteProvider) case final note?) {
        // Only to be read, so no line for the arrow keys.
        rows.add(
          KitSideRow(
            key: const ValueKey('clouds note'),
            group: group,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.x4,
                vertical: Space.x1,
              ),
              child: Text(
                displayText(note),
                style: s.text(12, color: s.detail),
              ),
            ),
          ),
        );
      } else if (remotes.hasError && clouds.isEmpty) {
        add(
          'retry',
          MacSidebarRow(
            glyph: Glyph.warning,
            label: 'Not loaded. Try again',
            accent: false,
            focusNode: _node('retry'),
            onTap: () => ref.invalidate(remotesProvider),
          ),
        );
      }
      add(
        'add',
        MacSidebarRow(
          glyph: Glyph.add,
          label: 'Add a remote\u2026',
          accent: false,
          focusNode: _node('add'),
          onTap: () => AppCommands.addRemote.call(CommandScope(context, ref)),
        ),
      );
      if (ref.watch(quickConnectAllowedProvider)) {
        add(
          'quick',
          MacSidebarRow(
            glyph: Glyph.bolt,
            label: 'Quick Connect\u2026',
            accent: false,
            focusNode: _node('quick'),
            onTap: () =>
                AppCommands.quickConnect.call(CommandScope(context, ref)),
          ),
        );
      }
    }
    _lines = lines;
    final ids = {for (final l in lines) l.id};
    if (!ids.contains(_cursor)) _cursor = null;
    _onlyStop(
      _cursor ??
          lines.where((l) => identical(l.place, current)).firstOrNull?.id ??
          lines.where((l) => l.place != null).firstOrNull?.id ??
          lines.first.id,
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Sidebar',
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        child: KitSideList(
          side: macSide,
          look: macSideLook(context),
          scroll: _scroll,
          child: CustomScrollView(
            controller: _scroll,
            primary: false,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: rows,
                ),
              ),
              // Folders dropped below the last row are pinned too.
              SliverFillRemaining(
                hasScrollBody: false,
                child: KitSideRow(
                  whole: (list: SideBarList.pins, before: null, into: ''),
                  child: SizedBox(
                    width: double.infinity,
                    height: 2 * s.size.sidebarRow,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

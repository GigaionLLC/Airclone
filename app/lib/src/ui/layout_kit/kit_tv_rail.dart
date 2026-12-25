import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import 'places.dart';
import 'transfers.dart';
import '../theme/tokens.dart';
import 'kit_tv_look.dart';
import 'kit_tv_menus.dart';
import 'kit_tv_parts.dart';

/// The pages of the television form.
enum KitTvPage { files, transfers, settings }

/// The rail on the left: the start page, pins and remotes, and under them Transfers
/// and Settings, which are always in sight.
class KitTvRail extends ConsumerStatefulWidget {
  const KitTvRail({
    super.key,
    required this.page,
    required this.onPlace,
    required this.onPage,
  });

  final KitTvPage page;

  /// Null is the start page.
  final ValueChanged<KitPlace?> onPlace;
  final ValueChanged<KitTvPage> onPage;

  @override
  ConsumerState<KitTvRail> createState() => KitTvRailState();
}

class KitTvRailState extends ConsumerState<KitTvRail> {
  /// By place, null for the start page, or by page.
  final _nodes = <Object?, FocusNode>{};
  Object? _current;
  final _scroll = ScrollController();

  /// Whether there is more of the list above and below what is in sight.
  (bool, bool) _more = (false, false);

  bool _measured(ScrollMetrics m) {
    final more = (m.extentBefore > 1, m.extentAfter > 1);
    if (more != _more) {
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (mounted) setState(() => _more = more);
        })
        ..scheduleFrame();
    }
    return false;
  }

  /// Where the window is stays in sight, whoever took it there.
  void _showCurrent() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = _nodes[_current]?.context;
    if (context == null || !context.mounted) return;
    // The first row brings the start of the list along.
    if (_current == null && _scroll.hasClients) return _scroll.jumpTo(0);
    kitTvReveal(context);
  });

  FocusNode _node(Object? of) => _nodes.putIfAbsent(
    of,
    () => FocusNode(debugLabel: 'rail ${of ?? 'home'}'),
  );

  /// Puts the focus on where the window is now.
  void focusCurrent() => _node(_current).requestFocus();

  @override
  void dispose() {
    for (final n in _nodes.values) {
      n.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  /// The row for where the active pane is: the deepest one it is in.
  Object? _whereIn(List<KitPlace> places) {
    if (widget.page != KitTvPage.files) return widget.page;
    final (remote, path) = ref.watch(
      paneProvider(
        ref.watch(activePaneProvider),
      ).select((s) => (s.remote, s.path)),
    );
    if (remote == null) return null;
    final here = placeKey(remote, path);
    KitPlace? best;
    for (final p in places) {
      if (placeIsWithin(here, p.address) &&
          p.address.length > (best?.address.length ?? -1)) {
        best = p;
      }
    }
    return best;
  }

  /// The list fades out at an end where it goes on. Only over a third of a row:
  /// the row at that end can be the one that shows where the window is.
  Widget _faded(Widget list) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (box) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        _more.$1 ? Colors.transparent : Colors.black,
        Colors.black,
        Colors.black,
        _more.$2 ? Colors.transparent : Colors.black,
      ],
      stops: [0, 16 / max(box.height, 64), 1 - 16 / max(box.height, 64), 1],
    ).createShader(box),
    child: list,
  );

  @override
  Widget build(BuildContext context) {
    final s = KitTvLook.of(context);
    final tv = KitTvTheme.of(context);
    final side = tv.side;
    final groups = [
      for (final g in side.watchGroups(ref))
        for (final (group, title) in tv.railGroups)
          if (group.inSide == g)
            (
              title,
              switch (group) {
                KitTvGroup.favorites => side.watchPins(ref),
                KitTvGroup.disks => ref.watch(drivePlacesProvider),
                KitTvGroup.remotes =>
                  ref.watch(remotePlacesProvider).valueOrNull ??
                      const <KitPlace>[],
              },
            ),
    ];
    final places = [for (final (_, places) in groups) ...places];
    final was = _current;
    _current = _whereIn(places);
    if (was != _current) _showCurrent();
    final transfers = ref.watch(transferSummaryProvider);

    Widget item(
      Object? of,
      String label,
      Widget Function(KitTvLook s) icon, {
      String? note,
    }) {
      final place = of is KitPlace ? of : null;
      final height = kitTvHeight(context, 44);
      // Level with the first line of a name that takes several.
      Widget beside(Widget child) => SizedBox(
        height: height,
        child: Center(widthFactor: 1, child: child),
      );
      return Padding(
        key: ValueKey(of ?? 'home'),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: KitTvItem(
          label: note == null || note.isEmpty ? label : '$label, $note',
          focusNode: _node(of),
          selected: _current == of,
          onOpen: () =>
              of is KitTvPage ? widget.onPage(of) : widget.onPlace(place),
          onMenu: place == null
              ? null
              : () => showKitTvPlaceMenu(context, ref, place, rail: true),
          builder: (s) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 24,
                height: height,
                child: Center(child: icon(s)),
              ),
              const SizedBox(width: Space.x3),
              Expanded(
                child: KitTvName(
                  label,
                  look: s,
                  rowHeight: height,
                  style: s.font(s.body, strong: _current == of),
                ),
              ),
              // Very large letters leave room for only one of them.
              if (note != null &&
                  note.isNotEmpty &&
                  MediaQuery.textScalerOf(context).scale(10) <= 13)
                beside(
                  Text(
                    note,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: s.small,
                      color: transfers.mood == TransferMood.failed
                          ? s.error
                          : s.muted,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    // Some side bars have a line between the groups instead of a title.
    Widget heading(String text) => text.isEmpty
        ? Divider(height: Space.x4, color: s.line)
        : Padding(
            padding: const EdgeInsets.fromLTRB(Space.x3, Space.x3, 0, Space.x1),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: s.font(s.small, muted: true),
            ),
          );
    Widget Function(KitTvLook s) glyph(KitTvIcon icon) =>
        (s) => tv.icon(icon, size: 24, color: s.accent);

    return KitTvKeeper(
      onCheck: (_) {
        // The row it was on is gone, such as a remote that was deleted.
        final scope = FocusScope.of(context, createDependency: false);
        if (scope.hasPrimaryFocus) focusCurrent();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (n) => _measured(n.metrics),
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: (n) => _measured(n.metrics),
                child: _faded(
                  SingleChildScrollView(
                    controller: _scroll,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        item(null, tv.words.home, glyph(KitTvIcon.home)),
                        for (final (title, places) in groups) ...[
                          if (places.isNotEmpty) heading(title),
                          for (final p in places)
                            item(p, p.label, (s) => tv.placeIcon(p, 24, s)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Divider(height: Space.x3, color: s.line),
          item(
            KitTvPage.transfers,
            tv.words.transfers,
            glyph(KitTvIcon.transfers),
            note: transfers.mood == TransferMood.done
                ? 'Done'
                : transfers.short,
          ),
          item(
            KitTvPage.settings,
            tv.words.settings,
            glyph(KitTvIcon.settings),
          ),
        ],
      ),
    );
  }
}

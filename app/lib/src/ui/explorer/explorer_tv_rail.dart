import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../layout_kit/places.dart';
import '../layout_kit/transfers.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'explorer_nav_pane_row.dart' show explorerIconOf;
import 'explorer_nav_row_path.dart';
import 'explorer_style.dart';
import 'explorer_tv_commands.dart';
import 'explorer_tv_parts.dart';

/// The pages of the television form.
enum ExplorerTvPage { files, transfers, settings }

/// The rail on the left: This PC, pins and remotes, and under them Transfers
/// and Settings, which are always in sight.
class ExplorerTvRail extends ConsumerStatefulWidget {
  const ExplorerTvRail({
    super.key,
    required this.page,
    required this.onPlace,
    required this.onPage,
  });

  final ExplorerTvPage page;

  /// Null is This PC.
  final ValueChanged<KitPlace?> onPlace;
  final ValueChanged<ExplorerTvPage> onPage;

  static const width = 208.0;

  @override
  ConsumerState<ExplorerTvRail> createState() => ExplorerTvRailState();
}

class ExplorerTvRailState extends ConsumerState<ExplorerTvRail> {
  /// By place, null for This PC, or by page.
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
    explorerTvReveal(context);
  });

  FocusNode _node(Object? of) => _nodes.putIfAbsent(
    of,
    () => FocusNode(debugLabel: 'rail ${of ?? 'This PC'}'),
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
    if (widget.page != ExplorerTvPage.files) return widget.page;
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
    final s = ExplorerStyle.of(context);
    final pins = ref.watch(pinnedPlacesProvider);
    final clouds = ref.watch(remotePlacesProvider).valueOrNull ?? const [];
    final places = [...pins, ...clouds];
    final was = _current;
    _current = _whereIn(places);
    if (was != _current) _showCurrent();
    final transfers = ref.watch(transferSummaryProvider);

    Widget item(Object? of, String label, Widget icon, {String? note}) {
      final place = of is KitPlace ? of : null;
      final height = explorerTvHeight(context, 44);
      // Level with the first line of a name that takes several.
      Widget beside(Widget child) => SizedBox(
        height: height,
        child: Center(widthFactor: 1, child: child),
      );
      return Padding(
        key: ValueKey(of ?? 'This PC'),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: ExplorerTvItem(
          label: note == null || note.isEmpty ? label : '$label, $note',
          focusNode: _node(of),
          selected: _current == of,
          onOpen: () =>
              of is ExplorerTvPage ? widget.onPage(of) : widget.onPlace(place),
          onMenu: place == null
              ? null
              : () => showExplorerTvPlaceMenu(context, ref, place),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 24,
                height: height,
                child: Center(child: icon),
              ),
              const SizedBox(width: Space.x3),
              Expanded(
                child: OverflowName(
                  label,
                  rowHeight: height,
                  style: ExplorerTvText.of(s, 16, strong: _current == of),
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
                      fontSize: ExplorerTvText.small,
                      color: transfers.mood == TransferMood.failed
                          ? s.c.error
                          : s.c.textMuted,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.x3, Space.x3, 0, Space.x1),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ExplorerTvText.of(s, ExplorerTvText.small, muted: true),
      ),
    );
    Widget glyph(IconData icon) => Icon(icon, size: 24, color: s.c.primary);

    return ExplorerTvKeeper(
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
                        item(
                          null,
                          kExplorerHome,
                          glyph(FluentIcons.desktop_24_regular),
                        ),
                        if (pins.isNotEmpty) heading('Folders'),
                        for (final p in pins)
                          item(p, p.label, explorerIconOf(p, 24)),
                        if (clouds.isNotEmpty) heading('Cloud'),
                        for (final p in clouds)
                          item(p, p.label, explorerIconOf(p, 24)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Divider(height: Space.x3, color: s.c.border),
          item(
            ExplorerTvPage.transfers,
            'Transfers',
            glyph(FluentIcons.arrow_swap_24_regular),
            note: transfers.mood == TransferMood.done
                ? 'Done'
                : transfers.short,
          ),
          item(
            ExplorerTvPage.settings,
            'Settings',
            glyph(FluentIcons.settings_24_regular),
          ),
        ],
      ),
    );
  }
}

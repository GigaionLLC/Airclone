import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../theme/tokens.dart';
import 'explorer_nav_pane_label.dart';
import 'explorer_nav_pane_place.dart';
import 'explorer_nav_pane_row.dart' show explorerIconOf;
import 'explorer_nav_row_path.dart' show kExplorerHome;
import 'explorer_style.dart';
import 'explorer_transfers_state.dart';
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
  final ValueChanged<ExplorerPlace?> onPlace;
  final ValueChanged<ExplorerTvPage> onPage;

  static const width = 208.0;

  @override
  ConsumerState<ExplorerTvRail> createState() => ExplorerTvRailState();
}

class ExplorerTvRailState extends ConsumerState<ExplorerTvRail> {
  /// By place, null for This PC, or by page.
  final _nodes = <Object?, FocusNode>{};
  Object? _current;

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
    super.dispose();
  }

  /// The row for where the active pane is: the deepest one it is in.
  Object? _whereIn(List<ExplorerPlace> places) {
    if (widget.page != ExplorerTvPage.files) return widget.page;
    final (remote, path) = ref.watch(
      paneProvider(
        ref.watch(activePaneProvider),
      ).select((s) => (s.remote, s.path)),
    );
    if (remote == null) return null;
    final here = explorerAddress(remote, path);
    ExplorerPlace? best;
    for (final p in places) {
      if (explorerIsWithin(here, p.address) &&
          p.address.length > (best?.address.length ?? -1)) {
        best = p;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final pins = ref.watch(explorerPinsProvider);
    final clouds = ref.watch(explorerRemotesProvider).valueOrNull ?? const [];
    final places = [...pins, ...clouds];
    _current = _whereIn(places);
    final transfers = ref.watch(explorerTransferSummaryProvider);

    Widget item(Object? of, String label, Widget icon, {String? note}) {
      final place = of is ExplorerPlace ? of : null;
      return Padding(
        key: ValueKey(of ?? 'This PC'),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: SizedBox(
          height: explorerTvHeight(context, 44),
          child: ExplorerTvItem(
            label: note == null || note.isEmpty ? label : '$label, $note',
            focusNode: _node(of),
            selected: _current == of,
            onOpen: () => of is ExplorerTvPage
                ? widget.onPage(of)
                : widget.onPlace(place),
            onMenu: place == null
                ? null
                : () => showExplorerTvPlaceMenu(context, ref, place),
            child: Row(
              children: [
                SizedBox(width: 24, child: icon),
                const SizedBox(width: Space.x3),
                Expanded(
                  child: ExplorerPlaceLabel(
                    label,
                    style: ExplorerTvText.of(s, 16, strong: _current == of),
                  ),
                ),
                // Very large letters leave room for only one of them.
                if (note != null &&
                    note.isNotEmpty &&
                    MediaQuery.textScalerOf(context).scale(10) <= 13)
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
              ],
            ),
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
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  item(
                    null,
                    kExplorerHome,
                    glyph(FluentIcons.desktop_24_regular),
                  ),
                  if (pins.isNotEmpty) heading('Folders'),
                  for (final p in pins) item(p, p.label, explorerIconOf(p, 24)),
                  if (clouds.isNotEmpty) heading('Cloud'),
                  for (final p in clouds)
                    item(p, p.label, explorerIconOf(p, 24)),
                ],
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

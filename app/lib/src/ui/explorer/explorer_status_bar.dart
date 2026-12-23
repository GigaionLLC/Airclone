import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/bandwidth_controller.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart';
import '../../state/thumbnail_load.dart';
import '../format.dart';
import '../layout_kit/text_size.dart';
import '../op_failure.dart';
import '../size_total.dart';
import '../theme/tokens.dart';
import '../thumbnail_load_status.dart';
import 'explorer_bandwidth.dart';
import 'explorer_form.dart';
import 'explorer_style.dart';
import 'explorer_transfers.dart';
import 'explorer_transfers_parts.dart';

/// The left side of the status bar. A null part is not shown.
@immutable
class ExplorerStatusTexts {
  const ExplorerStatusTexts({
    this.items,
    this.itemsHint,
    this.selected,
    this.size,
    this.sizeHint,
  });

  final String? items;

  /// What [items] leaves unsaid.
  final String? itemsHint;
  final String? selected;
  final String? size;

  /// What [size] leaves out, or why there is none.
  final String? sizeHint;

  static String _n(int n, String one, [String? many]) =>
      n == 1 ? '1 $one' : '${groupedNumber(n)} ${many ?? '${one}s'}';

  /// For a page without files, such as This PC.
  factory ExplorerStatusTexts.landing({int? items, int selected = 0}) =>
      ExplorerStatusTexts(
        items: items == null ? null : _n(items, 'item'),
        selected: selected == 0 ? null : '${_n(selected, 'item')} selected',
      );

  factory ExplorerStatusTexts.of(BrowserState st) {
    if (st.remote == null || st.activeIsConsole) {
      return const ExplorerStatusTexts();
    }
    final (items, itemsHint) = _items(st);
    final search = st.search;
    final picked = search.inSubfolders
        ? [
            for (final h in search.hits)
              if (h.absPath == search.selectedPath) h.entry,
          ]
        : st.viewMode == ViewMode.tree
        ? [for (final r in st.selectedTreeRows) ?r.entry]
        : st.selectedEntries;
    final total = SizeTotal.ofFiles(picked);
    return ExplorerStatusTexts(
      items: items,
      itemsHint: itemsHint,
      selected: picked.isEmpty ? null : '${_n(picked.length, 'item')} selected',
      size: picked.isEmpty ? null : total.label,
      sizeHint: picked.isEmpty ? null : total.missing,
    );
  }

  static String _withHidden(String count, int hidden) =>
      hidden == 0 ? count : '$count (${groupedNumber(hidden)} hidden)';

  static (String?, String?) _items(BrowserState st) {
    final s = st.search;
    if (s.inSubfolders) {
      final in_ = 'Searched ${_n(s.scanned, 'item')} in this folder and below';
      return switch (s.status) {
        SearchScanStatus.scanning => ('Searching...', null),
        SearchScanStatus.error => ('Search failed', null),
        SearchScanStatus.cancelled => ('Search stopped', null),
        SearchScanStatus.idle => (null, null),
        SearchScanStatus.done when st.filter.trim().isEmpty => (null, null),
        // A search that did not look everywhere must not sound final.
        SearchScanStatus.done when s.truncated || s.hiddenNames > 0 => (
          _withHidden(
            '${_n(s.hits.length, 'match', 'matches')} so far',
            s.leftOut,
          ),
          s.truncated
              ? '$in_. There is more that was not searched.'
              : '$in_. ${_n(s.hiddenNames, 'name')} could not be read.',
        ),
        SearchScanStatus.done => (
          _withHidden(_n(s.hits.length, 'match', 'matches'), s.leftOut),
          in_,
        ),
      };
    }
    // An empty list only means "0 items" once the folder has been read.
    if (st.entries.isEmpty) {
      if (st.loading) return ('Loading...', null);
      if (st.error != null) return ('Not loaded', null);
    }
    final hidden = st.leftOutIn(st.path);
    final all = _n(st.entries.length - hidden, 'item');
    final text = _withHidden(
      st.filter.trim().isEmpty
          ? all
          : '${groupedNumber(st.visibleEntries.length)} of $all',
      hidden,
    );
    return (
      text,
      st.isStale
          ? 'The last refresh failed, so this may be out of date'
          : st.hiddenUndecryptable > 0
          ? 'Not counting ${_n(st.hiddenUndecryptable, 'name')} '
                'that could not be decrypted'
          : null,
    );
  }
}

/// The active pane's texts, kept so that a progress tick does not add up the
/// selection again.
final _paneTextsProvider = Provider.autoDispose<ExplorerStatusTexts>(
  (ref) => ExplorerStatusTexts.of(
    ref.watch(paneProvider(ref.watch(activePaneProvider))),
  ),
);

/// Parts of the bar in the order they are given up when space runs out. Each
/// one is also somewhere else: the views in the View menu, the size in the
/// details pane. The transfer button, the bandwidth limit and the engine's
/// icon always stay.
enum ExplorerStatusPart {
  transferText,
  size,
  engineText,
  views,
  items,
  selected,
}

/// Which parts to leave out so that [widths] fit in [room].
Set<ExplorerStatusPart> explorerStatusDropped(
  Map<ExplorerStatusPart, double> widths,
  double room,
) {
  final gone = <ExplorerStatusPart>{};
  var need = widths.values.fold(0.0, (a, b) => a + b);
  for (final part in ExplorerStatusPart.values) {
    if (need <= room) break;
    if (!widths.containsKey(part)) continue;
    need -= widths[part]!;
    gone.add(part);
  }
  return gone;
}

/// What the engine is doing, or null when it is ready.
(String text, bool problem)? explorerEngineText(EnginePhase phase) =>
    switch (phase) {
      EnginePhase.ready => null,
      EnginePhase.idle ||
      EnginePhase.locating ||
      EnginePhase.starting => ('Engine starting...', false),
      EnginePhase.provisioning => ('Setting up the engine...', false),
      EnginePhase.needsPassword => ('Engine needs your password', true),
      EnginePhase.notInstalled => ('Engine not installed', true),
      EnginePhase.error => ('Engine error', true),
    };

/// Counts, engine, transfers, bandwidth limit and view switches.
class ExplorerStatusBar extends ConsumerWidget {
  const ExplorerStatusBar({super.key, this.landing, this.onShowAllTransfers});

  /// Shown instead of the pane's own counts, for a page that is not a folder.
  final ExplorerStatusTexts? landing;

  /// Opens the jobs dock with the recent activity.
  final VoidCallback? onShowAllTransfers;

  static const _pad = Space.x3;
  static const _gap = Space.x3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final sizing = ExplorerSizing.of(context);
    final viewWidth = sizing.touch ? ExplorerSizing.touching : 26.0;
    final side = ref.watch(activePaneProvider);
    // The view as this layout shows it: List and Tiles are not Details, though
    // the pane calls all three a list.
    ref.watch(explorerViewProvider);
    final views = ref.read(explorerViewProvider.notifier);
    final view = ref.watch(
      paneProvider(side).select(
        (st) => landing != null || st.remote == null || st.activeIsConsole
            ? null
            : views.viewOf(st),
      ),
    );
    final ExplorerStatusTexts texts = landing ?? ref.watch(_paneTextsProvider);
    final sum = ref.watch(transferSummaryProvider);
    final (phase, message) = ref.watch(
      engineControllerProvider.select((e) => (e.phase, e.message)),
    );
    final engine = explorerEngineText(phase);
    final limit = ref.watch(bandwidthControllerProvider);
    final loading = ref.watch(thumbnailLoadProvider);

    final font = DefaultTextStyle.of(
      context,
    ).style.merge(TextStyle(fontSize: 12, height: 1.2, color: s.c.text));
    final scaler = MediaQuery.textScalerOf(context);
    double measure(String text) {
      final p = TextPainter(
        text: TextSpan(text: text, style: font),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = p.width;
      p.dispose();
      return w.ceilToDouble() + 1;
    }

    const divider = _gap * 2 + 1;
    // Icon, its gap and the padding of [ExplorerBandwidthButton].
    final bandwidth = max(
      sizing.touch ? ExplorerSizing.touching : 0.0,
      measure(limit.isLimited ? rateLabel(limit.rate) : '∞') +
          16 +
          Space.x1 * 5,
    );

    return Container(
      height: scaledHeight(context, sizing.statusBar),
      decoration: BoxDecoration(
        color: s.content,
        border: Border(top: BorderSide(color: s.c.border)),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final gone = explorerStatusDropped(
            {
              ExplorerStatusPart.transferText:
                  measure(sum.text) - measure(sum.short),
              if (texts.size case final t?)
                ExplorerStatusPart.size: measure(t) + divider,
              if (engine != null)
                ExplorerStatusPart.engineText: measure(engine.$1) + Space.x1,
              if (view != null)
                ExplorerStatusPart.views: 2 * (viewWidth + 2) + Space.x1,
              if (texts.items case final t?)
                ExplorerStatusPart.items: measure(t) + divider,
              if (texts.selected case final t?)
                ExplorerStatusPart.selected: measure(t) + divider,
            },
            box.maxWidth -
                _pad * 2 -
                _gap -
                1 - // the announcer
                measure(sum.short) -
                ExplorerTransferChip.frameOf(sum) -
                Space.x1 -
                bandwidth -
                (loading == null
                    ? 0
                    : measure(thumbnailLoadText(loading)) +
                          ThumbnailLoadStatus.frame) -
                (engine == null ? 0 : 16),
          );
          bool has(ExplorerStatusPart p) => !gone.contains(p);

          Widget text(String t, [String? hint]) {
            final w = Text(
              t,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: font,
            );
            return hint == null ? w : Tooltip(message: hint, child: w);
          }

          // With the size gone, or never known, its hint moves to the count.
          final size = has(ExplorerStatusPart.size) ? texts.size : null;
          final sizeHint = size != null || texts.selected == null
              ? null
              : [?texts.size, ?texts.sizeHint].join('. ');
          final left = [
            if (engine != null)
              _Engine(
                text: engine.$1,
                problem: engine.$2,
                detail: message == null ? null : failureReason(message),
                showText: has(ExplorerStatusPart.engineText),
                font: font,
              ),
            if (has(ExplorerStatusPart.items))
              if (texts.items case final t?) text(t, texts.itemsHint),
            if (has(ExplorerStatusPart.selected))
              if (texts.selected case final t?)
                text(t, sizeHint == '' ? null : sizeHint),
            if (size != null) text(size, texts.sizeHint),
          ];
          return Row(
            children: [
              const SizedBox(width: _pad),
              Expanded(
                child: Row(
                  children: [
                    for (final (i, part) in left.indexed) ...[
                      if (i > 0)
                        Container(
                          width: 1,
                          height: 14,
                          margin: const EdgeInsets.symmetric(horizontal: _gap),
                          color: s.c.borderStrong,
                        ),
                      // Only the last one can meet a too small space.
                      Flexible(flex: i == left.length - 1 ? 1 : 0, child: part),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: _gap),
              ThumbnailLoadStatus(style: font),
              ExplorerTransferChip(
                summary: sum,
                short: !has(ExplorerStatusPart.transferText),
                barWidth: box.maxWidth,
                onShowAll: onShowAllTransfers,
              ),
              const SizedBox(width: Space.x1),
              const ExplorerBandwidthButton(),
              if (view != null && has(ExplorerStatusPart.views)) ...[
                const SizedBox(width: Space.x1),
                for (final (to, icon, name) in const [
                  (
                    ExplorerView.details,
                    FluentIcons.apps_list_20_regular,
                    'Details view',
                  ),
                  (
                    ExplorerView.large,
                    FluentIcons.image_20_regular,
                    'Large icons',
                  ),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: StatusIconButton(
                      icon: icon,
                      tooltip: name,
                      on: view == to,
                      onPressed: () => views.choose(side, to),
                      width: viewWidth,
                      height: scaledHeight(context, sizing.statusButton),
                    ),
                  ),
              ],
              const SizedBox(width: _pad),
            ],
          );
        },
      ),
    );
  }
}

/// The engine while it is not ready: an icon for trouble, else a dot.
class _Engine extends StatelessWidget {
  const _Engine({
    required this.text,
    required this.problem,
    required this.detail,
    required this.showText,
    required this.font,
  });

  final String text;
  final bool problem;
  final String? detail;
  final bool showText;
  final TextStyle font;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Tooltip(
      message: [text, ?detail].join('\n'),
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        liveRegion: true,
        label: [text, ?detail].join('. '),
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 16,
              child: problem
                  ? Icon(
                      FluentIcons.warning_20_filled,
                      size: 16,
                      color: c.error,
                    )
                  : Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: c.warning,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
            ),
            if (showText) ...[
              const SizedBox(width: Space.x1),
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: font,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

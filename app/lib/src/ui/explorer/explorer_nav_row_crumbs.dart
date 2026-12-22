import 'dart:async';
import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/local_locations.dart';
import '../../state/remotes_provider.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_nav_row_button.dart';
import '../layout_kit/known_folders.dart';
import 'explorer_nav_row_menu.dart';
import '../layout_kit/address.dart';
import 'explorer_style.dart';

/// Blank space always left after the trail, to click for typing.
const double _editRoom = 40;
const double _more = 28;
const double _pad = 7;

/// How many leading crumbs must go for the rest to fit in [room]. The last one
/// always stays.
int hiddenExplorerCrumbs(
  List<double> widths,
  double room, {
  double more = _more,
}) {
  var total = widths.fold(0.0, (a, b) => a + b);
  if (total <= room) return 0;
  var hidden = 0;
  while (hidden < widths.length - 1 && total + more > room) {
    total -= widths[hidden++];
  }
  return hidden;
}

/// Everything a pane can be opened at: the places on this computer, then the
/// remotes. This computer's places come from their own lists, so the stand-in
/// for it among the remotes is left out.
List<Remote> explorerPlaces(WidgetRef ref) => [
  for (final l in ref.read(userLocationsProvider)) l.remote,
  for (final l in ref.read(drivesProvider)) l.remote,
  for (final r in ref.read(remotesProvider).valueOrNull ?? const <Remote>[])
    if (!r.isLocal) r,
];

/// This PC > remote > folder > folder, with a menu of subfolders on each chevron.
class ExplorerCrumbs extends ConsumerWidget {
  const ExplorerCrumbs({
    super.key,
    required this.pane,
    required this.remote,
    required this.path,
  });
  final int pane;
  final Remote? remote;
  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LayoutBuilder(
    builder: (context, box) {
      final s = ExplorerStyle.of(context);
      final ctrl = ref.read(paneProvider(pane).notifier);
      final remote = this.remote;
      final names = [
        for (final n in path.split('/'))
          if (n.isNotEmpty) n,
      ];
      final sizing = ExplorerSizing.of(context);
      final chevron = sizing.chevron;
      final more = max(_more, sizing.touch ? sizing.button : 0.0);
      final height = sizing.touch ? sizing.field : explorerHeight(context, 26);
      final titles = [
        kExplorerHome,
        if (remote != null) ...[remote.name, ...names],
      ];
      // Crumb 0 is This PC, 1 the remote, 2 the first folder.
      String pathOf(int i) => explorerPathAt(names, i - 2);
      void go(int i) {
        if (i == 0) return ctrl.goHome();
        unawaited(ctrl.goToSegment(i - 2));
      }

      final style = DefaultTextStyle.of(context).style.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: s.c.text,
      );
      double measure(String text) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width.ceilToDouble();
        painter.dispose();
        return max(width + 2 * _pad, sizing.touch ? sizing.button : 0);
      }

      final room = max(0.0, box.maxWidth - _editRoom);
      // No room for buttons: only where it is. A press starts typing.
      if (room < more + chevron + (sizing.touch ? sizing.button : 0)) {
        return Align(
          alignment: Alignment.centerLeft,
          child: Text(
            titles.last,
            style: style,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        );
      }

      final widths = [for (final t in titles) measure(t) + chevron];
      final hidden = hiddenExplorerCrumbs(widths, room, more: more);
      var left = room - (hidden > 0 ? more : 0);

      final children = <Widget>[
        if (hidden > 0)
          Builder(
            builder: (context) => ExplorerChromeButton(
              icon: FluentIcons.more_horizontal_20_regular,
              tooltip: 'Show hidden folders of this path',
              width: more,
              height: height,
              onPressed: () async {
                final to = await showExplorerJumpMenu(
                  context,
                  jumps: [
                    for (var i = 0; i < hidden; i++)
                      ExplorerJump(
                        i,
                        titles[i],
                        explorerPlaceIcon(s, i == 0 ? null : remote, pathOf(i)),
                      ),
                  ],
                );
                if (to != null && context.mounted) go(to);
              },
            ),
          ),
      ];
      for (var i = hidden; i < titles.length; i++) {
        final width = max(0.0, min(widths[i], left) - chevron);
        left -= width + chevron;
        children
          ..add(
            ExplorerChromeButton(
              key: ValueKey('crumb-$i'),
              tooltip: explorerAddress(i == 0 ? null : remote, pathOf(i)),
              width: width,
              height: height,
              onPressed: () => go(i),
              child: Text(
                titles[i],
                style: style,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          ..add(
            _Chevron(
              key: ValueKey('chevron-$i'),
              pane: pane,
              title: titles[i],
              remote: i == 0 ? null : remote,
              path: pathOf(i),
              width: chevron,
              height: height,
              next: i + 1 < titles.length ? titles[i + 1] : null,
            ),
          );
      }
      return Row(children: children);
    },
  );
}

class _Chevron extends ConsumerStatefulWidget {
  const _Chevron({
    super.key,
    required this.pane,
    required this.title,
    required this.remote,
    required this.path,
    required this.next,
    required this.width,
    required this.height,
  });
  final int pane;
  final String title;
  final double width;
  final double height;

  /// Null for This PC, whose menu lists the places.
  final Remote? remote;
  final String path;

  /// The child that is already on the path.
  final String? next;

  @override
  ConsumerState<_Chevron> createState() => _ChevronState();
}

class _ChevronState extends ConsumerState<_Chevron> {
  bool _open = false;

  Future<void> _show() async {
    final s = ExplorerStyle.of(context);
    final provider = paneProvider(widget.pane);
    final ctrl = ref.read(provider.notifier);
    final from = ref.read(provider);
    final tab = ctrl.currentTab;
    final at = widget.remote;
    final path = widget.path;

    List<ExplorerJump<(Remote, String)>> folders(List<String> names) => [
      for (final n in names)
        ExplorerJump(
          (at!, explorerChild(path, n)),
          n,
          explorerPlaceIcon(s, at, n),
          current: n == widget.next,
        ),
    ];
    final cache = ref.read(explorerFoldersProvider);
    final known = at == null ? null : cache.known(from, at, path);

    setState(() => _open = true);
    final to = await showExplorerJumpMenu<(Remote, String)>(
      context,
      jumps: at == null
          ? [
              for (final r in explorerPlaces(ref))
                ExplorerJump(
                  (r, ''),
                  r.name,
                  explorerPlaceIcon(s, r, ''),
                  current: r == from.remote,
                ),
            ]
          : folders(known ?? const []),
      later: at == null || known != null
          ? null
          : () async => folders(await cache.list(at, path)),
      empty: at == null
          ? 'There are no places yet.'
          : 'There are no folders in here.',
    );
    if (!mounted) return;
    setState(() => _open = false);
    // Shortcuts work while a menu is open, so the tab may be another by now.
    if (to == null || !identical(ctrl.currentTab, tab)) return;
    await ctrl.goTo(to.$1, to.$2);
  }

  @override
  Widget build(BuildContext context) => ExplorerChromeButton(
    icon: _open
        ? FluentIcons.chevron_down_12_regular
        : FluentIcons.chevron_right_12_regular,
    tooltip: widget.remote == null
        ? 'All places'
        : 'Folders in ${widget.title}',
    width: widget.width,
    height: widget.height,
    iconSize: 10,
    muted: true,
    onPressed: _show,
  );
}

/// The trail with its icon, and room after it that starts typing.
class ExplorerTrail extends StatelessWidget {
  const ExplorerTrail({
    super.key,
    required this.pane,
    required this.remote,
    required this.path,
    required this.onEdit,
  });
  final int pane;
  final Remote? remote;
  final String path;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Address: ${explorerAddress(remote, path)}',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onEdit,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: Space.x3, right: Space.x1),
            child: explorerPlaceIcon(ExplorerStyle.of(context), remote, ''),
          ),
          Expanded(
            child: ExplorerCrumbs(pane: pane, remote: remote, path: path),
          ),
        ],
      ),
    ),
  );
}

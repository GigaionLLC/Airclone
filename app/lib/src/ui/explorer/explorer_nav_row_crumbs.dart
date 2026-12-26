import 'dart:async';
import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/hidden_files.dart';
import '../layout_kit/address.dart';
import '../layout_kit/known_folders.dart';
import '../layout_kit/places.dart';
import '../layout_kit/text_size.dart';
import '../pane_drag.dart' show joinPath;
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_home.dart';
import 'explorer_nav_pane_label.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_nav_row_menu.dart';
import 'explorer_nav_row_path.dart';
import 'explorer_place_drop.dart';
import 'explorer_style.dart';

/// Blank space always left after the trail, to click for typing.
const double _editRoom = 40;
const double _more = 28;
const double _pad = 7;

/// The icon before the trail, with the space around it.
const double _iconRoom = Space.x3 + 16 + Space.x1;

/// The least of the open folder that shows before the remote loses anything.
const double _leastFolder = 56;

TextStyle _styleOf(BuildContext context, ExplorerStyle s) =>
    DefaultTextStyle.of(context).style.copyWith(
      fontSize: explorerAddressText,
      fontWeight: FontWeight.w400,
      color: s.c.text,
    );

double _crumbWidth(BuildContext context, TextStyle style, String text) {
  final sizing = ExplorerSizing.of(context);
  final painter = TextPainter(
    text: TextSpan(text: displayName(text), style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return max(width + 2 * _pad, sizing.touch ? sizing.button : 0);
}

/// How wide the address has to be for the whole name of [remote], when all that
/// can give way before it has: This PC and the folders in the middle.
double explorerAddressWish(BuildContext context, Remote remote, String path) {
  final style = _styleOf(context, ExplorerStyle.of(context));
  final sizing = ExplorerSizing.of(context);
  final folder = path
      .split('/')
      .lastWhere((n) => n.isNotEmpty, orElse: () => '');
  return 2 + // the border
      _iconRoom +
      _editRoom +
      max(_more, sizing.touch ? sizing.button : 0.0) +
      _crumbWidth(context, style, remote.name) +
      sizing.chevron +
      (folder.isEmpty
          ? 0
          : sizing.chevron +
                min(_leastFolder, _crumbWidth(context, style, folder)));
}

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
      final height = sizing.touch ? sizing.field : scaledHeight(context, 26);
      final titles = [
        explorerHomeName(ref),
        if (remote != null) ...[remote.name, ...names],
      ];
      // Crumb 0 is This PC, 1 the remote, 2 the first folder.
      String pathOf(int i) => pathAtCrumb(names, i - 2);
      void go(int i) {
        if (i == 0) return ctrl.goHome();
        unawaited(ctrl.goToSegment(i - 2));
      }

      final style = _styleOf(context, s);
      double measure(String text) => _crumbWidth(context, style, text);

      final room = max(0.0, box.maxWidth - _editRoom);
      // With a folder, the remote keeps its chevron too.
      final least = more + (titles.length > 2 ? 2 : 1) * chevron;
      // No room for buttons: only where it is. A press starts typing.
      if (room < least + (sizing.touch ? sizing.button : 0)) {
        return Align(
          alignment: Alignment.centerLeft,
          child: _name(titles.last, style, remote: titles.length == 2),
        );
      }

      final widths = [for (final t in titles) measure(t) + chevron];
      final hidden = explorerFitCrumbs(
        widths,
        room,
        more: more,
        least: chevron + min(_leastFolder, room - least),
      );

      final rest = Builder(
        builder: (context) => ExplorerChromeButton(
          icon: FluentIcons.more_horizontal_20_regular,
          tooltip: 'Show hidden folders of this path',
          width: more,
          height: height,
          onPressed: () async {
            final to = await showExplorerJumpMenu(
              context,
              jumps: [
                for (final i in hidden)
                  ExplorerJump(
                    i,
                    displayName(titles[i]),
                    explorerPlaceIcon(s, i == 0 ? null : remote, pathOf(i)),
                  ),
              ],
            );
            if (to != null && context.mounted) go(to);
          },
        ),
      );
      final children = <Widget>[];
      for (var i = 0; i < titles.length; i++) {
        // Where they are missing: before the remote, or behind it.
        if (hidden.isNotEmpty && i == (hidden.length > 1 ? 2 : 1)) {
          children.add(rest);
        }
        if (hidden.contains(i)) continue;
        final width = max(0.0, widths[i] - chevron);
        final crumb = ExplorerChromeButton(
          key: ValueKey('crumb-$i'),
          tooltip: displayName(
            i == 0 ? titles.first : addressOf(remote!, pathOf(i)),
          ),
          width: width,
          height: height,
          onPressed: () => go(i),
          child: _name(titles[i], style, remote: i == 1),
        );
        children
          ..add(
            i == 0
                ? crumb
                : ExplorerPlaceDropArea(
                    place: KitPlace(
                      kind: KitPlaceKind.folder,
                      remote: remote!,
                      path: pathOf(i),
                      label: titles[i],
                    ),
                    borderRadius: BorderRadius.circular(Radii.sm),
                    child: crumb,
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

/// On its one line a folder loses its end, and a remote its middle, so that what
/// tells it from others stays.
Widget _name(String text, TextStyle style, {required bool remote}) => remote
    ? ExplorerPlaceLabel(text, style: style)
    : Text(
        displayName(text),
        style: style,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
      );

/// Which crumbs go so that the rest fits in [room], and makes [widths] smaller
/// where that is not enough. This PC is the first (0) to go, then the folders in
/// the middle. After those the open folder gets narrower, down to [least], and
/// the remote (1) only when nothing else is left.
List<int> explorerFitCrumbs(
  List<double> widths,
  double room, {
  required double more,
  required double least,
}) {
  final last = widths.length - 1;
  var total = widths.fold(0.0, (a, b) => a + b);
  if (total <= room) return const [];
  if (last == 0) {
    widths[0] = room;
    return const [];
  }
  final hidden = <int>[];
  for (final i in [0, for (var i = 2; i < last; i++) i]) {
    if (total + more <= room) break;
    total -= widths[i];
    hidden.add(i);
  }
  for (final (i, down) in [if (last > 1) (last, least), (1, 0.0)]) {
    final over = total + more - room;
    if (over <= 0) break;
    final width = max(min(down, widths[i]), widths[i] - over);
    total -= widths[i] - width;
    widths[i] = width;
  }
  return hidden;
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
          (at!, joinPath(path, n)),
          n,
          explorerPlaceIcon(s, at, n),
          current: n == widget.next,
        ),
    ];
    final cache = ref.read(knownFoldersProvider);
    final known = at == null ? null : cache.known(from, at, path);

    setState(() => _open = true);
    final to = await showExplorerJumpMenu<(Remote, String)>(
      context,
      jumps: at == null
          ? [
              for (final r in allPlaces(ref))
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
          : ref.read(hiddenModeProvider) == HiddenMode.leaveOut
          ? 'There are no folders to show in here.'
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
        : 'Folders in ${displayName(widget.title)}',
    width: widget.width,
    height: widget.height,
    iconSize: 10,
    muted: true,
    onPressed: _show,
  );
}

/// The trail with its icon, and room after it that starts typing.
class ExplorerTrail extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    label:
        'Address: '
        '${displayName(explorerAddress(remote, path, home: explorerHomeName(ref)))}',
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

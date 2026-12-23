import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/android_native.dart' show allFilesAccessProvider;
import '../../state/browser_controller.dart';
import '../../state/host_platform.dart';
import '../../state/remotes_provider.dart';
import '../add_remote_dialog.dart';
import '../engine_gate.dart' show StorageAccessBanner;
import '../format.dart';
import '../layout_kit/home_pick.dart';
import '../layout_kit/places.dart';
import '../layout_kit/service_name.dart';
import '../layout_kit/storage.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import '../touch.dart' show textEditingHasFocus;
import 'explorer_nav_pane_row.dart' show explorerIconOf;
import 'explorer_nav_row_path.dart';
import 'explorer_style.dart';
import 'explorer_this_pc.dart';
import 'explorer_this_pc_tile.dart' show ExplorerStorageBar;
import 'explorer_tv_commands.dart';
import 'explorer_tv_menu.dart';
import 'explorer_tv_parts.dart';

/// This PC on a television: large tiles for folders, disks and remotes.
class ExplorerTvHome extends ConsumerStatefulWidget {
  const ExplorerTvHome({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<ExplorerTvHome> createState() => _ExplorerTvHomeState();
}

class _ExplorerTvHomeState extends ConsumerState<ExplorerTvHome> {
  final _nodes = <Object, FocusNode>{};
  final _scroll = ScrollController();
  List<Object> _shown = const [];

  /// The focus still has to come here.
  bool _landing = true;

  static const _add = 'add';
  static const _retry = 'retry';
  static const _gap = Space.x2;

  @override
  void dispose() {
    for (final n in _nodes.values) {
      n.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  FocusNode _node(Object of) =>
      _nodes.putIfAbsent(of, () => FocusNode(debugLabel: 'tile $of'));

  void _check(bool lost) {
    if (!lost && !(_landing && ExplorerTvFresh.of(context))) {
      _landing = false;
      return;
    }
    if (_shown.isEmpty || textEditingHasFocus()) return;
    _landing = false;
    // The place just left, or the first one.
    final last = ref.read(homeSelectedProvider(widget.pane));
    _node(_shown.contains(last) ? last! : _shown.first).requestFocus();
  }

  void _open(KitPlace p) =>
      ref.read(paneProvider(widget.pane).notifier).goTo(p.remote, p.path);

  void _focused(KitPlace p, {required bool top}) {
    ref.read(homeSelectedProvider(widget.pane).notifier).select(p);
    // The first row brings its heading along.
    if (top) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  KeyEventResult _key(KeyEvent e) {
    if (e is KeyUpEvent || textEditingHasFocus()) return KeyEventResult.ignored;
    final scope = FocusScope.of(context, createDependency: false);
    return explorerTvLine(scope, e.logicalKey)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final remotes = ref.watch(remotePlacesProvider);
    final groups = [
      (ExplorerPcGroup.folders, ref.watch(pinnedPlacesProvider)),
      (ExplorerPcGroup.drives, ref.watch(drivePlacesProvider)),
      (ExplorerPcGroup.cloud, remotes.valueOrNull ?? const <KitPlace>[]),
    ];
    final failed = remotes.hasError && !remotes.isLoading;
    _shown = [
      for (final (_, places) in groups) ...places,
      if (failed) _retry,
      _add,
    ];
    final needsAccess =
        HostPlatform.isAndroid &&
        ref.watch(allFilesAccessProvider).valueOrNull == false;

    return ExplorerTvKeeper(
      onCheck: _check,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, e) => _key(e),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExplorerTvHeader(
              title: kExplorerHome,
              buttons: [
                ExplorerTvButton(
                  icon: FluentIcons.more_horizontal_24_regular,
                  label: 'More',
                  onPressed: () => showExplorerTvMenu(
                    context,
                    title: kExplorerHome,
                    rows: explorerTvFolderRows(context, ref),
                  ),
                ),
              ],
            ),
            if (needsAccess) const StorageAccessBanner(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final columns = max(1, box.maxWidth ~/ 200);
                  final width =
                      (box.maxWidth - 2 * _gap - (columns - 1) * _gap) /
                      columns;
                  var first = true;
                  final sections = <Widget>[];
                  for (final (group, places) in groups) {
                    final top = first;
                    final tiles = [
                      for (final (i, p) in places.indexed)
                        _Tile(
                          key: ValueKey(p),
                          place: p,
                          node: _node(p),
                          onOpen: () => _open(p),
                          onMenu: () =>
                              showExplorerTvPlaceMenu(context, ref, p),
                          onFocus: () => _focused(p, top: top && i < columns),
                        ),
                      if (group == ExplorerPcGroup.cloud) ...[
                        if (failed)
                          _action(
                            s,
                            _retry,
                            FluentIcons.arrow_clockwise_24_regular,
                            'Could not load. Retry',
                            () => ref.invalidate(remotesProvider),
                          ),
                        _action(
                          s,
                          _add,
                          FluentIcons.add_circle_32_regular,
                          'Add a remote',
                          () => showAddRemoteDialog(context),
                        ),
                      ],
                    ];
                    if (tiles.isEmpty) continue;
                    first = false;
                    sections.addAll([
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          _gap,
                          Space.x2,
                          0,
                          Space.x1,
                        ),
                        child: Semantics(
                          header: true,
                          child: Text(
                            group.title,
                            style: ExplorerTvText.of(
                              s,
                              ExplorerTvText.small,
                              strong: true,
                              muted: true,
                            ),
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: _gap,
                        runSpacing: _gap,
                        children: [
                          for (final t in tiles)
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: width,
                                maxWidth: width,
                                minHeight: explorerTvHeight(
                                  context,
                                  84,
                                  lines: 2,
                                ),
                              ),
                              child: t,
                            ),
                        ],
                      ),
                      const SizedBox(height: Space.x2),
                    ]);
                  }
                  return SingleChildScrollView(
                    controller: _scroll,
                    // Room for the ring.
                    padding: const EdgeInsets.fromLTRB(_gap, 0, _gap, Space.x2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: sections,
                    ),
                  );
                },
              ),
            ),
            const ExplorerTvHint(),
          ],
        ),
      ),
    );
  }

  Widget _action(
    ExplorerStyle s,
    Object id,
    IconData icon,
    String label,
    VoidCallback run,
  ) => ExplorerTvItem(
    key: ValueKey(id),
    label: label,
    focusNode: _node(id),
    onOpen: run,
    child: Row(
      children: [
        SizedBox(width: 40, child: Icon(icon, size: 32, color: s.c.primary)),
        const SizedBox(width: Space.x3),
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ExplorerTvText.of(s, 16),
          ),
        ),
      ],
    ),
  );
}

/// The one line that says how to get at a menu without a mouse.
class ExplorerTvHint extends StatelessWidget {
  const ExplorerTvHint({super.key, this.text});
  final String? text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.x3, Space.x1, 0, 0),
    child: Text(
      text ?? 'OK opens. Hold OK or press Menu for more.',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: ExplorerTvText.of(
        ExplorerStyle.of(context),
        ExplorerTvText.small,
        muted: true,
      ),
    ),
  );
}

class _Tile extends ConsumerWidget {
  const _Tile({
    super.key,
    required this.place,
    required this.node,
    required this.onOpen,
    required this.onMenu,
    required this.onFocus,
  });
  final KitPlace place;
  final FocusNode node;
  final VoidCallback onOpen;
  final VoidCallback onMenu;
  final VoidCallback onFocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final p = place;
    final about = p.kind == KitPlaceKind.drive || p.kind == KitPlaceKind.remote
        ? ref.watch(placeStorageProvider(p.remote)).valueOrNull
        : null;
    final total = about?.total ?? 0;
    final free = about?.free ?? (total > 0 ? total - (about?.used ?? 0) : null);
    final measured = total > 0 && free != null;
    final note = measured
        ? '${humanSize(free.clamp(0, total))} free'
        : switch (p.kind) {
            KitPlaceKind.remote => serviceName(p.remote.type),
            // Says which remote a pinned folder is on.
            KitPlaceKind.favorite when !p.remote.isLocal => p.remote.name,
            _ => null,
          };
    return ExplorerTvItem(
      label: note == null ? p.label : '${p.label}, $note',
      focusNode: node,
      onOpen: onOpen,
      onMenu: onMenu,
      onFocus: onFocus,
      child: Row(
        children: [
          explorerIconOf(p, 40),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OverflowName(p.label, style: ExplorerTvText.of(s, 16)),
                if (measured)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: ExplorerStorageBar(share: 1 - free / total),
                  ),
                if (note != null)
                  OverflowName(
                    note,
                    style: ExplorerTvText.of(
                      s,
                      ExplorerTvText.small,
                      muted: true,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

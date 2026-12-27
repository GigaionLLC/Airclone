import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/engine_controller.dart';
import '../../state/android_native.dart' show needsFileAccessProvider;
import '../../state/browser_controller.dart';
import '../../state/pane_layout.dart' show singlePaneProvider;
import '../../state/quick/quick_connections.dart';
import '../../state/remotes_provider.dart';
import '../add_remote_dialog.dart';
import '../commands/split_commands.dart' show kChooseForSide;
import '../engine_gate.dart' show StorageAccessBanner;
import '../format.dart';
import '../quick_connect_dialog.dart';
import 'home_pick.dart';
import 'places.dart';
import 'service_name.dart';
import 'storage.dart';
import '../theme/tokens.dart';
import '../touch.dart' show textEditingHasFocus;
import 'kit_tv_look.dart';
import 'kit_tv_menus.dart';
import 'kit_tv_parts.dart';
import 'kit_tv_split.dart';

/// The start page on a television: large tiles for folders, disks and remotes.
class KitTvHome extends ConsumerStatefulWidget {
  const KitTvHome({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<KitTvHome> createState() => _KitTvHomeState();
}

class _KitTvHomeState extends ConsumerState<KitTvHome> {
  final _nodes = <Object, FocusNode>{};
  final _scroll = ScrollController();
  List<Object> _shown = const [];

  /// The focus still has to come here.
  bool _landing = true;

  /// It came to the button for a new remote only because the remotes were not
  /// there yet, and no key was pressed since.
  bool _early = false;

  static const _add = 'add';
  static const _retry = 'retry';
  static const _quick = 'quick';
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
    if (!lost && !(_landing && KitTvFresh.of(context))) {
      _landing = false;
      return;
    }
    if (_shown.isEmpty || textEditingHasFocus()) return;
    _landing = false;
    // The place just left, or the first one.
    final last = ref.read(homeSelectedProvider(widget.pane));
    final to = _shown.contains(last) ? last! : _shown.first;
    _early = to == _add && !ref.read(remotePlacesProvider).hasValue;
    _node(to).requestFocus();
  }

  /// OK is not to add a remote when all one did was start the app.
  void _remotesCame() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_early) return;
    _early = false;
    if (_node(_add).hasPrimaryFocus) _node(_shown.first).requestFocus();
  });

  void _open(KitPlace p) =>
      ref.read(paneProvider(widget.pane).notifier).goTo(p.remote, p.path);

  void _focused(KitPlace p, {required bool top}) {
    ref.read(homeSelectedProvider(widget.pane).notifier).select(p);
    if (top) _toTop();
  }

  /// The first row brings its heading along.
  void _toTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  KeyEventResult _key(KeyEvent e) {
    _early = false;
    if (e is KeyUpEvent || textEditingHasFocus()) return KeyEventResult.ignored;
    final scope = FocusScope.of(context, createDependency: false);
    return kitTvLine(scope, e.logicalKey)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final s = KitTvLook.of(context);
    final remotes = ref.watch(remotePlacesProvider);
    if (_early && remotes.hasValue) _remotesCame();
    final tv = KitTvTheme.of(context);
    final groups = [
      for (final (group, title) in tv.homeGroups)
        (
          group,
          title,
          switch (group) {
            KitTvGroup.favorites => tv.side.watchPins(ref),
            KitTvGroup.disks => ref.watch(drivePlacesProvider),
            KitTvGroup.remotes => remotes.valueOrNull ?? const <KitPlace>[],
          },
        ),
    ];
    final failed = remotes.hasError && !remotes.isLoading;
    _shown = [
      for (final (group, _, places) in groups) ...[
        ...places,
        if (group == KitTvGroup.remotes) ...[
          if (failed) _retry,
          _add,
          if (ref.watch(quickConnectAllowedProvider)) _quick,
        ],
      ],
    ];
    final needsAccess = ref.watch(needsFileAccessProvider);

    return KitTvKeeper(
      onCheck: _check,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, e) => _key(e),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KitTvHeader(
              title: tv.words.home,
              detail: switch (kitTvSide(ref, widget.pane)) {
                final side? => '$side  \u2022  $kChooseForSide',
                null => null,
              },
              sides: ref.watch(singlePaneProvider)
                  ? null
                  : KitTvSides(pane: widget.pane),
              buttons: [
                if (ref.watch(singlePaneProvider)) const KitTvSplitButton(),
                KitTvButton(
                  icon: KitTvIcon.more,
                  label: tv.words.more,
                  onPressed: () =>
                      showKitTvFolderMenu(context, ref, title: tv.words.home),
                ),
              ],
            ),
            if (needsAccess) const StorageAccessBanner(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final columns = max(1, box.maxWidth ~/ s.tileWidth);
                  final width =
                      (box.maxWidth - 2 * _gap - (columns - 1) * _gap) /
                      columns;
                  var first = true;
                  final sections = <Widget>[];
                  for (final (group, title, places) in groups) {
                    final top = first;
                    final tiles = [
                      for (final (i, p) in places.indexed)
                        _Tile(
                          key: ValueKey(p),
                          place: p,
                          node: _node(p),
                          onOpen: () => _open(p),
                          onMenu: () => showKitTvPlaceMenu(context, ref, p),
                          onFocus: () => _focused(p, top: top && i < columns),
                        ),
                      if (group == KitTvGroup.remotes) ...[
                        if (failed)
                          _action(
                            _retry,
                            KitTvIcon.tryAgain,
                            tv.words.remotesFailed,
                            () => ref.invalidate(remotesProvider),
                            top: top && places.length < columns,
                          ),
                        if (ref.watch(engineControllerProvider).isReady)
                          _action(
                            _add,
                            KitTvIcon.addRemote,
                            tv.words.addRemote,
                            () => showAddRemoteDialog(context),
                            top:
                                top &&
                                places.length + (failed ? 1 : 0) < columns,
                          ),
                        if (ref.watch(engineControllerProvider).isReady &&
                            ref.watch(quickConnectAllowedProvider))
                          _action(
                            _quick,
                            KitTvIcon.quickConnect,
                            tv.words.quickConnect,
                            () => showQuickConnect(context),
                            top:
                                top &&
                                places.length + (failed ? 2 : 1) < columns,
                          ),
                      ],
                    ];
                    final note = group == KitTvGroup.remotes
                        ? ref.watch(cloudsNoteProvider)
                        : null;
                    if (tiles.isEmpty && note == null) continue;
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
                            title,
                            style: s.font(s.small, strong: true, muted: true),
                          ),
                        ),
                      ),
                      if (note != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            _gap,
                            Space.x1,
                            _gap,
                            Space.x2,
                          ),
                          child: Text(note, style: s.font(s.small)),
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
                                minHeight: kitTvHeight(context, 84, lines: 2),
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
            const KitTvHint(),
          ],
        ),
      ),
    );
  }

  Widget _action(
    Object id,
    KitTvIcon icon,
    String label,
    VoidCallback run, {
    required bool top,
  }) => KitTvItem(
    key: ValueKey(id),
    label: label,
    focusNode: _node(id),
    onOpen: run,
    onFocus: top ? _toTop : null,
    card: true,
    builder: (s) => Row(
      children: [
        SizedBox(
          width: 40,
          child: KitTvTheme.of(context).icon(icon, size: 32, color: s.accent),
        ),
        const SizedBox(width: Space.x3),
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: s.font(s.body),
          ),
        ),
      ],
    ),
  );
}

/// The one line that says how to get at a menu without a mouse.
class KitTvHint extends StatelessWidget {
  const KitTvHint({super.key, this.text});
  final String? text;

  @override
  Widget build(BuildContext context) {
    final look = KitTvLook.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.x3, Space.x1, 0, 0),
      child: Text(
        text ?? 'OK opens. Hold OK or press Menu for more.',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: look.font(look.small, muted: true),
      ),
    );
  }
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
    final p = place;
    final tv = KitTvTheme.of(context);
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
    return KitTvItem(
      label: note == null ? p.label : '${p.label}, $note',
      focusNode: node,
      onOpen: onOpen,
      onMenu: onMenu,
      onFocus: onFocus,
      subject: p,
      card: true,
      builder: (s) => Row(
        children: [
          tv.placeIcon(p, 40, s),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KitTvName(p.label, look: s, style: s.font(s.body)),
                if (measured)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: tv.storageBar(s, 1 - free / total),
                  ),
                if (note != null)
                  KitTvName(note, look: s, style: s.font(s.small, muted: true)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Get Info: a small panel per item, or one for several together. Unlike Quick
/// Look it stays about what it was opened for.
library;

import '../../state/display_name.dart';
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../layout_kit/back.dart';
import '../layout_kit/facts.dart';
import '../layout_kit/home_pick.dart';
import '../layout_kit/places.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/storage.dart';
import '../theme/tokens.dart';
import '../overflow_name.dart';
import 'mac_compact_sheet.dart';
import 'mac_facts.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_panels.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart' show macHomeName;

/// What a panel is about, as it was when it was opened.
@immutable
class MacInfoTarget {
  const MacInfoTarget({
    required this.id,
    required this.pane,
    required this.state,
    this.picked = const [],
    this.place,
  });

  /// The same for the same things, so that they have one panel.
  final String id;
  final int pane;
  final BrowserState state;

  /// Empty for a [place], and for the folder that was open.
  final List<EntryLoc> picked;
  final KitPlace? place;
}

class MacInfos extends AutoDisposeNotifier<List<MacInfoTarget>> {
  final _closers = <String, VoidCallback>{};

  @override
  List<MacInfoTarget> build() {
    ref.onDispose(() => _closers.values.forEach(KitFloats.instance.remove));
    return const [];
  }

  /// In front of the others, also when it is open already.
  void open(MacInfoTarget t) {
    if (state.lastOrNull?.id == t.id) return;
    if (!_closers.containsKey(t.id)) {
      KitFloats.instance.add(_closers[t.id] = () => close(t.id));
    }
    state = [
      for (final other in state)
        if (other.id != t.id) other,
      t,
    ];
  }

  void close(String id) {
    if (_closers.remove(id) case final closer?) {
      KitFloats.instance.remove(closer);
    }
    state = [
      for (final t in state)
        if (t.id != id) t,
    ];
  }
}

final macInfoProvider =
    NotifierProvider.autoDispose<MacInfos, List<MacInfoTarget>>(MacInfos.new);

/// Which parts of a panel are folded out, for the next one too.
final _openParts = StateProvider<Set<String>>((_) => const {'General'});

/// Get Info for what [s] is about: the selection, the entry that was clicked, a
/// place, or the open folder. For `macSpec`.
void showMacInfo(CommandScope s) {
  final place = _placeOf(s);
  final MacInfoTarget target;
  if (place != null) {
    target = MacInfoTarget(
      id: 'place ${place.address}',
      pane: s.pane,
      state: s.state,
      place: place,
    );
  } else {
    final remote = s.remote;
    if (remote == null) return;
    final picked = macPicked(s);
    final paths = picked.isEmpty
        ? [s.state.openFolder]
        : [for (final p in picked) p.path];
    target = MacInfoTarget(
      id: '${remote.fs} ${paths.join('\n')}',
      pane: s.pane,
      state: s.state,
      picked: picked,
    );
  }
  if (!macHasPanels(s)) return unawaited(showMacInfoSheet(s.context, target));
  s.ref.read(macInfoProvider.notifier).open(target);
}

KitPlace? _placeOf(CommandScope s) {
  final at = s.place;
  if (at == null) {
    return s.remote == null ? s.ref.read(homePickedProvider(s.pane)) : null;
  }
  final known = [
    ...s.ref.read(drivePlacesProvider),
    ...?s.ref.read(remotePlacesProvider).valueOrNull,
    ...s.ref.read(pinnedPlacesProvider),
  ].where((p) => p.remote == at.remote && p.path == at.path);
  return known.firstOrNull ??
      KitPlace(
        kind: at.path.isEmpty && !at.remote.isLocal
            ? KitPlaceKind.remote
            : KitPlaceKind.folder,
        remote: at.remote,
        path: at.path,
        label: at.path.isEmpty ? at.remote.name : at.path.split('/').last,
      );
}

class MacInfoPanel extends ConsumerStatefulWidget {
  const MacInfoPanel({
    super.key,
    required this.info,
    required this.place,
    required this.room,
  });

  final MacInfoTarget info;

  /// How many are behind it, which it leaves in sight.
  final int place;

  /// Of the window it floats in. Null in a sheet, which has a frame of its own.
  final Size? room;

  @override
  ConsumerState<MacInfoPanel> createState() => _MacInfoPanelState();
}

class _MacInfoPanelState extends ConsumerState<MacInfoPanel> {
  late Offset _at = Offset(
    widget.room!.width -
        _width -
        MacSizes.infoPlace.dx -
        widget.place * MacSizes.infoStep,
    MacSizes.infoPlace.dy + widget.place * MacSizes.infoStep,
  );

  double get _width => min(
    MacStyle.of(context).size.info * MacStyle.fontFactor,
    widget.room!.width,
  );

  void _close() => ref.read(macInfoProvider.notifier).close(widget.info.id);

  /// [one] as it is listed now, and whether it is not there any more.
  (EntryLoc, bool) _now(EntryLoc one) {
    final t = widget.info;
    final s = ref.watch(paneProvider(t.pane));
    if (s.remote != t.state.remote) return (one, false);
    final top = one.parentPath == s.path;
    final listed =
        (top ? s.loading : s.tree.loading.contains(one.parentPath)) ||
            (top ? s.error : s.tree.errors[one.parentPath]) != null
        ? null
        : s.childrenOf(one.parentPath);
    if (listed == null) return (one, false);
    for (final f in listed) {
      if (f.name != one.file.name || f.isDir != one.file.isDir) continue;
      return (
        EntryLoc(
          parentPath: one.parentPath,
          file: f,
          siblings: listed,
          visibleSiblings: listed,
        ),
        false,
      );
    }
    return (one, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.info;
    final s = MacStyle.of(context);
    var gone = false;
    var one = t.picked.length == 1 ? t.picked.single : null;
    if (one != null) (one, gone) = _now(one);
    final MacFacts facts;
    if (t.place case final place?) {
      facts = MacFacts.ofPlace(
        place,
        ref.watch(placeStorageProvider(place.remote)),
        home: macHomeName(ref),
      );
    } else {
      facts = MacFacts.of(
        context,
        t.state,
        one == null ? t.picked : [one],
        home: macHomeName(ref),
      );
    }
    final remote = t.place?.remote ?? t.state.remote!;
    final all = SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _head(s, facts, one, remote, gone),
          _Part(
            'General',
            children: [
              for (final f in facts.first) _InfoRow.of(f),
              if (facts.details.measures case (:final remote, :final path))
                _InfoRow(
                  'Size',
                  MacFolderSize(
                    remote: remote,
                    path: path,
                    align: TextAlign.start,
                  ),
                ),
              for (final f in facts.more)
                if (f.label == 'Where') _InfoRow.of(f),
              if (facts.details.kinds.length > 1)
                for (final k in facts.details.kinds)
                  _InfoRow(
                    k.label,
                    MacFactText(groupDigits(k.count), align: TextAlign.start),
                  ),
            ],
          ),
          _Part(
            'More Info',
            children: [
              for (final f in facts.more)
                if (f.label != 'Where') _InfoRow.of(f),
            ],
          ),
          if (one != null) ...[
            _Part(
              one.file.isDir ? 'Name' : 'Name & Extension',
              children: _name(one),
            ),
            _Part(
              'Preview',
              children: [
                Center(
                  child: MacItemArt(
                    remote: remote,
                    folder: one.parentPath,
                    file: one.file,
                    size: MacSizes.lookIcon * 1.5,
                    largestIcon: MacSizes.lookIcon,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: Space.x2),
        ],
      ),
    );
    final room = widget.room;
    if (room == null) return all;
    final least = Size(_width, MacSizes.infoLeast);
    final at = macKeepIn(_at, least, room);
    return Positioned(
      left: at.dx,
      top: at.dy,
      width: _width,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: max(MacSizes.infoLeast, room.height - at.dy - Space.x3),
        ),
        child: MacOwnKeys(
          onClose: _close,
          onPress: () => ref.read(macInfoProvider.notifier).open(t),
          child: MacPanelFrame(
            label: 'Info about ${facts.title}',
            fills: false,
            onClose: _close,
            onMove: (by) =>
                setState(() => _at = macKeepIn(at + by, least, room)),
            title: Text(
              'Info',
              maxLines: 1,
              style: s.text(13, weight: FontWeight.w600),
            ),
            child: all,
          ),
        ),
      ),
    );
  }

  static List<Widget> _name(EntryLoc one) {
    final name = one.file.name;
    final dot = one.file.isDir ? -1 : name.lastIndexOf('.');
    return [
      _InfoRow('Name', MacFactText(displayName(name), align: TextAlign.start)),
      if (dot > 0 && dot < name.length - 1)
        _InfoRow(
          'Extension',
          MacFactText(name.substring(dot + 1), align: TextAlign.start),
        ),
    ];
  }

  Widget _head(
    MacStyle s,
    MacFacts facts,
    EntryLoc? one,
    Remote remote,
    bool gone,
  ) {
    final t = widget.info;
    final changed = facts.value('Modified');
    final under = gone
        ? 'It is not there any more'
        : changed != null
        ? 'Modified $changed'
        : facts.value('Kind');
    return Padding(
      padding: const EdgeInsets.all(Space.x3),
      child: Row(
        children: [
          ExcludeSemantics(
            child: switch ((one, t.place, t.picked.firstOrNull)) {
              (final one?, _, _) => MacFileIcon(
                file: one.file,
                size: MacSizes.infoIcon,
              ),
              (_, final place?, _) => ServiceLogo(
                place.remote,
                path: place.path,
                child: MacIcon(
                  macPlaceGlyph(place),
                  size: MacSizes.infoIcon,
                  color: s.locationIcon,
                ),
              ),
              (_, _, final first?) => MacFileIcon(
                file: first.file,
                size: MacSizes.infoIcon,
              ),
              _ => ServiceLogo(
                remote,
                path: t.state.openFolder,
                child: MacIcon(
                  macFolderGlyph(remote, t.state.openFolder),
                  size: MacSizes.infoIcon,
                  color: s.favoriteIcon,
                ),
              ),
            },
          ),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  // The name of a remote is never cut.
                  child: one == null
                      ? OverflowName(
                          facts.title,
                          style: s.text(13, weight: FontWeight.w600),
                        )
                      : MacName(
                          facts.title,
                          lines: 2,
                          style: s.text(13, weight: FontWeight.w600),
                        ),
                ),
                if (under != null)
                  Text(
                    under,
                    style: s.text(11, color: gone ? s.app.error : s.detail),
                  ),
              ],
            ),
          ),
          if (facts.value('Size') case final size?) ...[
            const SizedBox(width: Space.x2),
            Text(size, style: s.text(11, color: s.detail)),
          ],
        ],
      ),
    );
  }
}

/// A part of the panel that folds. Nothing is drawn of one that has nothing to
/// say.
class _Part extends ConsumerWidget {
  const _Part(this.title, {required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (children.isEmpty) return const SizedBox();
    final s = MacStyle.of(context);
    final open = ref.watch(_openParts.select((o) => o.contains(title)));
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: s.barLine)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              onTap: () => ref
                  .read(_openParts.notifier)
                  .update(
                    (o) => open ? ({...o}..remove(title)) : {...o, title},
                  ),
              child: Container(
                constraints: BoxConstraints(minHeight: s.size.fact),
                padding: const EdgeInsetsDirectional.only(start: Space.x2),
                child: Row(
                  children: [
                    MacIcon(
                      open ? Glyph.chevronDown : Glyph.chevronRight,
                      size: MacSizes.arrowIcon,
                      color: s.detail,
                    ),
                    const SizedBox(width: Space.x1),
                    Text(title, style: s.text(11, weight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x3,
                0,
                Space.x3,
                Space.x2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
        ],
      ),
    );
  }
}

/// The labels end at one line, and the values start there.
class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.child) : note = null;
  _InfoRow.of(KitFact f)
    : label = f.label,
      note = f.note,
      child = MacFactText(f.value, align: TextAlign.start);

  final String label;
  final Widget child;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return MergeSemantics(
      child: Container(
        constraints: BoxConstraints(minHeight: s.size.infoRow),
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: s.size.factLabel,
              child: Text(
                '$label:',
                textAlign: TextAlign.end,
                style: s.text(11, color: s.previewLabel),
              ),
            ),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  child,
                  if (note case final note?)
                    Text(
                      displayText(note),
                      style: s.text(11, color: s.previewLabel),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

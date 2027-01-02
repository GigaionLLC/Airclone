/// Properties: a card over the window about what they were asked for. It stays
/// about that, whatever happens behind it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/device_form.dart';
import '../../state/engine_controller.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../layout_kit/facts.dart';
import '../layout_kit/places.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/storage.dart';
import '../overflow_name.dart';
import 'linux_dialog.dart';
import 'linux_facts.dart';
import 'linux_icons.dart';
import 'linux_item.dart';
import 'linux_style.dart';

/// The properties of what [s] is about: the selection, the entry that was
/// clicked, a place, or the open folder. For `linuxSpec`.
void showLinuxProperties(CommandScope s) => _show(s);

/// The same, and works out at once how large the folders are.
void showLinuxFolderSize(CommandScope s) => _show(s, measure: true);

void _show(CommandScope s, {bool measure = false}) {
  final place = _placeOf(s);
  if (place == null && s.remote == null) return;
  // Read now: this is what it is about, however late the first frame is.
  final picked = linuxPicked(s);
  unawaited(
    showLinuxDialog<void>(
      s,
      label: 'Properties',
      builder: (_) => LinuxProperties(
        scope: s,
        picked: picked,
        place: place,
        measure: measure,
      ),
    ),
  );
}

/// The place [s] is about, as the side bar knows it.
KitPlace? _placeOf(CommandScope s) {
  final at = s.place;
  if (at == null) return null;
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

class LinuxProperties extends ConsumerStatefulWidget {
  const LinuxProperties({
    super.key,
    required this.scope,
    required this.picked,
    this.place,
    this.measure = false,
  });

  final CommandScope scope;

  /// Empty for a [place], and for the folder that was open.
  final List<EntryLoc> picked;
  final KitPlace? place;
  final bool measure;

  @override
  ConsumerState<LinuxProperties> createState() => _LinuxPropertiesState();
}

class _LinuxPropertiesState extends ConsumerState<LinuxProperties> {
  Remote get _remote => widget.place?.remote ?? widget.scope.remote!;
  EntryLoc? get _one => widget.picked.length == 1 ? widget.picked.single : null;

  /// What the remote has kept about it, once it has answered.
  List<KitFact> _reported = const [];
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    unawaited(_ask());
  }

  Future<void> _ask() async {
    final client = ref.read(engineControllerProvider).client;
    final one = _one;
    if (client == null || one == null) return;
    final facts = await linuxReported(
      client,
      _remote,
      one,
      date: (at) => linuxDate(context, at, full: true),
      partialFolder:
          one.file.isDir &&
          widget.scope.state.isBigFolderIncomplete &&
          one.parentPath == widget.scope.state.path,
    );
    if (mounted && facts.isNotEmpty) setState(() => _reported = facts);
  }

  /// The top of a remote or disk, which can say how full it is.
  KitPlace? get _top {
    final place = widget.place;
    if (place != null || widget.picked.isNotEmpty) return place;
    if (widget.scope.state.openFolder.isNotEmpty) return null;
    return [
      ...ref.watch(drivePlacesProvider),
      ...?ref.watch(remotePlacesProvider).valueOrNull,
    ].where((p) => p.remote == _remote && p.path.isEmpty).firstOrNull;
  }

  LinuxFacts _facts() {
    final top = _top;
    if (widget.place != null) {
      return LinuxFacts.ofPlace(
        top!,
        ref.watch(placeStorageProvider(top.remote)),
        ref.watch(deviceFormProvider),
      );
    }
    return LinuxFacts.of(
      context,
      widget.scope.state,
      widget.picked,
      device: ref.watch(deviceFormProvider),
      place: top,
      about: top == null ? null : ref.watch(placeStorageProvider(top.remote)),
    );
  }

  Widget? _size(LinuxFacts facts) {
    if (widget.picked.isNotEmpty) {
      return LinuxFolderSize.of(_remote, widget.picked, now: widget.measure);
    }
    final folder = facts.details.measures;
    return folder == null
        ? null
        : LinuxFolderSize(
            remote: folder.remote,
            folders: [folder.path],
            now: widget.measure,
          );
  }

  static const _dates = {'Modified', 'Created', 'Accessed'};
  static const _where = {'Location', 'Stored on', 'Available'};

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final facts = _facts();
    final rows = [...facts.rest, ..._reported];
    final scope = widget.scope;
    final cards = <List<Widget>>[
      [?_size(facts)],
      [
        for (final f in rows)
          if (_where.contains(f.label)) LinuxFactRow(f),
      ],
      [
        for (final f in rows)
          if (_dates.contains(f.label)) LinuxFactRow(f),
      ],
      [
        for (final f in rows)
          if (!_dates.contains(f.label) && !_where.contains(f.label))
            LinuxFactRow(f),
      ],
      [
        for (final (c, label) in [
          (AppCommands.checksums, 'Checksums'),
          (AppCommands.publicLink, 'Public link'),
        ])
          if (_one != null && c.applies(scope) && c.blocked(scope) == null)
            LinuxCardRow(
              onTap: () => c.call(scope),
              end: LinuxIcon(Glyph.chevronRight, color: s.color.text),
              child: Text(label),
            ),
      ],
    ];
    return LinuxDialogCard(
      width: LinuxSizes.properties,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LinuxDialogStrip(),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                LinuxSizes.cardInset,
                0,
                LinuxSizes.cardInset,
                LinuxSizes.dialogInset,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinuxFactsHead(
                    facts: facts,
                    art: _art(LinuxSizes.propertiesPicture),
                  ),
                  for (final rows in cards)
                    if (rows.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: LinuxSizes.dialogInset,
                        ),
                        child: LinuxCard(children: rows),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _art(double size) {
    final color = LinuxStyle.of(context).color.second;
    if (widget.place case final place?) {
      return ServiceLogo(
        place.remote,
        path: place.path,
        child: LinuxIcon(
          linuxPlaceGlyph(place),
          size: size * .75,
          color: color,
        ),
      );
    }
    if (widget.picked.firstOrNull case final first?) {
      return LinuxItemArt(
        remote: _remote,
        folder: first.parentPath,
        file: first.file,
        size: size,
      );
    }
    return ServiceLogo(
      _remote,
      path: widget.scope.state.openFolder,
      child: LinuxIcon(
        linuxFolderGlyph(_remote, widget.scope.state.openFolder),
        size: size * .75,
        color: color,
      ),
    );
  }
}

/// The picture, the name, the kind and the size, in the middle.
class LinuxFactsHead extends StatelessWidget {
  const LinuxFactsHead({super.key, required this.facts, required this.art});
  final LinuxFacts facts;
  final Widget art;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: SizedBox.square(
              dimension: LinuxSizes.propertiesPicture,
              child: Center(child: art),
            ),
          ),
          const SizedBox(height: LinuxSizes.cardPadding),
          Semantics(
            header: true,
            child: facts.ofPlace
                ? OverflowName(
                    facts.title,
                    align: TextAlign.center,
                    style: s.bigTitle,
                  )
                : LinuxName(
                    facts.title,
                    lines: 3,
                    align: TextAlign.center,
                    style: s.bigTitle,
                  ),
          ),
          if (facts.kind case final kind?) ...[
            const SizedBox(height: LinuxSizes.stripInset),
            Text(kind, textAlign: TextAlign.center),
          ],
          if (facts.size case final size?) ...[
            const SizedBox(height: LinuxSizes.stripInset),
            Text(
              size,
              textAlign: TextAlign.center,
              style: s.text(size: LinuxStyle.smallSize),
            ),
          ],
        ],
      ),
    );
  }
}

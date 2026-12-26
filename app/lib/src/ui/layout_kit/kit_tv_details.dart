import 'dart:async';

import '../../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/file_ops.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/side_panes.dart';
import '../size_total.dart';
import '../theme/tokens.dart';
import 'facts.dart';
import 'home_pick.dart';
import 'kit_tv_look.dart';
import 'kit_tv_parts.dart';
import 'places.dart';
import 'storage.dart';

/// About what is selected, or else the open folder: its picture and what is known
/// of it, over the files. What can be done with it is in the menus.
class KitTvDetails extends ConsumerStatefulWidget {
  const KitTvDetails({super.key});

  static const width = 380.0;

  @override
  ConsumerState<KitTvDetails> createState() => _KitTvDetailsState();
}

class _KitTvDetailsState extends ConsumerState<KitTvDetails> {
  /// How big a folder is, once somebody has asked, and what was asked for.
  ({Object of, String? size, bool failed})? _asked;

  /// Of [_asked], while it is running.
  CompareJob? _job;

  @override
  void dispose() {
    unawaited(_job?.cancel());
    super.dispose();
  }

  void _stop() {
    unawaited(_job?.cancel());
    _job = _asked = null;
  }

  /// Listed again, what is in it may have changed.
  static Object _sizeOf(CommandScope s, Remote remote, String path) =>
      (remote.fs, path, identityHashCode(s.state.entries));

  Future<void> _measure(Object of, Remote remote, String path) async {
    _stop();
    final job = _job = CompareJob();
    setState(() => _asked = (of: of, size: null, failed: false));
    String? size;
    try {
      final (count, bytes, :sizeless) = await ref
          .read(fileOpsProvider)
          .folderSize('${remote.fs}$path', job: job);
      final total = SizeTotal.measured(bytes, sizeless: sizeless);
      size = [
        total.label ?? 'Not known',
        countOf(count, 'file'),
        if (total.unknownFiles > 0) ?total.missing,
      ].join(', ');
    } catch (_) {
      // Said below, with another try.
    }
    if (!mounted || _job != job) return;
    setState(() {
      _job = null;
      _asked = (of: of, size: size, failed: size == null);
    });
  }

  KitDetails? _details(CommandScope s, KitTvStyle tv) {
    final home = tv.words.home;
    final remote = s.remote;
    if (s.state.activeIsConsole) return null;
    if (remote == null) {
      final picked = ref.watch(homePickedProvider(s.pane));
      return picked == null
          ? homeDetails(
              home,
              folders: ref.watch(pinnedPlacesProvider).length,
              drives: ref.watch(drivePlacesProvider).length,
              remotes: ref.watch(remotePlacesProvider).valueOrNull?.length,
            )
          : placeDetails(
              picked,
              home: home,
              about: ref.watch(placeStorageProvider(picked.remote)),
            );
    }
    final entries = [
      if (s.one case final one?)
        one
      else
        for (final g in s.groups)
          for (final f in g.files)
            EntryLoc(
              parentPath: g.parentPath,
              file: f,
              siblings: const [],
              visibleSiblings: const [],
            ),
    ];
    return folderDetails(
      s.state,
      entries,
      home: home,
      date: (at) => tv.date(context, at),
      onlineOnly: (e) =>
          !e.file.isDir && wouldHydrateOnRead(remote, e.path, entry: e.file),
      about: entries.isEmpty && s.state.path.isEmpty
          ? ref.watch(placeStorageProvider(remote))
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = KitTvLook.of(context);
    final tv = KitTvTheme.of(context);
    final pane = ref.watch(activePaneProvider);
    ref.watch(paneProvider(pane));
    final s = CommandScope(context, ref, pane: pane);
    final d = _details(s, tv);
    // Something else is shown by now, and nobody waits for the answer.
    if (_job != null &&
        (d?.measures == null ||
            _asked?.of != _sizeOf(s, d!.measures!.remote, d.measures!.path))) {
      _stop();
    }
    final muted = look.font(look.small, muted: true);
    Widget fact(String label, Widget value) => Padding(
      padding: const EdgeInsets.only(top: Space.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: muted),
          value,
        ],
      ),
    );
    return SizedBox(
      width: KitTvDetails.width,
      child: Padding(
        padding: const EdgeInsets.only(left: Space.x5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: KitTvButton(
                icon: KitTvIcon.clear,
                label: tv.words.done,
                onPressed: () => ref
                    .read(sidePanesProvider.notifier)
                    .show(SidePane.details, false),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                // The arrows scroll it: the facts take no focus.
                primary: true,
                padding: const EdgeInsets.symmetric(vertical: Space.x3),
                child: d == null
                    ? const SizedBox.shrink()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 112,
                            child: Center(
                              child: ExcludeSemantics(child: _art(tv, look, d)),
                            ),
                          ),
                          const SizedBox(height: Space.x3),
                          Semantics(
                            header: true,
                            child: KitTvName(
                              d.title,
                              look: look,
                              style: look.font(look.menuTitle, strong: true),
                            ),
                          ),
                          for (final f in d.facts.map(tv.fact))
                            fact(
                              f.label,
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  KitTvName(
                                    f.value,
                                    look: look,
                                    style: look.font(look.body),
                                  ),
                                  if (f.note case final note?)
                                    Text(displayText(note), style: muted),
                                ],
                              ),
                            ),
                          if (d.measures case (:final remote, :final path))
                            fact('Size', _size(look, s, remote, path)),
                          if (d.kinds.length > 1)
                            for (final k in d.kinds)
                              fact(
                                k.label,
                                Text(
                                  groupDigits(k.count),
                                  style: look.font(look.body),
                                ),
                              ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _art(KitTvStyle tv, KitTvLook look, KitDetails d) {
    if (d.place case final place?) return tv.placeIcon(place, 80, look);
    if (d.art.firstOrNull case final one?) return tv.fileIcon(one.file, 96);
    return tv.icon(KitTvIcon.home, size: 80, color: look.muted);
  }

  /// On a remote it can take long to work out, so it is a button first.
  Widget _size(KitTvLook look, CommandScope s, Remote remote, String path) {
    final of = _sizeOf(s, remote, path);
    final asked = _asked?.of == of ? _asked : null;
    if (asked?.size case final size?) {
      return Text(size, style: look.font(look.body));
    }
    final busy = asked != null && !asked.failed;
    final label = busy
        ? 'Adding up\u2026 Stop'
        : asked == null
        ? 'Work out'
        : 'Failed. Try again';
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        height: kitTvHeight(context, 44),
        child: IntrinsicWidth(
          child: KitTvItem(
            label: label,
            onOpen: () =>
                busy ? setState(_stop) : unawaited(_measure(of, remote, path)),
            builder: (s) => Text(
              label,
              maxLines: 1,
              style: s
                  .font(s.body)
                  .copyWith(color: s == look ? look.accent : s.text),
            ),
          ),
        ),
      ),
    );
  }
}

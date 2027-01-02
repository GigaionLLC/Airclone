/// What Quick Look, Get Info and the preview pane say about files, and which
/// files those are.
library;

import '../../state/display_name.dart';
import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/file_ops.dart';
import '../../state/file_order.dart';
import '../../state/listing_order.dart' show galleryOrder;
import '../../state/remote_about.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../layout_kit/facts.dart';
import '../layout_kit/places.dart';
import '../size_total.dart';
import 'mac_item.dart';
import 'mac_style.dart';
import '../../state/mime_types.dart';

/// What [s] is about, each entry with the folder it lives in, in the order they
/// are listed there.
List<EntryLoc> macPicked(CommandScope s) {
  if (s.one case final one?) return [one];
  return [
    for (final g in s.groups)
      for (final f in _inOrder(
        s.state,
        g.files,
        s.state.childrenOf(g.parentPath),
      ))
        EntryLoc(
          parentPath: g.parentPath,
          file: f,
          siblings: s.state.childrenOf(g.parentPath) ?? const [],
          visibleSiblings: g.files,
        ),
  ];
}

List<RcloneFile> _inOrder(
  BrowserState s,
  List<RcloneFile> files,
  List<RcloneFile>? listed,
) {
  if (listed == null || files.length < 2) return files;
  final wanted = Set<RcloneFile>.identity()..addAll(files);
  final found = [
    for (final f
        in s.viewMode == ViewMode.media
            ? galleryOrder(listed)
            : _ordered(s, listed))
      if (wanted.contains(f)) f,
  ];
  return found.length == files.length ? found : files;
}

/// Asked for with every step through a folder, which can have 100,000 files.
final _orders = Expando<(Object, List<RcloneFile>)>();

/// [listed], a listing that is never changed, as the views show it.
List<RcloneFile> _ordered(BrowserState s, List<RcloneFile> listed) {
  if (listed.length < 2) return listed;
  final by = (s.sortKey, s.ascending);
  if (_orders[listed] case (final was, final rows) when was == by) return rows;
  final rows = fileOrder(listed, key: s.sortKey, ascending: s.ascending);
  _orders[listed] = (by, rows);
  return rows;
}

/// The entries beside [loc] that its view shows, in its order, to step through.
/// The results of a search and the photos by date have an order of their own.
List<RcloneFile> macBeside(BrowserState s, EntryLoc loc) {
  if (s.search.inSubfolders || s.viewMode == ViewMode.media) {
    return loc.visibleSiblings;
  }
  final listed = s.childrenOf(loc.parentPath);
  final all = _ordered(
    s,
    listed == null ? loc.visibleSiblings : s.shownIn(loc.parentPath, listed),
  );
  return s.filter.trim().isEmpty
      ? all
      : [
          for (final f in all)
            if (matchesName(f.name, s.filter)) f,
        ];
}

/// Selects [loc] and nothing else, in whatever view the pane is. In the columns
/// a folder opens with it, and a file closes what was open behind it.
void macSelect(WidgetRef ref, int pane, EntryLoc loc) {
  final ctrl = ref.read(paneProvider(pane).notifier);
  final s = ref.read(paneProvider(pane));
  if (s.search.inSubfolders) {
    return ctrl.selectSearchHit(loc.path, isDir: loc.file.isDir);
  }
  if (s.viewMode == ViewMode.columns) {
    if (loc.file.isDir) return unawaited(ctrl.openColumn(loc.path));
    ctrl.closeColumnsAfter(loc.parentPath);
  }
  s.viewMode.byPath
      ? ctrl.selectTreeOnly(loc.path)
      : ctrl.selectOnly(loc.file.name);
}

/// [path] in words: `Drive › Photos › 2026`.
String macWhere(Remote remote, String path) => [
  remote.name,
  for (final p in path.split('/'))
    if (p.isNotEmpty) p,
].join(' \u203a ');

/// Facts with the words of this layout. What the remote does not tell is left
/// out, never made up.
@immutable
class MacFacts {
  const MacFacts._(this.details, this.first, this.more);

  final KitDetails details;

  /// What everybody asks for, and what is behind "Show More".
  final List<KitFact> first;
  final List<KitFact> more;

  String get title => details.title;

  String? value(String label) =>
      [...first, ...more].where((f) => f.label == label).firstOrNull?.value;

  /// "JPEG image - 3.1 MB".
  String get line => [?value('Kind'), ?value('Size')].join(' - ');

  /// About [picked], or the folder that is open in [s] when that is empty.
  /// [home] is what this device is called.
  factory MacFacts.of(
    BuildContext context,
    BrowserState s,
    List<EntryLoc> picked, {
    required String home,
    KitPlace? place,
    AsyncValue<RemoteAbout?>? about,
  }) {
    final remote = s.remote!;
    final parents = {for (final p in picked) p.parentPath};
    return MacFacts._from(
      folderDetails(
        s,
        picked,
        date: (at) => macDate(context, at, long: true),
        onlineOnly: (e) =>
            !e.file.isDir && wouldHydrateOnRead(remote, e.path, entry: e.file),
        about: about,
        home: home,
        place: place,
      ),
      where: parents.length > 1
          ? null
          : macWhere(remote, parents.firstOrNull ?? parentOf(s.openFolder)),
      type: picked.length == 1 ? mimeTypeOf(picked.single.file) : '',
    );
  }

  factory MacFacts.ofPlace(
    KitPlace place,
    AsyncValue<RemoteAbout?> about, {
    required String home,
  }) => MacFacts._from(
    placeDetails(place, about: about, home: home),
    where: macWhere(place.remote, place.path),
  );

  factory MacFacts._from(
    KitDetails d, {
    required String? where,
    String type = '',
  }) {
    final first = <KitFact>[], more = <KitFact>[];
    for (final f in d.facts) {
      if (const {'Unknown', 'Not reported'}.contains(f.value) &&
          f.note == null) {
        continue;
      }
      switch (f.label) {
        case 'Type':
          first.add(
            KitFact('Kind', f.value == 'File folder' ? 'Folder' : f.value),
          );
        case 'Location':
          more.add(
            f.isPath && where != null
                ? KitFact('Where', where, isPath: true)
                : KitFact('Where', f.value),
          );
        case 'Stored on' || 'Available':
          more.add(f);
        case final label:
          first.add(
            KitFact(
              switch (label) {
                'Date modified' => 'Modified',
                'Space used' => 'Used',
                'Space free' => 'Free',
                'Total size' when d.kinds.isNotEmpty => 'Size',
                'Total size' => 'Capacity',
                _ => label,
              },
              f.value,
              note: f.note,
            ),
          );
      }
    }
    if (type.isNotEmpty && type != 'inode/directory') {
      more.add(KitFact('Content type', type));
    }
    return MacFacts._(d, first, more);
  }
}

/// A line of facts: the label at the start, the value at the end, 23 high.
class MacFactRow extends StatelessWidget {
  const MacFactRow(this.label, {super.key, required this.child, this.note});

  MacFactRow.of(KitFact f, {super.key})
    : label = f.label,
      note = f.note,
      child = MacFactText(f.value);

  final String label;
  final Widget child;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final quiet = s.text(11, color: s.previewLabel);
    return MergeSemantics(
      child: Container(
        constraints: BoxConstraints(minHeight: s.size.fact),
        padding: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: s.barLine)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(label, style: quiet),
                const SizedBox(width: MacSizes.toolbarGap),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    heightFactor: 1,
                    child: child,
                  ),
                ),
              ],
            ),
            if (note case final note?)
              Text(displayText(note), textAlign: TextAlign.end, style: quiet),
          ],
        ),
      ),
    );
  }
}

class MacFactText extends StatelessWidget {
  const MacFactText(this.text, {super.key, this.align = TextAlign.end});
  final String text;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return Text(
      text,
      textAlign: align,
      style: s.text(11, color: s.previewValue),
    );
  }
}

/// How big a folder is, which a listing does not say. On a remote it can take
/// long to work out, so it is a button first.
class MacFolderSize extends ConsumerStatefulWidget {
  MacFolderSize({
    required this.remote,
    required this.path,
    this.align = TextAlign.end,
  }) : super(key: ValueKey(('size', remote.fs, path)));

  final Remote remote;
  final String path;
  final TextAlign align;

  @override
  ConsumerState<MacFolderSize> createState() => _MacFolderSizeState();
}

class _MacFolderSizeState extends ConsumerState<MacFolderSize> {
  /// The count that is running.
  CompareJob? _job;
  bool _failed = false;
  String? _answer;

  @override
  void dispose() {
    unawaited(_job?.cancel());
    super.dispose();
  }

  void _stop() {
    unawaited(_job?.cancel());
    setState(() => _job = null);
  }

  Future<void> _ask() async {
    final job = CompareJob();
    setState(() {
      _job = job;
      _failed = false;
    });
    String? answer;
    try {
      final (count, bytes, :sizeless) = await ref
          .read(fileOpsProvider)
          .folderSize('${widget.remote.fs}${widget.path}', job: job);
      final size = SizeTotal.measured(bytes, sizeless: sizeless);
      answer = [
        size.label ?? 'Not known',
        countOf(count, 'file'),
        if (size.unknownFiles > 0) '$sizeless of unknown size',
      ].join(', ');
    } catch (_) {
      // Said below, with another try.
    }
    if (!mounted || _job != job) return;
    setState(() {
      _job = null;
      _answer = answer;
      _failed = answer == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_answer case final answer?) {
      return MacFactText(answer, align: widget.align);
    }
    final busy = _job != null;
    return Wrap(
      spacing: MacSizes.toolbarGap,
      children: [
        if (busy)
          const MacFactText('Adding up\u2026')
        else if (_failed)
          const MacFactText('Could not be worked out'),
        MacTextButton(
          busy
              ? 'Stop'
              : _failed
              ? 'Try Again'
              : 'Work Out',
          onPressed: busy ? _stop : _ask,
        ),
      ],
    );
  }
}

/// A word to press among small text.
class MacTextButton extends StatelessWidget {
  const MacTextButton(this.label, {super.key, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(MacSizes.pillRadius),
        child: Container(
          constraints: BoxConstraints(
            minHeight: s.size.input == MacInput.touch
                ? MacSizes.finger
                : s.size.infoRow,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          // Its words stay in the middle of what a finger hits.
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              label,
              style: s.text(
                11,
                color: onPressed == null ? s.glyphOff : s.accent,
                weight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

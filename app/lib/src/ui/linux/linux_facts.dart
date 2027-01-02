/// What properties and the preview say about files, folders and places, and
/// which files those are. The facts are those of `layout_kit/facts.dart`, in the
/// words of this layout; what is not known is left out, never made up.
library;

import '../../state/display_name.dart';
import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/device_form.dart';
import '../../state/file_ops.dart';
import '../../state/remote_about.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../layout_kit/facts.dart';
import '../layout_kit/places.dart';
import '../op_failure.dart' show failureReason;
import '../pane_drag.dart' show joinPath;
import '../size_total.dart';
import 'linux_button.dart';
import 'linux_dialog.dart';
import 'linux_item.dart';
import 'linux_style.dart';
import '../../state/mime_types.dart';

/// The entries [s] is about, each with the folder it is in.
List<EntryLoc> linuxPicked(CommandScope s) {
  if (s.one case final one?) return [one];
  return [
    for (final g in s.groups)
      for (final f in g.files)
        EntryLoc(
          parentPath: g.parentPath,
          file: f,
          siblings: s.state.childrenOf(g.parentPath) ?? const [],
          visibleSiblings: g.files,
        ),
  ];
}

/// [first] is what stands under the name: the kind and the size. [rest] are
/// the rows of the cards.
@immutable
class LinuxFacts {
  const LinuxFacts._({
    required this.details,
    required this.title,
    required this.kind,
    required this.size,
    required this.rest,
    this.ofPlace = false,
  });

  final KitDetails details;
  final String title;

  /// [title] is the name of a remote or a disk, which is always whole.
  final bool ofPlace;
  final String? kind;
  final String? size;
  final List<KitFact> rest;

  /// About [picked], or the folder that is open in [s] when that is empty.
  factory LinuxFacts.of(
    BuildContext context,
    BrowserState s,
    List<EntryLoc> picked, {
    required DeviceForm device,
    KitPlace? place,
    AsyncValue<RemoteAbout?>? about,
  }) {
    final remote = s.remote!;
    final details = folderDetails(
      s,
      picked,
      date: (at) => linuxDate(context, at, full: true),
      onlineOnly: (e) =>
          !e.file.isDir && wouldHydrateOnRead(remote, e.path, entry: e.file),
      about: about,
      home: device.thisOneTitle,
      place: place,
    );
    if (picked.length < 2) {
      final type = picked.isEmpty ? '' : mimeTypeOf(picked.single.file);
      return LinuxFacts._from(details, [
        if (type.isNotEmpty && type != 'inode/directory')
          KitFact('Content type', type),
      ], picked.isEmpty && s.openFolder.isEmpty);
    }
    const named = 4;
    final total = SizeTotal.ofFiles([for (final p in picked) p.file]).label;
    final count = countOf(picked.length, 'item');
    final kinds = {for (final p in picked) linuxKind(p.file)};
    return LinuxFacts._(
      details: details,
      title: [
        for (final p in picked.take(named)) p.file.name,
        if (picked.length > named)
          'and ${groupDigits(picked.length - named)} more',
      ].join(', '),
      kind: kinds.length == 1 ? kinds.single : null,
      size: total == null ? count : '$count, $total in total',
      rest: [
        for (final f in details.facts)
          if (f.label == 'Location' || f.label == 'Stored on') f,
        if (details.kinds.length > 1)
          for (final k in details.kinds) KitFact(k.label, groupDigits(k.count)),
      ],
    );
  }

  factory LinuxFacts.ofPlace(
    KitPlace place,
    AsyncValue<RemoteAbout?> about,
    DeviceForm device,
  ) => LinuxFacts._from(
    placeDetails(place, about: about, home: device.thisOneTitle),
    const [],
    true,
  );

  factory LinuxFacts._from(KitDetails d, List<KitFact> more, bool ofPlace) {
    String? value(String label) =>
        d.facts.where((f) => f.label == label).firstOrNull?.value;
    final kind = value('Type');
    // Only a file has one here; that of a disk is how much it holds.
    final size = value('Size');
    return LinuxFacts._(
      details: d,
      ofPlace: ofPlace,
      title: d.title,
      kind: kind == 'File folder' ? 'Folder' : kind,
      size: size == 'Unknown' ? null : size,
      rest: [
        for (final f in d.facts)
          if (f.label != 'Type' &&
              f.label != 'Size' &&
              (f.note != null ||
                  f.value != 'Unknown' && f.value != 'Not reported'))
            switch (f.label) {
              'Date modified' => KitFact('Modified', f.value),
              'Total size' => KitFact('Capacity', f.value),
              _ => f,
            },
        ...more,
      ],
    );
  }
}

/// A fact as a row of a card: a small pale label over the value.
class LinuxFactRow extends StatelessWidget {
  LinuxFactRow(KitFact fact, {super.key})
    : label = fact.label,
      value = fact.value,
      note = fact.note;

  const LinuxFactRow.text(this.label, this.value, {super.key, this.note});

  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return LinuxCardRow(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: s.caption),
          Text(value),
          if (note case final note?) Text(displayText(note), style: s.caption),
        ],
      ),
    );
  }
}

/// How large folders are, which a listing does not say. On a remote that can
/// take long and is a request for every folder in them, so it starts when it is
/// asked for.
class LinuxFolderSize extends ConsumerStatefulWidget {
  LinuxFolderSize({
    required this.remote,
    required this.folders,
    this.files = const [],
    this.now = false,
  }) : super(key: ValueKey(('size', remote.fs, folders.join('\n'))));

  final Remote remote;

  /// Their paths.
  final List<String> folders;

  /// What is counted beside them.
  final List<RcloneFile> files;

  /// It was asked for already.
  final bool now;

  /// For the [picked] of [remote], or nothing when no folder is among them.
  static LinuxFolderSize? of(
    Remote remote,
    List<EntryLoc> picked, {
    bool now = false,
  }) => !picked.any((p) => p.file.isDir)
      ? null
      : LinuxFolderSize(
          remote: remote,
          folders: [
            for (final p in picked)
              if (p.file.isDir) p.path,
          ],
          files: [
            for (final p in picked)
              if (!p.file.isDir) p.file,
          ],
          now: now,
        );

  @override
  ConsumerState<LinuxFolderSize> createState() => _LinuxFolderSizeState();
}

class _LinuxFolderSizeState extends ConsumerState<LinuxFolderSize> {
  /// The count that is running.
  CompareJob? _job;
  String? _answer;
  String? _note;
  String? _failed;

  @override
  void initState() {
    super.initState();
    if (widget.now) unawaited(_ask());
  }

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
    final job = _job = CompareJob();
    // Closed, or stopped and asked again.
    void set(VoidCallback change) =>
        mounted && _job == job ? setState(change) : null;
    set(() => _failed = null);
    final ops = ref.read(fileOpsProvider);
    try {
      var files = widget.files.length;
      final sizes = [SizeTotal.ofFiles(widget.files)];
      for (final path in widget.folders) {
        final (count, bytes, :sizeless) = await ops.folderSize(
          '${widget.remote.fs}$path',
          job: job,
        );
        files += count;
        sizes.add(SizeTotal.measured(bytes, sizeless: sizeless));
      }
      final total = SizeTotal.sum(sizes);
      set(() {
        _answer = [
          total.label ?? 'Not known',
          countOf(files, 'file'),
        ].join(', ');
        _note = total.missing;
      });
    } catch (e) {
      set(() => _failed = failureReason(e));
    } finally {
      set(() => _job = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_answer case final answer?) {
      return LinuxFactRow.text('Size', answer, note: _note);
    }
    final s = LinuxStyle.of(context);
    final busy = _job != null;
    return LinuxCardRow(
      end: LinuxTextButton(
        label: busy
            ? 'Stop'
            : _failed == null
            ? 'Work out'
            : 'Try again',
        height: s.size.button,
        onPressed: busy ? _stop : () => unawaited(_ask()),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('Size'),
          if (busy)
            Text('Working it out\u2026', style: s.caption)
          else if (_failed case final why?)
            Text(displayText(why), maxLines: 3, style: s.caption)
          else if (!widget.remote.isLocal)
            Text('Asks the remote for every folder in it', style: s.caption),
        ],
      ),
    );
  }
}

/// What a remote keeps about an item beside what a listing says, as rows: empty
/// when it keeps nothing, or does not answer. One request.
Future<List<KitFact>> linuxReported(
  RcloneClient client,
  Remote remote,
  EntryLoc of, {
  required String Function(DateTime) date,
  bool partialFolder = false,
}) async {
  try {
    final answer = await client.rpc('operations/stat', {
      'fs': remote.fs,
      'remote': joinPath(of.parentPath, of.file.name),
      'opt': {
        'metadata': true,
        'noMimeType': true,
        // A folder in a partly loaded S3 folder has no metadata for this to
        // bring: asking as a folder makes a stat on some engines list its
        // parent. filesOnly is a plain miss there and lists nothing.
        if (partialFolder) 'filesOnly': true,
      },
    });
    final item = answer['item'];
    final kept = item is Map ? item['Metadata'] : null;
    if (kept is! Map) return const [];
    String? text(String key) => switch (kept[key]) {
      final String v when v.trim().isNotEmpty => v.trim(),
      _ => null,
    };
    String? day(String key) {
      final at = DateTime.tryParse(text(key) ?? '');
      return at == null ? null : date(at);
    }

    return [
      for (final (label, value) in [
        ('Created', day('btime')),
        ('Accessed', day('atime')),
        ('Owner', text('owner')),
        ('Permissions', linuxPermissions(text('mode'))),
        ('Description', text('description')),
      ])
        if (value != null) KitFact(label, value),
    ];
  } catch (_) {
    // The rows that are there already do not need it.
    return const [];
  }
}

/// `100644` as `rw-r--r--`, or null when it is nothing of the kind.
String? linuxPermissions(String? mode) {
  final bits = int.tryParse(mode ?? '', radix: 8);
  if (bits == null) return null;
  return [
    for (var at = 8; at >= 0; at--) bits & (1 << at) == 0 ? '-' : 'xwr'[at % 3],
  ].join();
}

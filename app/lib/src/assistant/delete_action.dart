/// The command that deletes. It asks each time, whatever is allowed.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/remote.dart';
import '../state/delete_service.dart';
import '../state/disk_links.dart';
import '../state/display_name.dart';
import '../state/engine_controller.dart';
import '../state/file_ops.dart';
import '../state/folder_lister.dart';
import '../state/paste_flow.dart' show Reader;
import '../ui/format.dart';
import 'approval.dart';
import 'change_actions.dart';
import 'errors.dart';
import 'gate.dart';
import 'look_actions.dart';
import 'place_path.dart';
import 'window_actions.dart';

/// How far the folders of one question are counted.
const kMostCounted = 10000;
const _countTime = Duration(seconds: 20);

typedef _Doomed = ({ResolvedPath at, DeleteItem item, bool isLink});

String _key(DeleteItem i) => join(i.parentPath, i.file.name);

Future<Found> delete(
  AllowedCall call,
  CallStop stop,
  Reader read,
  AppWindow window,
) async {
  final place = call.at('place').$1;
  final remote = place.remote;
  final all = await _find(call);
  final service = read(deleteServiceProvider);
  final plan = await service.plan(remote, [for (final d in all) d.item]);
  String names(List<DeleteItem> items) => [
    for (final i in items.take(3)) '"${displayName(i.file.name)}"',
    if (items.length > 3) '${items.length - 3} more',
  ].join(', ');
  if (plan.never.isNotEmpty) {
    throw AssistantError(
      AssistantCode.badRequest,
      'Nothing was deleted: ${names(plan.never)} must not be deleted.',
    );
  }
  // One question is about one thing: what can be brought back, or what cannot.
  if (plan.toBin.isNotEmpty && plan.forGood.isNotEmpty) {
    throw AssistantError(
      AssistantCode.badRequest,
      'Nothing was deleted. Some of these can go to the trash and some would '
      'be gone for good: ${names(plan.forGood)}. Ask for the two kinds one '
      'after the other.',
    );
  }
  final items = [...plan.toBin, ...plan.forGood];
  if (items.length < all.length) {
    // The user is deleting some of it.
    throw const AssistantError(AssistantCode.busy);
  }

  final counts = await _count(call, stop, all);
  final question = _question(call, all, counts, plan);
  final (:files, :bytes, sizeless: _, :complete) = _sum(all, counts);
  if (call.dryRun) {
    return Found(
      () async => Answer(
        {
          'planned': {
            'items': items.length,
            'files': files,
            'bytes': bytes,
            'complete': complete,
            'toTrash': plan.forGood.isEmpty,
            'asks': true,
          },
          'report': _report(items.length, plan.toBin.length),
          if (call.dryRunOnly) 'dryRun': true,
          if (call.dryRunOnly) 'note': kDryRunOnlyNote,
        },
        count: items.length,
        note: call.dryRunOnly
            ? kDryRunOnlyNote
            : 'Only tried out. Nothing was changed.',
        dryRun: true,
      ),
    );
  }

  return Found(question: question, () async {
    if (!identical(read(engineControllerProvider).client, call.client)) {
      throw const AssistantError(AssistantCode.engineDown);
    }
    final DeleteReport done;
    try {
      done = await service.deleteAll(
        _asDisk(all.first.at),
        plan.forGood,
        toBin: plan.toBin,
        explain: (r) => r.left == 0
            ? null
            : [
                '${r.left} of ${r.total} were not deleted.',
                if (r.firstError ?? r.whyRefused case final why?) '$why',
              ].join(' '),
      );
    } finally {
      window.changed(remote);
    }
    final left = done.left > 0 ? await _left(call, all) : null;
    // The engine does not finish a folder with a link or a locked file in it.
    final inPart =
        done.left > 0 &&
        all.any(
          (d) =>
              d.item.file.isDir &&
              !d.isLink &&
              (left?.contains(d.at.rel) ?? true),
        );
    return Answer(
      {
        'report': _report(
          done.deleted,
          done.binned,
          failed: done.failed.length + (done.partly == null ? 0 : 1),
          refused: done.refused.length,
          stopped: done.stopped,
        ),
        'left': ?left,
        if (inPart) 'maybeInPart': true,
        'approval': 'allowed',
      },
      count: done.deleted,
      note: done.left == 0
          ? null
          : [
              '${done.deleted} of ${done.total} were deleted.',
              if (inPart) 'Some of what is in a folder may be gone.',
            ].join(' '),
      partly: done.left > 0,
    );
  });
}

/// The remote of [at], as the disk that it leads to. The app then removes a link
/// as a link; through the remote it would empty what the link leads to.
Remote _asDisk(ResolvedPath at) {
  final remote = at.place.remote;
  final disk = at.disk;
  if (remote.isDisk || disk == null) return remote;
  return Remote(name: remote.name, type: 'local', fs: disk, isLocal: true);
}

Map<String, Object?> _report(
  int deleted,
  int binned, {
  int failed = 0,
  int refused = 0,
  bool stopped = false,
}) => {
  'deleted': deleted,
  'binned': binned,
  'failed': failed,
  'refused': refused,
  'stopped': stopped,
};

/// Everything that is named, once. What is in a folder that is named too goes
/// with that one.
Future<List<_Doomed>> _find(AllowedCall call) async {
  final place = call.at('place').$1;
  final listed = <String, List<RcloneFile>>{};
  final found = <String, _Doomed>{};
  for (final raw in (call.args['paths']! as List).cast<String>().toSet()) {
    if (raw.isEmpty) {
      throw const AssistantError(
        AssistantCode.badRequest,
        'Name files or folders in the place, not the place itself.',
      );
    }
    final at = await call.resolve(place, raw);
    await refuseOwnChange(call, at.place.remote.fs, at.path);
    final cut = at.path.lastIndexOf('/');
    final parent = cut < 0 ? '' : at.path.substring(0, cut);
    final name = at.path.substring(cut + 1);
    final same = [
      for (final f in listed[parent] ??= await listFolder(
        call.client,
        at.fs,
        parent,
        remote: at.place.remote,
      ))
        if (f.name == name) f,
    ];
    if (same.isEmpty) {
      throw AssistantError(
        AssistantCode.notFound,
        'There is nothing with the name "${displayName(name)}", so nothing was '
        'deleted.',
      );
    }
    if (same.length > 1) {
      throw AssistantError(
        AssistantCode.badRequest,
        'Nothing was deleted: there are several with the name '
        '"${displayName(name)}", and they cannot be told apart by it.',
      );
    }
    found[at.path] = (
      at: at,
      item: (parentPath: parent, file: same.single),
      isLink: await DiskLinks(
        call.client,
      ).isAt((fs: place.remote.fs, path: at.path)),
    );
  }
  return [
    for (final i in withoutNested([for (final d in found.values) d.item]))
      found[_key(i)]!,
  ];
}

/// What is in each folder. Null for a file, for a link, and where it cannot be
/// read.
Future<List<FolderCount?>> _count(
  AllowedCall call,
  CallStop stop,
  List<_Doomed> all,
) async {
  final time = Stopwatch()..start();
  var left = kMostCounted;
  final counts = <FolderCount?>[];
  for (final (:at, :item, :isLink) in all) {
    if (!item.file.isDir || isLink) {
      counts.add(null);
      continue;
    }
    try {
      final one = await countFiles(
        call.client,
        at.noLinksFs,
        at.path,
        stop: stop,
        most: _countTime - time.elapsed,
        mostFiles: left,
      );
      counts.add(one);
      left = left > one.files ? left - one.files : 0;
    } on RcloneException {
      counts.add(null);
    }
  }
  return counts;
}

FolderCount _sum(List<_Doomed> all, List<FolderCount?> counts) {
  var (files, bytes, sizeless, complete) = (0, 0, 0, true);
  for (final (i, d) in all.indexed) {
    final one = counts[i];
    if (one != null) {
      files += one.files;
      bytes += one.bytes;
      sizeless += one.sizeless;
      complete &= one.complete;
    } else if (d.item.file.isDir && !d.isLink) {
      complete = false;
    } else {
      files++;
      d.item.file.size < 0 ? sizeless++ : bytes += d.item.file.size;
    }
  }
  return (files: files, bytes: bytes, sizeless: sizeless, complete: complete);
}

String _words(FolderCount n) {
  final shown = n.files > kMostCounted ? kMostCounted : n.files;
  final files = '${groupedNumber(shown)} ${shown == 1 ? 'file' : 'files'}';
  final size = humanSize(n.bytes);
  return n.complete
      ? '$files, ${n.sizeless > 0 ? 'more than ' : ''}$size'
      : 'more than $files, more than $size';
}

Question _question(
  AllowedCall call,
  List<_Doomed> all,
  List<FolderCount?> counts,
  DeletePlan plan,
) {
  // Folders first: they are what takes the most along.
  final order = [for (var i = 0; i < all.length; i++) i]
    ..sort((a, b) {
      int rank(int i) => all[i].item.file.isDir && !all[i].isLink ? 0 : 1;
      final by = rank(a).compareTo(rank(b));
      return by != 0 ? by : a.compareTo(b);
    });
  final what = all.length == 1
      ? 'the ${all.single.isLink
            ? 'link'
            : all.single.item.file.isDir
            ? 'folder'
            : 'file'} “${all.single.item.file.name}”'
      : '${all.length} items';
  final toBin = plan.forGood.isEmpty;
  final hasFolder = all.any((d) => d.item.file.isDir && !d.isLink);
  return Question(
    caller: call.caller,
    title: toBin
        ? 'Move $what to the ${plan.binName}?'
        : 'Delete $what for good?',
    place: call.at('place').$1.label,
    paths: [for (final i in order) all[i].at.rel],
    about: [
      for (final i in order)
        if (all[i].isLink)
          'Link. What it leads to stays.'
        else if (!all[i].item.file.isDir)
          ''
        else if (counts[i] case final n?)
          'Folder with ${_words(n)}'
        else
          'Folder. What is in it could not be counted.',
    ],
    total: all.length > 1 ? 'Together ${_words(_sum(all, counts))}' : '',
    warning: [
      if (!toBin) 'This cannot be undone: it does not go to a trash.',
      if (hasFolder) 'Everything in a folder goes with it.',
    ].join(' '),
    stamps: [
      toBin,
      for (final (i, d) in all.indexed)
        [
          d.isLink,
          d.item.file.isDir,
          d.item.file.id,
          if (!d.item.file.isDir) ...[
            d.item.file.size,
            d.item.file.modTime?.toIso8601String(),
          ],
          if (counts[i] case final n?) n.complete ? [n.files, n.bytes] : 'more',
        ],
    ],
  );
}

/// Those of [all] that are still there, or null when that cannot be told.
Future<List<String>?> _left(AllowedCall call, List<_Doomed> all) async {
  final there = <String, Set<String>>{};
  try {
    for (final parent in {for (final d in all) d.item.parentPath}) {
      there[parent] = {
        for (final f in await listNames(call.client, all.first.at.fs, parent))
          f.name,
      };
    }
  } on RcloneException {
    return null;
  }
  return [
    for (final d in all)
      if (there[d.item.parentPath]!.contains(d.item.file.name)) d.at.rel,
  ];
}

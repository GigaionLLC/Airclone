/// Everything about thumbnails that a menu offers, and what "Load all" does.
library;

import '../../state/display_name.dart';
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/device_form.dart';
import '../../state/engine_controller.dart';
import '../../state/remote_about.dart';
import '../../state/thumbnail_load.dart';
import '../../state/thumbnail_prefs.dart';
import '../../state/thumbnail_reload.dart';
import '../../state/thumbnail_rule.dart';
import '../../state/thumbnail_service.dart';
import '../../state/windows_disks.dart';
import '../thumb_request.dart' show buildThumbRequest, thumbSourceOf;
import '../file_icon.dart' show isThumbnailable;
import '../format.dart';
import '../thumbnail_load_status.dart';
import 'command.dart';
import 'entry_target.dart';

abstract final class ThumbnailCommands {
  static final menu = AppCommand(
    id: 'thumbnails',
    label: (_) => 'Thumbnails',
    icon: (_) => Icons.photo_outlined,
    applies: (s) => _where(s) != null,
    children: (_) => [
      [scope],
      choices,
      [loadAll, loadMissing, makeAgain],
    ],
  );

  /// The heading: which place the choice is for, or what overrules it.
  static final scope = AppCommand(
    id: 'thumbnailScope',
    label: (s) {
      final remote = _where(s);
      final rule = s.ref.read(thumbRuleProvider);
      if (rule.prefs.never) return 'Off everywhere (Settings)';
      if (remote == null || remote.isLocal) {
        return 'On ${s.ref.read(deviceFormProvider).thisOne}';
      }
      return rule.saving && !isOnThisMachine(remote)
          ? 'Saving mobile data'
          : 'In ${displayName(remote.name)}';
    },
    applies: (s) => _where(s) != null,
    blocked: (s) => s.ref.read(thumbnailPrefsProvider).never
        ? 'Settings > Thumbnails and previews turns them on again'
        : 'Each remote has its own choice, and so has '
              '${s.ref.read(deviceFormProvider).thisOne}',
    run: (_) {},
  );

  static final choices = [
    for (final (choice, id, icon) in const [
      (ThumbChoice.all, 'thumbnailsAll', Icons.perm_media_outlined),
      (ThumbChoice.pictures, 'thumbnailsPictures', Icons.photo_outlined),
      (ThumbChoice.off, 'thumbnailsOff', Icons.insert_drive_file_outlined),
    ])
      AppCommand(
        id: id,
        label: (_) => choice.label,
        icon: (_) => icon,
        mark: CommandMark.radio,
        applies: (s) => _where(s) != null,
        isOn: (s) {
          final remote = _where(s);
          return remote != null &&
              s.ref
                      .read(thumbnailPrefsProvider)
                      .choiceFor(thumbPlaceOf(remote)) ==
                  choice;
        },
        run: (s) => s.ref
            .read(thumbnailPrefsProvider.notifier)
            .choose(thumbPlaceOf(_where(s)!), choice),
      ),
  ];

  static final loadAll = AppCommand(
    id: 'loadAllThumbnails',
    label: (_) => 'Load all in this folder…',
    icon: (_) => Icons.download_for_offline_outlined,
    applies: (s) => s.place == null && _on(s),
    run: (s) => loadAllThumbnails(s.context, s.ref, s.pane),
  );

  static final loadMissing = AppCommand(
    id: 'reloadThumbnails',
    label: (_) => 'Load missing thumbnails',
    icon: (_) => Icons.refresh,
    applies: _on,
    run: (s) => s.ref
        .read(thumbnailReloadProvider.notifier)
        .reload(place: thumbPlaceOf(_where(s)!)),
  );

  static final makeAgain = AppCommand(
    id: 'rebuildThumbnails',
    label: (_) => 'Make thumbnails again',
    detail: (_) => 'Those on screen, from the files themselves',
    icon: (_) => Icons.auto_fix_high_outlined,
    applies: _on,
    run: (s) => s.ref
        .read(thumbnailReloadProvider.notifier)
        .rebuild(place: thumbPlaceOf(_where(s)!)),
  );

  /// The switch for everything, the same one as in Settings.
  static final never = AppCommand(
    id: 'thumbnailsNever',
    label: (_) => 'Always show icons, never thumbnails',
    icon: (_) => Icons.hide_image_outlined,
    mark: CommandMark.check,
    isOn: (s) => s.ref.read(thumbnailPrefsProvider).never,
    run: (s) => s.ref
        .read(thumbnailPrefsProvider.notifier)
        .setNever(!s.ref.read(thumbnailPrefsProvider).never),
  );

  /// For one file whose thumbnail is not made unasked.
  static final showOne = AppCommand(
    id: 'showThumbnail',
    label: (s) =>
        switch (s.oneFile) {
          final loc? => showThumbnailLabel(s.ref, s.remote!, loc),
          null => null,
        } ??
        'Show thumbnail',
    icon: (_) => Icons.cloud_download_outlined,
    applies: (s) => switch (s.oneFile) {
      final loc? => showThumbnailLabel(s.ref, s.remote!, loc) != null,
      null => false,
    },
    run: (s) => s.ref
        .read(thumbnailOptInProvider.notifier)
        .allow(s.remote!.fs, s.oneFile!.path),
  );

  static final all = [
    menu,
    scope,
    ...choices,
    loadAll,
    loadMissing,
    makeAgain,
    never,
    showOne,
  ];

  /// Whose thumbnails: those of the place that was right-clicked, or else of the
  /// open folder. A pin is a folder of a place, not a place of its own.
  static Remote? _where(CommandScope s) => switch (s.place) {
    null => s.remote,
    CommandPlace(kind: PlaceKind.favorite) => null,
    final place => place.remote,
  };

  static bool _on(CommandScope s) {
    final remote = _where(s);
    return remote != null &&
        thumbnailsOn(remote, s.ref.read(thumbnailPrefsProvider));
  }
}

/// What the command for the thumbnail of one file says, or null when it has one
/// without asking or cannot have one.
String? showThumbnailLabel(WidgetRef ref, Remote remote, EntryLoc loc) {
  final f = loc.file;
  if (f.isDir || !isThumbnailable(f)) return null;
  final rule = ref.read(thumbRuleProvider);
  ThumbSource source({required bool asked}) =>
      thumbSourceOf(remote, loc.path, f, asked: asked);
  final asked = ref.read(thumbnailOptInProvider.notifier);
  if (asked.has(remote.fs, loc.path)) return null;
  final why = rule.refuses(source(asked: false));
  if (why == null || !why.canAsk) return null;
  // Too large even then.
  if (rule.refuses(source(asked: true)) != null) return null;
  // Of a video on a remote only a part is read.
  if (isVideoOnRemote(remote, loc)) return 'Show thumbnail';
  return f.size < 0
      ? 'Show thumbnail (downloads it)'
      : 'Show thumbnail (downloads ${humanSize(f.size)})';
}

bool isVideoOnRemote(Remote remote, EntryLoc loc) {
  final source = thumbSourceOf(remote, loc.path, loc.file);
  return source.video && !source.onlineOnly;
}

/// Loads the thumbnail of every image and video in pane [index]'s folder, not
/// just of the tiles on screen, after saying how much that downloads.
///
/// Top-level so the phone's actions sheet fires the identical action as the
/// desktop View menu.
Future<void> loadAllThumbnails(
  BuildContext context,
  WidgetRef ref,
  int index,
) async {
  final state = ref.read(paneProvider(index));
  final remote = state.remote;
  if (remote == null) return;
  final client = ref.read(engineControllerProvider).client;
  final service = ref.read(thumbnailServiceProvider);
  final rule = ref.read(thumbRuleProvider);
  final asked = ref.read(thumbnailOptInProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);

  final possible = <ThumbRequest>[
    for (final f in state.visibleEntries)
      if (buildThumbRequest(state, client, f, hydrationAllowed: asked)
          case final request? when rule.refuses(request.source!) == null)
        request,
  ];
  final wanted = await service.notStored(possible);
  final videos = wanted.where((r) => r.isVideo).length;
  final bytes = wanted
      .where((r) => !r.isVideo)
      .fold(0, (sum, r) => sum + max(0, r.source!.size));
  if (wanted.isEmpty) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          possible.isNotEmpty
              ? 'All thumbnails of this folder are loaded already'
              : 'No thumbnails to load here',
        ),
      ),
    );
    return;
  }
  if (!context.mounted) return;
  final n = groupedNumber(wanted.length);
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        wanted.length == 1 ? 'Load 1 thumbnail?' : 'Load $n thumbnails?',
      ),
      content: Text(
        loadAllCost(
          bytes: bytes,
          videos: videos,
          from: isOnThisMachine(remote) ? null : remote.name,
          here: ref.read(deviceFormProvider).thisOne,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Load'),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  // The pane may have moved on behind the question.
  final now = ref.read(paneProvider(index));
  if (now.remote != remote || now.path != state.path) return;
  final loading = ref.read(thumbnailLoadProvider.notifier).start(index, wanted);
  if (!ThumbnailLoadStatus.isShown) {
    showThumbnailLoadMessage(messenger, ref, loading);
  }
  await loading;
}

/// What loading [bytes] of pictures and [videos] costs. [from] is the remote,
/// null for the device itself, which is [here].
@visibleForTesting
String loadAllCost({
  required int bytes,
  required int videos,
  String? from,
  String here = 'this computer',
}) {
  if (from == null) {
    return 'The files are on $here, so nothing is downloaded.';
  }
  final parts = videos == 1 ? 'part of 1 video' : 'parts of $videos videos';
  if (videos == 0) {
    return 'This downloads up to ${humanSize(bytes)} from $from.';
  }
  return bytes == 0
      ? 'This downloads $parts from $from.'
      : 'This downloads up to ${humanSize(bytes)} from $from, and $parts.';
}

/// Refresh as asked for by hand: thumbnails that were given up get another
/// chance too, and the disks are looked at again. Works on the start page, which
/// has no folder but shows the disks and how full everything is.
Future<void> refreshPane(WidgetRef ref, int pane) {
  ref.read(thumbnailReloadProvider.notifier).refreshed();
  unawaited(ref.read(windowsDisksProvider.notifier).look());
  if (ref.read(paneProvider(pane)).remote == null) {
    ref.read(storageBookProvider.notifier).changed();
  }
  return ref.read(paneProvider(pane).notifier).refresh();
}

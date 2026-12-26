/// Taking the mounts of a remote away without losing what is still being
/// uploaded from them: rclone would go on with it only when the remote is mounted
/// again.
library;

import '../../state/display_name.dart';
import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart' show MountInfo;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/mount_controller.dart';
import 'window_scope.dart';

/// The mounts that wait for uploads, by mount point, and how many files each
/// still waits for.
final unmountWaitsProvider = StateProvider<Map<String, int>>((_) => const {});

/// How often it is asked whether the uploads are done.
const Duration kUnmountPoll = Duration(seconds: 1);

/// The mounts of [remote], or of a folder on it, made by this app.
///
/// Nothing is mounted before the controller exists, and reading it would start
/// its timer.
List<MountInfo> mountsOf(WidgetRef ref, Remote remote) =>
    !ref.exists(mountControllerProvider)
    ? const []
    : mountsAmong(ref.read(mountControllerProvider), remote);

List<MountInfo> mountsAmong(List<MountInfo> mounts, Remote remote) => [
  for (final m in mounts)
    if (m.fs == remote.fs ||
        !remote.isLocal &&
            remote.fs.endsWith(':') &&
            m.fs.startsWith(remote.fs))
      m,
];

bool isWaitingToUnmount(WidgetRef ref, Remote remote) {
  final waits = ref.read(unmountWaitsProvider);
  return mountsOf(ref, remote).any((m) => waits.containsKey(m.mountPoint));
}

/// Unmounts [remote] once nothing is on its way up from it any more, and says
/// that it waits, or why it cannot. Called again while it waits, it stays
/// mounted.
Future<void> unmountRemote(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
) async {
  final w = windowOf(context, ref);
  final waits = w.ref.read(unmountWaitsProvider.notifier);
  void waitFor(String point, int? files) => waits.state = {
    for (final MapEntry(:key, :value) in waits.state.entries)
      if (key != point) key: value,
    point: ?files,
  };
  void say(String text) {
    if (!w.context.mounted) return;
    ScaffoldMessenger.maybeOf(w.context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(displayText(text))));
  }

  final mounts = mountsOf(w.ref, remote);
  if (mounts.any((m) => waits.state.containsKey(m.mountPoint))) {
    for (final m in mounts) {
      waitFor(m.mountPoint, null);
    }
    return say('${displayName(remote.name)} stays mounted.');
  }
  final control = w.ref.read(mountControllerProvider.notifier);
  for (final m in mounts) {
    final point = m.mountPoint;
    var said = false;
    while (true) {
      final left = await control.uploadsWaiting(m);
      if (!w.context.mounted) return;
      // Stopped meanwhile.
      if (said && !waits.state.containsKey(point)) return;
      if (left == null) {
        waitFor(point, null);
        return say(
          '$point stays mounted: it could not be checked whether files are '
          'still being uploaded from it.',
        );
      }
      if (left == 0) break;
      waitFor(point, left);
      if (!said) {
        said = true;
        say(
          '$point is unmounted when '
          '${left == 1 ? '1 file has' : '$left files have'} been uploaded.',
        );
      }
      await Future<void>.delayed(kUnmountPoll);
      if (!w.context.mounted) return;
    }
    waitFor(point, null);
    final why = await control.unmountOrSay(point);
    if (why != null) return say('$point stays mounted: $why');
    if (said) say('$point was unmounted.');
  }
}

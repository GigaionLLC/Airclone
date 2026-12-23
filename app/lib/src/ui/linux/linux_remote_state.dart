/// What the side bar and All locations know about a remote besides its name:
/// that it is mounted, that it waits to be unmounted, that it has to be signed
/// in to again. Nothing here asks a remote anything.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart' show MountInfo;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/mount_controller.dart';
import '../../state/reconnect.dart';
import '../commands/app_commands.dart';
import '../commands/unmount_action.dart';
import '../layout_kit/places.dart';
import 'linux_icons.dart';
import 'linux_menus.dart' show linuxPlace;
import 'linux_sidebar_row.dart';
import 'linux_style.dart';

/// The remotes whose last listing failed because the sign-in no longer works,
/// by `Remote.fs`. One that lists again is out of it.
class LinuxSignIns extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    for (final pane in const [0, 1]) {
      ref.listen(paneProvider(pane), (_, s) => state = _after(state, s));
    }
    return [
      for (final pane in const [0, 1]) ref.read(paneProvider(pane)),
    ].fold(const {}, _after);
  }

  static Set<String> _after(Set<String> before, BrowserState s) {
    final remote = s.remote;
    if (remote == null || remote.isLocal || s.openLoading) return before;
    final bad = looksLikeExpiredSignIn(s.openError);
    // Another failure says nothing about the sign-in.
    if (!bad && s.openError != null) return before;
    if (before.contains(remote.fs) == bad) return before;
    return bad ? {...before, remote.fs} : before.difference({remote.fs});
  }
}

final linuxSignInsProvider = NotifierProvider<LinuxSignIns, Set<String>>(
  LinuxSignIns.new,
);

/// Whether [remote] has to be signed in to again, as far as is known.
bool watchNeedsSignIn(WidgetRef ref, Remote remote) =>
    ref.watch(linuxSignInsProvider.select((all) => all.contains(remote.fs))) &&
    ref.watch(remoteUsesSignInProvider(remote.type));

/// The mounts this app has made. Nothing looks for them before the first one is
/// made, which is done in a dialog; closing one builds the widget of [context]
/// again.
List<MountInfo> watchMounts(BuildContext context, WidgetRef ref) {
  ModalRoute.isCurrentOf(context);
  return ref.exists(mountControllerProvider)
      ? ref.watch(mountControllerProvider)
      : const [];
}

/// Unmounts [place], or while it waits for uploads calls that off.
class LinuxUnmountButton extends ConsumerWidget {
  const LinuxUnmountButton({
    super.key,
    required this.place,
    required this.mounts,
  });
  final KitPlace place;

  /// Those of [place], at least one.
  final List<MountInfo> mounts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waits = ref.watch(unmountWaitsProvider);
    int? left;
    for (final m in mounts) {
      if (waits[m.mountPoint] case final n?) left = (left ?? 0) + n;
    }
    final points = mounts.map((m) => m.mountPoint).join(', ');
    return LinuxRowButton(
      glyph: Glyph.eject,
      waits: left != null,
      label: left == null
          ? 'Unmount $points'
          : 'Waiting for ${left == 1 ? '1 file' : '$left files'} to be '
                'uploaded. Press to keep $points mounted',
      onPressed: () => unawaited(
        Future.sync(
          () => MoreCommands.unmount.call(
            CommandScope(context, ref, place: linuxPlace(place)),
          ),
        ),
      ),
    );
  }
}

/// Opening the remote shows what to do.
class LinuxSignInMark extends StatelessWidget {
  const LinuxSignInMark({super.key});

  static const text = 'Needs a new sign-in';

  @override
  Widget build(BuildContext context) => Tooltip(
    message: text,
    excludeFromSemantics: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: LinuxIcon(
        Glyph.warning,
        size: 14,
        color: LinuxStyle.of(context).color.warning,
      ),
    ),
  );
}

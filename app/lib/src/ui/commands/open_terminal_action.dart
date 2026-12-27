/// The terminal of the system, in a folder that Airclone shows.
library;

import '../../state/display_name.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/diagnostics.dart';
import '../../state/engine_controller.dart';
import '../../state/host_platform.dart';
import '../../state/mount_controller.dart';
import '../../state/open_external.dart';
import '../../state/open_terminal.dart';
import 'command.dart' show FolderRef;
import 'window_scope.dart';

/// Whether this build opens terminals and [folder] is on this computer: on a
/// disk, or on a remote that Airclone has mounted. An alias can lead to a disk
/// too, but the engine does not say where to, so it counts as a cloud.
bool canOpenTerminal(WidgetRef ref, FolderRef folder) =>
    ref.read(openTerminalPossibleProvider) &&
    (folder.remote.isLocal ||
        // Reading it when nothing was mounted yet would start its timer.
        ref.exists(mountControllerProvider) &&
            _onMount(ref.read(mountControllerProvider), folder) != null);

String? _onMount(List<MountInfo> mounts, FolderRef folder) => mountedFolderPath(
  mounts: mounts,
  fs: folder.remote.fs,
  path: folder.path,
  windows: HostPlatform.isWindows,
);

/// Opens a terminal in [folder], or says why not.
Future<void> openTerminalAt(
  BuildContext context,
  WidgetRef ref,
  FolderRef folder,
) async {
  final w = windowOf(context, ref);
  final system = w.ref.read(terminalSystemProvider);
  try {
    if (w.ref.read(openTerminalBlockedProvider) case final why?) {
      throw TerminalFailed('$why.');
    }
    if (folder.remote.isLocal) {
      return await openTerminalIn(system, folder.remote.fs, folder.path);
    }
    // The menu went by a list that is some seconds old.
    final client = w.ref.read(engineControllerProvider).client;
    final mounts = client == null
        ? const <MountInfo>[]
        : await RcApi(client).mount
              .listMounts()
              .timeout(const Duration(seconds: 2))
              .catchError((_) => const <MountInfo>[]);
    final path = _onMount(mounts, folder);
    if (path == null) {
      throw TerminalFailed(
        '${displayName(folder.remote.name)} is not mounted any more.',
        forLog: 'The remote is not mounted any more.',
      );
    }
    await openTerminalIn(system, path, '', mounted: true);
  } catch (e) {
    // Without the names of the folder and the remote: this log can be sent to
    // others.
    logDiagnostic(
      DiagLevel.error,
      'open-terminal',
      'No terminal opened',
      detail: e is TerminalFailed ? e.forLog : e.runtimeType,
    );
    if (!w.context.mounted) return;
    ScaffoldMessenger.maybeOf(w.context)?.showSnackBar(
      SnackBar(
        content: Text(
          e is TerminalFailed ? e.message : 'The terminal could not be opened.',
        ),
      ),
    );
  }
}

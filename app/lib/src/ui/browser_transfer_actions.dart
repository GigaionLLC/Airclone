/// Browser-side file transfer: the Web UI's answer to "Download" and "Upload".
///
/// Everywhere else in Airclone those words mean "move bytes between two remotes
/// the host can see". In a browser they mean something different and narrower:
/// between the remote and *this browser*, over the same session that is already
/// serving the page. This file is the only place that distinction lives.
library;

import '../state/display_name.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../rclone/models/remote.dart';
import 'package:airclone_rc/airclone_rc.dart';
import '../rclone/web_rclone_client.dart';
import '../state/engine_controller.dart';
import 'commands/window_scope.dart';
import 'native_drag.dart';
import 'pane_drag.dart' show joinPath;
import 'paste_action.dart';

/// Hands each selected file to the browser to save.
///
/// One navigation per file, because a browser's save is per-response: there is
/// no "download these six" without zipping them, which is a different feature
/// with its own memory and cancellation story (see the plan).
///
/// The URL carries `download=1`, which is what makes the server send
/// `Content-Disposition: attachment` — the difference between saving a video and
/// playing it in the tab.
Future<void> downloadToBrowser(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
  List<dynamic> groups,
) async {
  final client = ref.read(engineControllerProvider).client;
  if (client is! WebRcloneClient) return;
  var count = 0;
  for (final g in groups) {
    final parent = (g.parentPath as String);
    for (final f in (g.files as List)) {
      final name = (f as dynamic).name as String;
      final path = parent.isEmpty ? name : '$parent/$name';
      await launchUrl(
        client.downloadUrl(remote.fs, path),
        webOnlyWindowName: '_blank',
      );
      count++;
    }
  }
  if (context.mounted && count > 0) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count == 1 ? 'Downloading 1 file.' : 'Downloading $count files.',
        ),
      ),
    );
  }
}

/// Picks files in the browser and writes them to [remote] under [folderPath].
///
/// A name that is taken is asked about first, as for every other transfer.
///
/// Goes through [ObjectUploader], so the UI never learns whether the host
/// streamed the bytes to rclone or staged them first — that is the engine's
/// business and it differs between them.
///
/// PLURAL. This picked a single file until a user pointed out that the button
/// exists for people who cannot drag and drop, and handing them one file at a
/// time is not the same feature. Uploads run one after another rather than at
/// once: the browser holds each body in memory while it is posted, and a
/// parallel pick of twenty photos is a tab that dies rather than a faster
/// upload.
Future<void> uploadFromBrowser(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
  String folderPath, {
  @visibleForTesting Future<List<XFile>> Function() pick = openFiles,
}) async {
  final w = windowOf(context, ref);
  final picked = await pick();
  if (picked.isEmpty || !w.context.mounted) return;

  final client = w.ref.read(engineControllerProvider).client;
  if (client is! ObjectUploader) {
    ScaffoldMessenger.of(w.context).showSnackBar(
      const SnackBar(content: Text('This engine cannot accept uploads.')),
    );
    return;
  }

  final messenger = ScaffoldMessenger.of(w.context);
  final uploader = client as ObjectUploader;
  final left = [...picked];
  var done = 0;
  final failed = <String>[];
  await uploadNamesIntoFolder(
    w.context,
    w.ref,
    names: [for (final f in picked) f.name],
    remote: remote,
    folderPath: folderPath,
    send: (step) async {
      final file = left.removeAt(left.indexWhere((f) => f.name == step.src));
      final name = step.dst;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            picked.length == 1
                ? 'Uploading ${displayName(name)}…'
                : 'Uploading ${displayName(name)} (${done + 1} of ${picked.length})…',
          ),
        ),
      );
      try {
        await uploader.putObject(
          remote.fs,
          joinPath(folderPath, name),
          file.openRead(),
          length: await file.length(),
        );
        done++;
      } catch (_) {
        // One bad file does not abandon the rest of the pick - the standing rule
        // for anything batched here. What failed is named at the end.
        failed.add(name);
      }
    },
  );
  if (done == 0 && failed.isEmpty) return; // cancelled, or all skipped
  if (failed.isEmpty) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(done == 1 ? 'Uploaded 1 file.' : 'Uploaded $done files.'),
      ),
    );
  } else {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Uploaded $done, failed ${failed.length}: ${failed.join(', ')}',
        ),
      ),
    );
  }
}

/// Writes a file the user DROPPED onto the page to [remote] under [folderPath].
///
/// The Web UI's other upload path picks a file; this one receives one already
/// chosen by a drag from the desktop. Both end at [ObjectUploader], so the
/// remote sees no difference.
///
/// [file] carries a stream that may be read once and only during this call, so
/// this must be awaited by the drop handler rather than started and forgotten.
Future<void> uploadDroppedBytes(
  BuildContext context,
  WidgetRef ref,
  DroppedBytes file,
  Remote remote,
  String folderPath,
) async {
  final w = windowOf(context, ref);
  final client = w.ref.read(engineControllerProvider).client;
  final messenger = ScaffoldMessenger.of(w.context);
  if (client is! ObjectUploader) {
    messenger.showSnackBar(
      const SnackBar(content: Text('This engine cannot accept uploads.')),
    );
    return;
  }
  await uploadNamesIntoFolder(
    w.context,
    w.ref,
    names: [file.name],
    remote: remote,
    folderPath: folderPath,
    send: (step) async {
      final name = step.dst;
      messenger.showSnackBar(
        SnackBar(content: Text('Uploading ${displayName(name)}...')),
      );
      try {
        await (client as ObjectUploader).putObject(
          remote.fs,
          joinPath(folderPath, name),
          file.bytes,
          length: file.size,
        );
        messenger.showSnackBar(
          SnackBar(content: Text('Uploaded ${displayName(name)}.')),
        );
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(content: Text('Upload failed: ${displayName(name)}: $e')),
        );
      }
    },
  );
}

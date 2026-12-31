import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browser_controller.dart';
import '../state/disk_identity.dart';
import '../state/disk_links.dart';
import '../state/display_name.dart';
import '../state/engine_controller.dart';
import '../state/engine_flags.dart';
import '../state/file_ops.dart';
import '../state/file_undo.dart';
import '../state/transfer_service.dart';
import 'commands/window_scope.dart';

Future<void> undoFileAction(
  BuildContext context,
  WidgetRef ref, {
  UndoAction? expected,
}) async {
  final window = windowOf(context, ref);
  final wref = window.ref;
  final at = window.context;
  if (wref.read(undoRunningProvider) ||
      wref.read(engineControllerProvider).client == null) {
    return;
  }
  if (expected != null &&
      !identical(wref.read(undoHistoryProvider).firstOrNull, expected)) {
    return;
  }
  final history = wref.read(undoHistoryProvider.notifier);
  final action = history.take();
  if (action == null) return;
  final generation = history.generation;
  final running = wref.read(undoRunningProvider.notifier);
  running.state = true;
  final failures = <String>[];
  var restored = 0;
  bool valid() => at.mounted && history.generation == generation;
  try {
    final files = wref.read(fileOpsProvider);
    final transfers = wref.read(transferServiceProvider);
    // One for the whole action, so that a folder is listed once for all of it.
    final client = wref.read(engineControllerProvider).client!;
    String folderOf(String path) {
      final at = path.lastIndexOf('/');
      return at < 0 ? '' : path.substring(0, at);
    }

    final partialFolders = <(String, String)>{
      for (final item in action.items) ...[
        if (item.arrivedPartial)
          (item.arrived.remote.fs, folderOf(item.arrived.path)),
        if (item.oldPartial) (item.old.remote.fs, folderOf(item.old.path)),
      ],
    };
    final checks = FileUndoChecks(
      client,
      links: DiskLinks(client, isLink: wref.read(linkCheckProvider)),
      engineFlags: wref.read(engineFlagsProvider),
      partial: (place) =>
          partialFolders.contains((place.remote.fs, folderOf(place.path))),
    );
    for (final item in action.items) {
      if (!at.mounted) return;
      String? why;
      try {
        why = !valid()
            ? 'The location or engine changed.'
            : action.rename
            ? await files.undoRename(item, valid: valid, checks: checks)
            : await transfers.undoMove(item, valid: valid, checks: checks);
      } catch (_) {
        why = 'Refresh both folders to check where the item is.';
      }
      if (why == null) {
        restored++;
      } else {
        failures.add('${displayName(item.name)}: ${displayText(why)}');
      }
    }
    if (!at.mounted) return;
    if (action.rename) {
      for (final pane in [browserAProvider, browserBProvider]) {
        await wref.read(pane.notifier).refresh();
        if (!at.mounted) return;
      }
    }
    final count = '$restored of ${action.items.length} put back.';
    if (failures.isEmpty) {
      ScaffoldMessenger.maybeOf(at)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(count)));
    } else {
      final failed = failures.join('\n\n');
      await showDialog<void>(
        context: at,
        builder: (dialog) => AlertDialog(
          title: const Text('Undo results'),
          content: SingleChildScrollView(child: Text('$count\n\n$failed')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }
  } finally {
    if (at.mounted) running.state = false;
  }
}

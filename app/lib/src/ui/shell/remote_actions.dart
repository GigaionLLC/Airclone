import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/remotes_provider.dart';
import '../connection_test_dialog.dart';
import '../theme/tokens.dart';

/// Asks before [remote] is removed from `rclone.conf`.
Future<bool> askDeleteRemote(BuildContext context, Remote remote) async =>
    await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        scrollable: true,
        title: Text('Delete "${displayName(remote.name)}"?'),
        content: const Text(
          'This removes the remote from your rclone config. Files stored in '
          'the cloud are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AircloneTheme.of(dctx).error,
            ),
            onPressed: () => Navigator.pop(dctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    ) ??
    false;

/// Confirms then removes a remote from `rclone.conf` (cloud files are untouched).
Future<void> confirmDeleteRemote(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
) async {
  if (!await askDeleteRemote(context, remote)) return;
  final client = ref.read(engineControllerProvider).client;
  if (client == null) return;
  try {
    await RcApi(client).config.delete(remote.name);
  } catch (_) {
    /* surfaced via the (unchanged) list if it fails */
  }
  for (final p in [browserAProvider, browserBProvider]) {
    if (ref.read(p).remote == remote) ref.read(p.notifier).clear();
  }
  ref.invalidate(remotesProvider);
}

/// Copies a remote's stored config under a new name. config/get returns its
/// passwords ALREADY OBSCURED, so config/create is sent with `noObscure: true` —
/// re-obscuring them (obscure: true) would double-obscure and corrupt them.
Future<void> duplicateRemoteRpc(
  RcloneClient client, {
  required String source,
  required String newName,
}) async {
  final cfg = await RcApi(client).config.get(source);
  final type = (cfg['type'] as String?) ?? '';
  final params = <String, dynamic>{
    for (final e in cfg.entries)
      if (e.key != 'type') e.key: e.value,
  };
  await RcApi(client).config.create(
    name: newName,
    type: type,
    parameters: params,
    // noObscure: the values came out of config/get already obscured, so
    // obscuring them again would produce a remote that cannot authenticate.
    extra: const {
      'opt': {'nonInteractive': true, 'all': true, 'noObscure': true},
    },
  );
}

/// Actively checks that [r] is reachable and shows the result (or the error).
void runConnectionTest(BuildContext context, WidgetRef ref, Remote r) {
  final client = ref.read(engineControllerProvider).client;
  if (client == null) return;
  showConnectionTest(context, client, r);
}

/// Prompts for a new name, then duplicates [source] (cloud config copy).
Future<void> duplicateRemote(
  BuildContext context,
  WidgetRef ref,
  Remote source,
) async {
  final controller = TextEditingController(text: '${source.name}-copy');
  final existing =
      ref.read(remotesProvider).valueOrNull?.map((r) => r.name).toSet() ??
      const {};
  final newName = await showDialog<String>(
    context: context,
    builder: (dctx) {
      final c = AircloneTheme.of(dctx);
      return AlertDialog(
        backgroundColor: c.surfaceRaised,
        title: const Text('Duplicate remote'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'New remote name',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.md),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final n = controller.text.trim();
              if (n.isNotEmpty) Navigator.pop(dctx, n);
            },
            child: const Text('Duplicate'),
          ),
        ],
      );
    },
  );
  if (newName == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  if (existing.contains(newName)) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'A remote named "${displayName(newName)}" already exists.',
        ),
      ),
    );
    return;
  }
  final client = ref.read(engineControllerProvider).client;
  if (client == null) return;
  try {
    await duplicateRemoteRpc(client, source: source.name, newName: newName);
    ref.invalidate(remotesProvider);
    messenger.showSnackBar(
      SnackBar(content: Text('Duplicated to "${displayName(newName)}".')),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(displayText('Duplicate failed: $e'))),
    );
  }
}

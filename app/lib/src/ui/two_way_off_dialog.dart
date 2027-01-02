import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';

import '../state/old_engine_guard.dart';
import '../state/transfer_options.dart';
import 'dialog_body.dart';
import 'theme/tokens.dart';

/// Asked before anything that would start a two-way run by hand, so that an
/// engine which is too old for it says so before a first sync is confirmed.
///
/// Null: two-way sync is not off, go on. True: try it as a dry run, which
/// changes nothing. False: leave it.
Future<bool?> askTwoWayOff(
  BuildContext context,
  RcloneClient? client,
  TransferOptions options,
) async {
  final off = await twoWayOff(client, options);
  if (off == null) return null;
  if (!context.mounted) return false;
  final dry = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final c = AircloneTheme.of(ctx);
      return AlertDialog(
        scrollable: true,
        backgroundColor: c.surfaceRaised,
        title: const Text('Two-way sync is off'),
        content: DialogBody(
          width: 440,
          child: Text(off, style: TextStyle(color: c.textMuted, fontSize: 13)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Dry run'),
          ),
        ],
      );
    },
  );
  return dry ?? false;
}

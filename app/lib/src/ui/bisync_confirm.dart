import 'package:flutter/material.dart';

import 'dialog_body.dart';
import 'theme/tokens.dart';
import 'overflow_name.dart';

/// One-time two-way-sync (bisync) baseline confirm for an ad-hoc run started
/// from the browser (no saved task backing it). The FIRST two-way sync of a
/// pair runs `--resync` to build its baseline: on any conflict the chosen
/// winner's file overwrites the other side, so it is destructive. Returns
/// `(dryRun: false)` to establish the baseline for real, `(dryRun: true)` to
/// preview it first, or `null` if the user cancels.
Future<({bool dryRun})?> showBisyncBaselineConfirm(
  BuildContext context, {
  required String path1Label,
  required String path2Label,
}) => showDialog<({bool dryRun})>(
  context: context,
  builder: (ctx) {
    final c = AircloneTheme.of(ctx);
    return AlertDialog(
      scrollable: true,
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      title: Text(
        'First two-way sync',
        style: TextStyle(
          color: c.text,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: DialogBody(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This makes both folders the same. A file that is only in one is '
              'copied to the other. Where a file differs, the one in the first '
              'folder replaces the one in the second. This cannot be undone.',
              style: TextStyle(color: c.textMuted, fontSize: 13),
            ),
            const SizedBox(height: Space.x3),
            _pathRow(c, 'First', path1Label),
            _pathRow(c, 'Second', path2Label),
            const SizedBox(height: Space.x3),
            Text(
              'Tip: save this as a task instead. Airclone then remembers the '
              'first sync, and later runs only carry over what changed.',
              style: TextStyle(color: c.textFaint, fontSize: 11),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        Space.x4,
        0,
        Space.x4,
        Space.x4,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text('Cancel', style: TextStyle(color: c.textMuted)),
        ),
        OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop((dryRun: true)),
          style: OutlinedButton.styleFrom(
            foregroundColor: c.text,
            side: BorderSide(color: c.borderStrong),
          ),
          child: const Text('Dry run first'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: c.error,
            foregroundColor: c.onPrimary,
          ),
          onPressed: () => Navigator.of(ctx).pop((dryRun: false)),
          child: const Text('Start first sync'),
        ),
      ],
    );
  },
);

/// A `First  remote:dir` row, mirroring the saved-task baseline dialog so the
/// two confirms read the same.
Widget _pathRow(AircloneColors c, String label, String value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 2),
  child: Row(
    children: [
      SizedBox(
        width: 60,
        child: Text(
          label,
          style: TextStyle(
            color: c.textFaint,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      Expanded(
        child: OverflowName(
          value,
          style: TextStyle(
            color: c.textMuted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  ),
);

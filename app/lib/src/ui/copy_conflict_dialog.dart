import 'package:flutter/material.dart';

import '../state/name_conflict.dart';
import 'dialog_body.dart';
import 'file_op_dialogs.dart' show dialogButtonStyle;
import 'theme/tokens.dart';

/// Asks how to handle [collisions] of [total] pasted items that already exist
/// at the destination. Those of them in [folders] are folders there: they are
/// not replaced as a whole but merged, and the words say so. Returns the chosen [ConflictChoice] (or
/// [ConflictChoice.cancel] if dismissed).
Future<ConflictChoice> showCopyConflictDialog(
  BuildContext context, {
  required List<String> collisions,
  required int total,
  Set<String> folders = const {},
}) async {
  final c = AircloneTheme.of(context);
  final button = dialogButtonStyle(context);
  final n = collisions.length;
  final merged = collisions.where(folders.contains).length;
  final choice = await showDialog<ConflictChoice>(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: c.surfaceRaised,
      title: Text(
        total == 1
            ? 'It already exists in the destination'
            : '$n of $total already exist in the destination',
      ),
      content: DialogBody(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              n == 1
                  ? 'This has the same name as something in the folder it '
                        'goes to:'
                  : 'These have the same name as something in the folder they '
                        'go to:',
              style: TextStyle(color: c.textMuted, fontSize: 13),
            ),
            const SizedBox(height: Space.x2),
            Container(
              constraints: const BoxConstraints(maxHeight: 140),
              padding: const EdgeInsets.all(Space.x3),
              decoration: BoxDecoration(
                color: c.surfaceSunken,
                borderRadius: BorderRadius.circular(Radii.md),
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final name in collisions)
                      Text(
                        name,
                        style: TextStyle(color: c.text, fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ),
            if (merged > 0) ...[
              const SizedBox(height: Space.x3),
              Text(
                merged == n
                    ? 'Merge puts both together: files with the same name are '
                          'replaced, and everything else stays.'
                    : 'Folders are merged: files in them with the same name '
                          'are replaced, and everything else stays.',
                style: TextStyle(color: c.text, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
      // One of these replaces files, so a finger must not slip onto it.
      actionsOverflowButtonSpacing: Space.x2,
      actions: [
        TextButton(
          style: button,
          onPressed: () => Navigator.of(context).pop(ConflictChoice.cancel),
          child: Text('Cancel', style: TextStyle(color: c.textMuted)),
        ),
        TextButton(
          style: button,
          onPressed: () => Navigator.of(context).pop(ConflictChoice.skip),
          child: const Text('Skip these'),
        ),
        TextButton(
          style: button,
          onPressed: () => Navigator.of(context).pop(ConflictChoice.overwrite),
          child: Text(
            merged == 0
                ? 'Replace'
                : merged == n
                ? 'Merge'
                : 'Replace and merge',
            style: TextStyle(color: c.error),
          ),
        ),
        FilledButton(
          style: button,
          onPressed: () => Navigator.of(context).pop(ConflictChoice.keepBoth),
          child: const Text('Keep both'),
        ),
      ],
    ),
  );
  return choice ?? ConflictChoice.cancel;
}

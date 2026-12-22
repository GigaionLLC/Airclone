import 'package:flutter/material.dart';

import '../state/name_conflict.dart';
import 'dialog_body.dart';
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
  final n = collisions.length;
  final merged = collisions.where(folders.contains).length;
  final choice = await showDialog<ConflictChoice>(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: c.surfaceRaised,
      title: Text('$n of $total already exist here'),
      content: DialogBody(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'These items have the same name as something in this folder:',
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
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(ConflictChoice.cancel),
          child: Text('Cancel', style: TextStyle(color: c.textMuted)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(ConflictChoice.skip),
          child: const Text('Skip these'),
        ),
        TextButton(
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
          onPressed: () => Navigator.of(context).pop(ConflictChoice.keepBoth),
          child: const Text('Keep both'),
        ),
      ],
    ),
  );
  return choice ?? ConflictChoice.cancel;
}

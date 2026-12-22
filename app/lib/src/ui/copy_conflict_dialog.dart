import 'package:flutter/material.dart';

import '../state/name_conflict.dart';
import 'dialog_body.dart';
import 'theme/tokens.dart';

/// Asks how to handle [collisions] of [total] pasted items that already exist
/// at the destination. Those of them in [folders] are folders there: they are
/// not replaced as a whole but merged, and the words say so. Returns the chosen
/// [ConflictChoice] (or [ConflictChoice.cancel] if dismissed).
///
/// "Keep both" has the focus: of the answers that do something, it is the one
/// that loses nothing.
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
      title: Text(
        total == 1
            ? 'This item already exists here'
            : '$n of $total already ${n == 1 ? 'exists' : 'exist'} here',
      ),
      content: DialogBody(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              n == 1
                  ? 'It has the same name as something in this folder:'
                  : 'They have the same names as things in this folder:',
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
              // Builds only the names in view: there can be thousands.
              child: ListView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: n,
                itemBuilder: (_, i) => Text(
                  collisions[i],
                  style: TextStyle(color: c.text, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(ConflictChoice.keepBoth),
          child: const Text('Keep both'),
        ),
      ],
    ),
  );
  return choice ?? ConflictChoice.cancel;
}

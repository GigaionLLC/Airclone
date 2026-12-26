import 'package:flutter/material.dart';

import '../state/display_name.dart';
import '../state/name_conflict.dart';
import 'dialog_body.dart';
import 'file_op_dialogs.dart' show dialogButtonStyle;
import 'theme/tokens.dart';

/// So many names are all built at once.
const _few = 20;

/// Asks how to handle [collisions] of [total] pasted items that already exist
/// at the destination. Those of them in [folders] are folders there: they are
/// not replaced as a whole but merged, and the words say so. Those in [unlike]
/// are a file on one side and a folder on the other. They can only be left out
/// or get another name, so with nothing else there is no Replace. Returns the
/// chosen [ConflictChoice] (or [ConflictChoice.cancel] if dismissed).
///
/// [doing] says what is being done and where, such as "Copying to work:Photos".
///
/// "Keep both" has the focus: of the answers that do something, it is the one
/// that loses nothing.
Future<ConflictChoice> showCopyConflictDialog(
  BuildContext context, {
  required List<String> collisions,
  required int total,
  Set<String> folders = const {},
  Set<String> unlike = const {},
  Set<String> equivalent = const {},
  String? doing,
}) async {
  final c = AircloneTheme.of(context);
  final button = dialogButtonStyle(context);
  final n = collisions.length;
  final separate = {...unlike, ...equivalent};
  final apart = collisions.where(separate.contains).length;
  final merged = collisions
      .where((name) => folders.contains(name) && !separate.contains(name))
      .length;
  Widget line(String name) =>
      Text(displayName(name), style: TextStyle(color: c.text, fontSize: 12));
  final choice = await showDialog<ConflictChoice>(
    context: context,
    builder: (_) => AlertDialog(
      scrollable: true,
      backgroundColor: c.surfaceRaised,
      title: Text(
        total == 1
            ? 'It already exists in the destination'
            : '$n of $total already ${n == 1 ? 'exists' : 'exist'} in the destination',
      ),
      content: DialogBody(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (doing != null) ...[
              Text(
                displayName(doing),
                style: TextStyle(color: c.text, fontSize: 13),
              ),
              const SizedBox(height: Space.x2),
            ],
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
              child: n <= _few
                  ? SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [for (final name in collisions) line(name)],
                      ),
                    )
                  // Builds only the names in view: there can be thousands.
                  : SizedBox(
                      height: 140,
                      child: ListView.builder(
                        padding: EdgeInsets.zero,
                        itemCount: n,
                        itemBuilder: (_, i) => line(collisions[i]),
                      ),
                    ),
            ),
            if (merged > 0) ...[
              const SizedBox(height: Space.x3),
              Text(
                merged == n - apart
                    ? 'Merge puts both together: files with the same name are '
                          'replaced, and everything else stays.'
                    : 'Folders are merged: files in them with the same name '
                          'are replaced, and everything else stays.',
                style: TextStyle(color: c.text, fontSize: 13),
              ),
            ],
            if (equivalent.isNotEmpty) ...[
              const SizedBox(height: Space.x3),
              Text(
                'Some names use a different spelling of the same name. '
                'Keep both gives the incoming item another name.',
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
            ],
            if (unlike.isNotEmpty) ...[
              const SizedBox(height: Space.x3),
              Text(
                apart < n
                    ? 'A file and a folder cannot replace each other. Where one '
                          'has the name of the other, both are kept.'
                    : n > 1
                    ? 'A file and a folder cannot replace each other. Keep '
                          'both gives the new ones another name.'
                    : folders.contains(collisions.single)
                    ? 'There it is a folder, and a file cannot replace a '
                          'folder. Keep both gives the file another name.'
                    : 'There it is a file, and a folder cannot replace a '
                          'file. Keep both gives the folder another name.',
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
        if (apart < n)
          TextButton(
            style: button,
            onPressed: () =>
                Navigator.of(context).pop(ConflictChoice.overwrite),
            child: Text(
              merged == 0
                  ? 'Replace'
                  : merged == n - apart
                  ? 'Merge'
                  : 'Replace and merge',
              style: TextStyle(color: c.error),
            ),
          ),
        FilledButton(
          style: button,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(ConflictChoice.keepBoth),
          child: const Text('Keep both'),
        ),
      ],
    ),
  );
  return choice ?? ConflictChoice.cancel;
}

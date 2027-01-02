import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';

import '../state/display_name.dart';
import '../rclone/models/remote.dart';
import '../state/hidden_files.dart' show takenNameText;
import 'dialog_body.dart';
import 'theme/tokens.dart';

/// Compact, themed dialogs for the browser's quick file operations
/// (new folder / rename / delete). Each returns a Future the caller awaits to
/// learn the user's choice; none of them touch rclone directly.

/// Whether this dialog is used by a finger, with no mouse.
bool _touchDialog(BuildContext context) => switch (Theme.of(context).platform) {
  TargetPlatform.android || TargetPlatform.iOS => true,
  _ => false,
};

/// Buttons high enough for a finger where there is no mouse. Elsewhere they are
/// as the theme has them.
ButtonStyle? dialogButtonStyle(BuildContext context) => _touchDialog(context)
    ? const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(64, 48)),
        visualDensity: VisualDensity.standard,
      )
    : null;

/// Prompts for a new folder name. Resolves to the trimmed name, or `null` when
/// the user cancels or submits an empty value. [note] is shown below the name.
Future<String?> showNewFolderDialog(
  BuildContext context, {
  Set<String> taken = const {},
  List<RcloneFile> hidden = const [],
  Future<String?>? note,
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(
    note: note,
    title: 'New folder',
    hint: 'Folder name',
    confirmLabel: 'Create',
    taken: taken,
    hidden: hidden,
  ),
);

/// Prompts to rename an entry, prefilled with [currentName]. Resolves to the
/// trimmed new name, or `null` when cancelled or unchanged/empty. [taken] is the
/// set of sibling names (excluding [currentName]); submitting a name already in
/// it is blocked inline so a rename can never silently overwrite another entry.
/// The part before the extension is selected, or all of it for a folder. [end] of
/// the name is not shown and stays as it is. [hidden] are the entries that are not
/// on screen, for saying what has the name.
Future<String?> showRenameDialog(
  BuildContext context,
  String currentName, {
  bool isFolder = false,
  Set<String> taken = const {},
  List<RcloneFile> hidden = const [],
  String end = '',
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(
    title: 'Rename',
    hint: 'New name',
    confirmLabel: 'Rename',
    initial: currentName.substring(0, currentName.length - end.length),
    select: isFolder || end.isNotEmpty ? null : _beforeExtension(currentName),
    taken: taken,
    hidden: hidden,
    end: end,
  ),
);

/// Where the extension of [name] starts, or null when it has none.
int? _beforeExtension(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? dot : null;
}

/// The title and warning for deleting [files]. It takes the entries themselves,
/// not a label and a flag, so no caller can forget to mention a folder: a
/// deleted folder takes everything inside it along.
({String title, String warning}) deleteWarning(List<RcloneFile> files) {
  final folders = files.where((f) => f.isDir).length;
  final plain = files.length - folders;
  if (files.length == 1) {
    return (
      title: 'Delete "${displayName(files.single.name)}"?',
      warning: folders == 1
          ? 'This permanently deletes the folder and everything inside it. '
                'This cannot be undone.'
          : 'This permanently deletes the file. This cannot be undone.',
    );
  }
  final fileCount = plain == 1 ? '1 file' : '$plain files';
  final folderCount = folders == 1 ? '1 folder' : '$folders folders';
  final inside = 'everything inside ${folders == 1 ? 'it' : 'them'}';
  if (folders == 0) {
    return (
      title: 'Delete $fileCount?',
      warning: 'This permanently deletes $fileCount. This cannot be undone.',
    );
  }
  return (
    title: plain == 0
        ? 'Delete $folderCount?'
        : 'Delete ${files.length} items?',
    warning: plain == 0
        ? 'This permanently deletes $folderCount and $inside. '
              'This cannot be undone.'
        : 'This permanently deletes $fileCount, and $folderCount with '
              '$inside. This cannot be undone.',
  );
}

/// The extra warning when [shared], some of the entries being deleted, have the
/// same name as others that are staying (see `sharingNames`).
String sharedNameWarning(List<RcloneFile> shared) {
  if (shared.length == 1) {
    final f = shared.single;
    final kind = f.isDir ? 'folder' : 'file';
    return 'Another $kind here is also called "${displayName(f.name)}". '
        "They can't be told apart, so that one may be deleted instead.";
  }
  final names = {for (final f in shared) '"${displayName(f.name)}"'}.toList();
  final list = names.length <= 3
      ? names.join(', ')
      : '${names.take(3).join(', ')} and ${names.length - 3} more';
  return 'Other items beside these have the same name: $list. '
      "They can't be told apart, so those may be deleted instead.";
}

/// Where the entries of a delete are, for people: "box:Inbox", or how many
/// folders when they come from several.
String deletePlace(Remote remote, Iterable<String> folders) {
  final all = folders.toSet();
  if (all.length > 1) {
    return '${all.length} folders of ${displayName(remote.name)}';
  }
  final path = all.isEmpty ? '' : all.single;
  if (!remote.isLocal) return '${remote.name}:$path';
  if (path.isEmpty) return remote.name;
  final root = remote.fs;
  return root.endsWith('/') || root.endsWith(r'\')
      ? '$root$path'
      : '$root/$path';
}

/// Asks the user to confirm deleting [files], which are in [place] (see
/// [deletePlace]): two files in different folders can have the same name.
/// Resolves to `true` on confirm. "Cancel" has the focus, so Enter is the safe
/// answer.
/// [sharedNames] are those of them that [sharedNameWarning] is about. [why] says
/// why they do not go to the bin of the system, and [alsoBinned] what does.
Future<bool> showDeleteConfirm(
  BuildContext context,
  List<RcloneFile> files, {
  required String place,
  required List<RcloneFile> sharedNames,
  String? why,
  String? alsoBinned,
}) async {
  final (:title, :warning) = deleteWarning(files);
  final result = await showDialog<bool>(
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
          title,
          style: TextStyle(
            color: c.text,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'In ${displayName(place)}',
              style: TextStyle(color: c.text, fontSize: 13),
            ),
            const SizedBox(height: Space.x2),
            if (why != null) ...[
              Text(
                displayText(why),
                style: TextStyle(color: c.text, fontSize: 13),
              ),
              const SizedBox(height: Space.x2),
            ],
            Text(
              displayText(warning),
              style: TextStyle(color: c.textMuted, fontSize: 13),
            ),
            if (alsoBinned != null) ...[
              const SizedBox(height: Space.x2),
              Text(
                alsoBinned,
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
            ],
            if (sharedNames.isNotEmpty) ...[
              const SizedBox(height: Space.x3),
              Text(
                sharedNameWarning(sharedNames),
                style: TextStyle(color: c.error, fontSize: 13),
              ),
            ],
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(
          Space.x4,
          0,
          Space.x4,
          Space.x4,
        ),
        actions: [
          TextButton(
            autofocus: true,
            style: dialogButtonStyle(ctx),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TextStyle(color: c.textMuted)),
          ),
          const SizedBox(width: Space.x1),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: c.error,
              foregroundColor: c.onPrimary,
            ).merge(dialogButtonStyle(ctx)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// Says [message] over a full-window overlay such as Quick Look, which would
/// cover the page's own snack bar.
Future<void> showOpFailed(BuildContext context, String message) =>
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final c = AircloneTheme.of(ctx);
        return AlertDialog(
          scrollable: true,
          backgroundColor: c.surfaceRaised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          content: Text(
            displayText(message),
            style: TextStyle(color: c.text, fontSize: 13),
          ),
          actions: [
            TextButton(
              autofocus: true,
              style: dialogButtonStyle(ctx),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );

/// Shared single-text-field dialog used by the new-folder and rename flows.
class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.hint,
    required this.confirmLabel,
    this.initial = '',
    this.select,
    this.taken = const {},
    this.hidden = const [],
    this.end = '',
    this.note,
  });

  /// What to know about the place, once it is found out.
  final Future<String?>? note;

  final String title;
  final String hint;
  final String confirmLabel;
  final String initial;

  /// How much of [initial] is selected; null for all of it.
  final int? select;

  /// Names that already exist at the destination; submitting one is blocked.
  final Set<String> taken;

  /// The entries there that are not on screen.
  final List<RcloneFile> hidden;

  /// Goes behind whatever is typed.
  final String end;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.select ?? widget.initial.length,
        );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _error;
  String? _note;

  @override
  void initState() {
    super.initState();
    widget.note?.then((note) {
      if (mounted && note != null) setState(() => _note = note);
    });
  }

  void _submit() {
    final typed = _controller.text.trim();
    if (typed.isEmpty) {
      Navigator.of(context).pop(null);
      return;
    }
    final value = '$typed${widget.end}';
    // Block a name that already exists at the target (unchanged rename is fine).
    if (typed != widget.initial && widget.taken.contains(value)) {
      setState(
        () => _error = takenNameText(
          value,
          widget.hidden.where((f) => f.name == value).firstOrNull,
        ),
      );
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.md),
    );
    final window = MediaQuery.sizeOf(context);
    // A phone on its side: the on-screen keyboard leaves about one row. Asked of
    // the window, so that nothing moves when the keyboard comes.
    final low = window.height < 480;
    final field = TextField(
      controller: _controller,
      autofocus: true,
      style: TextStyle(color: c.text, fontSize: 14),
      decoration: InputDecoration(
        isDense: true,
        constraints: _touchDialog(context)
            ? const BoxConstraints(minHeight: 48)
            : null,
        hintText: widget.hint,
        labelText: low ? widget.title : null,
        errorText: _error,
        errorMaxLines: 2,
        helperText: _note,
        helperMaxLines: 4,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.md),
        ),
      ),
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      onSubmitted: (_) => _submit(),
    );
    final buttons = [
      TextButton(
        style: dialogButtonStyle(context),
        onPressed: () => Navigator.of(context).pop(),
        child: Text('Cancel', style: TextStyle(color: c.textMuted)),
      ),
      const SizedBox(width: Space.x1),
      FilledButton(
        style: dialogButtonStyle(context),
        onPressed: _submit,
        child: Text(widget.confirmLabel),
      ),
    ];
    if (low && window.width >= 480) {
      return AlertDialog(
        scrollable: true,
        backgroundColor: c.surfaceRaised,
        shape: shape,
        semanticLabel: widget.title,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: Space.x6,
          vertical: Space.x1,
        ),
        contentPadding: const EdgeInsets.all(Space.x3),
        content: SizedBox(
          width: 640,
          child: Row(
            children: [
              Expanded(child: field),
              const SizedBox(width: Space.x3),
              ...buttons,
            ],
          ),
        ),
      );
    }
    return AlertDialog(
      scrollable: true,
      backgroundColor: c.surfaceRaised,
      shape: shape,
      title: Text(
        widget.title,
        style: TextStyle(
          color: c.text,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: DialogBody(width: 360, child: field),
      actionsPadding: const EdgeInsets.fromLTRB(
        Space.x4,
        0,
        Space.x4,
        Space.x4,
      ),
      actions: buttons,
    );
  }
}

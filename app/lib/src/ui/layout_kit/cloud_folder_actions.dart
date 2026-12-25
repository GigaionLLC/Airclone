/// What can be done with the folders of clouds, and the menu rows for it. The
/// same for every style.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/cloud_folders.dart';
import '../commands/window_scope.dart';
import '../escape_cancels.dart';
import 'cloud_tree.dart';
import 'menu_panel.dart';
import 'side_order.dart';

/// Says it when the config could not be changed.
void _tell(WidgetRef ref, Future<String?> done) {
  final messenger = ScaffoldMessenger.maybeOf(ref.context);
  unawaited(
    done
        .then<void>((problem) {
          if (problem == null) return;
          messenger?.showSnackBar(
            SnackBar(content: Text('The folder could not be saved. $problem')),
          );
        })
        // Closed meanwhile.
        .catchError((_) {}),
  );
}

/// Puts the remote [name] into [folder]; an empty one is none.
void putCloud(WidgetRef ref, String name, String folder) =>
    _tell(ref, ref.read(cloudFoldersProvider.notifier).put({name: folder}));

void moveCloudFolder(WidgetRef ref, String from, String to) =>
    _tell(ref, ref.read(cloudFoldersProvider.notifier).move(from, to));

void removeCloudFolder(WidgetRef ref, String folder) =>
    _tell(ref, ref.read(cloudFoldersProvider.notifier).remove(folder));

/// Asks for a name and makes a folder [inside] another one, or at the top. The
/// remote [cloud] goes into it at once.
Future<void> newCloudFolder(
  WidgetRef ref, {
  String inside = '',
  String? cloud,
}) async {
  // The row whose menu it was in can be gone when the name is typed.
  final w = windowOf(ref.context, ref);
  final name = await _askName(
    w,
    title: 'New folder',
    help: inside.isEmpty
        ? 'It sorts the clouds in the list. Nothing changes in the clouds.'
        : 'In “${shownCloudFolder(inside)}”.',
    button: 'Create',
    inside: inside,
  );
  if (name == null || !w.context.mounted) return;
  final folder = cloudFolderIn(inside, name);
  w.ref.read(cloudFoldersProvider.notifier).make(folder);
  if (cloud != null) putCloud(w.ref, cloud, folder);
}

Future<void> renameCloudFolder(WidgetRef ref, String folder) async {
  final w = windowOf(ref.context, ref);
  final above = cloudFolderAbove(folder);
  final name = await _askName(
    w,
    title: 'Rename the folder',
    button: 'Rename',
    inside: above,
    was: cloudFolderName(folder),
  );
  if (name == null || !w.context.mounted) return;
  moveCloudFolder(w.ref, folder, cloudFolderIn(above, name));
}

/// `Work › Clients`.
String shownCloudFolder(String folder) => folder.replaceAll('/', ' › ');

/// Why a folder cannot have the name [typed] in [inside]; null when it can.
String? whyNotCloudFolder(
  String typed, {
  required String inside,
  required Iterable<String> all,
  String? was,
}) {
  final name = typed.trim();
  if (name.isEmpty) return 'Type a name.';
  if (name.contains('/')) return 'A name cannot have a / in it.';
  final folder = cloudFolderIn(inside, name);
  if (cloudFolderFrom(folder) != folder) return 'This name cannot be used.';
  if (name == was) return null;
  final low = folder.toLowerCase();
  if (all.any(
    (f) => f.toLowerCase() == low && f != cloudFolderIn(inside, was ?? ''),
  )) {
    return 'There is already a folder with this name.';
  }
  return null;
}

Future<String?> _askName(
  WindowScope w, {
  required String title,
  required String button,
  required String inside,
  String? help,
  String was = '',
}) => showDialog<String>(
  context: w.context,
  builder: (_) => _NameDialog(
    title: title,
    button: button,
    help: help,
    was: was,
    whyNot: (typed) => whyNotCloudFolder(
      typed,
      inside: inside,
      all: cloudFolders(w.ref),
      was: was.isEmpty ? null : was,
    ),
  ),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.button,
    required this.help,
    required this.was,
    required this.whyNot,
  });
  final String title;
  final String button;
  final String? help;
  final String was;
  final String? Function(String typed) whyNot;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.was)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.was.length);
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final problem = widget.whyNot(_text.text);
    if (problem != null) return setState(() => _problem = problem);
    Navigator.pop(context, _text.text.trim());
  }

  @override
  Widget build(BuildContext context) => EscapeCancels(
    child: AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: SizedBox(
        width: 320,
        child: TextField(
          controller: _text,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Name',
            helperText: widget.help,
            helperMaxLines: 4,
            errorText: _problem,
            errorMaxLines: 4,
          ),
          onChanged: (_) {
            if (_problem != null) setState(() => _problem = null);
          },
          onSubmitted: (_) => _done(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _done, child: Text(widget.button)),
      ],
    ),
  );
}

// -- Menus --------------------------------------------------------------------

/// "Move to folder" for the remote [name], which is in the folder [now].
KitMenuItem cloudToFolder(
  WidgetRef ref,
  KitSide side,
  String name,
  String now,
) => KitMenuItem(
  label: 'Move to folder',
  icon: side.icons?.folder,
  children: () => [
    KitMenuItem(
      label: 'New folder…',
      icon: side.icons?.folder,
      onSelected: () => newCloudFolder(ref, cloud: name),
    ),
    const KitMenuSeparator(),
    ..._folders(ref, now, cloudFolders(ref), (f) => putCloud(ref, name, f)),
  ],
);

/// The same for a folder, which cannot go into itself.
KitMenuItem cloudFolderToFolder(WidgetRef ref, KitSide side, String folder) =>
    KitMenuItem(
      label: 'Move to folder',
      icon: side.icons?.group,
      children: () {
        final all = cloudFolders(ref);
        final name = cloudFolderName(folder);
        final above = cloudFolderAbove(folder);
        return [
          ..._folders(
            ref,
            above,
            [
              for (final f in all)
                if (!cloudFolderWithin(f, folder)) f,
            ],
            (f) => moveCloudFolder(ref, folder, cloudFolderIn(f, name)),
            taken: (f) => f != above && all.contains(cloudFolderIn(f, name)),
          ),
        ];
      },
    );

List<KitMenuItem> _folders(
  WidgetRef ref,
  String now,
  List<String> all,
  void Function(String folder) go, {
  bool Function(String folder)? taken,
}) => [
  for (final f in ['', ...all])
    KitMenuItem(
      label: f.isEmpty ? 'No folder' : shownCloudFolder(f),
      blocked: f == now
          ? 'It is there now'
          : taken?.call(f) ?? false
          ? 'There is a folder with this name'
          : null,
      onSelected: () => go(f),
    ),
];

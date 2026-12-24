import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browser_controller.dart';
import '../state/window_tabs.dart';
import 'commands/window_scope.dart';
import 'layout_kit/address.dart';
import 'layout_kit/known_folders.dart';
import 'layout_kit/places.dart';

/// Asks for a folder, such as `work:Photos`, and opens it in pane [index]. For
/// layouts without an address bar.
Future<void> showGoToFolderDialog(
  BuildContext context,
  WidgetRef ref,
  int index,
) async {
  final w = windowOf(context, ref);
  final to = await showDialog<TypedAddress>(
    context: w.context,
    builder: (_) => _GoToFolder(index),
  );
  if (to == null || !w.context.mounted) return;
  final ctrl = w.ref.read(paneProvider(index).notifier);
  final remote = to.remote;
  if (remote == null) return ctrl.goHome();
  // With window tabs every place is a step that Back returns from.
  await (w.ref.read(windowTabsProvider).enabled
      ? ctrl.goTo(remote, to.path)
      : ctrl.open(remote, path: to.path));
}

class _GoToFolder extends ConsumerStatefulWidget {
  const _GoToFolder(this.index);
  final int index;

  @override
  ConsumerState<_GoToFolder> createState() => _GoToFolderState();
}

class _GoToFolderState extends ConsumerState<_GoToFolder> {
  late final BrowserState _pane = ref.read(paneProvider(widget.index));
  late final _text = TextEditingController(
    text: _pane.remote == null
        ? ''
        : addressOf(_pane.remote!, _pane.openFolder),
  );
  String? _problem;

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _go() {
    final to = readAddress(
      _text.text,
      current: _pane.remote,
      places: allPlaces(ref),
      topFolders: ref.read(knownFoldersProvider).atTop(_pane),
    );
    if (to.problem case final why?) return setState(() => _problem = why);
    Navigator.of(context).pop(to);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Go to folder'),
    content: SizedBox(
      width: 420,
      child: TextField(
        controller: _text,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: 'Folder',
          hintText: 'work:Photos',
          errorText: _problem,
          errorMaxLines: 3,
        ),
        onChanged: (_) {
          if (_problem != null) setState(() => _problem = null);
        },
        onSubmitted: (_) => _go(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _go, child: const Text('Go')),
    ],
  );
}

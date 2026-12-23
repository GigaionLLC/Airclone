import 'package:flutter/material.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';

/// Whether [name] is what [pattern] says: * is any text, ? is one sign, and
/// capitals do not matter. An empty pattern is nothing.
bool linuxMatches(String name, String pattern) {
  final wanted = pattern.trim();
  if (wanted.isEmpty) return false;
  final text = [
    for (final sign in wanted.characters)
      switch (sign) {
        '*' => '.*',
        '?' => '.',
        _ => RegExp.escape(sign),
      },
  ].join();
  return RegExp(
    '^$text\$',
    caseSensitive: false,
    unicode: true,
    dotAll: true,
  ).hasMatch(name);
}

/// Selects everything on the screen that matches [pattern] and nothing else, in
/// whichever view it is, and says how many that is.
int linuxSelectMatching(
  BrowserController pane,
  BrowserState s,
  String pattern,
) {
  if (!s.viewMode.byPath) {
    final names = {
      for (final f in s.visibleEntries)
        if (linuxMatches(f.name, pattern)) f.name,
    };
    pane.setSelection(names);
    return names.length;
  }
  final paths = {
    for (final r in s.treeRows)
      if (r.isEntry && linuxMatches(r.entry!.name, pattern)) r.path,
  };
  pane.clearSelection();
  paths.forEach(pane.toggleTreeSelect);
  return paths.length;
}

/// Select items matching. For `linuxSpec`.
///
/// Stand-in: a plain dialog that does not say how many match.
Future<void> showLinuxPattern(CommandScope s) async {
  final pattern = await showDialog<String>(
    context: s.context,
    builder: (_) => const _Pattern(),
  );
  if (pattern == null) return;
  // As it is now: the folder may have been listed again.
  linuxSelectMatching(s.controller, s.ref.read(paneProvider(s.pane)), pattern);
}

class _Pattern extends StatefulWidget {
  const _Pattern();

  @override
  State<_Pattern> createState() => _PatternState();
}

class _PatternState extends State<_Pattern> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _text.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Select items matching'),
    content: TextField(
      controller: _text,
      autofocus: true,
      decoration: const InputDecoration(
        labelText: 'Pattern',
        helperText: 'For example *.png or file??.txt',
      ),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _done, child: const Text('Select')),
    ],
  );
}

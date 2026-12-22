import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/window_tabs.dart';
import 'commands/app_commands.dart';
import 'dialog_body.dart';
import 'theme/tokens.dart';

const _groups = <(String, List<(String, String)>)>[
  (
    'Navigate',
    [
      ('Ctrl + K', 'Command palette'),
      ('Ctrl + Shift + F', 'Search here and in subfolders'),
      ('Alt + ←', 'Back'),
      ('Alt + →', 'Forward'),
      ('Alt + ↑', 'Up a folder'),
      ('Ctrl + F', 'Search this folder'),
      ('type…', 'Jump to a name'),
    ],
  ),
  (
    'Tabs & panes',
    [
      ('Ctrl + T', 'New tab'),
      ('Ctrl + W', 'Close tab'),
      ('Ctrl + I', 'Toggle details'),
    ],
  ),
  (
    'Select',
    [
      ('Ctrl + A', 'Select all'),
      ('Esc', 'Clear selection'),
      ('Enter', 'Open folder / preview file'),
      ('Space', 'Quick Look'),
    ],
  ),
  (
    'Edit',
    [
      ('F2', 'Rename'),
      ('Del', 'Delete'),
      ('Ctrl + C', 'Copy'),
      ('Ctrl + X', 'Cut'),
      ('Ctrl + V', 'Paste'),
    ],
  ),
];

/// A line of the list for the Explorer layout: a command with all of its keys,
/// or a key that no command has.
typedef _Line = ({AppCommand? command, String? keys, String? label});

_Line _of(AppCommand c, [String? label]) =>
    (command: c, keys: null, label: label);
_Line _key(String keys, String label) =>
    (command: null, keys: keys, label: label);

/// The Explorer layout takes its keys from the commands, and so does this list:
/// it cannot say anything else than the menus do. The rest are keys of the file
/// area and the tabs.
final _explorerGroups = <(String, List<_Line>)>[
  (
    'Navigate',
    [
      _of(AppCommands.back),
      _of(AppCommands.forward),
      _of(AppCommands.up),
      _of(AppCommands.refresh),
      _of(AppCommands.editAddress),
      _of(AppCommands.search),
      _of(AppCommands.searchSubfolders),
      _of(AppCommands.palette),
      _key('Type a name', 'Go to it'),
    ],
  ),
  (
    'Tabs and panes',
    [
      _of(AppCommands.newTab),
      _of(AppCommands.closeTab),
      _of(AppCommands.reopenTab),
      _key('Ctrl+Tab', 'Next tab'),
      _key('Ctrl+Shift+Tab', 'Previous tab'),
      _key('Ctrl+1 to 8', 'Go to a tab'),
      _key('Ctrl+9', 'Go to the last tab'),
      _key('F6', 'Next part of the window'),
      _of(AppCommands.details),
      _of(AppCommands.properties),
    ],
  ),
  (
    'Select and open',
    [
      _key('Enter', 'Open folder / preview file'),
      _key('Shift+Arrows', 'Select more'),
      _key('Ctrl+Space', 'Select or deselect'),
      _of(AppCommands.selectAll),
      _key('Esc', 'Select none'),
      _key('Shift+F10', 'Open the menu'),
      _key('Ctrl+Wheel', 'Larger or smaller icons'),
    ],
  ),
  (
    'Edit',
    [
      _of(AppCommands.rename),
      _of(AppCommands.delete),
      _of(AppCommands.cut),
      _of(AppCommands.copy),
      _of(AppCommands.paste),
      _of(AppCommands.copyPath),
      _of(AppCommands.newFolder, 'New folder'),
      _of(AppCommands.keyboardHelp),
    ],
  ),
];

/// [_explorerGroups] as text: every key of every command, in the menus' words.
List<(String, List<(String, String)>)> explorerShortcuts(CommandScope s) => [
  for (final (title, lines) in _explorerGroups)
    (
      title,
      [
        for (final line in lines)
          if (line.command case final c?)
            for (final key in c.keys)
              (
                // Spelled by the same code as in a menu.
                AppCommand(
                  id: c.id,
                  label: c.label,
                  keys: [key],
                  run: (_) {},
                ).shortcut!,
                line.label ?? c.label(s),
              )
          else
            (line.keys!, line.label!),
      ],
    ),
];

/// A read-only cheat-sheet of the Explorer keyboard shortcuts (opened with F1).
Future<void> showShortcutsDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _ShortcutsDialog(),
);

class _ShortcutsDialog extends ConsumerWidget {
  const _ShortcutsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // On exactly while the Explorer layout is shown.
    final explorer = ref.watch(windowTabsProvider.select((s) => s.enabled));
    final c = AircloneTheme.of(context);
    return Dialog(
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: DialogBody(
        width: 520,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Space.x5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.keyboard_outlined, size: 20, color: c.primary),
                  const SizedBox(width: Space.x2),
                  Text(
                    'Keyboard shortcuts',
                    style: TextStyle(
                      color: c.text,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 18),
                    color: c.textMuted,
                  ),
                ],
              ),
              const SizedBox(height: Space.x3),
              Wrap(
                spacing: Space.x6,
                runSpacing: Space.x4,
                children: [
                  for (final (title, rows)
                      in explorer
                          ? explorerShortcuts(CommandScope(context, ref))
                          : _groups)
                    SizedBox(width: 220, child: _group(c, title, rows)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _group(AircloneColors c, String title, List<(String, String)> rows) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: TextStyle(
              color: c.textFaint,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: Space.x2),
          for (final (key, desc) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.x2,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceSunken,
                      borderRadius: BorderRadius.circular(Radii.sm),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      key,
                      style: TextStyle(color: c.textMuted, fontSize: 11),
                    ),
                  ),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: Text(
                      desc,
                      style: TextStyle(color: c.text, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
}

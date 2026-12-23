import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/app_layout.dart';
import '../state/arranged_layout.dart';
import '../state/host_platform.dart';
import 'commands/app_commands.dart';
import 'commands/primary_key.dart';
import 'dialog_body.dart';
import 'layout_kit/text_size.dart';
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
      ('Shift + Del', 'Delete permanently'),
      ('Ctrl + C', 'Copy'),
      ('Ctrl + X', 'Cut'),
      ('Ctrl + V', 'Paste'),
    ],
  ),
];

/// A line of the list for a layout that takes its keys from the commands: a
/// command with all of its keys, or a key of Explorer that no command has. That
/// is asked for when the list is made, and is null on a keyboard without it.
typedef _Line = ({
  AppCommand? command,
  String? Function()? keys,
  String? label,
});

_Line _of(AppCommand c, [String? label]) =>
    (command: c, keys: null, label: label);
_Line _key(String keys, String label) =>
    (command: null, keys: () => keys, label: label);

/// [keys] with the main modifier.
_Line _withPrimary(String keys, String label) =>
    (command: null, keys: () => '$primaryName+$keys', label: label);

/// Browsers change their own tabs with these.
_Line _notInBrowser(_Line line) => (
  command: null,
  keys: () => HostPlatform.isWeb ? null : line.keys!(),
  label: line.label,
);

/// Every layout but Airclone's takes its keys from the commands, and so does
/// this list: it cannot say anything else than the menus do. A command without a
/// key in the layout is left out. The rest are keys of Explorer's file area and
/// tabs.
final _commandGroups = <(String, List<_Line>)>[
  (
    'Navigate',
    [
      _of(AppCommands.back),
      _of(AppCommands.forward),
      _of(AppCommands.up),
      _of(AppCommands.refresh),
      _of(AppCommands.editAddress),
      _of(AppCommands.goToFolder),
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
      _of(AppCommands.nextTab),
      _of(AppCommands.previousTab),
      _notInBrowser(_key('Ctrl+Tab', 'Next tab')),
      _notInBrowser(_key('Ctrl+Shift+Tab', 'Previous tab')),
      _notInBrowser(_withPrimary('1 to 8', 'Go to a tab')),
      _notInBrowser(_withPrimary('9', 'Go to the last tab')),
      _key('F6', 'Next part of the window'),
      _of(AppCommands.nextRegion),
      _of(AppCommands.previousRegion),
      _of(AppCommands.details),
      _of(AppCommands.navPane),
      _of(AppCommands.previewPane),
      _of(AppCommands.pathBar),
      _of(AppCommands.statusBar),
      _of(AppCommands.properties),
      _of(AppCommands.getInfo),
    ],
  ),
  (
    'Select and open',
    [
      _of(AppCommands.openItem),
      _of(AppCommands.preview),
      _key('Enter', 'Open'),
      _key('Shift+Arrows', 'Select more'),
      (
        command: null,
        // The system has both on a Mac.
        keys: () => isAppleKeys ? null : 'Ctrl+Space',
        label: 'Select or deselect',
      ),
      _of(AppCommands.selectAll),
      _of(AppCommands.selectNone),
      _key('Esc', 'Select none'),
      _key('Shift+F10', 'Open the menu'),
      _withPrimary('Wheel', 'Larger or smaller icons'),
    ],
  ),
  (
    'Edit',
    [
      _of(AppCommands.rename),
      _of(AppCommands.delete),
      _of(AppCommands.deleteForGood),
      _of(AppCommands.cut),
      _of(AppCommands.copy),
      _of(AppCommands.paste),
      _of(AppCommands.moveHere),
      _of(AppCommands.duplicate),
      _of(AppCommands.copyPath),
      _of(AppCommands.newFolder, 'New folder'),
      _of(AppCommands.settings),
      _of(AppCommands.keyboardHelp),
    ],
  ),
  ('View', [for (final v in AppCommands.views) _of(v)]),
];

/// [_commandGroups] as text for the layout in use: every key of every command, in
/// the menus' words.
List<(String, List<(String, String)>)> layoutShortcuts(CommandScope s) => [
  for (final (title, lines) in _commandGroups)
    if ([
          for (final line in lines)
            if (line.command case final c?) ...[
              if (c.isIn(s.spec))
                for (final keys in s.spec.keys.wordsOf(c.id))
                  (keys, line.label ?? c.label(s)),
            ] else if (s.layout == AppLayout.explorer)
              if (line.keys!() case final keys?) (keys, line.label!),
        ]
        case final rows when rows.isNotEmpty)
      (title, rows),
];

/// A read-only cheat-sheet of the keyboard shortcuts (opened with F1).
Future<void> showShortcutsDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _ShortcutsDialog(),
);

class _ShortcutsDialog extends ConsumerWidget {
  const _ShortcutsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(arrangedLayoutProvider);
    final c = AircloneTheme.of(context);
    return Dialog(
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: DialogBody(
        width: 520 * textScaleOf(context),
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
                  Expanded(
                    child: Text(
                      'Keyboard shortcuts',
                      style: TextStyle(
                        color: c.text,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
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
                      in layout == AppLayout.airclone
                          ? _groups
                          : layoutShortcuts(CommandScope(context, ref)))
                    SizedBox(
                      width: 220 * textScaleOf(context),
                      child: _group(c, title, rows),
                    ),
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

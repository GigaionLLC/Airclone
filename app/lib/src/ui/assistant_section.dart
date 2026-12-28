/// Settings → Assistant access: what programs started on this computer may do
/// through Airclone, where, and how they connect.
///
/// Desktop only, and not in the Mac App Store build: [assistantPossibleHere].
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../assistant/client_snippets.dart';
import '../assistant/host.dart';
import '../assistant/settings.dart';
import '../state/assistant_settings_provider.dart';
import '../state/display_name.dart';
import '../state/host_platform.dart';
import 'assistant_audit_view.dart';
import 'destination_picker.dart';
import 'overflow_name.dart';
import 'theme/tokens.dart';

const _assistantShort =
    'Airclone has no AI of its own. This lets AI apps you use on this computer '
    '(Claude Desktop, opencode and others) work with it.';
const _cliShort =
    'Commands you type can use all your clouds and folders. Airclone still '
    'asks before it deletes, replaces or syncs.';
const _consoleShort =
    'These commands reach all your clouds and folders and never ask before '
    'they delete or overwrite, and any program that can run commands on this '
    'computer can use them.';
const _assistantLong =
    'AI apps on this computer can ask Airclone to look at and change files. '
    'Airclone opens no network port; the app talks to Airclone on this '
    'computer only. Off until you turn it on.';
const _cliLong =
    'Commands you type in a terminal can use all saved places and actions. '
    'Delete, replace and sync still ask in an Airclone window. Any program '
    'that can run commands on this computer can use this switch too.';
const _alwaysAsk =
    'Always ask me in an Airclone window: Delete · Replace · Sync';
const _alwaysAskShort =
    'These always ask in an Airclone window, even when the assistant may '
    'change files.';
const _alwaysAskLong =
    'Delete, replace and sync ask in an Airclone window even when allowed. If '
    'Airclone is not open, it opens one for the question. If it cannot show a '
    'window, nothing is done.';
const _honestLine =
    'Settings changes need a real terminal and a typed yes. A program that '
    'controls your whole computer can change any setting; Airclone cannot '
    'stop that.';
const _warningText =
    'The assistant can read files here and can put files here. If other '
    'people can add files to or see this place, a file may contain hidden '
    'instructions that tell the assistant to send data somewhere. Only allow '
    'this on places you control.';
const _damagedText =
    'Assistant settings could not be read (damaged or unknown version), so '
    'the switches are off.';

class AssistantSection extends ConsumerStatefulWidget {
  const AssistantSection({super.key});

  @override
  ConsumerState<AssistantSection> createState() => _AssistantSectionState();
}

class _AssistantSectionState extends ConsumerState<AssistantSection>
    with WidgetsBindingObserver {
  bool _more = false;
  bool _showAllPlaces = false;
  String _program = 'claude-desktop';
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    if (assistantPossibleHere) {
      WidgetsBinding.instance.addObserver(this);
      // The page is shown now: read the file again, in case a command line
      // changed it while it was closed.
      Future.microtask(() {
        if (mounted) {
          ref.read(assistantSettingsProvider.notifier).reload();
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!assistantPossibleHere) return;
    if (state == AppLifecycleState.resumed) {
      ref.read(assistantSettingsProvider.notifier).reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!assistantPossibleHere) return const SizedBox.shrink();
    final c = AircloneTheme.of(context);
    final ui = ref.watch(assistantSettingsProvider);
    final ctrl = ref.read(assistantSettingsProvider.notifier);
    final settings = ui.settings;
    final damaged = settings.damaged;
    final locked = damaged || ui.busy;
    final on = settings.enabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (damaged) ...[
          _Banner(
            key: const ValueKey('assistant.damaged'),
            text: _damagedText,
            background: c.errorBg,
            foreground: c.error,
            icon: Icons.error_outline,
          ),
          const SizedBox(height: Space.x2),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('assistant.startAnew'),
              onPressed: ui.busy ? null : () => ctrl.startAnew(),
              child: const Text('Start fresh'),
            ),
          ),
          const SizedBox(height: Space.x2),
        ],
        if (ui.error != null) ...[
          _Banner(
            key: const ValueKey('assistant.error'),
            text: ui.error!,
            background: c.errorBg,
            foreground: c.error,
            icon: Icons.error_outline,
          ),
          const SizedBox(height: Space.x2),
        ],
        _SwitchRow(
          key: const ValueKey('assistant.enabled'),
          title: 'Let an assistant on this computer use Airclone',
          help: _assistantShort,
          value: settings.enabled,
          onChanged: locked ? null : (v) => ctrl.setEnabled(v),
        ),
        const SizedBox(height: Space.x3),
        _SwitchRow(
          key: const ValueKey('assistant.cliEnabled'),
          title: 'Let commands in a terminal use Airclone',
          help: _cliShort,
          value: settings.cliEnabled,
          onChanged: locked ? null : (v) => ctrl.setCliEnabled(v),
        ),
        const SizedBox(height: Space.x3),
        _SwitchRow(
          key: const ValueKey('assistant.consoleEnabled'),
          title: 'rclone commands in the terminal',
          help: _consoleShort,
          value: settings.consoleEnabled,
          onChanged: locked || !settings.cliEnabled
              ? null
              : (v) => ctrl.setConsoleEnabled(v),
        ),
        _MoreLink(open: _more, onTap: () => setState(() => _more = !_more)),
        if (_more) _MoreBlock(),
        if (on) ...[
          const SizedBox(height: Space.x4),
          _SectionLabel(
            'What it may do',
            help:
                'Only what you tick here is possible. Nothing is allowed '
                'until you tick a place below.',
          ),
          RadioGroup<AssistantSet>(
            groupValue: settings.set,
            onChanged: (choice) {
              if (!locked && choice != null) ctrl.chooseSet(choice);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final set in const [
                  AssistantSet.lookOnly,
                  AssistantSet.lookAndRead,
                  AssistantSet.organize,
                  AssistantSet.everything,
                  AssistantSet.custom,
                ])
                  _SetChoice(
                    key: ValueKey('assistant.set.${set.name}'),
                    set: set,
                    enabled: !locked,
                  ),
              ],
            ),
          ),
          const SizedBox(height: Space.x4),
          _SectionLabel(
            'Where it may work',
            help:
                'The assistant can use only the places you tick here, and '
                'nothing outside them. Nothing is allowed until you tick it.',
          ),
          if (ui.placesWaiting) ...[
            Text(
              'Places are shown once the engine is running.',
              style: TextStyle(color: c.textFaint, fontSize: 11),
            ),
            const SizedBox(height: Space.x2),
          ],
          _places(ui, ctrl, locked),
          const SizedBox(height: Space.x4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.pan_tool_alt_outlined, size: 16, color: c.textMuted),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _alwaysAsk,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _alwaysAskShort,
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.x4),
          _connect(c),
        ],
        if (on || ui.changes.isNotEmpty || ui.looks.isNotEmpty) ...[
          const SizedBox(height: Space.x5),
          AssistantAuditView(hideWhenEmpty: !on),
        ],
      ],
    );
  }

  Widget _places(
    AssistantSettingsUi ui,
    AssistantSettingsController ctrl,
    bool locked,
  ) {
    if (ui.rows.isEmpty) {
      return Text(
        'No places yet.',
        style: TextStyle(
          color: AircloneTheme.of(context).textFaint,
          fontSize: 11,
        ),
      );
    }
    final ordered = [
      ...ui.rows.where((r) => r.grant != null),
      ...ui.rows.where((r) => r.grant == null),
    ];
    final many = ordered.length > 8;
    final shown = many && !_showAllPlaces ? ordered.take(8).toList() : ordered;
    final c = AircloneTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: c.surfaceSunken,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.md),
            side: BorderSide(color: c.border),
          ),
          child: Column(
            children: [
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) Divider(height: 1, color: c.border),
                _PlaceTile(
                  row: shown[i],
                  ui: ui,
                  locked: locked,
                  onToggle: () => ctrl.togglePlace(shown[i].id),
                  onPermission: (p, on) =>
                      ctrl.togglePermission(shown[i].id, p, on),
                  onShared: (on) => ctrl.setShared(shown[i].id, on),
                  onDryRunOnly: (on) => ctrl.setDryRunOnly(shown[i].id, on),
                  onAddFolder: () => _addFolder(shown[i]),
                ),
              ],
            ],
          ),
        ),
        if (many) ...[
          const SizedBox(height: Space.x1),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('assistant.showAllPlaces'),
              onPressed: () => setState(() => _showAllPlaces = !_showAllPlaces),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 28),
                padding: const EdgeInsets.symmetric(horizontal: Space.x2),
              ),
              child: Text(
                _showAllPlaces ? 'Show fewer' : 'Show all (${ordered.length})',
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _addFolder(AssistantPlaceRow row) async {
    final base = row.place;
    if (base == null) return;
    final picked = await showDestinationPicker(
      context,
      title: 'Add folder',
      startInRemote: base.remote,
      startInPath: base.root,
    );
    if (picked == null || !mounted) return;
    final error = await ref
        .read(assistantSettingsProvider.notifier)
        .addPickedFolder(base, remote: picked.remote, path: picked.path);
    if (error != null && mounted) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Widget _connect(AircloneColors c) {
    final command = assistantCommand();
    final storeNote = assistantStorePathNote();
    final os = HostPlatform.operatingSystem;
    final snippets = assistantSnippets(command, operatingSystem: os);
    final selected = snippets.where((s) => s.id == _program).firstOrNull;
    final text =
        selected?.text ?? '${command.program}\n${command.arguments.join(' ')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel('How to connect', help: null),
        Text(
          'Which program do you use?',
          style: TextStyle(color: c.textMuted, fontSize: 12),
        ),
        const SizedBox(height: Space.x1),
        Semantics(
          label: 'Which program do you use?',
          child: DropdownButton<String>(
            key: const ValueKey('assistant.program'),
            value: _program,
            isExpanded: true,
            dropdownColor: c.surfaceRaised,
            underline: const SizedBox.shrink(),
            borderRadius: BorderRadius.circular(Radii.md),
            items: [
              for (final snippet in snippets)
                DropdownMenuItem(
                  value: snippet.id,
                  child: Text(displayName(snippet.name)),
                ),
              const DropdownMenuItem(
                value: 'another',
                child: Text('Another program'),
              ),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  _program = value;
                  _copied = false;
                });
              }
            },
          ),
        ),
        const SizedBox(height: Space.x2),
        if (selected != null)
          Text(
            snippetHowTo(selected, operatingSystem: os),
            key: const ValueKey('assistant.howTo'),
            style: TextStyle(color: c.textMuted, fontSize: 12),
          )
        else
          Text(
            'Give this program the program and arguments below as a local MCP '
            'server (standard input and output).',
            key: const ValueKey('assistant.howTo'),
            style: TextStyle(color: c.textMuted, fontSize: 12),
          ),
        if (storeNote != null) ...[
          const SizedBox(height: Space.x1),
          Text(
            storeNote,
            key: const ValueKey('assistant.storeNote'),
            style: TextStyle(color: c.textMuted, fontSize: 12),
          ),
        ],
        const SizedBox(height: Space.x2),
        Container(
          padding: const EdgeInsets.all(Space.x3),
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            border: Border.all(color: c.border),
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: selected != null
              ? SelectableText(
                  selected.text,
                  key: const ValueKey('assistant.snippet'),
                  style: TextStyle(
                    color: c.text,
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Program',
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                    SelectableText(
                      command.program,
                      key: const ValueKey('assistant.programLine'),
                      style: TextStyle(
                        color: c.text,
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: Space.x2),
                    Text(
                      'Arguments',
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                    SelectableText(
                      command.arguments.join(' '),
                      key: const ValueKey('assistant.argsLine'),
                      style: TextStyle(
                        color: c.text,
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: Space.x2),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey('assistant.copy'),
            onPressed: () => _copy(text),
            icon: Icon(_copied ? Icons.check : Icons.copy_outlined, size: 16),
            label: const Text('Copy'),
          ),
        ),
      ],
    );
  }

  Future<void> _copy(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      return;
    }
    if (mounted) setState(() => _copied = true);
  }
}

class _MoreLink extends StatelessWidget {
  const _MoreLink({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const ValueKey('assistant.more'),
        onPressed: onTap,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          minimumSize: const Size(0, 28),
          padding: const EdgeInsets.symmetric(horizontal: Space.x1),
          foregroundColor: c.textMuted,
        ),
        icon: Icon(open ? Icons.expand_less : Icons.expand_more, size: 16),
        label: Text(open ? 'Less about this' : 'More about this'),
      ),
    );
  }
}

class _MoreBlock extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final style = TextStyle(color: c.textMuted, fontSize: 11, height: 1.35);
    Widget gap() => const SizedBox(height: Space.x2);
    return Container(
      margin: const EdgeInsets.only(top: Space.x1),
      padding: const EdgeInsets.all(Space.x3),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_assistantLong, style: style),
          gap(),
          Text(_cliLong, style: style),
          gap(),
          Text(_alwaysAskLong, style: style),
          gap(),
          Text(_honestLine, style: style),
          gap(),
          Text('Turning this off stops new requests at once.', style: style),
        ],
      ),
    );
  }
}

class _SetChoice extends StatelessWidget {
  const _SetChoice({super.key, required this.set, required this.enabled});

  final AssistantSet set;
  final bool enabled;

  static String label(AssistantSet set) => switch (set) {
    AssistantSet.lookOnly => 'Look only',
    AssistantSet.lookAndRead => 'Look and read',
    AssistantSet.organize => 'Organize',
    AssistantSet.everything => 'Everything',
    AssistantSet.custom => 'Own choice',
  };

  static String description(AssistantSet set) => switch (set) {
    AssistantSet.lookOnly => 'List, search, sizes and details.',
    AssistantSet.lookAndRead => 'Adds reading text files.',
    AssistantSet.organize => 'See names, add, move and rename.',
    AssistantSet.everything =>
      'Adds deleting, replacing and saved tasks. Airclone still asks before '
          'it deletes, replaces or syncs.',
    AssistantSet.custom => 'Choose the permissions for each place below.',
  };

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return RadioListTile<AssistantSet>(
      value: set,
      enabled: enabled,
      contentPadding: EdgeInsets.zero,
      dense: true,
      visualDensity: VisualDensity.compact,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(label(set), style: TextStyle(color: c.text, fontSize: 13)),
      subtitle: Text(
        description(set),
        style: TextStyle(color: c.textFaint, fontSize: 11),
      ),
    );
  }
}

/// Whether [row] is a whole disk or the home folder of this computer.
bool _isWholeComputerPlace(AssistantPlaceRow row) {
  final place = row.place;
  if (place == null || !place.remote.isLocal) return false;
  var fs = place.remote.fs.replaceAll('\\', '/');
  while (fs.endsWith('/')) {
    fs = fs.substring(0, fs.length - 1);
  }
  if (fs.isEmpty || RegExp(r'^[A-Za-z]:$').hasMatch(fs)) return true;
  final env = HostPlatform.environment;
  final home =
      ((HostPlatform.isWindows ? env['USERPROFILE'] : env['HOME']) ?? '')
          .replaceAll('\\', '/');
  var h = home;
  while (h.endsWith('/')) {
    h = h.substring(0, h.length - 1);
  }
  if (h.isNotEmpty && fs.toLowerCase() == h.toLowerCase()) return true;
  return row.label == 'Home';
}

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({
    required this.row,
    required this.ui,
    required this.locked,
    required this.onToggle,
    required this.onPermission,
    required this.onShared,
    required this.onDryRunOnly,
    required this.onAddFolder,
  });

  final AssistantPlaceRow row;
  final AssistantSettingsUi ui;
  final bool locked;
  final VoidCallback onToggle;
  final void Function(Permission permission, bool on) onPermission;
  final ValueChanged<bool> onShared;
  final ValueChanged<bool> onDryRunOnly;
  final VoidCallback onAddFolder;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final ticked = row.grant != null && !row.paused;
    final allow = ui.allowedFor(row);
    final shared = ui.sharedFor(row);
    final dryRunOnly = ui.dryRunOnlyFor(row);
    final canChange =
        ticked &&
        allow.any(
          (p) =>
              p == Permission.add ||
              p == Permission.move ||
              p == Permission.delete ||
              p == Permission.tasks,
        );
    // Expanded rows show the tick below; a collapsed row says it here.
    final showDryLabel = dryRunOnly && (!ticked || !canChange);
    final custom = ui.settings.set == AssistantSet.custom;
    final risky =
        ticked &&
        allow.contains(Permission.read) &&
        (allow.contains(Permission.add) || allow.contains(Permission.move)) &&
        (row.cloud || shared);
    final wholeComputer =
        ticked &&
        allow.any((permission) => permission != Permission.look) &&
        _isWholeComputerPlace(row);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x2,
        vertical: Space.x1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MergeSemantics(
                child: Semantics(
                  label: displayName(row.label),
                  child: Checkbox(
                    key: ValueKey('assistant.tick.${row.id}'),
                    value: ticked,
                    onChanged: locked || (row.paused && !row.canRetick)
                        ? null
                        : (_) => onToggle(),
                  ),
                ),
              ),
              const SizedBox(width: Space.x1),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: OverflowName(
                        displayName(row.label),
                        style: TextStyle(color: c.text, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: Space.x2),
                    Flexible(
                      child: Text(
                        row.kind,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.textFaint, fontSize: 11),
                      ),
                    ),
                    if (showDryLabel) ...[
                      const SizedBox(width: Space.x2),
                      Flexible(
                        child: Text(
                          'Dry run only',
                          key: ValueKey('assistant.dryRunOnlyLabel.${row.id}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!row.isFolder && row.place != null)
                IconButton(
                  key: ValueKey('assistant.addFolder.${row.id}'),
                  tooltip: 'Add folder',
                  onPressed: locked ? null : onAddFolder,
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(Space.x1),
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  icon: const Icon(Icons.create_new_folder_outlined),
                ),
            ],
          ),
          if (row.paused)
            Padding(
              padding: const EdgeInsets.only(
                left: 32,
                top: 2,
                bottom: Space.x1,
              ),
              child: Text(
                'This place changed since it was allowed: '
                '${displayName(row.label)}. It is paused until you tick it '
                'again.',
                key: ValueKey('assistant.paused.${row.id}'),
                style: TextStyle(color: c.warning, fontSize: 11),
              ),
            )
          else if (ticked)
            Padding(
              padding: const EdgeInsets.only(
                left: 32,
                top: Space.x1,
                bottom: Space.x1,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (custom)
                    Wrap(
                      spacing: Space.x1,
                      runSpacing: Space.x1,
                      children: [
                        for (final permission in Permission.values)
                          _PermissionChip(
                            key: ValueKey(
                              'assistant.perm.${row.id}.${permission.name}',
                            ),
                            permission: permission,
                            selected: allow.contains(permission),
                            enabled: !locked,
                            onSelected: (on) => onPermission(permission, on),
                          ),
                      ],
                    )
                  else
                    Text(
                      _summary(allow),
                      style: TextStyle(color: c.textMuted, fontSize: 11),
                    ),
                  CheckboxListTile(
                    key: ValueKey('assistant.shared.${row.id}'),
                    value: shared,
                    onChanged: locked ? null : (v) => onShared(v ?? false),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      'Others can add files or see them',
                      style: TextStyle(color: c.text, fontSize: 12),
                    ),
                  ),
                  if (canChange)
                    CheckboxListTile(
                      key: ValueKey('assistant.dryRunOnly.${row.id}'),
                      value: dryRunOnly,
                      onChanged: locked
                          ? null
                          : (v) => onDryRunOnly(v ?? false),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        'Dry run only',
                        style: TextStyle(color: c.text, fontSize: 12),
                      ),
                      subtitle: Text(
                        'The assistant can plan changes here, but Airclone does '
                        'not make them.',
                        style: TextStyle(color: c.textFaint, fontSize: 11),
                      ),
                    ),
                  if (wholeComputer)
                    Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: Space.x1),
                      child: Text(
                        'This is your whole disk. Better tick only the folders '
                        'that are needed.',
                        key: ValueKey('assistant.wholeDisk.${row.id}'),
                        style: TextStyle(color: c.warning, fontSize: 11),
                      ),
                    ),
                  if (risky) ...[
                    const SizedBox(height: Space.x1),
                    _Banner(
                      key: ValueKey('assistant.warning.${row.id}'),
                      text: _warningText,
                      background: shared ? c.errorBg : c.warningBg,
                      foreground: shared ? c.error : c.warning,
                      icon: shared
                          ? Icons.gpp_maybe_outlined
                          : Icons.warning_amber_rounded,
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _summary(Set<Permission> allow) {
    final words = [
      for (final permission in Permission.values)
        if (allow.contains(permission)) permission.words,
    ];
    return words.isEmpty
        ? 'Allowed here: nothing'
        : 'Allowed here: ${words.join(', ')}';
  }
}

class _PermissionChip extends StatelessWidget {
  const _PermissionChip({
    super.key,
    required this.permission,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final Permission permission;
  final bool selected;
  final bool enabled;
  final ValueChanged<bool> onSelected;

  static String label(Permission permission) => switch (permission) {
    Permission.look => 'Names and details',
    Permission.read => 'Read files',
    Permission.add => 'Add',
    Permission.move => 'Move and rename',
    Permission.delete => 'Delete and replace',
    Permission.tasks => 'Run saved tasks',
  };

  static String description(Permission permission) => switch (permission) {
    Permission.look => 'See names, sizes and dates, and search.',
    Permission.read => 'Read text files, up to limits.',
    Permission.add => 'Add files and folders.',
    Permission.move => 'Move and rename files and folders.',
    Permission.delete => 'Delete files and replace them.',
    Permission.tasks => 'Run saved tasks; sync and delete always ask.',
  };

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final desc = description(permission);
    return Tooltip(
      message: desc,
      excludeFromSemantics: true,
      child: MergeSemantics(
        child: Semantics(
          label: '${label(permission)}. $desc',
          child: FilterChip(
            label: Text(label(permission)),
            selected: selected,
            onSelected: enabled ? onSelected : null,
            showCheckmark: true,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            labelStyle: TextStyle(
              color: selected ? c.primary : c.text,
              fontSize: 12,
            ),
            selectedColor: c.primary.withValues(alpha: 0.12),
            checkmarkColor: c.primary,
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    super.key,
    required this.title,
    required this.help,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String help;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(help, style: TextStyle(color: c.textFaint, fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(width: Space.x2),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label, {this.help});

  final String label;
  final String? help;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            label,
            style: TextStyle(
              color: c.text,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (help != null) ...[
          const SizedBox(height: 2),
          Text(help!, style: TextStyle(color: c.textFaint, fontSize: 11)),
        ],
        const SizedBox(height: Space.x2),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    super.key,
    required this.text,
    required this.background,
    required this.foreground,
    required this.icon,
  });

  final String text;
  final Color background;
  final Color foreground;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x3,
        vertical: Space.x2,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: foreground),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: foreground, fontSize: 11, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

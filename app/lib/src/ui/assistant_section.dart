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
import '../state/host_platform.dart';
import '../state/places.dart';
import 'assistant_audit_view.dart';
import 'dialog_body.dart';
import 'overflow_name.dart';
import 'theme/tokens.dart';

class AssistantSection extends ConsumerStatefulWidget {
  const AssistantSection({super.key});

  @override
  ConsumerState<AssistantSection> createState() => _AssistantSectionState();
}

class _AssistantSectionState extends ConsumerState<AssistantSection>
    with WidgetsBindingObserver {
  String? _copied;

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Assistant access',
            style: TextStyle(
              color: c.text,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: Space.x2),
        if (damaged) ...[
          _Banner(
            key: const ValueKey('assistant.damaged'),
            text:
                'Assistant settings could not be read (damaged or unknown '
                'version), so both switches are off.',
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
          help:
              'A program you start on this computer (for example an AI chat '
              'app) can ask Airclone to look at and change files through MCP. '
              'Airclone opens no network port for this; the program talks to '
              'Airclone on this computer only. Off until you turn it on.',
          value: settings.enabled,
          onChanged: locked ? null : (v) => ctrl.setEnabled(v),
        ),
        const SizedBox(height: Space.x5),

        _SectionLabel(
          'What it may do',
          help:
              'Only what you tick here is possible. Nothing is allowed until '
              'you tick a place below.',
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
        const SizedBox(height: Space.x5),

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
        _PlacesList(
          ui: ui,
          locked: locked,
          onToggle: (row) => ctrl.togglePlace(row.id),
          onPermission: (row, p, on) => ctrl.togglePermission(row.id, p, on),
          onShared: (row, on) => ctrl.setShared(row.id, on),
          onAddFolder: (row) => _showAddFolder(row),
        ),
        const SizedBox(height: Space.x5),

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
                    'Always ask me in an Airclone window: Delete · Replace · '
                    'Sync',
                    style: TextStyle(
                      color: c.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'These always ask in an Airclone window, even when the '
                    'assistant may change files. If Airclone is not open, it '
                    'opens a window to ask. If it cannot show a window, the '
                    'action is refused.',
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.x5),

        Semantics(
          header: true,
          child: Text(
            'Commands in a terminal',
            style: TextStyle(
              color: c.text,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: Space.x2),
        _SwitchRow(
          key: const ValueKey('assistant.cliEnabled'),
          title: 'Let commands in a terminal use Airclone',
          help:
              'Airclone commands you type in a terminal can use all saved '
              'places and actions. Delete, replace and sync still ask in an '
              'Airclone window. Any program that can run commands on this '
              'computer can use this switch too.',
          value: settings.cliEnabled,
          onChanged: locked ? null : (v) => ctrl.setCliEnabled(v),
        ),
        const SizedBox(height: Space.x5),

        _ConnectBlock(
          copied: _copied,
          onCopy: (snippet) => _copy(snippet),
        ),
        const SizedBox(height: Space.x5),
        _WarningNote(
          text:
              'Command line changes (airclone-cli mcp status|allow|deny|off, '
              'airclone-cli cli status|on|off) need a real terminal and a '
              'typed yes. A program that controls your whole computer can '
              'change any setting; Airclone cannot stop that.',
        ),
        const SizedBox(height: Space.x2),
        _WarningNote(text: 'Turning this off stops new requests at once.'),
        const SizedBox(height: Space.x6),
        const AssistantAuditView(),
      ],
    );
  }

  Future<void> _copy(AssistantSnippet snippet) async {
    try {
      await Clipboard.setData(ClipboardData(text: snippet.text));
    } catch (_) {
      // A copy that the platform refused changes nothing on screen.
      return;
    }
    if (mounted) setState(() => _copied = snippet.id);
  }

  Future<void> _showAddFolder(AssistantPlaceRow row) async {
    final base = row.place;
    if (base == null) return;
    final ctrl = ref.read(assistantSettingsProvider.notifier);
    await showDialog<void>(
      context: context,
      builder: (_) => _AddFolderDialog(base: base, controller: ctrl),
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
    AssistantSet.lookAndRead => 'Adds reading text files up to limits.',
    AssistantSet.organize => 'Names, add, move, rename.',
    AssistantSet.everything =>
      'Adds delete, replace and saved tasks. The always-ask list still '
          'applies.',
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

class _PlacesList extends StatelessWidget {
  const _PlacesList({
    required this.ui,
    required this.locked,
    required this.onToggle,
    required this.onPermission,
    required this.onShared,
    required this.onAddFolder,
  });

  final AssistantSettingsUi ui;
  final bool locked;
  final ValueChanged<AssistantPlaceRow> onToggle;
  final void Function(AssistantPlaceRow row, Permission permission, bool on)
  onPermission;
  final void Function(AssistantPlaceRow row, bool on) onShared;
  final ValueChanged<AssistantPlaceRow> onAddFolder;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    if (ui.rows.isEmpty) {
      return Text(
        'No places yet.',
        style: TextStyle(color: c.textFaint, fontSize: 11),
      );
    }
    return Material(
      color: c.surfaceSunken,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        side: BorderSide(color: c.border),
      ),
      child: Column(
        children: [
          for (var i = 0; i < ui.rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: c.border),
            _PlaceTile(
              row: ui.rows[i],
              ui: ui,
              locked: locked,
              onToggle: () => onToggle(ui.rows[i]),
              onPermission: (p, on) => onPermission(ui.rows[i], p, on),
              onShared: (on) => onShared(ui.rows[i], on),
              onAddFolder: () => onAddFolder(ui.rows[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({
    required this.row,
    required this.ui,
    required this.locked,
    required this.onToggle,
    required this.onPermission,
    required this.onShared,
    required this.onAddFolder,
  });

  final AssistantPlaceRow row;
  final AssistantSettingsUi ui;
  final bool locked;
  final VoidCallback onToggle;
  final void Function(Permission permission, bool on) onPermission;
  final ValueChanged<bool> onShared;
  final VoidCallback onAddFolder;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final ticked = row.grant != null && !row.paused;
    final allow = ui.allowedFor(row);
    final shared = ui.sharedFor(row);
    final custom = ui.settings.set == AssistantSet.custom;
    final risky = ticked &&
        allow.contains(Permission.read) &&
        (allow.contains(Permission.add) || allow.contains(Permission.move)) &&
        (row.cloud || shared);

    return Padding(
      padding: const EdgeInsets.all(Space.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MergeSemantics(
                child: Semantics(
                  label: assistantShownName(row.label),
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OverflowName(
                      assistantShownName(row.label),
                      style: TextStyle(
                        color: c.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      row.kind,
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                    if (!row.isFolder && row.place != null && !row.paused)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: ValueKey('assistant.addFolder.${row.id}'),
                          onPressed: locked ? null : onAddFolder,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.x2,
                            ),
                            minimumSize: const Size(0, 28),
                          ),
                          child: const Text('Add folder'),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (row.paused) ...[
            const SizedBox(height: Space.x2),
            _Banner(
              key: ValueKey('assistant.paused.${row.id}'),
              text:
                  'This place changed since it was allowed: '
                  '${assistantShownName(row.label)}. It is paused until you '
                  'tick it again.',
              background: c.warningBg,
              foreground: c.warning,
              icon: Icons.pause_circle_outline,
            ),
          ] else ...[
            if (!custom)
              Padding(
                padding: const EdgeInsets.only(top: Space.x2),
                child: Text(
                  _summary(allow),
                  style: TextStyle(color: c.textMuted, fontSize: 11),
                ),
              )
            else
              for (final permission in Permission.values)
                _PermissionCheck(
                  key: ValueKey('assistant.perm.${row.id}.${permission.name}'),
                  permission: permission,
                  value: allow.contains(permission),
                  enabled: !locked,
                  onChanged: (on) => onPermission(permission, on),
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
            if (risky) ...[
              const SizedBox(height: Space.x2),
              _Banner(
                key: ValueKey('assistant.warning.${row.id}'),
                text:
                    'The assistant can read files here and can put files '
                    'here. If other people can add files to or see this place, '
                    'a file may contain hidden instructions that tell the '
                    'assistant to send data somewhere. Only allow this on '
                    'places you control.',
                background: shared ? c.errorBg : c.warningBg,
                foreground: shared ? c.error : c.warning,
                icon: shared
                    ? Icons.gpp_maybe_outlined
                    : Icons.warning_amber_rounded,
              ),
            ],
          ],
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

class _PermissionCheck extends StatelessWidget {
  const _PermissionCheck({
    super.key,
    required this.permission,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final Permission permission;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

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
    return CheckboxListTile(
      value: value,
      onChanged: enabled ? (v) => onChanged(v ?? false) : null,
      contentPadding: EdgeInsets.zero,
      dense: true,
      visualDensity: VisualDensity.compact,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(
        label(permission),
        style: TextStyle(color: c.text, fontSize: 12),
      ),
      subtitle: Text(
        description(permission),
        style: TextStyle(color: c.textFaint, fontSize: 11),
      ),
    );
  }
}

class _ConnectBlock extends StatelessWidget {
  const _ConnectBlock({required this.copied, required this.onCopy});

  final String? copied;
  final ValueChanged<AssistantSnippet> onCopy;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final command = assistantCommand();
    final snippets = assistantSnippets(
      command,
      operatingSystem: HostPlatform.operatingSystem,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'How to connect',
            style: TextStyle(
              color: c.text,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: Space.x2),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.x3,
            vertical: Space.x2,
          ),
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            border: Border.all(color: c.border),
            borderRadius: BorderRadius.circular(Radii.sm),
          ),
          child: Text(
            'airclone-cli --mcp',
            style: TextStyle(
              color: c.text,
              fontSize: 12,
              fontFamily: 'monospace',
            ),
          ),
        ),
        const SizedBox(height: Space.x2),
        Text(
          'No port is opened; only programs you start on this computer can '
          'talk to it.',
          style: TextStyle(color: c.textMuted, fontSize: 11),
        ),
        const SizedBox(height: 2),
        Text(
          'airclone-cli --mcp --only look can only narrow what is allowed here.',
          style: TextStyle(color: c.textMuted, fontSize: 11),
        ),
        const SizedBox(height: Space.x3),
        for (final snippet in snippets)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x3),
            child: Container(
              padding: const EdgeInsets.all(Space.x3),
              decoration: BoxDecoration(
                color: c.surfaceRaised,
                border: Border.all(color: c.border),
                borderRadius: BorderRadius.circular(Radii.md),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              snippet.name,
                              style: TextStyle(
                                color: c.text,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              snippet.where,
                              style: TextStyle(
                                color: c.textFaint,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: 'Copy setup for ${snippet.name}',
                        excludeFromSemantics: true,
                        child: Semantics(
                          button: true,
                          label: 'Copy setup for ${snippet.name}',
                          child: IconButton(
                            key: ValueKey('assistant.copy.${snippet.id}'),
                            iconSize: 16,
                            visualDensity: VisualDensity.compact,
                            onPressed: () => onCopy(snippet),
                            icon: Icon(
                              copied == snippet.id
                                  ? Icons.check
                                  : Icons.copy_outlined,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.x1),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(Space.x2),
                    decoration: BoxDecoration(
                      color: c.surfaceSunken,
                      borderRadius: BorderRadius.circular(Radii.sm),
                    ),
                    child: SelectableText(
                      snippet.text,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 11,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _AddFolderDialog extends StatefulWidget {
  const _AddFolderDialog({required this.base, required this.controller});

  final SavedPlace base;
  final AssistantSettingsController controller;

  @override
  State<_AddFolderDialog> createState() => _AddFolderDialogState();
}

class _AddFolderDialogState extends State<_AddFolderDialog> {
  final _path = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_path.text.isEmpty) {
      setState(() => _error = 'Enter a folder inside this place.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.controller.addFolder(widget.base, _path.text);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return AlertDialog(
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      title: Text(
        'Add folder',
        style: TextStyle(
          color: c.text,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: DialogBody(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Folder inside ${assistantShownName(widget.base.label)}',
              style: TextStyle(color: c.textMuted, fontSize: 12),
            ),
            const SizedBox(height: Space.x2),
            TextField(
              controller: _path,
              autofocus: true,
              enabled: !_busy,
              style: const TextStyle(fontSize: 12),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Folder path',
                helperText: 'Names separated by /, from the top of the place',
                errorText: _error,
                isDense: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('assistant.addFolder.submit'),
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Adding…' : 'Add'),
        ),
      ],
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
                  style: TextStyle(color: c.text, fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(
                  help,
                  style: TextStyle(color: c.textFaint, fontSize: 11),
                ),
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
  const _SectionLabel(this.label, {required this.help});

  final String label;
  final String help;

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
        const SizedBox(height: 2),
        Text(help, style: TextStyle(color: c.textFaint, fontSize: 11)),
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

class _WarningNote extends StatelessWidget {
  const _WarningNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Text(text, style: TextStyle(color: c.textMuted, fontSize: 11));
  }
}

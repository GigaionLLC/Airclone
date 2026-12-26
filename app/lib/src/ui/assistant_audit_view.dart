/// Settings → Assistant access → What the assistant did.
///
/// Two lists, newest first: changes, refusals and questions apart from looking
/// and reading, so looking around never pushes a change out of sight. Every
/// row opens its redacted detail; clearing asks first.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../assistant/activity_log.dart';
import '../state/assistant_settings_provider.dart';
import 'dialog_body.dart';
import 'theme/tokens.dart';

class AssistantAuditView extends ConsumerWidget {
  const AssistantAuditView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final ui = ref.watch(assistantSettingsProvider);
    final ctrl = ref.read(assistantSettingsProvider.notifier);
    final empty = ui.changes.isEmpty && ui.looks.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'What the assistant did',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('assistant.clearList'),
              onPressed: empty || ui.clearing
                  ? null
                  : () => _askClear(context, ctrl),
              child: Text(ui.clearing ? 'Clearing…' : 'Clear list'),
            ),
          ],
        ),
        const SizedBox(height: Space.x1),
        if (ui.auditError != null) ...[
          Text(
            ui.auditError!,
            key: const ValueKey('assistant.audit.error'),
            style: TextStyle(color: c.error, fontSize: 11),
          ),
          const SizedBox(height: Space.x2),
        ],
        _ListBlock(
          key: const ValueKey('assistant.audit.changes'),
          title: 'Changes, refusals and questions',
          entries: ui.changes,
          emptyText: 'Nothing changed or refused yet.',
        ),
        const SizedBox(height: Space.x4),
        _ListBlock(
          key: const ValueKey('assistant.audit.looks'),
          title: 'Look and read entries',
          entries: ui.looks,
          emptyText: 'Nothing looked at or read yet.',
        ),
      ],
    );
  }

  Future<void> _askClear(
    BuildContext context,
    AssistantSettingsController ctrl,
  ) async {
    final c = AircloneTheme.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: c.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        title: Text(
          'Clear the list?',
          style: TextStyle(
            color: c.text,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: DialogBody(
          width: 380,
          child: Text(
            'Everything in What the assistant did is removed. This cannot be '
            'undone.',
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (yes == true) await ctrl.clearLog();
  }
}

class _ListBlock extends StatelessWidget {
  const _ListBlock({
    super.key,
    required this.title,
    required this.entries,
    required this.emptyText,
  });

  final String title;
  final List<ActivityEntry> entries;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              color: c.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: Space.x1),
        if (entries.isEmpty)
          Text(emptyText, style: TextStyle(color: c.textFaint, fontSize: 11))
        else
          Material(
            color: c.surfaceSunken,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.md),
              side: BorderSide(color: c.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < entries.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.border),
                  _AuditRow(entry: entries[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

String auditTime(DateTime time) {
  final t = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

String _placePath(ActivityEntry entry) {
  final place = assistantShownName(entry.place);
  final path = assistantShownName(entry.path);
  if (place.isEmpty) return path;
  if (path.isEmpty) return place;
  return '$place / $path';
}

class _AuditRow extends StatelessWidget {
  const _AuditRow({required this.entry});

  final ActivityEntry entry;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final where = _placePath(entry);
    final details = <String>[
      if (entry.count != null) '${entry.count} items',
      if (entry.ms > 0) '${entry.ms} ms',
      if (entry.repeats > 1) '${entry.repeats} times',
    ];
    return InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => _AuditDetail(entry: entry),
      ),
      child: Semantics(
        button: true,
        hint: 'Show details',
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.x3,
            vertical: Space.x2,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: Space.x2,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    auditTime(entry.time),
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                  Text(
                    assistantShownName(entry.client),
                    style: TextStyle(
                      color: c.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  _OutcomeChip(outcome: entry.outcome),
                ],
              ),
              const SizedBox(height: 2),
              Wrap(
                spacing: Space.x2,
                runSpacing: 2,
                children: [
                  Text(
                    assistantShownName(entry.action),
                    style: TextStyle(color: c.text, fontSize: 12),
                  ),
                  if (where.isNotEmpty)
                    Text(
                      where,
                      style: TextStyle(color: c.textMuted, fontSize: 12),
                    ),
                  for (final detail in details)
                    Text(
                      detail,
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                ],
              ),
              if (entry.error != null && entry.error!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  assistantShownName(entry.error!),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.error, fontSize: 11),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OutcomeChip extends StatelessWidget {
  const _OutcomeChip({required this.outcome});

  final Outcome outcome;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final (color, background) = switch (outcome) {
      Outcome.done => (c.success, c.successBg),
      Outcome.refused => (c.error, c.errorBg),
      Outcome.failed => (c.error, c.errorBg),
      Outcome.cancelled => (c.textMuted, c.surfaceRaised),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.x2, vertical: 1),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      child: Text(
        outcome.name,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _AuditDetail extends StatelessWidget {
  const _AuditDetail({required this.entry});

  final ActivityEntry entry;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final rows = <(String, String)>[
      ('Time', auditTime(entry.time)),
      ('Client', assistantShownName(entry.client)),
      ('Action', assistantShownName(entry.action)),
      if (entry.place.isNotEmpty) ('Place', assistantShownName(entry.place)),
      if (entry.path.isNotEmpty) ('Path', assistantShownName(entry.path)),
      if (entry.note.isNotEmpty) ('Note', assistantShownName(entry.note)),
      ('Outcome', entry.outcome.name),
      if (entry.count != null) ('Count', '${entry.count}'),
      ('Duration', '${entry.ms} ms'),
      if (entry.repeats > 1) ('Repeats', '${entry.repeats}'),
      if (entry.looking) ('Kind', 'look or read'),
      if (entry.error != null && entry.error!.isNotEmpty)
        ('Error', assistantShownName(entry.error!)),
    ];
    return AlertDialog(
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      title: Text(
        'Details',
        style: TextStyle(
          color: c.text,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: DialogBody(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (label, value) in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.x2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 72,
                        child: Text(
                          label,
                          style: TextStyle(color: c.textFaint, fontSize: 11),
                        ),
                      ),
                      Expanded(
                        child: SelectableText(
                          value,
                          style: TextStyle(color: c.text, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

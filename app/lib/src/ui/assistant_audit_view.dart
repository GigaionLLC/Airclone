/// Settings → Assistant access → What the assistant did.
///
/// Here only the newest five of both lists together. "Show all" opens the two
/// full lists in a dialog, built lazily so 1000 rows cost nothing until looked
/// at. Rows use plain words and short times.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../assistant/activity_log.dart';
import '../state/assistant_settings_provider.dart';
import '../state/display_name.dart';
import 'dialog_body.dart';
import 'theme/tokens.dart';

/// "Today 10:31", "Yesterday 10:31", or "26.12.2026 10:31".
String auditTimeShort(DateTime time, {DateTime? now}) {
  final t = time.toLocal();
  final n = (now ?? DateTime.now()).toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final hm = '${two(t.hour)}:${two(t.minute)}';
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today $hm';
  if (diff == 1) return 'Yesterday $hm';
  return '${two(t.day)}.${two(t.month)}.${t.year} $hm';
}

/// The full date and time in a row's detail.
String auditTimeFull(DateTime time) {
  final t = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

String auditActionWords(ActivityEntry entry) {
  final past = entry.outcome == Outcome.done;
  final verb = switch (entry.action) {
    'copy' => past ? 'Copied' : 'Copy',
    'move' => past ? 'Moved' : 'Move',
    'rename' => past ? 'Renamed' : 'Rename',
    'new_folder' => past ? 'Made a folder' : 'New folder',
    'delete' => past ? 'Deleted' : 'Delete',
    'read_file' => 'Read',
    'list' => past ? 'Looked in' : 'Look in',
    'search' => past ? 'Searched' : 'Search',
    'details' => past ? 'Checked' : 'Check',
    'folder_size' => past ? 'Measured' : 'Measure',
    'open_in_airclone' => past ? 'Opened' : 'Open',
    'transfers' => 'Transfers',
    'tasks' when !entry.looking => past ? 'Ran a task' : 'Run a task',
    'tasks' => 'Tasks',
    'places' => 'Places',
    'mcp.allow' => 'Allowed an assistant',
    'mcp.deny' => 'Took permissions away',
    'mcp.off' => 'Turned assistant access off',
    'cli.on' => 'Turned terminal commands on',
    'cli.off' => 'Turned terminal commands off',
    'console' => past ? 'Ran a terminal command' : 'Run a terminal command',
    _ => 'Unknown command',
  };
  final place = displayName(entry.place);
  final path = displayName(entry.path);
  final where = place.isEmpty
      ? path
      : path.isEmpty
      ? place
      : '$place / $path';
  return where.isEmpty ? verb : '$verb $where';
}

String auditStatusWords(ActivityEntry entry) {
  if (entry.outcome == Outcome.done) return '';
  if (entry.error == 'approval_declined') return 'You said no';
  if (entry.error == 'asked_enough') return 'Not asked again';
  if (entry.error == 'approval_timeout') return 'Nobody answered';
  return switch (entry.outcome) {
    Outcome.cancelled => 'Cancelled',
    Outcome.failed => 'Failed',
    Outcome.refused => entry.error == 'not_found' ? 'Not found' : 'Not allowed',
    Outcome.done => '',
  };
}

/// Whether the user was asked before something was done. Null where that is no
/// question: nothing was done, only looked at, or it was typed in a terminal.
String? auditQuestionWords(ActivityEntry entry) {
  if (entry.allowed) return 'You allowed this';
  final did = entry.outcome == Outcome.done || entry.outcome == Outcome.failed;
  return did && !entry.looking && !entry.action.contains('.')
      ? 'Nobody was asked'
      : null;
}

const _shownOthers = 20;

String _others(List<String> paths) => [
  for (final p in paths.take(_shownOthers)) displayName(p),
  if (paths.length > _shownOthers) 'and ${paths.length - _shownOthers} more',
].join('\n');

class AssistantAuditView extends ConsumerWidget {
  const AssistantAuditView({super.key, this.hideWhenEmpty = false});

  /// When the assistant is off, nothing is shown if there is nothing to show.
  final bool hideWhenEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final ui = ref.watch(assistantSettingsProvider);
    if (ui.changes.isEmpty && ui.looks.isEmpty) {
      if (hideWhenEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AuditHeader(onShowAll: null),
          const SizedBox(height: Space.x1),
          Text(
            'Nothing yet.',
            style: TextStyle(color: c.textFaint, fontSize: 11),
          ),
        ],
      );
    }
    final recent = [...ui.changes, ...ui.looks]
      ..sort((a, b) => b.time.compareTo(a.time));
    final newest = recent.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AuditHeader(
          onShowAll: () => showDialog<void>(
            context: context,
            builder: (_) => const _FullAuditDialog(),
          ),
        ),
        const SizedBox(height: Space.x1),
        Material(
          color: c.surfaceSunken,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.md),
            side: BorderSide(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < newest.length; i++) ...[
                if (i > 0) Divider(height: 1, color: c.border),
                _AuditRow(entry: newest[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _AuditHeader extends StatelessWidget {
  const _AuditHeader({required this.onShowAll});

  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              'What the assistant did',
              style: TextStyle(
                color: c.text,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        if (onShowAll != null)
          TextButton(
            key: const ValueKey('assistant.showAll'),
            onPressed: onShowAll,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            ),
            child: const Text('Show all'),
          ),
      ],
    );
  }
}

class _FullAuditDialog extends ConsumerWidget {
  const _FullAuditDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final ui = ref.watch(assistantSettingsProvider);
    final ctrl = ref.read(assistantSettingsProvider.notifier);
    return Dialog(
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: DialogBody(
        width: 760,
        height: 720,
        child: Padding(
          padding: const EdgeInsets.all(Space.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'What the assistant did',
                        style: TextStyle(
                          color: c.text,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('assistant.clearList'),
                    onPressed: ui.changes.isEmpty && ui.looks.isEmpty
                        ? null
                        : () => _askClear(context, ctrl),
                    child: Text(ui.clearing ? 'Clearing…' : 'Clear list'),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              if (ui.auditError != null) ...[
                const SizedBox(height: Space.x1),
                Text(
                  ui.auditError!,
                  key: const ValueKey('assistant.audit.error'),
                  style: TextStyle(color: c.error, fontSize: 11),
                ),
              ],
              const SizedBox(height: Space.x2),
              Expanded(
                child: _FullList(
                  title: 'Changes and refusals',
                  entries: ui.changes,
                ),
              ),
              const SizedBox(height: Space.x3),
              Expanded(
                child: _FullList(
                  title: 'Looked at and read',
                  entries: ui.looks,
                ),
              ),
            ],
          ),
        ),
      ),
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

class _FullList extends StatelessWidget {
  const _FullList({required this.title, required this.entries});

  final String title;
  final List<ActivityEntry> entries;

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
        Expanded(
          child: Material(
            color: c.surfaceSunken,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.md),
              side: BorderSide(color: c.border),
            ),
            child: entries.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(Space.x3),
                    child: Text(
                      'Nothing yet.',
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                  )
                : ListView.builder(
                    key: ValueKey('assistant.audit.full.$title'),
                    itemCount: entries.length,
                    itemBuilder: (context, i) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (i > 0) Divider(height: 1, color: c.border),
                        _AuditRow(entry: entries[i]),
                      ],
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

class _AuditRow extends StatelessWidget {
  const _AuditRow({required this.entry});

  final ActivityEntry entry;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final status = auditStatusWords(entry);
    final details = <String>[
      if (entry.count != null) '${entry.count} items',
      if (entry.repeats > 1) '${entry.repeats} times',
    ];
    final (statusColor, statusBg) = switch (entry.outcome) {
      Outcome.done => (c.success, c.successBg),
      Outcome.cancelled => (c.textMuted, c.surfaceRaised),
      Outcome.failed => (c.error, c.errorBg),
      Outcome.refused => (c.error, c.errorBg),
    };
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
                    auditTimeShort(entry.time),
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                  Text(
                    displayName(entry.client),
                    style: TextStyle(
                      color: c.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    auditActionWords(entry),
                    style: TextStyle(color: c.text, fontSize: 12),
                  ),
                  if (status.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.x2,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(Radii.sm),
                      ),
                      child: Text(
                        status,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (entry.dryRun)
                    Container(
                      key: const ValueKey('assistant.audit.dryRun'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.x2,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceRaised,
                        borderRadius: BorderRadius.circular(Radii.sm),
                      ),
                      child: Text(
                        'dry run',
                        style: TextStyle(
                          color: c.textMuted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  for (final detail in details)
                    Text(
                      detail,
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                ],
              ),
            ],
          ),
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
    final status = auditStatusWords(entry);
    final rows = <(String, String)>[
      ('Time', auditTimeFull(entry.time)),
      ('Client', displayName(entry.client)),
      ('Action', auditActionWords(entry)),
      if (entry.place.isNotEmpty) ('Place', displayName(entry.place)),
      if (entry.path.isNotEmpty) ('Path', displayName(entry.path)),
      if (entry.others.isNotEmpty) ('Also', _others(entry.others)),
      if (entry.toPlace.isNotEmpty) ('To place', displayName(entry.toPlace)),
      if (entry.toPath.isNotEmpty) ('To', displayName(entry.toPath)),
      if (entry.note.isNotEmpty) ('Note', displayName(entry.note)),
      ('Outcome', status.isEmpty ? 'Done' : status),
      if (auditQuestionWords(entry) case final asked?) ('Question', asked),
      if (entry.count != null) ('Count', '${entry.count}'),
      ('Duration', '${entry.ms} ms'),
      if (entry.repeats > 1) ('Repeats', '${entry.repeats}'),
      if (entry.looking) ('Kind', 'look or read'),
      if (entry.dryRun) ('Dry run', 'yes'),
      if (entry.error != null && entry.error!.isNotEmpty)
        ('Error', displayName(entry.error!)),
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

import 'dart:async';

import '../state/local_locations.dart';
import '../state/task_places.dart';
import '../state/display_name.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import '../state/browser_controller.dart';
import '../state/cache_crypto.dart';
import '../state/config_password_vault.dart';
import '../state/engine_controller.dart';
import '../state/file_times.dart';
import '../state/host_platform.dart';
import '../state/scheduler_controller.dart';
import '../state/poll_cadence.dart';
import '../state/registration_policy.dart';
import '../state/remotes_provider.dart';
import '../state/scheduler_pause.dart';
import '../state/scheduler_registration.dart';
import '../state/scheduling_policy.dart';
import '../state/task_schedule.dart';
import '../state/task_runner.dart';
import '../state/tasks_controller.dart';
import '../state/transfer_options.dart';
import '../state/windows_task_scheduler.dart';
import '../state/backup_restore.dart';
import '../state/task_kind.dart';
import '../state/task_run_gate.dart';
import '../state/backup_retention.dart';
import 'backup_actions.dart';
import 'two_way_off_dialog.dart';
import 'backup_wizard.dart';
import 'dialog_body.dart';
import 'from_to_picker.dart';
import 'theme/tokens.dart';
import 'transfer_options_dialog.dart';

/// Opens the saved-tasks dialog (list · run · delete · new).
Future<void> showTasksDialog(BuildContext context) =>
    showDialog(context: context, builder: (_) => const _TasksDialog());

class _TasksDialog extends ConsumerWidget {
  const _TasksDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final tasks = ref.watch(tasksProvider);
    // Re-read each tick; also carries the "a run was due while the engine was
    // locked" flag surfaced in the footer below.
    final sched = ref.watch(schedulerProvider);
    // A tripped delete-cap breaker stops every scheduled task, so it belongs
    // above the list rather than in the footer with the softer warnings.
    final paused = ref.watch(schedulerPausedProvider);
    return Dialog(
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: DialogBody(
        width: 560,
        height: 480,
        child: LayoutBuilder(
          builder: (context, box) {
            // A phone held sideways, a split screen or very large text: a
            // fixed header and notes would leave the list no room, so the
            // whole dialog scrolls.
            final short =
                box.maxHeight < MediaQuery.textScalerOf(context).scale(360);
            final close = IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close, size: 18),
              color: c.textMuted,
              tooltip: 'Close',
            );
            final banner = [if (paused != null) _PausedBanner(pause: paused)];
            final notes = <Widget>[
              if (tasks.any((t) => t.schedule != null)) ...[
                Divider(height: 1, color: c.border),
                if (sched.skippedWhileUnavailable != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.x5,
                      Space.x2,
                      Space.x5,
                      0,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 13,
                          color: c.warning,
                        ),
                        const SizedBox(width: Space.x2),
                        Expanded(
                          child: Text(
                            'A scheduled task was due while the engine was '
                            'locked — unlock to let it run.',
                            style: TextStyle(color: c.warning, fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                // A due task held back because its previous run is still going.
                // Not a warning: nothing is wrong, the slot just waits for it.
                if (sched.skippedWhileRunning.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.x5,
                      Space.x2,
                      Space.x5,
                      0,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.hourglass_top_rounded,
                          size: 13,
                          color: c.textFaint,
                        ),
                        const SizedBox(width: Space.x2),
                        Expanded(
                          child: Text(
                            skippedWhileRunningMessage([
                              for (final t in tasks)
                                if (sched.skippedWhileRunning.contains(t.id))
                                  t.name,
                            ]),
                            style: TextStyle(color: c.textFaint, fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.x5,
                    vertical: Space.x2,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, size: 13, color: c.textFaint),
                      const SizedBox(width: Space.x2),
                      Expanded(
                        child: Text(
                          // Per-platform, not a fixed sentence: on Windows and
                          // Android a schedule DOES fire with the app closed, and
                          // this panel used to tell those users the opposite —
                          // contradicting the Settings section a few pixels away,
                          // which has always used this same helper.
                          schedulingSummary,
                          style: TextStyle(color: c.textFaint, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ];
            final list = tasks.isEmpty
                ? _empty(c)
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: Space.x1),
                    shrinkWrap: short,
                    physics: short
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    itemCount: tasks.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: c.border),
                    itemBuilder: (_, i) => _TaskRow(task: tasks[i]),
                  );
            final all = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x5,
                    Space.x4,
                    Space.x2,
                    Space.x3,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        // The button moves under the title when both do not fit.
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            // The icon stays with the title when the button
                            // goes under them.
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.checklist_rounded,
                                  size: 20,
                                  color: c.primary,
                                ),
                                const SizedBox(width: Space.x2),
                                Flexible(
                                  child: Text(
                                    'Saved tasks',
                                    style: TextStyle(
                                      color: c.text,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            TextButton.icon(
                              onPressed: () => _newTask(context, ref),
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('New task'),
                            ),
                          ],
                        ),
                      ),
                      // Where it is short the close button stays put, above
                      // the scrolling header, which leaves it this room.
                      short ? const SizedBox(width: 48) : close,
                    ],
                  ),
                ),
                Divider(height: 1, color: c.border),
                ...banner,
                short ? list : Expanded(child: list),
                ...notes,
              ],
            );
            if (!short) return all;
            return Stack(
              children: [
                SingleChildScrollView(child: all),
                Positioned(
                  top: Space.x4,
                  right: Space.x2,
                  child: Material(
                    color: c.surfaceRaised,
                    shape: const CircleBorder(),
                    child: close,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _empty(AircloneColors c) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Space.x6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.checklist_rounded, size: 40, color: c.textFaint),
          const SizedBox(height: Space.x3),
          Text(
            'No saved tasks yet',
            style: TextStyle(
              color: c.textMuted,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: Space.x1),
          Text(
            'Press Split, open a source on one side and a destination on '
            'the other, then click "New task".',
            textAlign: TextAlign.center,
            style: TextStyle(color: c.textFaint, fontSize: 12),
          ),
        ],
      ),
    ),
  );

  /// New task: pick From and To, then options, then a name.
  ///
  /// This used to read the two browser panes and refuse if either was empty,
  /// which made "save a task" depend on a layout the user had to arrange first
  /// - and made it impossible on any shell that has no second pane. The panes
  /// now only SEED the picker; they are no longer a requirement.
  Future<void> _newTask(BuildContext context, WidgetRef ref) async {
    final active = ref.read(activePaneProvider);
    final srcPane = ref.read(paneProvider(active));
    final dstPane = ref.read(paneProvider(active == 0 ? 1 : 0));
    final picked = await showFromToPicker(
      context,
      // A task is still there tomorrow, and a server of Quick Connect is not.
      src: srcPane.remote?.temporary ?? true
          ? null
          : (remote: srcPane.remote!, path: srcPane.openFolder),
      dst: dstPane.remote?.temporary ?? true
          ? null
          : (remote: dstPane.remote!, path: dstPane.openFolder),
    );
    if (picked == null || !context.mounted) return;

    final srcLabel = '${picked.src.remote.name}:${picked.src.path}';
    final dstLabel = '${picked.dst.remote.name}:${picked.dst.path}';
    final options = await showTransferOptionsDialog(
      context,
      fromLabel: srcLabel,
      toLabel: dstLabel,
      command: (o) => rcloneCmdPreview(
        o,
        '${picked.src.remote.fs}${picked.src.path}',
        '${picked.dst.remote.fs}${picked.dst.path}',
      ),
      note: sizeOnlyNote(
        ref.read(engineControllerProvider).client,
        '${picked.src.remote.fs}${picked.src.path}',
        '${picked.dst.remote.fs}${picked.dst.path}',
        ref.read(fileTimesProvider),
      ),
      noDetails: (
        from: refusesDetails(
          '${picked.src.remote.fs}${picked.src.path}',
          ref.read(fileTimesProvider),
        ),
        to: refusesDetails(
          '${picked.dst.remote.fs}${picked.dst.path}',
          ref.read(fileTimesProvider),
        ),
      ),
      fromPhone:
          ref.read(fileTimesProvider) != null &&
          '${picked.src.remote.fs}${picked.src.path}'.startsWith('/'),
    );
    if (options == null || !context.mounted) return;
    final name = await _promptName(context, '$srcLabel → $dstLabel');
    if (name == null) return;
    ref
        .read(tasksProvider.notifier)
        .add(
          TransferTask(
            id: TransferTask.newId(),
            name: name,
            srcFs: '${picked.src.remote.fs}${picked.src.path}',
            srcLabel: srcLabel,
            dstFs: '${picked.dst.remote.fs}${picked.dst.path}',
            dstLabel: dstLabel,
            options: options,
          ),
        );
  }

  Future<String?> _promptName(BuildContext context, String dflt) =>
      promptTaskName(context, dflt);
}

/// Edits a saved task in place (#51): the same three steps as a new one
/// (From and To, options, name), each starting from what the task has now. The
/// task keeps its id, schedule and run history. Before this the only way to
/// change a saved task was to delete it and build it again.
///
/// A backup or photo backup is only renamed here: its folders and options
/// belong to its versions, and moving them would orphan every earlier one.
Future<void> editTask(
  BuildContext context,
  WidgetRef ref,
  TransferTask task,
) async {
  if (task.kind != TaskKind.transfer) {
    final name = await promptTaskName(context, task.name, title: 'Rename task');
    if (name == null || name == task.name) return;
    ref.read(tasksProvider.notifier).update(task.copyWith(name: name));
    return;
  }
  // The places of this device are not among the remotes, and on Android none of
  // them is: a phone folder came up as "Not chosen yet".
  await ref.read(userLocationsProvider.notifier).ready;
  var remotes = const <Remote>[];
  try {
    remotes = await ref.read(remotesProvider.future);
  } catch (_) {
    // With no engine the folders of this device are still there.
  }
  if (!context.mounted) return;
  final known = [
    ...remotes,
    for (final l in ref.read(userLocationsProvider)) l.remote,
    for (final d in ref.read(drivesProvider)) d.remote,
  ];
  final from = savedPlace(task.srcFs, task.srcLabel, known);
  final to = savedPlace(task.dstFs, task.dstLabel, known);

  final picked = await showFromToPicker(
    context,
    title: 'Edit task',
    src: from.ref,
    dst: to.ref,
    savedSrc: (label: task.srcLabel, missing: from.missing),
    savedDst: (label: task.dstLabel, missing: to.missing),
  );
  if (picked == null || !context.mounted) return;
  // An end left as it was keeps what the task stored, to the letter.
  final sameSrc = picked.src == from.ref;
  final sameDst = picked.dst == to.ref;
  final srcFs = sameSrc
      ? task.srcFs
      : '${picked.src.remote.fs}${picked.src.path}';
  final dstFs = sameDst
      ? task.dstFs
      : '${picked.dst.remote.fs}${picked.dst.path}';
  final srcLabel = sameSrc ? task.srcLabel : folderRefLabel(picked.src);
  final dstLabel = sameDst ? task.dstLabel : folderRefLabel(picked.dst);
  final options = await showTransferOptionsDialog(
    context,
    fromLabel: srcLabel,
    toLabel: dstLabel,
    initial: task.options,
    command: (o) => rcloneCmdPreview(o, srcFs, dstFs),
    note: sizeOnlyNote(
      ref.read(engineControllerProvider).client,
      srcFs,
      dstFs,
      ref.read(fileTimesProvider),
    ),
    noDetails: (
      from: refusesDetails(srcFs, ref.read(fileTimesProvider)),
      to: refusesDetails(dstFs, ref.read(fileTimesProvider)),
    ),
    fromPhone: ref.read(fileTimesProvider) != null && srcFs.startsWith('/'),
    // An existing task shows its own Keep file details value, never the
    // remembered default for new windows.
    editingExisting: true,
  );
  if (options == null || !context.mounted) return;
  final name = await promptTaskName(context, task.name);
  if (name == null) return;
  ref
      .read(tasksProvider.notifier)
      .update(
        task.copyWith(
          name: name,
          srcFs: srcFs,
          srcLabel: srcLabel,
          dstFs: dstFs,
          dstLabel: dstLabel,
          options: options,
        ),
      );
}

/// Asks for a task's name, starting from [dflt].
Future<String?> promptTaskName(
  BuildContext context,
  String dflt, {
  String title = 'Save task as',
}) {
  final ctrl = TextEditingController(text: dflt);
  return showDialog<String>(
    context: context,
    builder: (dctx) {
      final c = AircloneTheme.of(dctx);
      String? result() => ctrl.text.trim().isEmpty ? null : ctrl.text.trim();
      return AlertDialog(
        backgroundColor: c.surfaceRaised,
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Task name',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.md),
            ),
          ),
          onSubmitted: (_) => Navigator.of(dctx).pop(result()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dctx).pop(result()),
            child: const Text('Save'),
          ),
        ],
      );
    },
  );
}

/// The always-visible face of scheduling, for Settings → Automation.
///
/// Scheduling has existed for several releases and almost nobody could find it:
/// it sat behind advanced mode (then off by default), behind a 700 dp shell, and behind
/// an arranged two-pane layout. This widget is behind none of those. It states
/// what a schedule means on THIS platform, lists what is already scheduled, and
/// surfaces a tripped circuit breaker where a user will actually see it rather
/// than only inside the dialog they could not reach.
///
/// It deliberately does not duplicate the editor. Everything here is read-only
/// plus one door into the real panel.
class AutomationSettingsSection extends ConsumerWidget {
  const AutomationSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final scheduled = ref
        .watch(tasksProvider)
        .where((t) => t.schedule != null)
        .toList();
    final paused = ref.watch(schedulerPausedProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          schedulingSummary,
          style: TextStyle(color: c.textMuted, fontSize: 12),
        ),
        if (paused != null) ...[
          const SizedBox(height: Space.x3),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.md),
            child: _PausedBanner(pause: paused),
          ),
        ],
        const SizedBox(height: Space.x3),
        if (!canSchedule)
          Text(
            'Saved tasks still work here — open one and run it when you want '
            'it. Background scheduling on this platform is planned.',
            style: TextStyle(color: c.textFaint, fontSize: 11),
          )
        else if (scheduled.isEmpty)
          Text(
            'Nothing is scheduled yet. Open Saved tasks, pick a task, and give '
            'it a schedule.',
            style: TextStyle(color: c.textFaint, fontSize: 11),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              borderRadius: BorderRadius.circular(Radii.md),
              border: Border.all(color: c.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < scheduled.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.border),
                  _AutomationRow(task: scheduled[i]),
                ],
              ],
            ),
          ),
        // Only shown once a backup exists: a retention window with nothing to
        // retain is a setting asking about a thing the user has not done yet.
        if (ref.watch(tasksProvider).any(canRestoreFrom)) ...[
          const SizedBox(height: Space.x3),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Clean up may delete replaced files older than',
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
              ),
              const SizedBox(width: Space.x2),
              DropdownButton<int>(
                value: ref.watch(backupRetentionProvider),
                dropdownColor: c.surfaceRaised,
                borderRadius: BorderRadius.circular(Radii.md),
                items: [
                  for (final d in kRetentionDayChoices)
                    DropdownMenuItem(value: d, child: Text('$d days')),
                ],
                onChanged: (v) => v == null
                    ? null
                    : ref.read(backupRetentionProvider.notifier).set(v),
              ),
            ],
          ),
          Text(
            'A file that gets overwritten is kept beside the new one so you '
            'can restore it. Every earlier one is kept and takes up space in '
            'your storage until you clean up, per backup, from the button on '
            'its row. Nothing is deleted on a timer.',
            style: TextStyle(color: c.textFaint, fontSize: 11),
          ),
        ],
        const SizedBox(height: Space.x3),
        Wrap(
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            // The primary door, and deliberately first: "back up a folder" is a
            // concept an ordinary user has, where "saved task" is not.
            FilledButton.icon(
              onPressed: () => showBackupWizard(context),
              icon: const Icon(Icons.backup_outlined, size: 16),
              label: const Text('Back up a folder'),
            ),
            OutlinedButton.icon(
              onPressed: () => showTasksDialog(context),
              icon: const Icon(Icons.checklist_rounded, size: 16),
              label: const Text('Saved tasks'),
            ),
          ],
        ),
      ],
    );
  }
}

/// One scheduled task in the Automation section: what it does, when it next
/// runs, and how the last run went. Read-only — the editor is one tap away.
class _AutomationRow extends StatelessWidget {
  const _AutomationRow({required this.task});
  final TransferTask task;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final last = task.history.isEmpty ? null : task.history.first;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x3,
        vertical: Space.x2,
      ),
      child: Row(
        children: [
          Icon(Icons.schedule, size: 14, color: c.primary),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName(task.name),
                  style: TextStyle(
                    color: c.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '${task.schedule!.describe()} · ${_nextLabel(task)} · '
                  'last ran ${_lastRanLabel(task.lastRun)}',
                  maxLines: 2,
                  style: TextStyle(color: c.textFaint, fontSize: 11),
                ),
              ],
            ),
          ),
          if (last != null) ...[
            const SizedBox(width: Space.x2),
            Tooltip(
              // The error verbatim, for the same reason the paused banner
              // quotes it: a summary of a failure is one more thing that can
              // be wrong.
              message: last.ok
                  ? 'Last run succeeded'
                  : 'Last run failed: ${displayText(last.error ?? "no detail recorded")}',
              child: Icon(
                last.ok ? Icons.check_circle_outline : Icons.error_outline,
                size: 14,
                color: last.ok ? c.success : c.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A task's text beside its controls, or above them where the controls would
/// leave it one letter a line (a phone, very large text).
///
/// [children] are the row's: the [Expanded] text, the gap, then the controls.
class _BesideOrBelow extends StatelessWidget {
  const _BesideOrBelow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth >= MediaQuery.textScalerOf(context).scale(440)) {
        return Row(children: children);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          (children.first as Expanded).child,
          const SizedBox(height: Space.x2),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: children.sublist(2),
          ),
        ],
      );
    },
  );
}

/// Shown while the delete-cap circuit breaker is tripped, or while the tasks came
/// back with a copy of the settings and nobody has looked at them.
///
/// Nothing scheduled runs until Resume is pressed, so this states which task
/// tripped it and quotes the engine verbatim — a user deciding whether it is
/// safe to resume needs the actual error, not a paraphrase of it.
class _PausedBanner extends ConsumerWidget {
  const _PausedBanner({required this.pause});
  final SchedulerPause pause;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    return Container(
      width: double.infinity,
      color: c.error.withValues(alpha: 0.10),
      padding: const EdgeInsets.fromLTRB(
        Space.x5,
        Space.x3,
        Space.x3,
        Space.x3,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.pause_circle_outline, size: 16, color: c.error),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Scheduling is paused',
                  style: TextStyle(
                    color: c.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  pause.copyFrom != null
                      ? 'Your settings came back from a copy of '
                            '${_stamp(pause.copyFrom!)}. A task that you '
                            'changed or deleted after that may be back as it '
                            'was. Look through your tasks before resuming: '
                            'nothing scheduled runs until then.'
                      : '"${displayName(pause.taskName)}" would have deleted more than its '
                            'cap, so nothing scheduled has run since '
                            '${_stamp(pause.at)}. Check that the source is '
                            'where you expect it before resuming.',
                  style: TextStyle(color: c.textMuted, fontSize: 11),
                ),
                if (pause.copyFrom == null && pause.reason.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    pause.reason,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textFaint,
                      fontSize: 10,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: Space.x2),
          TextButton(
            onPressed: () =>
                ref.read(schedulerPausedProvider.notifier).resume(),
            child: const Text('Resume'),
          ),
        ],
      ),
    );
  }

  static String _stamp(DateTime d) {
    final t =
        '${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')} $t';
  }
}

class _TaskRow extends ConsumerWidget {
  const _TaskRow({required this.task});
  final TransferTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    // Re-time the schedule labels below (due now / next / last ran) whenever the
    // scheduler ticks (~30 s) so they don't go stale while the dialog is open.
    ref.watch(schedulerProvider);
    final again = needsFirstSyncAgain(
      task.options,
      task.srcFs,
      task.dstFs,
      ref.watch(fileTimesProvider),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x3,
      ),
      child: _BesideOrBelow(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName(task.name),
                  style: TextStyle(
                    color: c.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  task.options.mode == TransferMode.bisync
                      ? 'two-way · ${task.srcLabel} ⇄ ${task.dstLabel}'
                      : '${task.options.mode.name} · '
                            '${task.srcLabel} → ${task.dstLabel}',
                  style: TextStyle(color: c.textFaint, fontSize: 11),
                ),
                if (task.options.mode == TransferMode.bisync &&
                    (!task.options.baselineEstablished || again)) ...[
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 12,
                        color: c.warning,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          again
                              ? 'Needs its first sync again after an update: tap Run'
                              : 'Needs its first sync: tap Run',
                          style: TextStyle(
                            color: c.warning,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (comparesSizeOnly(task, ref.watch(fileTimesProvider))) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Only file sizes are compared, so a file changed without '
                    'changing its size is missed. "Do the first sync again" '
                    'below also compares contents, if the storage can.',
                    style: TextStyle(color: c.warning, fontSize: 11),
                  ),
                ],
                if (task.schedule != null) ...[
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.schedule, size: 12, color: c.primary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '${task.schedule!.describe()} · ${_nextLabel(task)}',
                          style: TextStyle(
                            color: c.primary,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
                // Last-run outcome (manual or scheduled): a check/error glyph +
                // relative time, with a tooltip of the last few runs. Falls back
                // to the bare "last ran" when a scheduled task has no history yet.
                if (task.history.isNotEmpty)
                  _lastOutcome(c, task.history.first)
                else if (task.schedule != null && task.lastRun != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    'last ran ${_lastRanLabel(task.lastRun)}',
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: Space.x3),
          // Bisync escape hatch: once the baseline is established there's no other
          // way to force a fresh --resync, so a task whose listings rclone has
          // lost would fail forever. Only shown for already-baselined bisync tasks.
          if (task.options.mode == TransferMode.bisync &&
              task.options.baselineEstablished &&
              !again)
            IconButton(
              onPressed: () => _run(context, ref, reestablish: true),
              icon: const Icon(Icons.restart_alt, size: 18),
              color: c.textFaint,
              tooltip: 'Do the first sync again…',
            ),
          // Backups only: the destination is an ordinary folder, so restoring
          // is opening it and copying back through the preflight everything
          // else already uses.
          if (canRestoreFrom(task)) ...[
            IconButton(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final problem = await openBackupForRestore(ref, task);
                if (problem != null) {
                  messenger.showSnackBar(
                    SnackBar(content: Text(displayText(problem))),
                  );
                } else {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Backup opened on the other side. Copy from it to '
                        'restore.',
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.restore, size: 18),
              color: c.textFaint,
              tooltip: 'Restore from this backup…',
            ),
            IconButton(
              onPressed: () => showVersionCleanup(context, ref, task),
              icon: const Icon(Icons.cleaning_services_outlined, size: 18),
              color: c.textFaint,
              tooltip: 'Clean up old versions…',
            ),
          ],
          IconButton(
            onPressed: () => editTask(context, ref, task),
            icon: const Icon(Icons.edit_outlined, size: 18),
            color: c.textFaint,
            tooltip: task.kind == TaskKind.transfer ? 'Edit…' : 'Rename…',
          ),
          IconButton(
            onPressed: () => showScheduleDialog(context, ref, task),
            icon: Icon(
              task.schedule == null ? Icons.alarm_add_outlined : Icons.alarm_on,
              size: 18,
            ),
            color: task.schedule == null ? c.textFaint : c.primary,
            tooltip: task.schedule == null ? 'Schedule…' : 'Edit schedule',
          ),
          FilledButton.icon(
            onPressed: () => _run(context, ref),
            icon: const Icon(Icons.play_arrow, size: 16),
            label: const Text('Run'),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: Space.x3),
            ),
          ),
          IconButton(
            onPressed: () {
              // Best-effort: drop any OS Scheduled Task registered for this task
              // so a deleted task can't keep firing in the background while the
              // app is closed (Windows only; a no-op everywhere else).
              unawaited(
                ref.read(windowsTaskSchedulerProvider).unregister(task.id),
              );
              ref.read(tasksProvider.notifier).remove(task.id);
            },
            icon: const Icon(Icons.delete_outline, size: 18),
            color: c.textFaint,
            tooltip: 'Delete',
          ),
        ],
      ),
    );
  }

  /// Runs the task. A two-way (bisync) task that hasn't established its baseline
  /// shows a guarded confirm first, then runs `--resync`; on a successful
  /// (non-dry-run) baseline run [startBaselineRun] flips `baselineEstablished` so later runs are
  /// normal two-way syncs.
  ///
  /// [reestablish] forces that same guarded `--resync` confirm for a task whose
  /// baseline is *already* established — the escape hatch when rclone's listings
  /// are lost/corrupt and every normal run would otherwise fail forever. A
  /// successful non-dry re-resync leaves `baselineEstablished` true.
  Future<void> _run(
    BuildContext context,
    WidgetRef ref, {
    bool reestablish = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    // Grab the container up front so supervising the run to a history record
    // outlives this dialog: a WidgetRef would tear the watcher down when the
    // tasks dialog closes — the same widget-lifecycle trap that can silently
    // drop the bisync baseline flip (phase-3 plan §3).
    final container = ProviderScope.containerOf(context, listen: false);

    // One run per task (TaskRunGate): a task the scheduler, an earlier click or
    // a background run is already running gets no second copy beside it, which
    // would race the first on the same destination. Claimed through the
    // container, not the WidgetRef, for the same lifetime reason as above.
    final gate = container.read(taskRunGateProvider.notifier);
    final claim = await gate.tryClaim(task.id);
    if (claim != TaskClaim.claimed) {
      messenger.showSnackBar(
        SnackBar(content: Text(alreadyRunningMessage(task.name, claim))),
      );
      return;
    }
    // The claim awaited; the baseline dialog below needs a live context.
    if (!context.mounted) {
      gate.release(task.id);
      return;
    }

    // Not what is stored: the raw task editor can set a backup's mode to sync,
    // and a task called "Back up Documents" must not delete anything.
    final effectiveOptions = optionsToRun(task);

    // Read from the EFFECTIVE options, not the stored ones: a backup forced back
    // to copy has no baseline to establish, so it must not take the bisync path
    // on the strength of a mode it is not going to run in.
    final again = needsFirstSyncAgain(
      effectiveOptions,
      task.srcFs,
      task.dstFs,
      container.read(fileTimesProvider),
    );
    final needsBaseline =
        effectiveOptions.mode == TransferMode.bisync &&
        (!effectiveOptions.baselineEstablished || again);

    try {
      final dry = await askTwoWayOff(
        context,
        container.read(engineControllerProvider).client,
        effectiveOptions,
      );
      if (!context.mounted || dry == false) {
        gate.release(task.id);
        return;
      }
      if (dry == true) {
        if (needsBaseline || reestablish) {
          await startBaselineRun(
            container,
            task,
            resyncMode: again ? 'newer' : task.options.resyncMode,
            dryRun: true,
          );
        } else {
          await startClaimedTask(
            container.read,
            task,
            effectiveOptions.copyWith(dryRun: true),
          );
        }
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Trying "${displayName(task.name)}"; nothing is changed',
            ),
          ),
        );
      } else if (!needsBaseline && !reestablish) {
        await startClaimedTask(container.read, task, effectiveOptions);
        messenger.showSnackBar(
          SnackBar(content: Text('Started "${displayName(task.name)}"')),
        );
      } else {
        final choice = await showBaselineDialog(
          context,
          task,
          again: again,
          keeps: comparesSizeOnly(task, ref.read(fileTimesProvider)),
        );
        if (choice == null || !context.mounted) {
          gate.release(task.id);
          return;
        }
        await startBaselineRun(
          container,
          task,
          resyncMode: choice.resyncMode,
          dryRun: choice.dryRun,
        );
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              choice.dryRun
                  ? 'Trying the first sync of "${displayName(task.name)}"; nothing is changed'
                  : 'First sync of "${displayName(task.name)}" started…',
            ),
          ),
        );
      }
    } catch (_) {
      gate.release(task.id);
      rethrow;
    }
  }

  /// The last-run outcome line: a status glyph + relative time (red "· failed"
  /// on a failure), wrapped in a tooltip listing the most recent runs.
  Widget _lastOutcome(AircloneColors c, TaskRunRecord last) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Tooltip(
      message: _historyTooltip(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            last.ok ? Icons.check_circle_outline : Icons.error_outline,
            size: 12,
            color: last.ok ? c.success : c.error,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              'last ran ${_lastRanLabel(last.at)}${last.ok ? '' : ' · failed'}',
              style: TextStyle(
                color: last.ok ? c.textFaint : c.error,
                fontSize: 11,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );

  /// A compact multi-line summary of the last few runs for the outcome tooltip
  /// (✓/✗ · when · how long · error text on failures).
  String _historyTooltip() => [
    for (final r in task.history.take(5))
      [
        r.ok ? '✓' : '✗',
        _lastRanLabel(r.at),
        if (r.duration > Duration.zero) _fmtRunDuration(r.duration),
        if (r.error != null) r.error!,
        if (r.notice != null && !(r.error?.contains(r.notice!) ?? false))
          r.notice!,
      ].join(' · '),
  ].join('\n');
}

/// The one-time two-way baseline confirm. Shows which concrete location is
/// Path1 vs Path2 (and that Path1/active wins by default), a resync-mode
/// choice, and a Dry-run-first option. Returns null on cancel.
Future<({String resyncMode, bool dryRun})?> showBaselineDialog(
  BuildContext context,
  TransferTask task, {
  bool again = false,
  bool keeps = false,
}) {
  var mode = again ? 'newer' : task.options.resyncMode;
  return showDialog<({String resyncMode, bool dryRun})>(
    context: context,
    builder: (dctx) {
      final c = AircloneTheme.of(dctx);
      return StatefulBuilder(
        builder: (dctx, setState) => AlertDialog(
          scrollable: true,
          backgroundColor: c.surfaceRaised,
          title: Text(
            again || keeps ? 'First sync again' : 'First two-way sync',
          ),
          content: DialogBody(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final said in [
                  if (again)
                    'An update changed how this phone compares files, so '
                        'both sides have to be matched once more.'
                  else
                    'This makes both sides the same. A file that is only on '
                        'one side is copied to the other. Nothing is deleted.',
                  if (again)
                    'A file you deleted on one side since the last sync '
                        'comes back.',
                  if (again || keeps)
                    'A file that gets replaced is not lost. It is moved into '
                        'a folder named "$kKeptFolder …" on the same side. '
                        'Look there afterwards: a file can look newer and '
                        'still be the older one.'
                  else
                    'Where a file differs, the one you choose below replaces '
                        'the other. This cannot be undone.',
                ]) ...[
                  Text(
                    said,
                    style: TextStyle(color: c.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: Space.x2),
                ],
                if (again || keeps) _DifferingFiles(task),
                const SizedBox(height: Space.x3),
                Text(
                  'Where a file differs, keep:',
                  style: TextStyle(color: c.text, fontSize: 12),
                ),
                const SizedBox(height: Space.x1),
                DropdownButton<String>(
                  value: mode,
                  isExpanded: true,
                  // As high as its lines: large text needs more than one.
                  itemHeight: null,
                  dropdownColor: c.surfaceRaised,
                  items: [
                    const DropdownMenuItem(
                      value: 'newer',
                      child: Text('The newer one'),
                    ),
                    const DropdownMenuItem(
                      value: 'older',
                      child: Text('The older one'),
                    ),
                    DropdownMenuItem(
                      value: 'path1',
                      child: Text('The one on ${task.srcLabel}'),
                    ),
                    DropdownMenuItem(
                      value: 'path2',
                      child: Text('The one on ${task.dstLabel}'),
                    ),
                  ],
                  onChanged: (v) => setState(() => mode = v ?? mode),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dctx).pop(),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(dctx).pop((resyncMode: mode, dryRun: true)),
              child: const Text('Dry run first'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dctx).pop((resyncMode: mode, dryRun: false)),
              child: const Text('Start first sync'),
            ),
          ],
        ),
      );
    },
  );
}

/// How far the two sides of [task] are apart, so far as that can be said
/// without moving anything.
class _DifferingFiles extends ConsumerStatefulWidget {
  const _DifferingFiles(this.task);
  final TransferTask task;

  @override
  ConsumerState<_DifferingFiles> createState() => _DifferingFilesState();
}

class _DifferingFilesState extends ConsumerState<_DifferingFiles> {
  late final Future<String> _said = _count();

  Future<String> _count() async {
    const unknown = 'The two sides could not be compared just now.';
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return unknown;
    final task = widget.task;
    try {
      final r = await client.rpc('operations/check', {
        'srcFs': task.srcFs,
        'dstFs': task.dstFs,
        'differ': true,
        'missingOnSrc': true,
        'missingOnDst': true,
        '_filter': task.options.keptFolders.fold<Object?>(
          filterBlock(task.options),
          filterLeavingOut,
        ),
      });
      int many(String key) => switch (r[key]) {
        final List<Object?> l => l.length,
        _ => 0,
      };
      String files(int n) => n == 1 ? '1 file is' : '$n files are';
      final differ = many('differ');
      final said = [
        if (differ > 0) '${files(differ)} different on the two sides.',
        for (final (n, side) in [
          (many('missingOnDst'), task.srcLabel),
          (many('missingOnSrc'), task.dstLabel),
        ])
          if (n > 0) '${files(n)} only on $side and will be copied across.',
      ];
      return said.isEmpty
          ? 'Right now both sides hold the same files.'
          : 'Right now: ${said.join(' ')}';
    } catch (_) {
      return unknown;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _said,
    builder: (context, said) => Text(
      said.data ?? 'Comparing the two sides…',
      style: TextStyle(
        color: AircloneTheme.of(context).textMuted,
        fontSize: 12,
      ),
    ),
  );
}

/// "due now" or "next today 18:00" for a scheduled task's status line.
String _nextLabel(TransferTask task) {
  final s = task.schedule!;
  final now = DateTime.now();
  if (isDue(s, now: now, lastRun: task.lastRun)) return 'due now';
  return 'next ${_fmtNext(nextRun(s, from: now, lastRun: task.lastRun))}';
}

/// "just now" / "5 min ago" / "2 h ago" / "3 d ago" / "never" for a task's
/// persisted [lastRun] on the schedule status line.
String _lastRanLabel(DateTime? lastRun) {
  if (lastRun == null) return 'never';
  final d = DateTime.now().difference(lastRun);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

/// "1.2s" / "3m 05s" / "1h 04m" for a run's wall-clock [Duration] in the
/// history tooltip.
String _fmtRunDuration(Duration d) {
  if (d.inSeconds < 60) {
    return '${(d.inMilliseconds / 1000).toStringAsFixed(1)}s';
  }
  if (d.inMinutes < 60) {
    return '${d.inMinutes}m ${(d.inSeconds % 60).toString().padLeft(2, '0')}s';
  }
  return '${d.inHours}h ${(d.inMinutes % 60).toString().padLeft(2, '0')}m';
}

String _fmtNext(DateTime dt) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(dt.year, dt.month, dt.day);
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final diff = day.difference(today).inDays;
  if (diff == 0) return 'today $hh:$mm';
  if (diff == 1) return 'tomorrow $hh:$mm';
  const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${wd[(dt.weekday - 1) % 7]} $hh:$mm';
}

/// Opens the per-task schedule editor.
Future<void> showScheduleDialog(
  BuildContext context,
  WidgetRef ref,
  TransferTask task,
) => showDialog(
  context: context,
  builder: (_) => _ScheduleDialog(task: task),
);

const _intervalPresets = <(int, String)>[
  (15, '15 minutes'),
  (30, '30 minutes'),
  (60, 'hour'),
  (120, '2 hours'),
  (360, '6 hours'),
  (720, '12 hours'),
  (1440, '24 hours'),
];

class _ScheduleDialog extends ConsumerStatefulWidget {
  const _ScheduleDialog({required this.task});
  final TransferTask task;

  @override
  ConsumerState<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends ConsumerState<_ScheduleDialog> {
  late bool _on;
  late ScheduleKind _kind;
  late int _interval;
  late int _hour;
  late int _minute;
  late Set<int> _weekdays;

  /// The delete cap this task will run under, for a one-way Sync only. Seeded
  /// from the task if it already has one and from [kDefaultScheduledDeleteCap]
  /// if it does not, so turning a schedule on shows the number rather than
  /// applying it invisibly at run time.
  ///
  /// There is deliberately no "no cap" here. A repeating Sync gets a cap when
  /// it runs whatever this dialog saves ([withScheduledDeleteCap]), so offering
  /// to clear it would be offering something the scheduler does not honour.
  late final TextEditingController _cap;

  /// Whether the cap field applies at all. Copy and Move never delete at the
  /// destination; a two-way sync caps by PERCENT, a different setting on a
  /// different screen.
  bool get _capApplies => widget.task.options.mode == TransferMode.sync;

  /// The cap as saved: whatever parses, floored at 0. An unparseable or empty
  /// field falls back to the default rather than to "unlimited".
  int get _capValue {
    final n = int.tryParse(_cap.text.trim());
    if (n == null || n < 0) return kDefaultScheduledDeleteCap;
    return n;
  }

  /// Windows-only: also register this schedule as an OS Scheduled Task so it runs
  /// while Airclone is closed. Task Scheduler itself is the source of truth (we
  /// persist nothing on the model), so the box is seeded from an [isRegistered]
  /// probe on open.
  late bool _runWhileClosed;

  /// A short `schtasks` failure surfaced under the checkbox (never crashes the
  /// dialog); null while healthy.
  String? _osError;

  /// Set when "run while closed" is ticked on an ENCRYPTED config whose password
  /// isn't available for an unattended unlock (empty vault): a background run
  /// would fail exit-2 every fire with no history trace, so we block Save and
  /// point the user at "Remember config password". Null when not blocked.
  String? _bgPasswordError;

  /// True while a register/unregister is in flight — disables Save so a slow
  /// `schtasks` can't be double-submitted.
  bool _osBusy = false;

  /// Whether OS-level background scheduling is offered here.
  ///
  /// Delegates to [canRunWhileClosed] rather than testing the platform inline:
  /// when launchd and systemd-user land, they land in one place instead of in
  /// every surface that had its own opinion.
  bool get _canOsSchedule => canRunWhileClosed;

  @override
  void initState() {
    super.initState();
    final s = widget.task.schedule;
    _on = s != null;
    _kind = s?.kind ?? ScheduleKind.interval;
    _interval = s?.intervalMinutes ?? 360;
    _hour = s?.hour ?? 9;
    _minute = s?.minute ?? 0;
    _weekdays = {...?s?.weekdays};
    if (_weekdays.isEmpty) _weekdays = {DateTime.now().weekday};
    _cap = TextEditingController(
      text: (widget.task.options.maxDeleteFiles ?? kDefaultScheduledDeleteCap)
          .toString(),
    );
    // Read from the model rather than probed from Task Scheduler. Under the
    // hybrid an interval schedule has no entry of its own to ask about, so the
    // intent lives on the task - which also removes the open-time `schtasks
    // /Query` spawn and the Save-disabled-while-probing state it needed.
    _runWhileClosed = widget.task.runWhileClosed;
  }

  @override
  void dispose() {
    _cap.dispose();
    super.dispose();
  }

  /// Whether enabling "run while closed" right now would produce a background
  /// task that can never unlock the config unattended: the config is encrypted
  /// but the OS vault holds no password. In a running GUI a non-null cache
  /// passphrase is set ONLY by a successful encrypted unlock
  /// ([EngineController._startWith]), so it doubles as the "config is encrypted"
  /// signal here without a fresh rclone probe; combined with an empty vault it
  /// means every scheduled fire would exit 2 with no history entry.
  Future<bool> _backgroundUnlockBlocked() async {
    final encrypted = ref.read(cachePassphraseProvider) != null;
    if (!encrypted) return false;
    final stored = await ref.read(configPasswordVaultProvider).read();
    return stored == null || stored.isEmpty;
  }

  /// Re-checks the encrypted-config/empty-vault gate and surfaces (or clears)
  /// the inline block. Returns whether a background run is blocked. Kept off the
  /// toggle's synchronous path since the vault read is async.
  Future<bool> _refreshBgPasswordGate() async {
    final blocked = await _backgroundUnlockBlocked();
    if (!mounted) return blocked;
    setState(() {
      _bgPasswordError = (_runWhileClosed && blocked)
          ? 'This config is encrypted and no password is stored, so a '
                'background run could never unlock it. Enable "Remember config '
                'password" in Settings first.'
          : null;
    });
    return blocked;
  }

  Future<void> _save() async {
    final notifier = ref.read(tasksProvider.notifier);
    final TransferTask updated;
    if (!_on) {
      updated = widget.task.copyWith(schedule: null);
    } else {
      updated = widget.task.copyWith(
        schedule: TaskSchedule(
          kind: _kind,
          intervalMinutes: _interval,
          hour: _hour,
          minute: _minute,
          weekdays: _kind == ScheduleKind.weekly
              ? (_weekdays.toList()..sort())
              : const [],
        ),
        // Persist the cap the dialog showed, so the task carries the number the
        // user saw rather than acquiring one silently on its first run.
        options: _capApplies
            ? widget.task.options.copyWith(maxDeleteFiles: _capValue)
            : widget.task.options,
        runWhileClosed: _canOsSchedule && _runWhileClosed,
        // Reset the clock so a slot already past today doesn't fire instantly.
        lastRun: DateTime.now(),
      );
    }
    // Refuse a background task for an encrypted config with no stored password:
    // every fire would exit 2 unattended with no history entry. Block Save and
    // point the user at "Remember config password".
    if (updated.runWhileClosed && _on) {
      if (await _refreshBgPasswordGate()) return;
    }

    // The model is committed FIRST now, which is a reversal, and the reason is
    // the hybrid: reconciling reads the whole task list, so this task's new
    // state has to be in that list to be acted on. The old code registered one
    // task and could do it before saving; a reconcile cannot.
    //
    // Committing first is safe in a way it would not have been before, because
    // reconcile is idempotent and runs again at launch: the worst case is a
    // registration that lags the model until then, rather than a schedule the
    // user cannot see running behind a stale entry.
    notifier.update(updated);

    if (_canOsSchedule) {
      setState(() {
        _osBusy = true;
        _osError = null;
      });
      // `refresh` because the definition may have changed under an unchanged
      // name — a daily schedule moved from 09:00 to 10:00 registers no new
      // entry, so nothing else would rewrite it.
      await reconcileRegistrations(
        notifier: notifier,
        readTasks: () => ref.read(tasksProvider),
        os: ref.read(windowsTaskSchedulerProvider),
        pollMinutes: ref.read(pollCadenceProvider),
        refresh: {updated.id},
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hour, minute: _minute),
    );
    if (picked != null) {
      setState(() {
        _hour = picked.hour;
        _minute = picked.minute;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final intervals = {
      for (final (m, _) in _intervalPresets) m,
      _interval,
    }.toList()..sort();
    final time =
        '${_hour.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')}';
    return AlertDialog(
      backgroundColor: c.surfaceRaised,
      title: Text('Schedule "${displayName(widget.task.name)}"'),
      content: DialogBody(
        width: 400,
        // Scrollable because this dialog grows: weekly adds a chip row, Windows
        // adds the background-run block, a Sync adds the delete cap. On a short
        // window that is taller than the dialog gets, and an unscrollable Column
        // clips the buttons rather than the content.
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Run automatically on a schedule'),
                value: _on,
                onChanged: (v) => setState(() => _on = v),
              ),
              if (_on) ...[
                const SizedBox(height: Space.x2),
                Wrap(
                  spacing: Space.x2,
                  children: [
                    for (final k in ScheduleKind.values)
                      ChoiceChip(
                        label: Text(switch (k) {
                          ScheduleKind.interval => 'Interval',
                          ScheduleKind.daily => 'Daily',
                          ScheduleKind.weekly => 'Weekly',
                        }),
                        selected: _kind == k,
                        onSelected: (_) => setState(() => _kind = k),
                      ),
                  ],
                ),
                const SizedBox(height: Space.x3),
                if (_kind == ScheduleKind.interval)
                  Row(
                    children: [
                      Text('Every', style: TextStyle(color: c.textMuted)),
                      const SizedBox(width: Space.x3),
                      DropdownButton<int>(
                        value: _interval,
                        dropdownColor: c.surfaceRaised,
                        borderRadius: BorderRadius.circular(Radii.md),
                        items: [
                          for (final m in intervals)
                            DropdownMenuItem(
                              value: m,
                              child: Text(
                                _intervalPresets
                                        .where((p) => p.$1 == m)
                                        .map((p) => p.$2)
                                        .firstOrNull ??
                                    '$m minutes',
                              ),
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _interval = v ?? _interval),
                      ),
                    ],
                  )
                else ...[
                  if (_kind == ScheduleKind.weekly) ...[
                    Text('On days', style: TextStyle(color: c.textMuted)),
                    const SizedBox(height: Space.x2),
                    Wrap(
                      spacing: Space.x1,
                      children: [
                        for (var d = 1; d <= 7; d++)
                          FilterChip(
                            label: Text(
                              const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][d - 1],
                            ),
                            selected: _weekdays.contains(d),
                            onSelected: (sel) => setState(() {
                              sel ? _weekdays.add(d) : _weekdays.remove(d);
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: Space.x3),
                  ],
                  Row(
                    children: [
                      Text('At', style: TextStyle(color: c.textMuted)),
                      const SizedBox(width: Space.x3),
                      OutlinedButton.icon(
                        onPressed: _pickTime,
                        icon: const Icon(Icons.schedule, size: 16),
                        label: Text(time),
                      ),
                    ],
                  ),
                ],
                if (_capApplies) ...[
                  const SizedBox(height: Space.x3),
                  Divider(height: 1, color: c.border),
                  const SizedBox(height: Space.x3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          'Stop if a run would delete more than',
                          style: TextStyle(color: c.textMuted),
                        ),
                      ),
                      const SizedBox(width: Space.x2),
                      SizedBox(
                        width: 76,
                        child: TextField(
                          controller: _cap,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.end,
                          style: TextStyle(color: c.text, fontSize: 13),
                          decoration: InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(Radii.md),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.x2),
                      Text('files', style: TextStyle(color: c.textMuted)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sync deletes anything the source no longer has. If the '
                    'source is ever missing or empty, that is the whole '
                    'destination — this stops the run instead, and pauses '
                    'scheduling until you have looked.',
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                ],
                // Windows only: opt into an OS Scheduled Task so the run fires even
                // with Airclone closed. Only meaningful when a schedule is set, so
                // it lives inside the `_on` block.
                if (_canOsSchedule) ...[
                  const SizedBox(height: Space.x2),
                  Divider(height: 1, color: c.border),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Also run while Airclone is closed'),
                    subtitle: Text(
                      // Windows registers a Scheduled Task; Android is woken by
                      // WorkManager and has no "PC". This line was the Windows
                      // sentence on every platform, so an Android user read
                      // about a Windows Scheduled Task — directly above the
                      // correct Android explanation.
                      backgroundRegistrationBlurb(HostPlatform.operatingSystem),
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                    value: _runWhileClosed,
                    onChanged: (v) {
                      setState(() {
                        _runWhileClosed = v ?? false;
                        if (!_runWhileClosed) _bgPasswordError = null;
                      });
                      // Ticking ON: verify an encrypted config actually has a
                      // stored password for the unattended unlock (async vault
                      // read), and surface an inline block if not.
                      if (_runWhileClosed) unawaited(_refreshBgPasswordGate());
                    },
                  ),
                  if (_runWhileClosed &&
                      widget.task.options.mode == TransferMode.bisync &&
                      (!widget.task.options.baselineEstablished ||
                          needsFirstSyncAgain(
                            widget.task.options,
                            widget.task.srcFs,
                            widget.task.dstFs,
                            ref.watch(fileTimesProvider),
                          )))
                    Padding(
                      padding: const EdgeInsets.only(left: Space.x1),
                      child: Text(
                        'Needs first run — it will not run until you have run '
                        'it once from this list.',
                        style: TextStyle(color: c.warning, fontSize: 11),
                      ),
                    ),
                  if (_bgPasswordError != null)
                    Padding(
                      padding: const EdgeInsets.only(left: Space.x1),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 13,
                            color: c.warning,
                          ),
                          const SizedBox(width: Space.x2),
                          Expanded(
                            child: Text(
                              _bgPasswordError!,
                              style: TextStyle(color: c.warning, fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_osError != null)
                    Padding(
                      padding: const EdgeInsets.only(left: Space.x1),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.error_outline, size: 13, color: c.error),
                          const SizedBox(width: Space.x2),
                          Expanded(
                            child: Text(
                              'Could not register the background task: $_osError',
                              style: TextStyle(color: c.error, fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
              const SizedBox(height: Space.x3),
              // Base-case caveat — suppressed once an OS Scheduled Task is opted in
              // above, where the closed-app behaviour no longer applies.
              // Which of the three runners owns this schedule, named so it can
              // be checked. "It runs in the background" is not something a user
              // can act on when it stops.
              Text(
                _on
                    ? registrationExplanation(
                        schedule: TaskSchedule(
                          kind: _kind,
                          intervalMinutes: _interval,
                          hour: _hour,
                          minute: _minute,
                          weekdays: _kind == ScheduleKind.weekly
                              ? (_weekdays.toList()..sort())
                              : const [],
                        ),
                        operatingSystem: HostPlatform.operatingSystem,
                        runWhileClosed: _canOsSchedule && _runWhileClosed,
                        pollMinutes: ref.watch(pollCadenceProvider),
                        taskName: widget.task.name,
                        taskFolder: ref
                            .watch(windowsTaskSchedulerProvider)
                            .folder,
                      )
                    : schedulingSummary,
                style: TextStyle(color: c.textFaint, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // Disabled while the registration probe is still resolving (so a fast
          // Save can't unregister on the stale default), while a schtasks call
          // is in flight, or with a weekly schedule and no weekday chosen.
          onPressed:
              (_osBusy ||
                  (_on && _kind == ScheduleKind.weekly && _weekdays.isEmpty))
              ? null
              : () => _save(),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

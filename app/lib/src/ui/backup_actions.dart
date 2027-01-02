import 'package:flutter/material.dart';
import '../state/display_name.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/backup_prune.dart';
import '../state/backup_restore.dart';
import '../state/backup_retention.dart';
import '../state/browser_controller.dart';
import '../state/remotes_provider.dart';
import '../state/tasks_controller.dart';
import 'commands/command.dart';
import 'commands/file_actions.dart' show openInOtherPane;
import 'commands/split_commands.dart';
import 'dialog_body.dart';
import 'format.dart';
import 'size_total.dart';
import 'theme/tokens.dart';

/// Opens a backup's destination on the other side, ready to copy out of. The
/// window is split for it.
///
/// This IS the restore. A backup destination is an ordinary remote folder, so
/// pointing the browser at it and letting the user copy back is a restore that
/// inherits the conflict preflight, the transfer options, the job list and the
/// progress UI — instead of a parallel implementation that would have to grow
/// each of those again, later and worse.
///
/// Returns a message to show, or null on success. The caller owns the SnackBar
/// because it has the messenger; this function owns the decisions.
Future<String?> openBackupForRestore(WidgetRef ref, TransferTask task) async {
  if (!canRestoreFrom(task)) {
    return 'Only backups can be restored from.';
  }
  final split = splitFs(task.dstFs);
  if (split == null) return 'That backup has no usable destination.';

  final remotes = await ref.read(remotesProvider.future);
  final remote = restoreRemoteFor(task, remotes);
  if (remote == null) {
    // Naming the remote is the useful half: "gdrive is gone" tells the user
    // what to reconnect, where "could not open backup" tells them nothing.
    return 'The remote "${displayName(split.remoteName)}" no longer exists, '
        'so this backup cannot be opened.';
  }

  final active = ref.read(activePaneProvider);
  if (!ref.context.mounted) return null;
  if (splitFor(CommandScope(ref.context, ref)) case final why?) {
    return 'The backup opens on a second side. $why.';
  }

  // The OTHER side, deliberately: restoring is copying from the backup into
  // wherever the user already is, and putting the backup where they were
  // standing would take away the destination.
  await openInOtherPane(ref, active, remote, split.path);
  return null;
}

/// Shows what a version cleanup would delete, and deletes it only if asked.
///
/// The dialog is the dry run. [BackupPruner.prune] defaults to reporting rather
/// than deleting, so the list a user is looking at was produced by exactly the
/// code that will act on it — not by a separate preview that could disagree.
Future<void> showVersionCleanup(
  BuildContext context,
  WidgetRef ref,
  TransferTask task,
) async {
  final days = ref.read(backupRetentionProvider);
  final pruner = ref.read(backupPrunerProvider);

  // Dry run first, always.
  final preview = await pruner.prune(fs: task.dstFs, retentionDays: days);
  if (!context.mounted) return;

  // The files with no time in their name are taken only where this is ticked,
  // and it is off every time.
  var withUnstamped = false;
  final unstamped = [
    for (final f in preview.all)
      if (replacedAt(f.name) == null) f,
  ];
  var picked = pickVersions(preview.all);

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dctx) => StatefulBuilder(
      builder: (dctx, setState) {
        final c = AircloneTheme.of(dctx);
        final n = picked.candidates.length;
        final more = picked.total - n;
        final size = SizeTotal.ofFiles(picked.candidates).label;
        return AlertDialog(
          backgroundColor: c.surfaceRaised,
          title: const Text('Clean up old versions'),
          content: DialogBody(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (preview.error != null)
                    Text(
                      'Could not read the backup folder, so nothing will be '
                      'deleted.\n\n${preview.error}',
                      style: TextStyle(color: c.error, fontSize: 12),
                    )
                  else if (n == 0)
                    Text(
                      unstamped.isEmpty
                          ? 'Nothing to clean up. Versions are kept for $days '
                                'days.'
                          : 'No version with a date in its name is older than '
                                '$days days.',
                      style: TextStyle(color: c.textMuted, fontSize: 12),
                    )
                  else ...[
                    Text(
                      more == 0
                          ? 'Delete $n old version${n == 1 ? '' : 's'} '
                                '${size == null ? '' : '($size) '}'
                                'kept from more than $days days ago?'
                          : 'There are ${groupedNumber(picked.total)} old '
                                'versions from more than $days days ago. This '
                                'time the ${groupedNumber(n)} oldest '
                                '${size == null ? '' : '($size) '}are deleted. '
                                'Run it again for the other '
                                '${groupedNumber(more)}.',
                      style: TextStyle(color: c.text, fontSize: 13),
                    ),
                    const SizedBox(height: Space.x2),
                    Text(
                      'Current files are never touched, and neither is a version '
                      'whose current file no longer exists — that one is the last '
                      'copy left.',
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                    const SizedBox(height: Space.x3),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 180),
                      decoration: BoxDecoration(
                        color: c.surfaceSunken,
                        borderRadius: BorderRadius.circular(Radii.md),
                        border: Border.all(color: c.border),
                      ),
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(Space.x2),
                        children: [
                          for (final v in picked.candidates)
                            Text(
                              displayName(v.path),
                              style: TextStyle(
                                color: c.textMuted,
                                fontSize: 11,
                                fontFamily: 'monospace',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (preview.error == null && unstamped.isNotEmpty) ...[
                    const SizedBox(height: Space.x3),
                    Text(
                      unstamped.length == 1
                          ? '1 file without a date in the name may be a copy '
                                'kept by an older Airclone, or a file of your '
                                'own.'
                          : '${groupedNumber(unstamped.length)} files without a '
                                'date in the name may be copies kept by an older '
                                'Airclone, or files of your own.',
                      style: TextStyle(color: c.warning, fontSize: 12),
                    ),
                    CheckboxListTile(
                      value: withUnstamped,
                      onChanged: (v) => setState(() {
                        withUnstamped = v ?? false;
                        picked = pickVersions(
                          preview.all,
                          includeUnstamped: withUnstamped,
                        );
                      }),
                      title: Text(
                        'Delete these too',
                        style: TextStyle(color: c.text, fontSize: 13),
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 100),
                      child: SingleChildScrollView(
                        child: Text(
                          [
                            for (final v in unstamped) displayName(v.path),
                          ].join('\n'),
                          style: TextStyle(
                            color: c.textMuted,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dctx).pop(false),
              child: Text(n == 0 || preview.error != null ? 'Close' : 'Cancel'),
            ),
            if (n > 0 && preview.error == null)
              FilledButton(
                onPressed: () => Navigator.of(dctx).pop(true),
                child: Text(
                  more == 0 ? 'Delete them' : 'Delete ${groupedNumber(n)}',
                ),
              ),
          ],
        );
      },
    ),
  );

  if (confirmed != true || !context.mounted) return;

  final done = await showDialog<PruneResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Deleting(
      of: picked.candidates.length,
      run: (stopped, onDeleted) => pruner.prune(
        fs: task.dstFs,
        retentionDays: days,
        dryRun: false,
        includeUnstamped: withUnstamped,
        stopped: stopped,
        onDeleted: onDeleted,
      ),
    ),
  );
  if (done == null || !context.mounted) return;
  final freed = SizeTotal.ofFiles(
    done.candidates.take(done.deleted).toList(),
  ).label;
  final left = done.total - done.deleted;
  final versions =
      '${groupedNumber(done.deleted)} old version'
      '${done.deleted == 1 ? '' : 's'}';
  final rest = left == 0
      ? ''
      : ' ${groupedNumber(left)} ${left == 1 ? 'is' : 'are'} left: run it '
            'again.';
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        done.error != null
            ? 'Deleted ${done.deleted} before stopping: ${done.error}'
            : '${done.stopped ? 'Stopped. ' : ''}Deleted $versions'
                  '${freed == null ? '' : ', freeing $freed'}.$rest',
      ),
    ),
  );
}

/// Runs the deleting with a count and a Stop, and closes with what it did.
class _Deleting extends StatefulWidget {
  const _Deleting({required this.of, required this.run});

  final int of;
  final Future<PruneResult> Function(
    bool Function() stopped,
    void Function(int) onDeleted,
  )
  run;

  @override
  State<_Deleting> createState() => _DeletingState();
}

class _DeletingState extends State<_Deleting> {
  int _deleted = 0;
  bool _stop = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final done = await widget.run(() => _stop, (n) {
      if (mounted) setState(() => _deleted = n);
    });
    if (mounted) Navigator.of(context).pop(done);
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: c.surfaceRaised,
        title: const Text('Deleting old versions'),
        content: Text(
          '${groupedNumber(_deleted)} of ${groupedNumber(widget.of)}',
          style: TextStyle(color: c.text, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: _stop ? null : () => setState(() => _stop = true),
            child: Text(_stop ? 'Stopping…' : 'Stop'),
          ),
        ],
      ),
    );
  }
}

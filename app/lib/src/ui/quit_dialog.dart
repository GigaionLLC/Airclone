import 'package:flutter/material.dart';

import '../state/quit_guard.dart';
import 'close_with_mounts_dialog.dart';
import 'escape_cancels.dart';

/// "2 transfers are running and 1 is waiting."
String quitTransfersLine(QuitCost cost) {
  String are(int n) => n == 1 ? 'is' : 'are';
  String count(int n) => '$n transfer${n == 1 ? '' : 's'}';
  final r = cost.running, w = cost.waiting;
  if (r == 0) return '${count(w)} ${are(w)} waiting to start.';
  if (w == 0) return '${count(r)} ${are(r)} running.';
  return '${count(r)} ${are(r)} running and $w ${are(w)} waiting.';
}

/// What a quit can leave at the destination. Not every remote does: many write
/// under another name first, or show a file only once it is whole. Airclone does
/// not remove it, because it cannot tell which it is.
const kUnfinishedWarning =
    'A file that is being sent right now can be left at the destination '
    'unfinished, under its normal name. Check there before you rely on it. '
    'The original is not changed.';

/// Asks before a quit that would stop transfers. With drives mounted as well,
/// this one question covers both, so a quit never asks twice.
///
/// Returns true to quit. "Keep running" has the focus, so Enter is the safe
/// answer, and a dismissed dialog keeps the app open.
Future<bool> confirmQuitWithTransfers(
  BuildContext context,
  QuitCost cost,
) async {
  final line = quitTransfersLine(cost);
  final one = cost.running + cost.waiting == 1;
  final answer = await showDialog<bool>(
    context: context,
    // Like the mounts question: a stray click must not decide this.
    barrierDismissible: false,
    builder: (dctx) => EscapeCancels(
      child: AlertDialog(
        title: Text(
          cost.running > 0
              ? 'Quit while transfers are running?'
              : 'Quit with transfers waiting?',
        ),
        content: Text(
          [
            one
                ? '$line Quitting stops it, and it will not carry on by itself '
                      'next time.'
                : '$line Quitting stops them, and they will not carry on by '
                      'themselves next time.',
            if (cost.writing > 0) kUnfinishedWarning,
            if (cost.mounts.isNotEmpty) mountsWarning(cost.mounts),
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx, true),
            child: const Text('Quit anyway'),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dctx, false),
            child: const Text('Keep running'),
          ),
        ],
      ),
    ),
  );
  return answer ?? false;
}

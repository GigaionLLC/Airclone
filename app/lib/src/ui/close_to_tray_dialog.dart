import 'package:flutter/material.dart';

import 'close_with_mounts_dialog.dart';
import 'escape_cancels.dart';
import 'quit_dialog.dart' show kUnfinishedWarning;

/// The answer to "keep running in the tray?" (#54).
enum CloseToTrayAnswer {
  /// Hide the window and keep going; remember it.
  keepRunning,

  /// Quit as before; remember it.
  quit,

  /// Dismissed: neither close nor remember anything.
  cancel,
}

/// Asked once, the first time the window is closed while transfers are
/// running and the user has never chosen what closing should do. The answer
/// is saved (Settings > Tray changes it later), so this never shows again.
///
/// [activity] is a whole sentence saying what is going on.
///
/// [mounts] are the drives a quit would disconnect. They are named here because
/// "Quit Airclone" is then the whole answer: nothing asks again after it.
///
/// The same goes for [sending]: a file is on its way, and a quit can leave it
/// behind unfinished.
///
/// Lives apart from `app.dart` so it can be widget-tested without the whole
/// application.
Future<CloseToTrayAnswer> askCloseToTray(
  BuildContext context, {
  required String activity,
  List<String> mounts = const [],
  bool sending = false,
}) async {
  final answer = await showDialog<CloseToTrayAnswer>(
    context: context,
    barrierDismissible: false,
    builder: (dctx) => EscapeCancels(
      child: AlertDialog(
        title: const Text('Keep Airclone running in the tray?'),
        content: Text(
          '$activity Airclone can keep working in the tray when you close the '
          'window: transfers, mounted drives and scheduled tasks carry on, and '
          'you quit from the tray icon. Or it can quit now, which stops them.\n\n'
          '${sending ? 'If you quit: $kUnfinishedWarning\n\n' : ''}'
          '${mounts.isEmpty ? '' : '${mountsWarning(mounts)}\n\n'}'
          'You can change this later in Settings > Tray.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dctx, CloseToTrayAnswer.cancel),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dctx, CloseToTrayAnswer.quit),
            child: const Text('Quit Airclone'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dctx, CloseToTrayAnswer.keepRunning),
            child: const Text('Keep running in the tray'),
          ),
        ],
      ),
    ),
  );
  return answer ?? CloseToTrayAnswer.cancel;
}

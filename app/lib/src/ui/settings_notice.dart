import 'package:flutter/material.dart';

import '../state/settings_file.dart';
import 'escape_cancels.dart';
import 'theme/tokens.dart';

/// Tells the user that Airclone started without their settings, and where the
/// file is. Completes when they have closed it, or at once with nothing to tell.
Future<void> showSettingsNotice(
  BuildContext context,
  SettingsStart start,
) async {
  final trouble = start.trouble;
  if (trouble == null) return;
  const untouched =
      'Your files, and the cloud connections rclone has saved, were not '
      'changed.';
  final (title, text) = switch (trouble) {
    SettingsTrouble.setAside => (
      'Airclone started with default settings',
      'The file with your settings was damaged and could not be read. Your '
          'scheduled tasks, favorites and other choices were in it, so please '
          'set them up again. $untouched\n\nThe damaged file is kept here:',
    ),
    SettingsTrouble.damaged => (
      'Your settings file is damaged',
      'Airclone started with default settings, but could not move the damaged '
          'file out of the way. Your scheduled tasks do not run, and changes '
          'to the settings are lost when you quit. $untouched\n\nTo start '
          'afresh, quit Airclone and rename this file:',
    ),
    SettingsTrouble.unreadable => (
      'Your settings could not be opened',
      'Another program may be using them, or Airclone may not be allowed to '
          'read them. Airclone started with default settings for now and left '
          'yours as they are. Your scheduled tasks do not run, and changes to '
          'the settings are lost when you quit.\n\nQuit Airclone and start it '
          'again to try once more.',
    ),
  };
  await showDialog<void>(
    context: context,
    // It is said only once, so a stray click must not close it unread.
    barrierDismissible: false,
    builder: (dctx) => EscapeCancels(
      child: AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text),
            if (start.path case final path?) ...[
              const SizedBox(height: Space.x2),
              SelectableText(
                path,
                style: TextStyle(color: AircloneTheme.of(dctx).textMuted),
              ),
            ],
          ],
        ),
        actions: [
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dctx),
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}

import 'package:flutter/material.dart';

import '../state/display_name.dart';
import '../state/settings_file.dart';
import 'escape_cancels.dart';
import 'explorer/explorer_file_area_details.dart' show explorerDate;
import 'theme/tokens.dart';

/// Tells the user that Airclone started without their settings, and where the
/// file is. Completes when they have closed it, or at once with nothing to tell:
/// true when they want to see their scheduled tasks.
Future<bool> showSettingsNotice(
  BuildContext context,
  SettingsStart start,
) async {
  final trouble = start.trouble;
  if (trouble == null) return false;
  const untouched =
      'Your files, and the cloud connections rclone has saved, were not '
      'changed.';
  final from = switch (explorerDate(context, start.copyFrom)) {
    '' => '',
    final date => ' from $date',
  };
  final wait = start.tasksWait
      ? '\n\nYour scheduled tasks are paused, because one that you changed or '
            'deleted after that may be back as it was. Look through them, then '
            'press Resume above the list.'
      : '';
  final (title, text) = switch (trouble) {
    SettingsTrouble.putBack => (
      'Your settings are back from a copy',
      'The file with your settings was damaged, so Airclone goes on with its '
          'copy$from. If you changed anything after that, such as a scheduled '
          'task or a favorite, please do it again. $untouched$wait\n\nThe '
          'damaged file is kept here:',
    ),
    SettingsTrouble.notPutBack => (
      'Your settings file is damaged',
      'Airclone has a copy of your settings$from, but could not put it in '
          'place: the disk may be full, or another program may be using the '
          'file. It started with default settings for now. Your scheduled '
          'tasks do not run, and changes to the settings are lost when you '
          'quit. $untouched\n\nMake room on the disk, quit Airclone and start '
          'it again. Do not delete the copy:',
    ),
    SettingsTrouble.setAside => (
      'Airclone started with default settings',
      'The file with your settings was damaged and could not be read. Your '
          'scheduled tasks, favorites and other choices were in it, so please '
          'set them up again. $untouched\n\nThe damaged file is kept here:',
    ),
    SettingsTrouble.earlierCopy => (
      'Airclone started with default settings',
      'The file with your settings was damaged, and an older Airclone went on '
          'without them. A copy of your settings$from is still there. '
          '$untouched\n\nTo go back to it, quit Airclone and put the copy in '
          'the place of shared_preferences.json, in the same folder. What you '
          'have set since then is lost in that case. The copy is kept here:',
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
  final look = await showDialog<bool>(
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
            Text(displayText(text)),
            if (start.path case final path?) ...[
              const SizedBox(height: Space.x2),
              SelectableText(
                displayName(path),
                style: TextStyle(color: AircloneTheme.of(dctx).textMuted),
              ),
            ],
          ],
        ),
        actions: [
          if (start.tasksWait)
            TextButton(
              onPressed: () => Navigator.pop(dctx),
              child: const Text('Later'),
            ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dctx, start.tasksWait),
            child: Text(start.tasksWait ? 'Show my tasks' : 'OK'),
          ),
        ],
      ),
    ),
  );
  return look ?? false;
}

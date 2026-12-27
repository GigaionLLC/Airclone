import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';

import '../state/display_name.dart';
import '../state/diagnostics.dart';

/// [error] as something to show a person. The engine's reason can quote a
/// request URL with its credentials, so it is redacted.
String failureReason(Object error) => displayName(
  redactSensitive(error is RcloneException ? error.message : '$error'),
);

/// Runs [action]. When it fails, says "[couldNot]: reason" on the page and
/// returns false, so a caller cannot let a failure pass for success. [reason] can
/// put a failure it knows in better words.
Future<bool> runOrReport(
  BuildContext context,
  String couldNot,
  Future<void> Function() action, {
  String? Function(Object error)? reason,
}) async {
  // Taken now: the widget may be gone by the time a slow remote answers.
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await action();
    return true;
  } catch (e) {
    if (messenger?.mounted ?? false) {
      messenger!
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              displayName('$couldNot: ${reason?.call(e) ?? failureReason(e)}'),
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
    }
    return false;
  }
}

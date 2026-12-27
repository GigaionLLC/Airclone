import 'package:airclone_rc/airclone_rc.dart' show redactEngineLine;

import '../state/console/console_redaction.dart' show redactOutputLine;
import '../state/diagnostics.dart' show redactSensitive;

/// [text] from outside as it may be written down: without what looks like a
/// sign-in or a home folder, and not without end.
String redacted(String text) {
  // Far more than is kept, so that a sign-in at the end of that is still whole.
  final start = text.length > 1000 ? text.substring(0, 1000) : text;
  final out = redactSensitive(redactOutputLine(redactEngineLine(start)));
  if (out.length <= 300) return out;
  // Not through the middle of a sign that takes two units.
  final end = out.codeUnitAt(299) & 0xFC00 == 0xD800 ? 299 : 300;
  return '${out.substring(0, end)}…';
}

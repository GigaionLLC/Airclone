/// The local, no-telemetry error log — Airclone's answer to "send us your logs"
/// for a product that refuses to phone home.
///
/// Airclone's privacy position (PRIVACY.md) rules out crash/analytics reporting:
/// nothing about a user's remotes, paths, or failures may leave their device
/// unbidden. But a bug report with no evidence is a bug that never gets fixed,
/// so failures are recorded HERE — a bounded, in-memory ring the user can read,
/// copy, and choose to attach to an issue. Nothing is written to disk unless the
/// user saves a report; nothing is ever transmitted.
///
/// Two rules make this safe to hand to a stranger:
///  * every message passes through [redactSensitive] before it is stored, so a
///    token, password, or bearer header that rclone echoed into an error never
///    reaches the ring in the first place (redaction at INGEST, not at export —
///    a copy path that forgot to redact would otherwise leak);
///  * the report header carries versions and platform only, never a remote name,
///    account, or hostname.
library;

import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'host_platform.dart';

/// How bad an entry is, least to most severe (#36).
///
///  * [notice]: expected, and not a bug by itself. Context that makes the
///    rest readable (an update verified, a dropped connection the retry
///    recovered), and things the OS does that look alarming but are not
///    Airclone's fault (Android closing the engine in the background).
///  * [warning]: a problem that may matter, or that something degraded.
///  * [error]: an operation failed. What a bug report is usually about.
///  * [fatal]: something stopped working and the user has to act: the engine
///    crashed, or the interface hit an uncaught error.
///
/// The order is load-bearing: a report filters with `index >=`.
enum DiagLevel {
  notice('NOTICE'),
  warning('WARN'),
  error('ERROR'),
  fatal('FATAL');

  const DiagLevel(this.tag);

  /// What a report line shows. Upper case so a level stands out when skimming.
  final String tag;
}

/// One recorded event.
@immutable
class DiagEntry {
  const DiagEntry({
    required this.time,
    required this.level,
    required this.area,
    required this.message,
    this.detail,
  });

  final DateTime time;
  final DiagLevel level;

  /// Which subsystem produced it — `config-import`, `open-external`, `engine`,
  /// `transfer`. Short and stable so a report is skimmable.
  final String area;

  /// The redacted one-line summary.
  final String message;

  /// Optional redacted extra context (an exception's detail, a stack tail).
  final String? detail;

  /// One report line: `12:04:31  ERROR  config-import  message`.
  String format() {
    final t = time.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
    final head = '$stamp  ${level.tag.padRight(6)}  $area  $message';
    final d = detail;
    if (d == null || d.isEmpty) return head;
    // Indent continuation lines so multi-line details stay visually attached.
    return '$head\n${d.split('\n').map((l) => '           $l').join('\n')}';
  }
}

// --- Redaction ---------------------------------------------------------------

/// Patterns replaced before anything is stored. Ordered most-specific first: a
/// `token = {...}` blob must be caught before the generic key/value rule reduces
/// it to a partial match.
//
// Every one of these has to be done quickly with any text: some of it comes from
// other programs, and the window stands still meanwhile. So a word is looked at
// once, from its start, and not again from each sign in it.
final List<(RegExp, String Function(Match))> _redactions = [
  // FIRST, deliberately — rule ORDER is load-bearing here. The generic
  // `key = value` rule below matches `key: -----BEGIN` and rewrites the PEM's
  // own header, after which this pattern no longer matches and the key body
  // walks through in full. Specific shapes go before greedy ones.
  //
  // A PEM block carries no '=' and no secret-ish keyword, so before this rule
  // existed every pattern in the list walked past it. The app generates and
  // reads private keys (webui_tls.dart), and a read failure puts the
  // surrounding text into a log.
  (
    RegExp(
      r'-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----',
    ),
    (_) => '<redacted private key>',
  ),
  // The same secret-ish key names in the `--flag value` argv shape, which has
  // no separator for the `k = v` rule to match. Not hypothetical: the engine
  // client's own comment says this ring redacts rc credentials at ingest "as a
  // second line of defence" when -vv echoes them — and for `--rc-pass hunter2`
  // that was simply untrue until this rule existed. console_redaction.dart
  // already handled the argv shape; the two redactors were not at parity.
  (
    RegExp(
      r'''(?<!-)(--(?=[\w-]*(?:pass|token|secret|key|auth|credential|cookie))[\w-]*)\s+(?!-)([^\s]+)''',
      caseSensitive: false,
    ),
    (m) => '${m[1]} <redacted>',
  ),
  // Presigned-URL signatures. X-Amz-Credential and X-Amz-Security-Token are
  // caught by the key rule; the SIGNATURE is not — and for a presigned URL the
  // signature IS the credential, the part that makes the link work without one.
  // Azure's SAS parameters are the same story under shorter names.
  (
    RegExp(
      r'''(X-Amz-Signature|sig|se|sp|sv|st|srt|ss|spr)=([^&\s"']+)''',
      caseSensitive: false,
    ),
    (m) => '${m[1]}=<redacted>',
  ),
  // `scheme://user:secret@host` — credentials embedded in a URL.
  (
    RegExp(r'([a-zA-Z][a-zA-Z0-9+.-]{0,30}://)[^/\s:@]+:[^/\s@]+@'),
    (m) => '${m[1]}<credentials>@',
  ),
  // An OAuth token blob as rclone stores it: `token = {"access_token":...}`.
  (
    RegExp(r'(?<![\w-])(token|refresh_token|access_token)\s*[=:]\s*\{[^}]*\}'),
    (m) => '${m[1]} = <redacted>',
  ),
  // `Authorization: Bearer …` / `Basic …` headers. BEFORE the generic key rule
  // below, which would otherwise match `Authorization:` and redact the word
  // "Bearer" while leaving the token itself in the clear.
  (
    RegExp(r'(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{8,}', caseSensitive: false),
    (m) => '${m[1]} <redacted>',
  ),
  // Any config key whose NAME contains a secret-ish word, in `k = v` or
  // `"k": "v"`. Matching the WHOLE key token (not just the word) is what makes
  // this hold up against rclone's real key names: `secret_access_key`,
  // `client_secret`, `sa_credentials_file`, `chunker_pass`. Over-redacting a
  // harmless `monkey = 3` is a trade we take every time.
  (
    RegExp(
      r'''(?<![\w.-])(?=[\w.-]*(?:pass|token|secret|key|auth|credential|cookie))([\w.-]+)"?'''
      r'''\s*[=:]\s*"?([^\s,"}\]]+)''',
      caseSensitive: false,
    ),
    (m) => '${m[1]} = <redacted>',
  ),
  // Email addresses (a remote's account often appears verbatim in an error).
  // The lookbehind keeps this off a `<credentials>@host` placeholder the URL
  // rule above just wrote — otherwise it would swallow the hostname too, which
  // is the one part of a failing URL worth keeping.
  (RegExp(r'(?<![<>\w.+-])[\w.+-]+@[\w-]+\.[\w.-]+'), (_) => '<email>'),
  // Windows/macOS/Linux home directories, so a report never carries the user's
  // real name. The rest of the path is kept — it is what makes a report useful.
  (
    RegExp(r'([A-Za-z]:\\Users\\)[^\\\s"]+', caseSensitive: false),
    (m) => '${m[1]}<user>',
  ),
  (RegExp(r'(/Users/)[^/\s"]+'), (m) => '${m[1]}<user>'),
  (RegExp(r'(/home/)[^/\s"]+'), (m) => '${m[1]}<user>'),
];

/// Strips secrets and personal identifiers from [text]. Applied to every message
/// and detail BEFORE it enters the ring, so no export path can leak by omission.
/// Pure — exhaustively unit-tested in test/diagnostics_test.dart.
String redactSensitive(String text) {
  var out = text;
  for (final (pattern, replace) in _redactions) {
    out = out.replaceAllMapped(pattern, replace);
  }
  return out;
}

// --- The ring ----------------------------------------------------------------

/// How many entries are kept. Bounded so a long session with a chatty failure
/// can't grow without limit; large enough that the events leading to a problem
/// are still there when the user goes looking.
const int kDiagnosticsCapacity = 300;

/// The in-memory log. A [Notifier] so the settings panel rebuilds as entries
/// arrive; the list it exposes is newest-LAST (chronological, as a log reads).
class DiagnosticsLog extends Notifier<List<DiagEntry>> {
  final Queue<DiagEntry> _entries = Queue<DiagEntry>();

  @override
  List<DiagEntry> build() => const [];

  /// Records one event. [message]/[detail] are redacted here — callers must not
  /// pre-sanitise, and must not assume they can bypass this by other means.
  void record(
    DiagLevel level,
    String area,
    String message, {
    Object? detail,
    DateTime? at,
  }) {
    final entry = DiagEntry(
      time: at ?? DateTime.now(),
      level: level,
      area: area,
      message: redactSensitive(message),
      detail: detail == null ? null : redactSensitive(detail.toString()),
    );
    _entries.addLast(entry);
    while (_entries.length > kDiagnosticsCapacity) {
      _entries.removeFirst();
    }
    state = List<DiagEntry>.unmodifiable(_entries);
  }

  /// Convenience for the overwhelmingly common call.
  void error(String area, String message, {Object? detail}) =>
      record(DiagLevel.error, area, message, detail: detail);

  void warn(String area, String message, {Object? detail}) =>
      record(DiagLevel.warning, area, message, detail: detail);

  void notice(String area, String message, {Object? detail}) =>
      record(DiagLevel.notice, area, message, detail: detail);

  void fatal(String area, String message, {Object? detail}) =>
      record(DiagLevel.fatal, area, message, detail: detail);

  void clear() {
    _entries.clear();
    state = const [];
  }
}

final diagnosticsProvider = NotifierProvider<DiagnosticsLog, List<DiagEntry>>(
  DiagnosticsLog.new,
);

/// A process-wide handle to the running app's log, so code with no [Ref] —
/// [FlutterError.onError], the platform-dispatcher error hook — can still
/// record. Set once from the app root; null in tests that never build the app.
DiagnosticsLog? _globalLog;

/// Publishes [log] as the process-wide sink (see [_globalLog]).
void attachGlobalDiagnostics(DiagnosticsLog log) => _globalLog = log;

/// Records through the process-wide log if one has been attached, else drops the
/// event. Never throws — a logging failure must not become the user's problem.
void logDiagnostic(
  DiagLevel level,
  String area,
  String message, {
  Object? detail,
}) {
  try {
    _globalLog?.record(level, area, message, detail: detail);
  } catch (_) {
    // The log is a convenience, never a dependency.
  }
}

// --- Report ------------------------------------------------------------------

/// Environment facts a maintainer needs, collected by the UI (which can reach
/// the version providers) and passed to [buildDiagnosticsReport].
@immutable
class DiagnosticsEnvironment {
  const DiagnosticsEnvironment({
    required this.appVersion,
    required this.platform,
    required this.osVersion,
    required this.installChannel,
    required this.buildKind,
    this.engineVersion,
    this.engineMode,
  });

  final String appVersion;
  final String platform;
  final String osVersion;

  /// How the app was installed (see install_source.dart) — the single most
  /// useful field for reproducing a packaging-specific bug.
  final String installChannel;

  /// WHICH package this is (see build_kind.dart). The channel cannot say: the
  /// AppImage, the tar.gz and the release `.flatpak` are one channel and three
  /// packages, and they fail in different ways.
  final String buildKind;
  final String? engineVersion;
  final String? engineMode;
}

/// Reads the OS description without any user-identifying detail
/// (`Platform.operatingSystemVersion` is a build string, not a machine name).
DiagnosticsEnvironment describeEnvironment({
  required String appVersion,
  required String installChannel,
  required String buildKind,
  String? engineVersion,
  String? engineMode,
}) => DiagnosticsEnvironment(
  appVersion: appVersion,
  platform: HostPlatform.operatingSystem,
  osVersion: Platform.operatingSystemVersion,
  installChannel: installChannel,
  buildKind: buildKind,
  engineVersion: engineVersion,
  engineMode: engineMode,
);

/// The most a copied report holds, in characters. A GitHub issue body is
/// capped at 65,536; this leaves room for the reporter's own description. A
/// saved or shared file has no cap and always holds everything.
const int kClipboardReportBudget = 60000;

/// Which entries a report holds, as the user picks it from the copy menu.
enum ReportScope {
  /// Everything recorded. The default, and what a file always holds.
  all(DiagLevel.notice, 'Copy everything'),

  /// What a bug report is about, without the context around it.
  errors(DiagLevel.error, 'Copy errors and fatal only'),

  /// Only what stopped Airclone working.
  fatal(DiagLevel.fatal, 'Copy fatal only');

  const ReportScope(this.minLevel, this.label);
  final DiagLevel minLevel;
  final String label;
}

/// A rendered report, and what was left out of it to fit.
@immutable
class DiagnosticsReport {
  const DiagnosticsReport({
    required this.text,
    required this.recorded,
    required this.included,
    required this.minLevel,
    required this.leftOutOldest,
  });

  final String text;

  /// Everything in the log when the report was made.
  final int recorded;

  /// How many of those are in [text].
  final int included;

  /// The least severe level included.
  final DiagLevel minLevel;

  /// Entries at or above [minLevel] that still did not fit: the oldest go.
  final int leftOutOldest;

  bool get complete => included == recorded;

  /// One line for the user after a copy: what went to the clipboard.
  String get summary {
    if (recorded == 0) return 'Copied. Nothing was recorded this session.';
    if (complete) {
      return 'Copied all $recorded entr${recorded == 1 ? 'y' : 'ies'}.';
    }
    return 'Copied $included of $recorded entries: ${levelsFrom(minLevel)}'
        '${leftOutOldest > 0 ? ', newest first' : ''}.';
  }
}

/// `fatal, error and warning`: the levels from [min] up, most severe first.
String levelsFrom(DiagLevel min) {
  final words = DiagLevel.values.reversed
      .where((l) => l.index >= min.index)
      .map((l) => l.name)
      .toList();
  if (words.length == 1) return words.single;
  return '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
}

/// Renders the copyable/savable report: a short header, then the log oldest
/// first. Everything in [entries] was redacted at ingest; the header is built
/// from version strings only. Pure so its exact shape is unit-tested.
///
/// [minLevel] is the user's choice (see [ReportScope]). With [maxChars], the
/// report is made to fit by leaving out what helps least first: notices, then
/// warnings, then the OLDEST of what remains. Fatal and error entries are never
/// dropped in favour of a less severe one. Whatever is left out is stated in
/// the report itself, so whoever reads it knows it is partial.
DiagnosticsReport buildDiagnosticsReport(
  DiagnosticsEnvironment env,
  List<DiagEntry> entries, {
  DiagLevel minLevel = DiagLevel.notice,
  int? maxChars,
}) {
  var min = minLevel;
  List<DiagEntry> atLeast(DiagLevel l) =>
      entries.where((e) => e.level.index >= l.index).toList();
  var kept = atLeast(min);
  var text = _render(env, entries, kept, min, 0);
  // Raise the floor one level at a time, but never above error: making room
  // among errors is the oldest-first step below, not this one.
  while (maxChars != null &&
      text.length > maxChars &&
      min.index < DiagLevel.error.index) {
    min = DiagLevel.values[min.index + 1];
    kept = atLeast(min);
    text = _render(env, entries, kept, min, 0);
  }
  var oldest = 0;
  if (maxChars != null && text.length > maxChars) {
    // Keep the newest that fit. Measured, not estimated: an entry's size
    // depends on its detail. The header is rendered with a non-zero count so
    // its "left out" line is part of what is measured.
    var budget = maxChars - _render(env, entries, const [], min, 1).length;
    final fitted = <DiagEntry>[];
    for (final e in kept.reversed) {
      final size = e.format().length + 1;
      if (size > budget) break;
      budget -= size;
      fitted.add(e);
    }
    oldest = kept.length - fitted.length;
    kept = fitted.reversed.toList();
    text = _render(env, entries, kept, min, oldest);
  }
  return DiagnosticsReport(
    text: text,
    recorded: entries.length,
    included: kept.length,
    minLevel: min,
    leftOutOldest: oldest,
  );
}

String _render(
  DiagnosticsEnvironment env,
  List<DiagEntry> all,
  List<DiagEntry> kept,
  DiagLevel min,
  int leftOutOldest,
) {
  final b = StringBuffer()
    ..writeln('Airclone diagnostics report')
    ..writeln('---------------------------')
    ..writeln('App:      ${env.appVersion}')
    ..writeln('Platform: ${env.platform} ${env.osVersion}')
    ..writeln('Install:  ${env.installChannel}')
    ..writeln('Build:    ${env.buildKind}');
  if (env.engineVersion != null) b.writeln('Engine:   ${env.engineVersion}');
  if (env.engineMode != null) b.writeln('Mode:     ${env.engineMode}');
  b.writeln('Entries:  ${all.length}${_counts(all)}');
  final byLevel = all.where((e) => e.level.index < min.index).length;
  if (byLevel > 0 || leftOutOldest > 0) {
    final notes = [
      if (byLevel > 0)
        '$byLevel less severe entr${byLevel == 1 ? 'y' : 'ies'} left out',
      if (leftOutOldest > 0) 'the oldest $leftOutOldest left out to fit',
    ];
    b.writeln('Included: ${levelsFrom(min)}; ${notes.join('; ')}.');
  }
  b
    ..writeln()
    ..writeln(
      'Secrets, emails and home-directory names are removed automatically. '
      'Please still skim this before sharing it.',
    )
    ..writeln();
  if (all.isEmpty) {
    b.writeln('(nothing recorded this session)');
  } else if (kept.isEmpty) {
    b.writeln('(nothing at this level)');
  } else {
    for (final e in kept) {
      b.writeln(e.format());
    }
  }
  return b.toString();
}

/// ` (1 fatal, 2 error, 3 notice)`: most severe first, absent levels skipped.
String _counts(List<DiagEntry> entries) {
  if (entries.isEmpty) return '';
  final parts = [
    for (final l in DiagLevel.values.reversed)
      if (entries.any((e) => e.level == l))
        '${entries.where((e) => e.level == l).length} ${l.name}',
  ];
  return ' (${parts.join(', ')})';
}

import 'package:flutter/foundation.dart';

import 'file_times.dart';
import 'task_kind.dart';

/// How a transfer reconciles source and destination. [bisync] is two-way
/// (keeps both locations mirrored); the rest are one-way.
enum TransferMode { copy, move, sync, bisync }

/// How rclone decides two files are equal (skip vs. retransfer).
enum CompareMode { sizeModTime, size, checksum }

/// The delete cap a REPEATING one-way Sync gets when the user has not chosen one.
///
/// Not a tuning number. The case it guards is a source that vanished or emptied,
/// where rclone would otherwise delete the entire destination: any cap well below
/// a real destination's file count catches that. 100 is high enough not to trip on
/// ordinary churn - somebody tidying a folder - and low enough that a wipe of
/// anything substantial aborts.
///
/// What it does NOT cover is a destination holding fewer than 100 files, which can
/// still be emptied without tripping. That end is the empty-source refusal's job.
/// Neither guard covers both ends alone, and neither should be described as if it
/// does.
const int kDefaultScheduledDeleteCap = 100;

/// Gives a repeating one-way Sync a delete cap if it has none.
///
/// Applied when a task RUNS, not only when it is defined, so that tasks saved
/// before this existed are covered too - an uncapped scheduled sync is exactly
/// the shape this is for, and those are the ones already sitting in people's
/// configs. Anything that is not a one-way Sync is returned untouched: copy and
/// move do not delete, and bisync has its own percentage cap.
TransferOptions withScheduledDeleteCap(TransferOptions o) =>
    o.mode == TransferMode.sync && o.maxDeleteFiles == null
    ? o.copyWith(maxDeleteFiles: kDefaultScheduledDeleteCap)
    : o;

/// Sentinel telling [TransferOptions.copyWith] to leave [maxDeleteFiles]
/// unchanged, distinct from an explicit `null` ("clear the cap"). Needed
/// because — unlike every other field — `null` is itself a meaningful value
/// here (no cap), so the usual `x ?? this.x` idiom can't express "clear it".
const Object _keepMaxDelete = Object();

/// Immutable bundle of advanced Copy/Move/Sync settings.
///
/// The easy path does a one-click copy; this is the power path surfaced by
/// the transfer options dialog. [includes]/[excludes]/[filters] are raw rclone
/// patterns (one per entry).
///
/// Everything here reaches the actual run. There used to be an `extraFlags`
/// list that did not: it was rendered into the command preview and dropped by
/// [buildRcCall], so anything in it described a command that would not be the
/// one that ran. Nothing ever wrote to it, so it never lied in practice — but a
/// preview is the thing people copy out and run by hand, and a field whose only
/// possible effect is to make it wrong is a trap for whoever wires up the next
/// input. Arbitrary CLI flags cannot pass through the RC as flags at all (it
/// takes a `_config` map of Go field names), so offering them means a real
/// argv→RC translator, the way the console has one — not a list the preview
/// prints and the dispatcher ignores.
@immutable
class TransferOptions {
  const TransferOptions({
    this.mode = TransferMode.copy,
    this.skipNewer = false,
    this.skipExisting = false,
    this.compare,
    this.dryRun = false,
    this.keepReplaced = false,
    this.keepFileDetails = false,
    this.transfers = 0,
    this.checkers = 0,
    this.orderBy = '',
    this.trackRenames = false,
    this.immutable = false,
    this.maxDeleteFiles,
    this.resyncMode = 'path1',
    this.conflictResolve = 'none',
    this.conflictLoser = 'num',
    this.conflictSuffix = 'conflict',
    this.maxDeletePercent = 50,
    this.checkAccess = false,
    this.createEmptySrcDirs = false,
    this.baselineEstablished = false,
    this.baselineHasTimes = false,
    this.keptFolders = const [],
    this.comparesContents = false,
    this.keepsReplaced = false,
    this.includes = const [],
    this.excludes = const [],
    this.filters = const [],
  });

  final TransferMode mode;

  /// Don't overwrite a destination file that is newer (`--update`).
  final bool skipNewer;

  /// Don't touch files that already exist on the destination
  /// (`--ignore-existing`).
  final bool skipExisting;

  /// Equality test; `null` leaves rclone's default (size + mod-time).
  final CompareMode? compare;

  /// Report-only run (`--dry-run`).
  final bool dryRun;

  /// Preserve overwritten/deleted destination files instead of losing them:
  /// rclone renames them in place with a `.replaced` suffix (`--suffix` +
  /// `--suffix-keep-extension`). Makes a sync/move recoverable.
  final bool keepReplaced;

  /// Keep file details from the source with the copied file (`--metadata`):
  /// permissions, owner, extra attributes and cloud details. One-time: later
  /// changes to details alone are not copied. Off by default; a saved task
  /// without this field reads as false and never picks up the remembered
  /// dialog default.
  final bool keepFileDetails;

  // ── Performance & safety (one-way copy/move/sync) ─────────────────────────

  /// Parallel file transfers (`--transfers`); 0 = rclone's default.
  final int transfers;

  /// Parallel checkers (`--checkers`); 0 = rclone's default.
  final int checkers;

  /// Sort order for transfers (`--order-by`, e.g. `size,descending`); empty =
  /// rclone's default.
  final String orderBy;

  /// Detect server-side renames instead of re-uploading (`--track-renames`).
  final bool trackRenames;

  /// Refuse to modify already-existing files — abort on any change
  /// (`--immutable`).
  final bool immutable;

  /// One-way Sync delete cap: abort the run if more than this many destination
  /// files would be deleted (`--max-delete`, a COUNT). `null` = no cap. Only
  /// applied when [mode] is [TransferMode.sync] — the mode that deletes
  /// destination-only files. Distinct from bisync's [maxDeletePercent], which
  /// is a percentage. A wrong/empty source can otherwise wipe the destination,
  /// so this is a data-loss guard, not a tuning knob.
  final int? maxDeleteFiles;

  // ── Two-way sync (bisync) settings — only used when mode == bisync ─────────

  /// Which side wins during the one-time `--resync` baseline: `path1` (default),
  /// `path2`, `newer`, `older`, `larger`, `smaller`.
  final String resyncMode;

  /// How a both-sides-changed conflict is resolved: `none` (keep both, default),
  /// `newer`, `older`, `larger`, `smaller`, `path1`, `path2`.
  final String conflictResolve;

  /// What happens to the losing side of a resolved conflict: `num` (auto-number,
  /// default), `pathname`, `delete`.
  final String conflictLoser;

  /// Suffix used when both versions are kept (`--conflict-suffix`).
  final String conflictSuffix;

  /// bisync's own `--max-delete` guard, as a PERCENT 0–100 (default 50). Aborts
  /// a run that would delete more than this share. Distinct from the global
  /// `--max-delete` count. (See rclone.org/bisync.)
  final int maxDeletePercent;

  /// Require `RCLONE_TEST` sentinel files on both sides before running
  /// (`--check-access`). Opt-in safety; off by default.
  final bool checkAccess;

  /// Propagate empty directories (`--create-empty-src-dirs`).
  final bool createEmptySrcDirs;

  /// Whether the one-time `--resync` baseline has been established for this
  /// (saved) pair. Flips true exactly once, on the first successful non-dry-run
  /// resync. Until then bisync runs must resync; the scheduler must not fire.
  final bool baselineEstablished;

  /// Whether the baseline was made on Android with file times ([FileTimes]).
  /// The engine names its listings after that, and the times in older ones are
  /// when a file was copied; see [needsFirstSyncAgain].
  final bool baselineHasTimes;

  /// The folders that repeated first syncs of this two-way task have kept
  /// replaced files in, by their names at the top of both sides. Exactly these
  /// are left alone: a folder of the user with a name like them is synced.
  final List<String> keptFolders;

  /// Whether the baseline was made comparing checksums, where times cannot be
  /// set. A two-way task keeps the comparison of its first run.
  final bool comparesContents;

  /// Whether this one first sync keeps what it replaces, on each side, in the
  /// last of [keptFolders]. Never saved.
  final bool keepsReplaced;

  /// `--include` patterns.
  final List<String> includes;

  /// `--exclude` patterns.
  final List<String> excludes;

  /// `--filter` rules.
  final List<String> filters;

  TransferOptions copyWith({
    TransferMode? mode,
    bool? skipNewer,
    bool? skipExisting,
    CompareMode? compare,
    bool? dryRun,
    bool? keepReplaced,
    bool? keepFileDetails,
    int? transfers,
    int? checkers,
    String? orderBy,
    bool? trackRenames,
    bool? immutable,
    // Object? (not int?) so an explicit `null` clears the cap; omitting the
    // argument leaves it unchanged (see [_keepMaxDelete]).
    Object? maxDeleteFiles = _keepMaxDelete,
    String? resyncMode,
    String? conflictResolve,
    String? conflictLoser,
    String? conflictSuffix,
    int? maxDeletePercent,
    bool? checkAccess,
    bool? createEmptySrcDirs,
    bool? baselineEstablished,
    bool? baselineHasTimes,
    List<String>? keptFolders,
    bool? comparesContents,
    bool? keepsReplaced,
    List<String>? includes,
    List<String>? excludes,
    List<String>? filters,
  }) => TransferOptions(
    mode: mode ?? this.mode,
    skipNewer: skipNewer ?? this.skipNewer,
    skipExisting: skipExisting ?? this.skipExisting,
    compare: compare ?? this.compare,
    dryRun: dryRun ?? this.dryRun,
    keepReplaced: keepReplaced ?? this.keepReplaced,
    keepFileDetails: keepFileDetails ?? this.keepFileDetails,
    transfers: transfers ?? this.transfers,
    checkers: checkers ?? this.checkers,
    orderBy: orderBy ?? this.orderBy,
    trackRenames: trackRenames ?? this.trackRenames,
    immutable: immutable ?? this.immutable,
    maxDeleteFiles: identical(maxDeleteFiles, _keepMaxDelete)
        ? this.maxDeleteFiles
        : maxDeleteFiles as int?,
    resyncMode: resyncMode ?? this.resyncMode,
    conflictResolve: conflictResolve ?? this.conflictResolve,
    conflictLoser: conflictLoser ?? this.conflictLoser,
    conflictSuffix: conflictSuffix ?? this.conflictSuffix,
    maxDeletePercent: maxDeletePercent ?? this.maxDeletePercent,
    checkAccess: checkAccess ?? this.checkAccess,
    createEmptySrcDirs: createEmptySrcDirs ?? this.createEmptySrcDirs,
    baselineEstablished: baselineEstablished ?? this.baselineEstablished,
    baselineHasTimes: baselineHasTimes ?? this.baselineHasTimes,
    keptFolders: keptFolders ?? this.keptFolders,
    comparesContents: comparesContents ?? this.comparesContents,
    keepsReplaced: keepsReplaced ?? this.keepsReplaced,
    includes: includes ?? this.includes,
    excludes: excludes ?? this.excludes,
    filters: filters ?? this.filters,
  );

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'skipNewer': skipNewer,
    'skipExisting': skipExisting,
    'compare': compare?.name,
    'dryRun': dryRun,
    'keepReplaced': keepReplaced,
    'keepFileDetails': keepFileDetails,
    // Performance: omit at default so legacy/simple task JSON is unchanged.
    if (transfers != 0) 'transfers': transfers,
    if (checkers != 0) 'checkers': checkers,
    if (orderBy.isNotEmpty) 'orderBy': orderBy,
    if (trackRenames) 'trackRenames': trackRenames,
    if (immutable) 'immutable': immutable,
    // One-way Sync delete cap: omit when null (no cap) so legacy task JSON that
    // never had this key round-trips byte-identical.
    if (maxDeleteFiles != null) 'maxDeleteFiles': maxDeleteFiles,
    // bisync settings: omit when at their defaults so legacy task JSON (which
    // never had these keys) round-trips byte-identical.
    if (resyncMode != 'path1') 'resyncMode': resyncMode,
    if (conflictResolve != 'none') 'conflictResolve': conflictResolve,
    if (conflictLoser != 'num') 'conflictLoser': conflictLoser,
    if (conflictSuffix != 'conflict') 'conflictSuffix': conflictSuffix,
    if (maxDeletePercent != 50) 'maxDeletePercent': maxDeletePercent,
    if (checkAccess) 'checkAccess': checkAccess,
    if (createEmptySrcDirs) 'createEmptySrcDirs': createEmptySrcDirs,
    if (baselineEstablished) 'baselineEstablished': baselineEstablished,
    if (baselineHasTimes) 'baselineHasTimes': baselineHasTimes,
    if (keptFolders.isNotEmpty) 'keptFolders': keptFolders,
    if (comparesContents) 'comparesContents': comparesContents,
    'includes': includes,
    'excludes': excludes,
    'filters': filters,
  };

  factory TransferOptions.fromJson(Map<String, dynamic> j) {
    List<String> list(Object? v) =>
        (v as List?)?.whereType<String>().toList() ?? const [];
    return TransferOptions(
      mode: TransferMode.values.firstWhere(
        (m) => m.name == j['mode'],
        orElse: () => TransferMode.copy,
      ),
      skipNewer: j['skipNewer'] == true,
      skipExisting: j['skipExisting'] == true,
      compare: j['compare'] == null
          ? null
          : CompareMode.values.firstWhere(
              (m) => m.name == j['compare'],
              orElse: () => CompareMode.sizeModTime,
            ),
      dryRun: j['dryRun'] == true,
      keepReplaced: j['keepReplaced'] == true,
      keepFileDetails: j['keepFileDetails'] == true,
      transfers: (j['transfers'] as num?)?.toInt() ?? 0,
      checkers: (j['checkers'] as num?)?.toInt() ?? 0,
      orderBy: (j['orderBy'] as String?) ?? '',
      trackRenames: j['trackRenames'] == true,
      immutable: j['immutable'] == true,
      maxDeleteFiles: (j['maxDeleteFiles'] as num?)?.toInt(),
      resyncMode: (j['resyncMode'] as String?) ?? 'path1',
      conflictResolve: (j['conflictResolve'] as String?) ?? 'none',
      conflictLoser: (j['conflictLoser'] as String?) ?? 'num',
      conflictSuffix: (j['conflictSuffix'] as String?) ?? 'conflict',
      maxDeletePercent: (j['maxDeletePercent'] as num?)?.toInt() ?? 50,
      checkAccess: j['checkAccess'] == true,
      createEmptySrcDirs: j['createEmptySrcDirs'] == true,
      baselineEstablished: j['baselineEstablished'] == true,
      baselineHasTimes: j['baselineHasTimes'] == true,
      keptFolders: list(j['keptFolders']),
      comparesContents: j['comparesContents'] == true,
      includes: list(j['includes']),
      excludes: list(j['excludes']),
      filters: list(j['filters']),
    );
  }
}

/// rclone subcommand name for a [TransferMode].
String _modeVerb(TransferMode m) => switch (m) {
  TransferMode.copy => 'copy',
  TransferMode.move => 'move',
  TransferMode.sync => 'sync',
  TransferMode.bisync => 'bisync',
};

/// Whether files that are in the destination already stay as they are.
///
/// The engine deletes the source of a move also where it skipped it because the
/// one in the destination is newer, and then the older one is nowhere. So with a
/// move, [TransferOptions.skipNewer] leaves whatever is there already alone, and
/// its source too.
bool leavesExisting(TransferOptions o) =>
    o.skipExisting || o.skipNewer && o.mode == TransferMode.move;

/// [o] for the one file [name] of a folder. The engine takes folders alone, so a
/// selected file goes as its folder with everything else left out. Sync is a
/// copy then: beside one file there is nothing to delete.
TransferOptions oneFileOnly(TransferOptions o, String name) => o.copyWith(
  mode: o.mode == TransferMode.sync ? TransferMode.copy : o.mode,
  includes: const [],
  excludes: const [],
  filters: [
    // Said outright: the engine copies into a folder inside this one only when
    // the rules show that it never goes there.
    '- /*/**',
    // A regexp: a name may hold anything a pattern reads, and end in a space.
    '+ /{{${RegExp.escape(name)}}}',
    '- **',
  ],
);

/// Builds the read-only command shown on the preview tab.
///
/// Mirrors what [buildRcCall] sends, in CLI form — purely for display.
String rcloneCmdPreview(TransferOptions o, String src, String dst) {
  if (o.mode == TransferMode.bisync) return _bisyncCmdPreview(o, src, dst);

  final parts = <String>['rclone', _modeVerb(o.mode), _word(src), _word(dst)];

  final moves = o.mode == TransferMode.move;
  if (o.skipNewer && !moves) parts.add('--update');
  if (leavesExisting(o)) parts.add('--ignore-existing');
  if (moves) parts.add('--ignore-times');
  switch (o.compare) {
    case CompareMode.size:
      parts.add('--size-only');
    case CompareMode.checksum:
      parts.add('--checksum');
    case CompareMode.sizeModTime:
    case null:
      break;
  }
  if (o.dryRun) parts.add('--dry-run');
  if (o.keepReplaced) {
    // The app adds the date and time of each run.
    parts.add('--suffix .replaced-DATE-TIME --suffix-keep-extension');
    if (o.mode == TransferMode.sync) {
      parts.add("--exclude '$kStampedPattern'");
    }
  }
  if (o.keepFileDetails) parts.add('--metadata');
  if (o.transfers > 0) parts.add('--transfers ${o.transfers}');
  if (o.checkers > 0) parts.add('--checkers ${o.checkers}');
  if (o.orderBy.isNotEmpty) parts.add('--order-by ${o.orderBy}');
  if (o.trackRenames) parts.add('--track-renames');
  if (o.immutable) parts.add('--immutable');
  // Sync-only delete cap (a COUNT here — distinct from bisync's percent below).
  // Negatives are never emitted (they mean "unlimited" to rclone).
  if (o.mode == TransferMode.sync &&
      o.maxDeleteFiles != null &&
      o.maxDeleteFiles! >= 0) {
    parts.add('--max-delete ${o.maxDeleteFiles}');
  }

  for (final p in o.includes) {
    if (p.trim().isEmpty) continue;
    parts.add('--include ${_word(p.trim())}');
  }
  for (final p in o.excludes) {
    if (p.trim().isEmpty) continue;
    parts.add('--exclude ${_word(p.trim())}');
  }
  for (final p in o.filters) {
    if (p.trim().isEmpty) continue;
    parts.add('--filter ${_word(p.trim())}');
  }
  return parts.join(' ');
}

/// CLI preview for a two-way (bisync) run. Shows `--resync` while the baseline
/// hasn't been established yet.
String _bisyncCmdPreview(TransferOptions o, String p1, String p2) {
  final parts = <String>['rclone', 'bisync', _word(p1), _word(p2)];
  if (!o.baselineEstablished) {
    parts.add('--resync');
    if (o.resyncMode != 'path1') parts.add('--resync-mode ${o.resyncMode}');
  }
  if (o.conflictResolve != 'none') {
    parts.add('--conflict-resolve ${o.conflictResolve}');
  }
  if (o.conflictLoser != 'num') {
    parts.add('--conflict-loser ${o.conflictLoser}');
  }
  if (o.conflictSuffix != 'conflict') {
    parts.add('--conflict-suffix ${o.conflictSuffix}');
  }
  if (o.maxDeletePercent != 50) parts.add('--max-delete ${o.maxDeletePercent}');
  if (o.checkAccess) parts.add('--check-access');
  if (o.createEmptySrcDirs) parts.add('--create-empty-src-dirs');
  if (o.dryRun) parts.add('--dry-run');
  if (o.keepFileDetails) parts.add('--metadata');
  for (final p in o.includes) {
    if (p.trim().isEmpty) continue;
    parts.add('--include ${_word(p.trim())}');
  }
  for (final p in o.excludes) {
    if (p.trim().isEmpty) continue;
    parts.add('--exclude ${_word(p.trim())}');
  }
  for (final p in o.filters) {
    if (p.trim().isEmpty) continue;
    parts.add('--filter ${_word(p.trim())}');
  }
  return parts.join(' ');
}

/// [s] as one word of a command line. In double quotes, which a Windows command
/// line reads too, unless a shell would still change something inside them.
String _word(String s) => RegExp(r'["$`]|\\\\').hasMatch(s)
    ? "'${s.replaceAll("'", r"'\''")}'"
    : '"$s"';

/// Drops blank lines and trims each entry.
List<String> _clean(List<String> patterns) => [
  for (final p in patterns)
    if (p.trim().isNotEmpty) p.trim(),
];

/// Assembles the rclone RC call for [o] given full `fs<path>` strings.
///
/// Returns the method (`sync/copy` | `sync/move` | `sync/sync`) plus params
/// carrying `srcFs`/`dstFs`, a `_config` override map, and a `_filter` block of
/// include/exclude/filter rule lists. Runs async (`_async: true`).
({String method, Map<String, dynamic> params}) buildRcCall(
  TransferOptions o,
  String srcFs,
  String dstFs, {
  bool resync = false,
}) {
  // Two-way sync takes a different RC method + a top-level param shape (only
  // an optional _config for global options such as Metadata), so branch out
  // before assembling the one-way call.
  if (o.mode == TransferMode.bisync) {
    return _buildBisyncCall(o, srcFs, dstFs, resync: resync);
  }

  final method = 'sync/${_modeVerb(o.mode)}';

  final config = <String, dynamic>{};
  if (o.dryRun) config['DryRun'] = true;
  final moves = o.mode == TransferMode.move;
  if (leavesExisting(o)) config['IgnoreExisting'] = true;
  if (o.skipNewer && !moves) config['UpdateOlder'] = true;
  // What looks the same is not sent, and a move would delete it all the same.
  // The contents can differ, so a move sends everything.
  if (moves) config['IgnoreTimes'] = true;
  // Recoverable transfer: rename (don't delete/overwrite) replaced files.
  if (o.keepReplaced) {
    // The time of the attempt is added when it starts, see [stampedNow].
    config['Suffix'] = kReplacedSuffix;
    config['SuffixKeepExtension'] = true;
  }
  if (o.keepFileDetails) config['Metadata'] = true;
  if (o.transfers > 0) config['Transfers'] = o.transfers;
  if (o.checkers > 0) config['Checkers'] = o.checkers;
  if (o.orderBy.isNotEmpty) config['OrderBy'] = o.orderBy;
  if (o.trackRenames) config['TrackRenames'] = true;
  if (o.immutable) config['Immutable'] = true;
  // Sync delete cap (data-loss guard): rclone `_config` MaxDelete = max number
  // of destination deletes allowed before the run aborts. Only meaningful for
  // sync (the mode that deletes destination-only files); copy/move never do.
  // Negative values mean "unlimited" to rclone — the opposite of a guard — so
  // they are never emitted (the input field also rejects them; this is the
  // belt to that suspender for values arriving via JSON).
  if (o.mode == TransferMode.sync &&
      o.maxDeleteFiles != null &&
      o.maxDeleteFiles! >= 0) {
    config['MaxDelete'] = o.maxDeleteFiles;
  }
  switch (o.compare) {
    case CompareMode.size:
      config['SizeOnly'] = true;
    case CompareMode.checksum:
      config['Checksum'] = true;
    case CompareMode.sizeModTime:
    case null:
      break;
  }

  final params = <String, dynamic>{
    'srcFs': srcFs,
    'dstFs': dstFs,
    '_async': true,
  };
  if (config.isNotEmpty) params['_config'] = config;
  final filter = runFilter(o);
  if (filter != null) params['_filter'] = filter;

  return (method: method, params: params);
}

/// [params] with the time [at] in the names of what it replaces.
Map<String, dynamic> stampedNow(Map<String, dynamic> params, DateTime at) {
  final config = params['_config'];
  if (config is! Map || !'${config['Suffix']}'.startsWith(kReplacedSuffix)) {
    return params;
  }
  return {
    ...params,
    '_config': {...config, 'Suffix': replacedSuffix(at)},
  };
}

/// The `_filter` block (include/exclude/filter rule lists), or null when empty.
/// Shared by the one-way and bisync calls (filters apply to both) — and by the
/// dry-run PREVIEW, which is why it is public. `operations/check` honours
/// `_filter`, so a preview given different rules than the run reports a
/// different set of deletions than the run performs: the one kind of lie a
/// preview must not tell.
Map<String, dynamic>? filterBlock(TransferOptions o) {
  final filter = <String, dynamic>{};
  final inc = _clean(o.includes);
  final exc = _clean(o.excludes);
  final flt = _clean(o.filters);
  if (inc.isNotEmpty) filter['IncludeRule'] = inc;
  if (exc.isNotEmpty) filter['ExcludeRule'] = exc;
  if (flt.isNotEmpty) filter['FilterRule'] = flt;
  return filter.isEmpty ? null : filter;
}

/// What a run of [o] leaves out: [filterBlock], and for a Sync that keeps what
/// it replaces the files kept before. They are in the destination only, so the
/// engine would take each of them for one to delete and rename it again.
Map<String, dynamic>? runFilter(TransferOptions o) {
  final filter = filterBlock(o);
  return o.mode == TransferMode.sync && o.keepReplaced
      ? _rulesFirst(filter, ['- $kStampedPattern'])
      : filter;
}

/// [filter] (see [filterBlock]) with a rule in front of all others that leaves
/// the folder [name] at the top of both sides alone. The rules are written in
/// the order in which the engine reads the lists: first one that fits, wins.
Map<String, dynamic> filterLeavingOut(Object? filter, String name) =>
    _rulesFirst(filter, ['- /$name/**']);

/// [filter] with the files at [paths] left alone, whatever their names hold.
Map<String, dynamic>? filterLeavingOutFiles(
  Map<String, dynamic>? filter,
  List<String> paths,
) => paths.isEmpty
    ? filter
    : _rulesFirst(filter, [
        for (final path in paths) '- /{{${RegExp.escape(path)}}}',
      ]);

Map<String, dynamic> _rulesFirst(Object? filter, List<String> first) {
  List<String> rules(String key) => [
    if (filter is Map)
      if (filter[key] case final List<Object?> l) ...l.whereType<String>(),
  ];
  final includes = rules('IncludeRule');
  final all = [
    for (final r in includes) '+ $r',
    for (final r in rules('ExcludeRule')) '- $r',
    ...rules('FilterRule'),
  ];
  return {
    'FilterRule': [
      ...first,
      // A `!` forgets the rules before it.
      ...all.skip(all.lastIndexOf('!') + 1),
      if (includes.isNotEmpty) '- /**',
    ],
  };
}

/// What the folders of a repeated first sync are called, before the time.
const String kKeptFolder = 'Airclone kept';

/// The folder for the run that starts [at].
String keptFolderName(DateTime at) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '$kKeptFolder ${at.year}-${two(at.month)}-${two(at.day)} '
      '${two(at.hour)}${two(at.minute)}${two(at.second)}';
}

/// The folder [name] in [fs].
String insideFs(String fs, String name) =>
    fs.endsWith(':') || fs.endsWith('/') ? '$fs$name' : '$fs/$name';

/// Whether the two-way task with [o] has to make its first sync again before it
/// may run: it has a side on this device, and the engine now treats the times
/// there differently from when its listings were made. [times] is null off
/// Android and while no engine has started.
bool needsFirstSyncAgain(
  TransferOptions o,
  String path1,
  String path2,
  FileTimes? times,
) =>
    times != null &&
    o.mode == TransferMode.bisync &&
    o.baselineEstablished &&
    // A folder of this device is a path; a remote has a name in front.
    (path1.startsWith('/') || path2.startsWith('/')) &&
    o.baselineHasTimes != (times == FileTimes.kept);

/// Builds the `sync/bisync` call. bisync params are TOP-LEVEL, not `_config`,
/// except global rclone options like `Metadata` which ride in `_config` (proven
/// against rclone 1.76.1 over RC). Only non-default values are sent. [resync]
/// (the one-time baseline run) also sends [TransferOptions.resyncMode].
/// Verified against rclone `cmd/bisync/rc.go`.
({String method, Map<String, dynamic> params}) _buildBisyncCall(
  TransferOptions o,
  String path1,
  String path2, {
  required bool resync,
}) {
  final params = <String, dynamic>{
    'path1': path1,
    'path2': path2,
    '_async': true,
  };
  if (resync) {
    params['resync'] = true;
    params['resyncMode'] = o.resyncMode; // only meaningful with resync
  }
  if (o.conflictResolve != 'none') {
    params['conflictResolve'] = o.conflictResolve;
  }
  if (o.conflictLoser != 'num') params['conflictLoser'] = o.conflictLoser;
  if (o.conflictSuffix != 'conflict') {
    params['conflictSuffix'] = o.conflictSuffix;
  }
  // bisync's --max-delete is a PERCENT (default 50); omit at default.
  if (o.maxDeletePercent != 50) params['maxDelete'] = o.maxDeletePercent;
  if (o.checkAccess) params['checkAccess'] = true;
  if (o.createEmptySrcDirs) params['createEmptySrcDirs'] = true;
  if (o.dryRun) params['dryRun'] = true;

  // Global rclone options travel in `_config`, which sync/bisync honours over
  // RC; omit it entirely when off so an engine-wide flag still applies.
  if (o.keepFileDetails) {
    params['_config'] = <String, dynamic>{'Metadata': true};
  }

  if (o.comparesContents) params['compare'] = 'size,checksum';
  // Only the repeated first sync: a newer time can be that of an old copy.
  if (resync && o.keepsReplaced && o.keptFolders.isNotEmpty) {
    params['backupDir1'] = insideFs(path1, o.keptFolders.last);
    params['backupDir2'] = insideFs(path2, o.keptFolders.last);
  }

  var filter = filterBlock(o);
  for (final name in o.keptFolders) {
    filter = filterLeavingOut(filter, name);
  }
  if (filter != null) params['_filter'] = filter;

  return (method: 'sync/bisync', params: params);
}

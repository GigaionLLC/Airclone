import 'package:flutter/foundation.dart';

import 'package:airclone_rc/airclone_rc.dart';
import '../ui/pane_drag.dart' show joinPath;
import 'file_type_label.dart';
import 'name_order.dart';

/// One pane search box, two reaches (dev/plans/search-scope-plan.md).
///
/// [folder] is the old Filter box: live, over the listing already on screen.
/// [subfolders] is the old Search dialog, moved into the pane: one recursive
/// listing of the pane's folder, kept while the query is refined.
enum SearchScope { folder, subfolders }

/// Where a [SearchScope.subfolders] scan stands.
enum SearchScanStatus { idle, scanning, done, error, cancelled }

/// The most entries one recursive scan keeps. A drive with millions of files
/// is one JSON answer in the engine and one list of objects here; past this
/// the search says it looked at part of the tree rather than eat the memory
/// of a phone or a television (plan §3 Q5).
const int kSearchScanCap = 250000;

/// How long a finished scan is reused when Subfolders is chosen again on the
/// same folder. Long enough that leaving a result and coming Back is instant;
/// short enough that a tree changed from elsewhere is not shown stale for long.
const Duration kSearchCacheTtl = Duration(minutes: 2);

/// `operations/list` options for the scan. Modification times are not shown in
/// results, so they are not fetched; the MIME type is kept so extensionless
/// files get the same icon they get in the browser.
const Map<String, Object?> kRecursiveScanOpt = {
  'recurse': true,
  'noModTime': true,
  'showHash': false,
};

/// The part of [path] below [folder], or null when it is not in there.
///
/// `operations/list` gives every entry with its whole path from the top of the
/// `fs`, whatever folder was listed. Joining the folder on again points at
/// another file, and a delete then takes that one. (`rclone lsjson` differs: it
/// makes the folder the `fs`.)
String? pathBelow(String folder, String path) {
  if (folder.isEmpty) return path;
  return path.startsWith('$folder/') ? path.substring(folder.length + 1) : null;
}

/// One entry found by a recursive scan, with its place in the remote. That is
/// worked out once here so nothing downstream builds a path from the pane's
/// folder.
@immutable
class SearchHit {
  const SearchHit({
    required this.entry,
    required this.parentPath,
    required this.relParent,
  });

  /// The entry; [RcloneFile.name] is its leaf.
  final RcloneFile entry;

  /// The folder it lives in, from the remote's root ('' = the root).
  final String parentPath;

  /// The same folder relative to where the search started ('' = there). What
  /// a result row shows, and what the query is matched against.
  final String relParent;

  String get absPath => joinPath(parentPath, entry.name);
}

/// The scan's answer as [SearchHit]s rooted at [basePath], capped at [cap].
/// Returns the hits and whether some are missing: the cap cut the list short, or
/// an entry is not in [basePath], and a guess where it is could hit another file.
(List<SearchHit>, bool) hitsFromListing(
  List<RcloneFile> files,
  String basePath, {
  int cap = kSearchScanCap,
}) {
  final out = <SearchHit>[];
  var missing = false;
  for (final f in files) {
    if (out.length >= cap) return (out, true);
    final rel = pathBelow(basePath, f.path);
    if (rel == null || rel.isEmpty) {
      missing = true;
      continue;
    }
    final slash = rel.lastIndexOf('/');
    final relParent = slash < 0 ? '' : rel.substring(0, slash);
    out.add(
      SearchHit(
        entry: f,
        parentPath: relParent.isEmpty
            ? basePath
            : joinPath(basePath, relParent),
        relParent: relParent,
      ),
    );
  }
  return (out, missing);
}

/// The words of [query], lower-cased. Every one of them has to match.
List<String> queryTokens(String query) => query
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .where((t) => t.isNotEmpty)
    .toList(growable: false);

/// The This-folder rule: every word of [query] appears in [name], ignoring
/// case. An empty query matches everything.
bool matchesName(String name, String query) {
  final tokens = queryTokens(query);
  if (tokens.isEmpty) return true;
  final n = name.toLowerCase();
  return tokens.every(n.contains);
}

/// The Subfolders rule: every word appears in the name OR in the folder path
/// below the search root, so `2024 holiday` finds `Photos/2024/holiday.jpg`.
///
/// Ranked so the likeliest result is first: the name starts with the first
/// word, then the name holds every word, then only the path does; folders
/// before files within each; then by path. An empty query matches nothing —
/// there is no point listing a quarter of a million rows nobody asked for.
List<SearchHit> matchHits(List<SearchHit> all, String query) {
  final tokens = queryTokens(query);
  if (tokens.isEmpty) return const [];
  final ranked = <(int, SearchHit, List<NameKey>)>[];
  for (final h in all) {
    final name = h.entry.name.toLowerCase();
    final rel = h.relParent.toLowerCase();
    var inName = true;
    var ok = true;
    for (final t in tokens) {
      if (name.contains(t)) continue;
      inName = false;
      if (!rel.contains(t)) {
        ok = false;
        break;
      }
    }
    if (!ok) continue;
    final rank = !inName ? 2 : (name.startsWith(tokens.first) ? 0 : 1);
    // Folder by folder, each in the order a folder lists its files.
    ranked.add((
      rank,
      h,
      [for (final part in h.absPath.split('/')) NameKey(part)],
    ));
  }
  ranked.sort((a, b) {
    final r = a.$1.compareTo(b.$1);
    if (r != 0) return r;
    final da = a.$2.entry.isDir, db = b.$2.entry.isDir;
    if (da != db) return da ? -1 : 1;
    final pa = a.$3, pb = b.$3;
    for (var i = 0; i < pa.length && i < pb.length; i++) {
      final byName = pa[i].compareTo(pb[i]);
      if (byName != 0) return byName;
    }
    return pa.length.compareTo(pb.length);
  });
  return [for (final r in ranked) r.$2];
}

/// What results can be sorted by. There are no dates (see [kRecursiveScanOpt]).
enum HitColumn { name, folder, type, size }

/// The order the user has given the results.
typedef HitOrder = ({HitColumn by, bool up});

/// [hits], which are the best ones first, in [order]. Like files, folders come
/// first and names go the way people count; equal ones go by name and then by
/// folder.
List<SearchHit> orderHits(List<SearchHit> hits, HitOrder? order) {
  if (order == null) return hits;
  final rows = [
    for (final h in hits)
      (
        hit: h,
        name: NameKey(h.entry.name),
        folder: NameKey(h.relParent),
        type: order.by == HitColumn.type
            ? NameKey(fileTypeLabel(h.entry))
            : null,
      ),
  ];
  rows.sort((a, b) {
    final (x, y) = (a.hit.entry, b.hit.entry);
    if (x.isDir != y.isDir) return x.isDir ? -1 : 1;
    final by = switch (order.by) {
      HitColumn.name => a.name.compareTo(b.name),
      HitColumn.folder => a.folder.compareTo(b.folder),
      HitColumn.type => a.type!.compareTo(b.type!),
      HitColumn.size => x.isDir ? 0 : x.size.compareTo(y.size),
    };
    if (by != 0) return order.up ? by : -by;
    final name = a.name.compareTo(b.name);
    return name != 0 ? name : a.folder.compareTo(b.folder);
  });
  return [for (final r in rows) r.hit];
}

/// The entries of [parentPath] among [all] — a result's folder-mates, which a
/// recursive scan has already listed. Rename checks names against them and
/// Quick Look walks them, so neither needs a listing of its own.
List<RcloneFile> siblingsIn(List<SearchHit> all, String parentPath) => [
  for (final h in all)
    if (h.parentPath == parentPath) h.entry,
];

/// One pane's search, beside its filter text ([BrowserState.filter] holds the
/// query for both scopes — one box, one string).
@immutable
class PaneSearch {
  const PaneSearch({
    this.scope = SearchScope.folder,
    this.open = false,
    this.status = SearchScanStatus.idle,
    this.hits = const [],
    this.scanned = 0,
    this.truncated = false,
    this.hiddenNames = 0,
    this.leftOut = 0,
    this.error,
    this.startedAt,
    this.selectedPath,
    this.selectedIsDir,
    this.order,
  });

  final SearchScope scope;

  /// Whether the phone/TV header shows the box instead of the breadcrumb. The
  /// desktop toolbar's box is always there and ignores it.
  final bool open;

  final SearchScanStatus status;

  /// The ranked matches of the current query in the scan (Subfolders only).
  final List<SearchHit> hits;

  /// How many entries the scan found (the denominator of "n matches in N").
  final int scanned;

  /// True when the scan hit [kSearchScanCap] and the rest was not searched.
  final bool truncated;

  /// Names a crypt remote could not decrypt during the scan — results may be
  /// missing them, and the search says so instead of a confident "No matches".
  final int hiddenNames;

  /// Matches that are not in [hits] because they are hidden items and the
  /// layout does not show those.
  final int leftOut;

  final String? error;

  /// When the running scan began, for the elapsed clock.
  final DateTime? startedAt;

  /// The highlighted result (full path). One at a time: bulk operations on
  /// results are a later phase of the plan.
  final String? selectedPath;

  /// Whether that is a folder, or null when nobody said. An object store can
  /// have a file and a folder of one path.
  final bool? selectedIsDir;

  bool isSelected(SearchHit hit) =>
      selectedPath != null && isSelectedAs(hit.absPath, hit.entry.isDir);

  bool isSelectedAs(String path, bool isDir) =>
      path == selectedPath && isDir == (selectedIsDir ?? isDir);

  SearchHit? get selectedHit =>
      selectedPath == null ? null : hits.where(isSelected).firstOrNull;

  /// How [hits] are sorted; the best matches come first when null.
  final HitOrder? order;

  bool get inSubfolders => scope == SearchScope.subfolders;

  PaneSearch copyWith({
    SearchScope? scope,
    bool? open,
    SearchScanStatus? status,
    List<SearchHit>? hits,
    int? scanned,
    bool? truncated,
    int? hiddenNames,
    int? leftOut,
    String? error,
    bool clearError = false,
    DateTime? startedAt,
    String? selectedPath,
    bool? selectedIsDir,
    bool clearSelected = false,
    HitOrder? order,
  }) => PaneSearch(
    scope: scope ?? this.scope,
    open: open ?? this.open,
    status: status ?? this.status,
    hits: hits ?? this.hits,
    scanned: scanned ?? this.scanned,
    truncated: truncated ?? this.truncated,
    hiddenNames: hiddenNames ?? this.hiddenNames,
    leftOut: leftOut ?? this.leftOut,
    error: clearError ? null : (error ?? this.error),
    startedAt: startedAt ?? this.startedAt,
    selectedPath: clearSelected ? null : (selectedPath ?? this.selectedPath),
    // About that path only.
    selectedIsDir: clearSelected
        ? null
        : selectedPath == null
        ? this.selectedIsDir
        : selectedIsDir,
    order: order ?? this.order,
  );
}

/// Cancels a running recursive scan — the same shape as `CompareJob`.
class SearchJob {
  RcloneClient? _client;
  int? _jobid;
  bool _cancelled = false;

  bool get cancelled => _cancelled;

  /// Stops the scan on the engine. Safe before the job exists and safe twice.
  Future<void> cancel() async {
    _cancelled = true;
    final c = _client;
    final j = _jobid;
    if (c == null || j == null) return;
    try {
      await RcApi(c).job.stop(j);
    } catch (_) {
      // Best effort: the job may already have finished.
    }
  }
}

/// Lists [basePath] on [fs] recursively as an ASYNC job and waits for it.
///
/// The synchronous form is what the old Search dialog used, and it failed on
/// exactly the remotes worth searching: every rpc carries a 30-second timeout.
/// Each poll here is a fast call, and the job id makes Cancel real. Returns
/// null when [job] was cancelled.
Future<List<RcloneFile>?> scanRecursive(
  RcloneClient client,
  String fs,
  String basePath, {
  required SearchJob job,
  Duration pollEvery = const Duration(milliseconds: 400),
}) async {
  final api = RcApi(client);
  final started = await api.operations.listAsync(
    fs,
    basePath,
    opt: kRecursiveScanOpt,
  );
  final jobid = (started['jobid'] as num?)?.toInt();
  // An engine that answered inline is still an answer.
  if (jobid == null) return RcOperations.parseList(started) ?? const [];
  job
    .._client = client
    .._jobid = jobid;
  if (job.cancelled) {
    await job.cancel(); // cancelled between dispatch and attach
    return null;
  }
  while (true) {
    await Future<void>.delayed(pollEvery);
    if (job.cancelled) return null;
    final st = await api.job.status(jobid);
    if (st['finished'] != true) continue;
    if (st['success'] != true) {
      // A stopped job reports failure; that is a cancel, not a fault.
      if (job.cancelled) return null;
      final err = (st['error'] ?? '').toString();
      throw RcloneException('operations/list', err.isEmpty ? 'failed' : err);
    }
    final out = st['output'];
    return RcOperations.parseList(
          out is Map ? out.cast<String, dynamic>() : const <String, dynamic>{},
        ) ??
        const [];
  }
}

/// State and paging loop for giant S3 folders loaded in parts (way c).
///
/// This is a fall-through from step 1: it starts only after the normal job has
/// not finished in time and the cloud is a plain S3 remote with a static key.
/// Any failure here restores step 1.
library;

import 'package:flutter/foundation.dart';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/remote.dart';
import 's3_pager.dart';
export 's3_pager.dart'
    show
        S3UnsupportedNameException,
        checkS3NameParts,
        isSafeS3NamePart,
        s3FolderTarget,
        S3NameTaken;

/// How long the normal (step 1) listing may run before a plain S3 folder falls
/// through to direct paging. Tests lower this.
Duration bigFolderFallthrough = const Duration(seconds: 8);

/// Rows the first paging chunk loads before showing the notice, and how many
/// more each scroll/load-more chunk adds.
const int kBigFolderFirstChunk = 5000;
const int kBigFolderChunk = 5000;

/// The most rows a partial listing holds.
const int kBigFolderMaxRows = 100000;

/// The partial-listing state shown in the notice and used to qualify actions.
@immutable
class BigFolderState {
  const BigFolderState({
    this.more = false,
    this.loading = false,
    this.capped = false,
    this.stopped = false,
    this.startsWith = '',
    this.loadError = false,
    this.nameError,
    this.refreshError = false,
    this.filterError = false,
    this.filterText = '',
    this.unsupportedName = false,
  });

  /// More pages remain on the server.
  final bool more;

  /// A chunk is in flight.
  final bool loading;

  /// Reached [kBigFolderMaxRows] rows with more pages remaining.
  final bool capped;

  /// The user pressed Stop; loaded rows stay, marked incomplete.
  final bool stopped;

  /// The S3 name-prefix filter active for this listing ('' = none).
  final String startsWith;

  /// The last load-more chunk failed; rows stay and Try again continues from
  /// the page that failed.
  final bool loadError;

  /// Why the "Name starts with" text was refused (no request was made).
  final String? nameError;

  /// A refresh failed; the old rows and partial mark stay, with Try again.
  final bool refreshError;

  /// A "Name starts with" request failed; the old view stays and [filterText]
  /// is kept for Try again.
  final bool filterError;
  final String filterText;

  /// A later chunk had a name rclone would show differently; listing stopped
  /// for good with a plain explanation.
  final bool unsupportedName;

  /// Whether this listing is not the whole folder (part of it or filtered).
  bool get incomplete =>
      more ||
      capped ||
      stopped ||
      startsWith.isNotEmpty ||
      refreshError ||
      filterError ||
      unsupportedName;

  BigFolderState copyWith({
    bool? more,
    bool? loading,
    bool? capped,
    bool? stopped,
    String? startsWith,
    bool? loadError,
    String? nameError,
    bool clearNameError = false,
    bool? refreshError,
    bool? filterError,
    String? filterText,
    bool? unsupportedName,
  }) => BigFolderState(
    more: more ?? this.more,
    loading: loading ?? this.loading,
    capped: capped ?? this.capped,
    stopped: stopped ?? this.stopped,
    startsWith: startsWith ?? this.startsWith,
    loadError: loadError ?? this.loadError,
    nameError: clearNameError ? null : (nameError ?? this.nameError),
    refreshError: refreshError ?? this.refreshError,
    filterError: filterError ?? this.filterError,
    filterText: filterText ?? this.filterText,
    unsupportedName: unsupportedName ?? this.unsupportedName,
  );
}

/// UTF-8 byte order (equivalently Unicode code point order), the order S3
/// returns keys in. No allocation: names are compared code point by code point,
/// so one 100,000-row merge stays cheap on the UI thread.
int compareS3NameOrder(String a, String b) {
  var i = 0;
  var j = 0;
  while (i < a.length && j < b.length) {
    final ca = a.codeUnitAt(i);
    final cb = b.codeUnitAt(j);
    if (ca == cb) {
      i++;
      j++;
      continue;
    }
    final sa = ca >= 0xD800 && ca <= 0xDBFF;
    final sb = cb >= 0xD800 && cb <= 0xDBFF;
    if (sa != sb) return sa ? 1 : -1;
    if (sa) {
      final pa =
          0x10000 + ((ca - 0xD800) << 10) + (a.codeUnitAt(i + 1) - 0xDC00);
      final pb =
          0x10000 + ((cb - 0xD800) << 10) + (b.codeUnitAt(j + 1) - 0xDC00);
      if (pa != pb) return pa < pb ? -1 : 1;
      i += 2;
      j += 2;
      continue;
    }
    return ca < cb ? -1 : 1;
  }
  final la = a.length - i;
  final lb = b.length - j;
  return la == lb ? 0 : (la < lb ? -1 : 1);
}

/// Files before a folder of the same name, as S3 orders `foo` before `foo/`.
int compareS3FileOrder(RcloneFile a, RcloneFile b) {
  final c = compareS3NameOrder(a.name, b.name);
  if (c != 0) return c;
  if (a.isDir != b.isDir) return a.isDir ? 1 : -1;
  return 0;
}

/// Merges two lists already in S3 order, preserving that order for equal names.
List<RcloneFile> mergeS3Ordered(
  List<RcloneFile> existing,
  List<RcloneFile> added,
) {
  if (existing.isEmpty) return List.of(added);
  if (added.isEmpty) return existing;
  final out = <RcloneFile>[];
  var i = 0;
  var j = 0;
  while (i < existing.length && j < added.length) {
    if (compareS3FileOrder(existing[i], added[j]) <= 0) {
      out.add(existing[i++]);
    } else {
      out.add(added[j++]);
    }
  }
  if (i < existing.length) out.addAll(existing.skip(i));
  if (j < added.length) out.addAll(added.skip(j));
  return out;
}

/// One S3 page entry as the app row rclone's own listing would make it.
///
/// Only direct children of [folder] are kept; nested keys from a prefix cut are
/// not rows of this folder. A name rclone would encode differently throws, so
/// the caller falls back to step 1.
RcloneFile? s3EntryToFile(
  S3PageEntry e, {
  required String folder,
  required String folderPrefix,
}) {
  String join(String name) => folder.isEmpty ? name : '$folder/$name';
  if (e.isPrefix) {
    final p = e.prefix!;
    if (!p.startsWith(folderPrefix)) return null;
    if (p == folderPrefix) return null; // the folder's own prefix
    final rel = p.substring(folderPrefix.length);
    if (rel.isEmpty) return null;
    final body = rel.endsWith('/') ? rel.substring(0, rel.length - 1) : rel;
    final parts = body.split('/');
    for (final part in parts) {
      if (!isSafeS3NamePart(part)) {
        throw const S3UnsupportedNameException('unsupported object name');
      }
    }
    if (parts.length != 1) return null;
    return RcloneFile(
      name: parts.single,
      path: join(parts.single),
      isDir: true,
      size: 0,
    );
  }
  final key = e.key!;
  if (!key.startsWith(folderPrefix)) return null;
  final rel = key.substring(folderPrefix.length);
  if (rel.isEmpty) return null; // key equal to the folder's own prefix
  final trailing = rel.endsWith('/');
  final body = trailing ? rel.substring(0, rel.length - 1) : rel;
  final parts = body.split('/');
  for (final part in parts) {
    if (!isSafeS3NamePart(part)) {
      throw const S3UnsupportedNameException('unsupported object name');
    }
  }
  if (parts.length != 1) return null;
  final name = parts.single;
  if (trailing) {
    if (e.size != 0) {
      throw const S3UnsupportedNameException('unsupported object name');
    }
    return RcloneFile(name: name, path: join(name), isDir: true, size: 0);
  }
  return RcloneFile(
    name: name,
    path: join(name),
    isDir: false,
    size: e.size,
    modTime: e.lastModified,
  );
}

/// A chunk that failed after some pages were already fetched: those rows are
/// kept and the token still points at the failed page.
class BigFolderChunkInterrupted extends S3PagingException {
  const BigFolderChunkInterrupted(
    super.message,
    this.rows, {
    this.unsupportedName = false,
  });
  final List<RcloneFile> rows;

  /// The page held a name rclone would show differently.
  final bool unsupportedName;
}

/// A direct-paging session for one folder/filter. It owns a pager only through
/// its caller; the pager's key never leaves the pager.
class BigFolderPagingSession {
  BigFolderPagingSession({
    required this.pager,
    required this.remote,
    required this.folder,
    required this.startsWith,
  }) : _target =
           s3FolderTarget(folder) ??
           (throw const S3PagingException('no folder to page')) {
    if (startsWith.isNotEmpty) checkS3NameParts(startsWith);
    if (startsWith.contains('/')) _done = true;
  }

  final S3Pager pager;
  final Remote remote;
  final String folder;
  final String startsWith;
  final ({String bucket, String prefix}) _target;
  String? _token;
  bool _done = false;
  bool _capped = false;
  final Set<String> _tokens = {};
  final Set<(bool, String)> _seenRows = {};
  int _emptyPages = 0;

  String get bucket => _target.bucket;
  String get folderPrefix => _target.prefix;
  String get queryPrefix => '$folderPrefix$startsWith';
  bool get more => !_done && !_capped;
  bool get capped => _capped;

  /// Load up to [wantRows] new rows, never letting the caller exceed
  /// [maxRows] total rows. Stops at end of listing or the memory cap.
  ///
  /// A failure after an earlier page in the same chunk throws
  /// [BigFolderChunkInterrupted] carrying the rows already fetched; the token
  /// stays on the failed page so the next call fetches it again.
  Future<List<RcloneFile>> loadChunk({
    required int wantRows,
    required int currentRows,
    int maxRows = kBigFolderMaxRows,
  }) async {
    if (_done || _capped) return const [];
    final out = <RcloneFile>[];
    while (out.length < wantRows && !_done && !_capped) {
      final left = maxRows - currentRows - out.length;
      if (left <= 0) {
        _capped = true;
        break;
      }
      final S3Page page;
      try {
        page = await pager.fetchPage(
          bucket: bucket,
          prefix: queryPrefix,
          continuation: _token,
        );
      } on S3PagingException catch (e) {
        if (out.isEmpty) rethrow;
        throw BigFolderChunkInterrupted(e.message, List.unmodifiable(out));
      } catch (_) {
        if (out.isEmpty) {
          throw const S3PagingException('listing failed');
        }
        throw BigFolderChunkInterrupted(
          'listing failed',
          List.unmodifiable(out),
        );
      }
      // Map and check the whole page before committing any of it. A bad row,
      // token or marker leaves _seenRows, _token and the page counters
      // untouched, and rows from earlier pages in this chunk are returned.
      try {
        String? next;
        if (page.truncated) {
          next = page.nextToken;
          if (next == null || next.isEmpty) {
            throw const S3PagingException('truncated page without next token');
          }
          if (pager.listVersion == 1 &&
              _token != null &&
              compareS3NameOrder(next, _token!) <= 0) {
            throw const S3PagingException('listing marker did not advance');
          }
          if (_tokens.contains(next)) {
            throw const S3PagingException('repeated continuation token');
          }
        }
        final mapped = <RcloneFile>[];
        final seenHere = <(bool, String)>{};
        for (final e in page.entries) {
          final f = s3EntryToFile(
            e,
            folder: folder,
            folderPrefix: folderPrefix,
          );
          if (f == null) continue;
          final key = (f.isDir, f.path);
          if (_seenRows.contains(key) || !seenHere.add(key)) continue;
          mapped.add(f);
        }
        final emptyPages = mapped.isEmpty && page.truncated
            ? _emptyPages + 1
            : 0;
        if (emptyPages > 10) {
          throw const S3PagingException('empty pages keep coming');
        }
        if (mapped.length > left) {
          final taken = mapped.take(left).toList(growable: false);
          _seenRows.addAll(taken.map((f) => (f.isDir, f.path)));
          _emptyPages = emptyPages;
          _token = next;
          if (next != null) _tokens.add(next);
          _capped = true;
          out.addAll(taken);
          break;
        }
        _seenRows.addAll(mapped.map((f) => (f.isDir, f.path)));
        _emptyPages = emptyPages;
        out.addAll(mapped);
        if (!page.truncated) {
          _done = true;
          _token = null;
          break;
        }
        _tokens.add(next!);
        _token = next;
      } on S3UnsupportedNameException catch (e) {
        if (out.isEmpty) rethrow;
        throw BigFolderChunkInterrupted(
          e.message,
          List.unmodifiable(out),
          unsupportedName: true,
        );
      } on S3PagingException catch (e) {
        if (out.isEmpty) rethrow;
        throw BigFolderChunkInterrupted(
          e.message,
          List.unmodifiable(out),
          unsupportedName: e is S3UnsupportedNameException,
        );
      } catch (_) {
        if (out.isEmpty) {
          throw const S3PagingException('listing failed');
        }
        throw BigFolderChunkInterrupted(
          'listing failed',
          List.unmodifiable(out),
        );
      }
    }
    return out;
  }
}

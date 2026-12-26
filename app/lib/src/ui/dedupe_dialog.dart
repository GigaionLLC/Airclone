import 'package:airclone_rc/airclone_rc.dart';
import '../state/display_name.dart';
import 'package:flutter/material.dart';

import '../rclone/models/remote.dart';
import '../state/cloud_placeholder.dart';
import '../state/dedupe.dart';
import '../state/pane_search.dart' show pathBelow;
import '../state/server_links.dart';
import '../state/tree_state.dart' show leafOf, parentOf;
import 'delete_action.dart' show DeleteDone, DeleteItem;
import 'dialog_body.dart';
import 'format.dart';
import 'op_failure.dart';
import 'size_total.dart';
import 'theme/tokens.dart';
import 'overflow_name.dart';

/// Deletes copies on a disk of this computer. Null when the user said no.
typedef DedupeDelete =
    Future<DeleteDone?> Function(BuildContext context, List<DeleteItem> copies);

/// Finds content-identical files (same size + hash) under [basePath] and lets
/// the user keep one copy per group and delete the rest. Deletion targets each
/// copy by its path via `operations/deletefile`, so files that share one path
/// (Google Drive allows it) are left out, and counted. [onChanged] is
/// called after any deletion so the caller can refresh the pane.
///
/// [deleteLocal] does the deleting instead, questions included, on a disk of this
/// computer, where copies go to the bin.
Future<void> showDedupeDialog(
  BuildContext context, {
  required RcloneClient client,
  required Remote remote,
  required String fs,
  required String label,
  required String basePath,
  required Future<void> Function() onChanged,
  DedupeDelete? deleteLocal,
}) => showDialog<void>(
  context: context,
  // Closed only via the (busy-guarded) X — never scrim-tap mid-delete.
  barrierDismissible: false,
  builder: (_) => _DedupeDialog(
    client: client,
    remote: remote,
    fs: fs,
    label: label,
    basePath: basePath,
    onChanged: onChanged,
    deleteLocal: deleteLocal,
  ),
);

class _DedupeDialog extends StatefulWidget {
  const _DedupeDialog({
    required this.client,
    required this.remote,
    required this.fs,
    required this.label,
    required this.basePath,
    required this.onChanged,
    this.deleteLocal,
  });
  final RcloneClient client;
  final Remote remote;
  final String fs;
  final String label;
  final String basePath;
  final Future<void> Function() onChanged;
  final DedupeDelete? deleteLocal;

  @override
  State<_DedupeDialog> createState() => _DedupeDialogState();
}

class _DedupeDialogState extends State<_DedupeDialog> {
  bool _scanning = false;
  bool _deleting = false;
  String? _error;
  String? _status;
  bool _statusFailed = false;
  List<DupGroup>? _groups;

  /// Files that share a path with another one; see [sharedPaths].
  int _leftOut = 0;

  /// Per-group index of the copy to KEEP (default 0); the rest are deleted.
  final _keep = <int, int>{};

  /// Groups the user opted out of (keep every copy).
  final _skip = <int>{};

  int _gen = 0;

  /// [status] stays up as the outcome of what was done just before, in the
  /// error colour when some of it [failed].
  Future<void> _scan({String? status, bool failed = false}) async {
    final g = ++_gen;
    setState(() {
      _scanning = true;
      _error = null;
      _status = status;
      _statusFailed = failed;
      _groups = null;
      _leftOut = 0;
      _keep.clear();
      _skip.clear();
    });
    try {
      // Guard: on a LOCAL backend, the recursive content-hash scan below reads
      // every file — which HYDRATES any online-only cloud placeholder (Proton
      // Drive / OneDrive / iCloud "Files On-Demand") in scope, silently
      // downloading it in full. Detect those first WITHOUT hydrating (a
      // metadata-only list never hydrates) and require explicit consent, with the
      // total bytes, before the hashing pass touches their content.
      // NOT `type == 'local'`. A crypt/alias remote over a local path reports
      // its wrapper type, so gating on that skipped the probe AND the consent
      // prompt and went straight to the hashing pass - the single worst thing
      // this dialog can do. isLocalBacked() follows the chain; null means
      // unresolved (config not read yet, or union/combine, which are not
      // followed) and is treated as "might be local", because being wrong the
      // other way downloads the tree.
      final localBacked = isLocalBacked(widget.remote);
      if (localBacked != false && widget.remote.type != 'local') {
        // Backed by local storage through a wrapper. Per-file placeholder
        // checks are unreliable here - a crypt remote's paths are the DECRYPTED
        // names, which do not exist on disk under those names - so ask once for
        // the whole scan rather than pretend to enumerate.
        final probe = await RcApi(widget.client).operations.list(
          widget.fs,
          widget.basePath,
          opt: const {'recurse': true, 'showHash': false, 'noModTime': true},
        );
        if (g != _gen || !mounted) return;
        var count = 0;
        final sizes = <int>[];
        for (final f in probe) {
          if (f.isDir) continue;
          count++;
          sizes.add(f.size);
        }
        if (g != _gen || !mounted) return;
        if (count > 0) {
          final ok = await _confirmHydrate(
            count,
            SizeTotal.ofSizes(sizes),
            wrapper: true,
          );
          if (!ok || g != _gen || !mounted) {
            if (mounted && g == _gen) {
              setState(() {
                _scanning = false;
                _statusFailed = false;
                _status = 'Scan cancelled - nothing was downloaded.';
              });
            }
            return;
          }
        }
      }
      if (widget.remote.type == 'local') {
        final probe = await widget.client.rpc('operations/list', {
          'fs': widget.fs,
          'remote': widget.basePath,
          'opt': {'recurse': true, 'showHash': false, 'noModTime': true},
        });
        if (g != _gen || !mounted) return;
        var onlineCount = 0;
        final onlineSizes = <int>[];
        // How many entries we could actually resolve to a filesystem path, and
        // the totals if we could not. A named local remote configured without a
        // root (`localdisk:`) has no root to join onto, so a RELATIVE browse
        // path resolves to nothing - and "nothing resolved" then read as
        // "nothing is online-only", which is the same silent yes as before.
        // That is the one remote shape that actually points at a sync root on a
        // typical Windows setup, so it is the case that matters most.
        var resolved = 0;
        var allCount = 0;
        final allSizes = <int>[];
        for (final item in (probe['list'] as List? ?? const [])) {
          final m = (item as Map).cast<String, dynamic>();
          if ((m['IsDir'] ?? false) as bool) continue;
          // The whole path from the top of the remote, see [pathBelow].
          final within = (m['Path'] ?? '') as String;
          final entry = RcloneFile.fromJson(m);
          allCount++;
          allSizes.add(entry.size);
          if (localAbsolutePath(widget.remote, within) != null) resolved++;
          // The map came straight from operations/list, so on web it
          // already carries the host's answer; rebuilding the entry is how
          // that reaches the guard instead of being discarded here.
          if (wouldHydrateOnRead(widget.remote, within, entry: entry)) {
            onlineCount++;
            onlineSizes.add(entry.size);
          }
        }
        if (g != _gen || !mounted) return;
        if (resolved == 0 && allCount > 0) {
          // We proved nothing. Ask about the whole scan rather than report a
          // confident zero we never established.
          final ok = await _confirmHydrate(
            allCount,
            SizeTotal.ofSizes(allSizes),
            wrapper: true,
          );
          if (!ok || g != _gen || !mounted) {
            if (mounted && g == _gen) {
              setState(() {
                _scanning = false;
                _statusFailed = false;
                _status = 'Scan cancelled - nothing was downloaded.';
              });
            }
            return;
          }
        } else if (onlineCount > 0) {
          final ok = await _confirmHydrate(
            onlineCount,
            SizeTotal.ofSizes(onlineSizes),
          );
          if (!ok || g != _gen || !mounted) {
            if (mounted && g == _gen) {
              setState(() {
                _scanning = false;
                _statusFailed = false;
                _status = 'Scan cancelled — nothing was downloaded.';
              });
            }
            return;
          }
        }
      }
      final res = await widget.client.rpc('operations/list', {
        // An SFTP server shows a link as what it leads to. That is no second
        // copy, and deleting one of the two can delete the only file.
        'fs': await ServerLinks(widget.client).without(widget.fs),
        'remote': widget.basePath,
        'opt': {'recurse': true, 'showHash': true, 'noModTime': true},
      });
      if (g != _gen || !mounted) return;
      final items = [
        for (final item in (res['list'] as List? ?? const []))
          (item as Map).cast<String, dynamic>(),
      ];
      final shared = sharedPaths(items);
      final linked = linkedPaths(items);
      final files = <DupFile>[];
      var leftOut = 0;
      for (final m in items) {
        final f = DupFile.fromJson(m);
        // Not in this folder: nothing to offer for a delete.
        if (f == null || pathBelow(widget.basePath, f.path) == null) continue;
        if (shared.contains(f.path)) {
          leftOut++;
        } else if (!linked.contains(f.path)) {
          files.add(f);
        }
      }
      final groups = findDuplicateGroups(files);
      setState(() {
        _scanning = false;
        _leftOut = leftOut;
        _groups = groups;
      });
    } catch (e) {
      if (g != _gen || !mounted) return;
      setState(() {
        _scanning = false;
        _error = failureReason(e);
      });
    }
  }

  /// Consent gate shown when a scan would hydrate online-only cloud files.
  Future<bool> _confirmHydrate(
    int count,
    SizeTotal total, {
    bool wrapper = false,
  }) async {
    final c = AircloneTheme.of(context);
    final size = total.label;
    final n =
        '${count == 1 ? '1 file' : '$count files'} in this folder'
        '${size == null ? '' : ' ($size)'}';
    return await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            scrollable: true,
            backgroundColor: c.surfaceRaised,
            title: const Text('Download online-only files?'),
            content: Text(
              wrapper
                  ? '$n sit on local '
                        'storage through this remote. If that storage is a '
                        'sync folder (Proton Drive, OneDrive, iCloud), files '
                        'kept online-only will be DOWNLOADED in full. Which '
                        'ones cannot be told apart from here, so this counts '
                        'all of them. Continue?'
                  : '$n live only in the '
                        'cloud. Comparing file contents to find duplicates '
                        'will DOWNLOAD them in full to this device. Continue?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Download & scan'),
              ),
            ],
          ),
        ) ??
        false;
  }

  /// The copies queued for deletion across all non-skipped groups.
  List<DupFile> _targets() {
    final groups = _groups ?? const [];
    final out = <DupFile>[];
    for (var gi = 0; gi < groups.length; gi++) {
      if (_skip.contains(gi)) continue;
      final keep = _keep[gi] ?? 0;
      final files = groups[gi].files;
      for (var fi = 0; fi < files.length; fi++) {
        if (fi != keep) out.add(files[fi]);
      }
    }
    return out;
  }

  /// The copies through [_DedupeDialog.deleteLocal].
  Future<void> _deleteLocal(DedupeDelete delete, List<DupFile> targets) async {
    setState(() {
      _deleting = true;
      _error = null;
      _status = null;
    });
    DeleteDone? done;
    try {
      done = await delete(context, [
        for (final t in targets)
          (
            parentPath: parentOf(t.path),
            file: RcloneFile(
              name: leafOf(t.path),
              path: t.path,
              isDir: false,
              size: t.size,
            ),
          ),
      ]);
      if (done?.report != null) await widget.onChanged();
    } catch (_) {
      // Refreshing the pane must not leave this dialog busy.
    }
    if (!mounted) return;
    setState(() => _deleting = false);
    if (done == null) return;
    final deleted = done.report?.deleted ?? 0;
    await _scan(
      status:
          done.said ??
          'Deleted $deleted duplicate ${deleted == 1 ? 'copy' : 'copies'}.',
      failed: done.problem != null,
    );
  }

  Future<void> _delete() async {
    final targets = _targets();
    if (targets.isEmpty) return;
    if (widget.deleteLocal case final delete?) {
      return _deleteLocal(delete, targets);
    }
    final ok = await _confirm(targets.length);
    if (!ok || !mounted) return;
    setState(() {
      _deleting = true;
      _error = null;
      _status = null;
    });
    var done = 0;
    var failed = 0;
    String? firstError;
    for (final t in targets) {
      try {
        await RcApi(widget.client).operations.deleteFile(widget.fs, t.path);
        done++;
      } catch (e) {
        failed++;
        firstError ??= failureReason(e);
      }
    }
    // Pane refresh is best-effort — never let it strand the dialog as busy.
    try {
      await widget.onChanged();
    } catch (_) {
      /* ignore */
    }
    if (!mounted) return;
    setState(() => _deleting = false);
    // Re-scan so the list reflects what's left, and keep saying what happened.
    await _scan(
      status: failed == 0
          ? 'Deleted $done duplicate ${done == 1 ? 'copy' : 'copies'}.'
          : 'Deleted $done; $failed could not be removed ($firstError).',
      failed: failed > 0,
    );
  }

  Future<bool> _confirm(int n) async {
    final c = AircloneTheme.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        backgroundColor: c.surfaceRaised,
        title: const Text('Delete duplicates?'),
        content: Text(
          'Permanently delete $n duplicate ${n == 1 ? 'copy' : 'copies'}? '
          'One copy of each file is kept. This cannot be undone.',
          style: TextStyle(color: c.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Delete $n'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final busy = _scanning || _deleting;
    return PopScope(
      // Block Escape/back while a scan or delete is in flight.
      canPop: !busy,
      child: Dialog(
        backgroundColor: c.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
        ),
        child: DialogBody(
          width: 640,
          height: 560,
          child: Padding(
            padding: const EdgeInsets.all(Space.x4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.content_copy_outlined,
                      size: 18,
                      color: c.primary,
                    ),
                    const SizedBox(width: Space.x2),
                    Expanded(
                      child: OverflowName(
                        'Find duplicates in ${widget.label}',
                        style: TextStyle(
                          color: c.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, size: 18),
                      color: c.textMuted,
                    ),
                  ],
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: Space.x3),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: Space.x1),
                              Text(
                                'Matches files with identical content (size + hash). Remotes '
                                'that expose no file hashes can’t be scanned.',
                                style: TextStyle(
                                  color: c.textFaint,
                                  fontSize: 11,
                                ),
                              ),
                              if (_leftOut > 0) ...[
                                const SizedBox(height: Space.x1),
                                Text(
                                  '${_leftOut == 1 ? '1 file was' : '$_leftOut files were'} '
                                  'left out: another file in the same folder has the same '
                                  'name, so the wrong one could be deleted.',
                                  style: TextStyle(
                                    color: c.warning,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      _body(c),
                    ],
                  ),
                ),
                const SizedBox(height: Space.x2),
                _footer(c),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A sliver, under the words about it: with large text on a small phone there
  /// is no room for both.
  Widget _body(AircloneColors c) {
    final groups = _groups;
    if (!_scanning && _error == null && (groups?.isNotEmpty ?? false)) {
      return SliverList.builder(
        itemCount: groups!.length,
        itemBuilder: (_, gi) => _groupTile(c, groups[gi], gi),
      );
    }
    return SliverFillRemaining(
      hasScrollBody: false,
      child: _scanning
          ? _centered(c, spinner: true, text: 'Scanning… (computing hashes)')
          : _error != null
          ? Center(
              child: Text(
                _error!,
                style: TextStyle(color: c.error, fontSize: 12),
              ),
            )
          : _centered(
              c,
              text: groups == null
                  ? 'Scan this folder to find duplicate files.'
                  : 'No duplicates found. 🎉',
            ),
    );
  }

  Widget _groupTile(AircloneColors c, DupGroup g, int gi) {
    final keep = _keep[gi] ?? 0;
    final skipped = _skip.contains(gi);
    return Container(
      margin: const EdgeInsets.only(bottom: Space.x2),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.x3, Space.x2, Space.x2, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    g.size < 0
                        ? '${g.files.length} copies · size unknown'
                        : '${g.files.length} copies · ${humanSize(g.size)} each · '
                              '${humanSize(g.reclaimable)} reclaimable',
                    style: TextStyle(color: c.textMuted, fontSize: 11),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    skipped ? _skip.remove(gi) : _skip.add(gi);
                  }),
                  child: Text(
                    skipped ? 'Include' : 'Skip group',
                    style: TextStyle(color: c.textMuted, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          for (var fi = 0; fi < g.files.length; fi++)
            _fileRow(c, g, gi, fi, keep, skipped),
          const SizedBox(height: Space.x1),
        ],
      ),
    );
  }

  Widget _fileRow(
    AircloneColors c,
    DupGroup g,
    int gi,
    int fi,
    int keep,
    bool skipped,
  ) {
    final f = g.files[fi];
    final isKeep = fi == keep;
    final willDelete = !skipped && !isKeep;
    return InkWell(
      onTap: skipped ? null : () => setState(() => _keep[gi] = fi),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 3),
        child: Row(
          children: [
            // Tap the row to choose the copy to keep; this is the indicator.
            Padding(
              padding: const EdgeInsets.only(right: Space.x2),
              child: Icon(
                isKeep
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 18,
                color: skipped
                    ? c.textFaint
                    : (isKeep ? c.primary : c.textMuted),
              ),
            ),
            Expanded(
              child: Text(
                displayName(pathBelow(widget.basePath, f.path) ?? f.path),
                style: TextStyle(
                  color: willDelete ? c.textFaint : c.text,
                  fontSize: 12,
                  decoration: willDelete ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            const SizedBox(width: Space.x2),
            Text(
              isKeep ? 'keep' : (skipped ? '' : 'delete'),
              style: TextStyle(
                color: isKeep ? c.success : c.error,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footer(AircloneColors c) {
    final groups = _groups;
    final targets = groups == null ? const <DupFile>[] : _targets();
    final reclaim = SizeTotal.ofSizes(targets.map((f) => f.size)).label;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Space.x2,
      runSpacing: Space.x2,
      children: [
        // On a line of its own where it does not fit beside the buttons.
        if (_status != null)
          Text(
            _status!,
            style: TextStyle(
              color: _statusFailed ? c.error : c.success,
              fontSize: 12,
            ),
          )
        else
          Text(
            groups == null || groups.isEmpty
                ? ''
                : reclaim == null
                ? '${targets.length} marked'
                : '${targets.length} marked · $reclaim to free',
            style: TextStyle(color: c.textMuted, fontSize: 12),
          ),
        Wrap(
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            OutlinedButton(
              onPressed: (_scanning || _deleting) ? null : _scan,
              child: Text(groups == null ? 'Scan' : 'Re-scan'),
            ),
            FilledButton(
              onPressed: (_deleting || _scanning || targets.isEmpty)
                  ? null
                  : _delete,
              child: _deleting
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text('Delete ${targets.length}'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _centered(
    AircloneColors c, {
    bool spinner = false,
    required String text,
  }) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (spinner) ...[
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(height: Space.x3),
          ],
          Text(
            displayText(text),
            style: TextStyle(color: c.textFaint, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

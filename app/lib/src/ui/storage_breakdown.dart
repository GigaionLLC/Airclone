import 'dart:async';

import '../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browser_controller.dart';
import '../state/file_ops.dart';
import 'dialog_body.dart';
import 'size_total.dart';
import 'theme/tokens.dart';

/// Shows where space goes in the current folder: each subfolder sized via
/// `operations/size`, sorted largest-first with a relative bar.
Future<void> showStorageBreakdown(
  BuildContext context,
  WidgetRef ref,
  int index,
) => showDialog<void>(
  context: context,
  builder: (_) => _StorageBreakdownDialog(index: index),
);

class _Row {
  const _Row(this.name, this.bytes, this.count, this.size);
  final String name;
  final int bytes;
  final int count;
  final SizeTotal size;
}

class _StorageBreakdownDialog extends ConsumerStatefulWidget {
  const _StorageBreakdownDialog({required this.index});
  final int index;
  @override
  ConsumerState<_StorageBreakdownDialog> createState() =>
      _StorageBreakdownDialogState();
}

class _StorageBreakdownDialogState
    extends ConsumerState<_StorageBreakdownDialog> {
  List<_Row>? _rows;
  String? _error;
  bool _partial = false;
  final _job = CompareJob();

  /// How many folders are gone through at once. Each is a whole tree.
  static const _atOnce = 8;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    unawaited(_job.cancel());
    super.dispose();
  }

  Future<void> _run() async {
    final state = ref.read(paneProvider(widget.index));
    final partial = state.isBigFolderIncomplete;
    final remote = state.remote;
    if (remote == null) {
      setState(() => _error = 'No remote open.');
      return;
    }
    // Hidden folders too: they take room like any other.
    final dirs = [
      for (final e in state.entries)
        if (e.isDir && matchesName(e.name, state.filter)) e,
    ];
    final ops = ref.read(fileOpsProvider);
    try {
      final rows = <_Row>[];
      final left = dirs.iterator;
      Future<void> next() async {
        while (left.moveNext()) {
          final name = left.current.name;
          final sub = state.path.isEmpty ? name : '${state.path}/$name';
          final (count, bytes, :sizeless) = await ops.folderSize(
            '${remote.fs}$sub',
            job: _job,
          );
          final size = SizeTotal.measured(bytes, sizeless: sizeless);
          rows.add(_Row(name, bytes, count, size));
        }
      }

      await Future.wait([
        for (var i = 0; i < _atOnce; i++) next(),
      ], eagerError: true);
      rows.sort((a, b) => b.bytes.compareTo(a.bytes));
      if (mounted) {
        setState(() {
          _rows = rows;
          _partial = partial;
        });
      }
    } catch (e) {
      // There is no answer without this one, so the others are not needed.
      unawaited(_job.cancel());
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final rows = _rows;
    final maxBytes = (rows != null && rows.isNotEmpty && rows.first.bytes > 0)
        ? rows.first.bytes
        : 1;
    final total = SizeTotal.sum([
      for (final r in rows ?? const <_Row>[]) r.size,
    ]);
    final totalLabel = total.label == null
        ? 'total size unknown'
        : '${total.label} total';
    return AlertDialog(
      backgroundColor: c.surfaceRaised,
      title: const Text('Storage breakdown'),
      content: DialogBody(
        width: 460,
        height: 420,
        child: _error != null
            ? Text(_error!, style: TextStyle(color: c.error, fontSize: 12))
            : rows == null
            ? const Center(
                child: SizedBox(
                  height: 22,
                  width: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : rows.isEmpty
            ? Center(
                child: Text(
                  'No subfolders here.',
                  style: TextStyle(color: c.textFaint, fontSize: 12),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${rows.length} folders · $totalLabel'
                    '${_partial ? ' · loaded folders only' : ''}',
                    style: TextStyle(color: c.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: Space.x2),
                  Expanded(
                    child: ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) => _bar(c, rows[i], maxBytes),
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _bar(AircloneColors c, _Row r, int maxBytes) {
    final frac = maxBytes > 0 && r.bytes > 0
        ? (r.bytes / maxBytes).clamp(0.0, 1.0)
        : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.folder_outlined, size: 14, color: c.primary),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  displayName(r.name),
                  style: TextStyle(color: c.text, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                r.size.label ?? '—',
                style: TextStyle(color: c.textMuted, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 4,
              backgroundColor: c.surfaceSunken,
              color: c.primary,
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../state/jobs_controller.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/transfers.dart';
import '../layout_kit/transfers_open.dart';
import '../recent_activity_panel.dart';
import '../theme/tokens.dart';
import 'explorer_compact_sheet.dart';
import 'explorer_style.dart';
import 'explorer_transfers.dart';
import 'explorer_transfers_parts.dart';

/// The transfers and what was transferred before, as a sheet.
Future<void> showExplorerCompactTransfers(BuildContext context) async {
  final seen = ProviderScope.containerOf(
    context,
  ).read(seenTransfersProvider.notifier);
  await showExplorerCompactPage<void>(
    context,
    const ExplorerCompactText(child: ExplorerCompactTransfers()),
  );
  // On closing: what finished while it was open was seen as well.
  seen.markAll();
}

class ExplorerCompactTransfers extends ConsumerStatefulWidget {
  const ExplorerCompactTransfers({super.key});

  @override
  ConsumerState<ExplorerCompactTransfers> createState() =>
      _ExplorerCompactTransfersState();
}

class _ExplorerCompactTransfersState
    extends ConsumerState<ExplorerCompactTransfers> {
  bool _recent = false;
  final _open = <int>{};

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.x4),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: SegmentedButton<bool>(
              style: const ButtonStyle(
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: Space.x3, vertical: 16),
                ),
                visualDensity: VisualDensity.standard,
              ),
              segments: const [
                ButtonSegment(value: false, label: Text('Transfers')),
                ButtonSegment(value: true, label: Text('Recent')),
              ],
              selected: {_recent},
              showSelectedIcon: false,
              onSelectionChanged: (to) => setState(() => _recent = to.first),
            ),
          ),
        ),
        const SizedBox(height: Space.x2),
        Divider(height: 1, thickness: 1, color: s.c.border),
        Expanded(child: _recent ? const RecentActivityPanel() : _transfers(s)),
        if (!_recent) ...[
          Divider(height: 1, thickness: 1, color: s.c.border),
          KitOpenTransfersSwitch(
            style: TextStyle(fontSize: 13, color: s.c.text),
            accent: s.c.primary,
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: Space.x3),
          ),
        ],
      ],
    );
  }

  Widget _transfers(ExplorerStyle s) {
    final all = ref.watch(transfersProvider);
    final paused = ref.watch(queuePausedProvider);
    if (all.isEmpty) {
      return Center(
        child: Text(
          'No transfers',
          style: TextStyle(fontSize: 12, color: s.c.textMuted),
        ),
      );
    }
    final flat = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      visualDensity: VisualDensity.standard,
      textStyle: barButtonText(context),
    );
    final buttons = [
      if (paused || all.any((t) => t.waiting > 0))
        TextButton(
          style: flat,
          onPressed: ref.read(queuePausedProvider.notifier).toggle,
          child: Text(paused ? 'Resume queue' : 'Pause queue'),
        ),
      if (all.any((t) => t.jobs.any((j) => j.isFinished)))
        TextButton(
          style: flat,
          onPressed: ref.read(jobsControllerProvider.notifier).clearFinished,
          child: const Text('Clear finished'),
        ),
    ];
    // One entry per line, so that a transfer of thousands of items builds only
    // what is on screen.
    final lines = <(KitTransfer, Job?)>[
      for (final t in all.reversed) ...[
        (t, null),
        if (_open.contains(t.id) && t.jobs.length > 1)
          for (final j in t.jobs) (t, j),
      ],
    ];
    return ListView.builder(
      itemCount: lines.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return Wrap(alignment: WrapAlignment.end, children: buttons);
        }
        final (t, job) = lines[i - 1];
        if (job != null) {
          return TransferItemRow(key: ValueKey(job.id), job: job);
        }
        return Column(
          key: ValueKey('transfer ${t.id}'),
          mainAxisSize: MainAxisSize.min,
          children: [
            if (i > 1) Divider(height: 1, thickness: 1, color: s.c.border),
            TransferRow(
              transfer: t,
              expanded: _open.contains(t.id),
              onExpand: () =>
                  setState(() => _open.remove(t.id) || _open.add(t.id)),
            ),
          ],
        );
      },
    );
  }
}

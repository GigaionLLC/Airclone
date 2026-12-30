/// The notice line in the file area for big-folder listings.
///
/// Step 1: a listing runs as a job with a live count and Stop; S3 folders over
/// 1,000 rows show upload dates and say so (their exact dates would need one
/// request per file).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browse_listing.dart';
import '../state/browser_controller.dart';
import 'theme/tokens.dart';

class BigFolderNotice extends ConsumerWidget {
  const BigFolderNotice({super.key, required this.pane});

  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(paneProvider(pane));
    final remote = s.remote;
    if (remote == null) return const SizedBox.shrink();
    final c =
        Theme.of(context).extension<AircloneTheme>()?.colors ??
        AircloneColors.light;

    if (s.loading && s.listingCount != null) {
      return _NoticeBar(
        icon: Icons.hourglass_top_rounded,
        color: c.info,
        text: 'Loading folder… at least ${s.listingCount} items listed.',
        action: TextButton(
          onPressed: ref.read(paneProvider(pane).notifier).stop,
          child: const Text('Stop'),
        ),
      );
    }

    if (!s.loading &&
        usesServerDates(remote) &&
        s.entries.length > kRealDateFolderLimit) {
      return _NoticeBar(
        icon: Icons.info_outline,
        color: c.info,
        text:
            'Showing upload dates. Exact file dates are not loaded in folders '
            'with more than 1,000 items.',
      );
    }
    return const SizedBox.shrink();
  }
}

class _NoticeBar extends StatelessWidget {
  const _NoticeBar({
    required this.icon,
    required this.color,
    required this.text,
    this.action,
  });

  final IconData icon;
  final Color color;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Container(
      color: color.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x3,
        vertical: Space.x1,
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Text(text, style: TextStyle(color: c.text, fontSize: 12)),
          ),
          ?action,
        ],
      ),
    );
  }
}

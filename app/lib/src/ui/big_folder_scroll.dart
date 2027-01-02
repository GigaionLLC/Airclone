/// Loads the next chunk of a partial S3 folder when a file area scrolls close
/// to its end. Wraps a file area; does nothing for ordinary folders.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browser_controller.dart';

class BigFolderScroll extends ConsumerWidget {
  const BigFolderScroll({super.key, required this.pane, required this.child});

  final int pane;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis != Axis.vertical) return false;
        final s = ref.read(paneProvider(pane));
        final bf = s.bigFolder;
        if (bf == null || !bf.more || bf.loading || bf.stopped || bf.capped) {
          return false;
        }
        if (n.metrics.pixels >= n.metrics.maxScrollExtent - 600) {
          ref.read(paneProvider(pane).notifier).loadMoreBigFolder();
        }
        return false;
      },
      child: child,
    );
  }
}

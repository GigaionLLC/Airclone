import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/thumbnail_load.dart';
import 'format.dart';
import 'theme/tokens.dart';

/// "Thumbnails 214 of 1,912", as "Load all in this folder" goes on.
String thumbnailLoadText(ThumbLoadProgress p) =>
    'Thumbnails ${groupedNumber(p.done)} of ${groupedNumber(p.total)}';

/// The part of a status bar that shows it, with Stop. Takes no room while
/// nothing is being loaded.
class ThumbnailLoadStatus extends ConsumerStatefulWidget {
  const ThumbnailLoadStatus({super.key, required this.style});
  final TextStyle style;

  /// The width beside the text itself.
  static const double frame = 2 * Space.x2 + _button;
  static const double _button = 44;

  static int _shown = 0;

  /// Whether a status bar is there to show it.
  static bool get isShown => _shown > 0;

  @override
  ConsumerState<ThumbnailLoadStatus> createState() =>
      _ThumbnailLoadStatusState();
}

class _ThumbnailLoadStatusState extends ConsumerState<ThumbnailLoadStatus> {
  @override
  void initState() {
    super.initState();
    ThumbnailLoadStatus._shown++;
  }

  @override
  void dispose() {
    ThumbnailLoadStatus._shown--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = ref.watch(thumbnailLoadProvider);
    if (at == null) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            thumbnailLoadText(at),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style,
          ),
        ),
        const SizedBox(width: Space.x2),
        Tooltip(
          message: 'Stop loading thumbnails',
          child: InkWell(
            onTap: ref.read(thumbnailLoadProvider.notifier).stop,
            borderRadius: BorderRadius.circular(Radii.sm),
            child: SizedBox(
              width: ThumbnailLoadStatus._button,
              child: Text(
                'Stop',
                maxLines: 1,
                textAlign: TextAlign.center,
                style: widget.style.copyWith(
                  color: AircloneTheme.of(context).primary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: Space.x2),
      ],
    );
  }
}

/// The same as a message over the page, for a layout without a status bar. It
/// goes when [loading] ends.
void showThumbnailLoadMessage(
  ScaffoldMessengerState? messenger,
  WidgetRef ref,
  Future<void> loading,
) {
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  final shown = messenger.showSnackBar(
    SnackBar(
      duration: const Duration(days: 1),
      content: Consumer(
        builder: (context, ref, _) =>
            Text(switch (ref.watch(thumbnailLoadProvider)) {
              final at? => thumbnailLoadText(at),
              null => 'Thumbnails',
            }),
      ),
      action: SnackBarAction(
        label: 'Stop',
        onPressed: ref.read(thumbnailLoadProvider.notifier).stop,
      ),
    ),
  );
  var gone = false;
  shown.closed.then((_) => gone = true);
  loading.whenComplete(() {
    if (!gone && messenger.mounted) shown.close();
  });
}

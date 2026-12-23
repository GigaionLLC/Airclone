import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// A thin progress bar; moving back and forth when [value] is null.
class TransferLine extends StatelessWidget {
  const TransferLine({super.key, required this.value, required this.color});

  final double? value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    Widget bar(double? v) => LinearProgressIndicator(
      value: v,
      minHeight: 4,
      color: color,
      backgroundColor: AircloneTheme.of(
        context,
      ).borderStrong.withValues(alpha: .5),
      borderRadius: BorderRadius.circular(Radii.full),
    );
    // The text beside it already says the percentage.
    return ExcludeSemantics(
      child: value == null
          ? bar(still ? 0 : null)
          : TweenAnimationBuilder<double>(
              tween: Tween(end: value),
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              builder: (_, v, _) => bar(v),
            ),
    );
  }
}

/// "45 seconds left", "3 min left", "2 h 5 min left".
String timeLeftLabel(Duration d) {
  if (d.inSeconds < 60) {
    return d.inSeconds == 1 ? '1 second left' : '${d.inSeconds} seconds left';
  }
  if (d.inMinutes < 60) return '${d.inMinutes} min left';
  return '${d.inHours} h ${d.inMinutes % 60} min left';
}

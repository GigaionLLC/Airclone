import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// [base] with what the Explorer layout changes for the whole window, so that
/// every dialog and message in it looks alike, whichever file it comes from:
/// small corners, small titles, and messages that float above the status bar.
///
/// [touch]: the bars are as high as a finger needs.
ThemeData explorerTheme(ThemeData base, {required bool touch}) {
  final c = base.extension<AircloneTheme>()!.colors;
  final card = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(Radii.md),
  );
  final shape = WidgetStatePropertyAll<OutlinedBorder>(
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
  );
  final button = ButtonStyle(shape: shape);
  return base.copyWith(
    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      shape: card,
      titleTextStyle: base.textTheme.titleMedium!.copyWith(
        color: c.text,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: base.textTheme.bodyMedium!.copyWith(
        color: c.text,
        fontSize: 13,
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        Space.x4,
        0,
        Space.x4,
        Space.x4,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      // No width: the theme fades from one layout to the other, and halfway a
      // width without the behavior is an error.
      shape: card,
      insetPadding: EdgeInsets.fromLTRB(
        Space.x4,
        Space.x2,
        Space.x4,
        touch ? 72 : 44,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(style: button),
    textButtonTheme: TextButtonThemeData(style: button),
    segmentedButtonTheme: SegmentedButtonThemeData(style: button),
  );
}

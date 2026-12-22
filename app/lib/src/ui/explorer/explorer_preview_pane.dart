import 'package:flutter/material.dart';

import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';
import 'explorer_style.dart';

/// The selected file itself, beside the files. Empty for now.
class ExplorerPreviewPane extends StatelessWidget {
  const ExplorerPreviewPane({super.key, required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return Container(
      width: width,
      padding: const EdgeInsets.all(Space.x4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: s.content,
        border: Border(left: BorderSide(color: s.c.border)),
      ),
      child: Text(
        'Select a file to preview.',
        textAlign: TextAlign.center,
        style: barButtonText(context).copyWith(color: s.c.textMuted),
      ),
    );
  }
}

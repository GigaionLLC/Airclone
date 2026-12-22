import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../theme/tokens.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_style.dart';

/// The preview of what is selected in [pane], as wide as the room it is given:
/// beside the files, and in the column view as the last column. It keeps its
/// room when there is nothing to preview. It draws no edge.
///
/// Stand-in: the icon and a few facts.
class MacPreview extends ConsumerWidget {
  const MacPreview({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(paneProvider(pane));
    final scope = CommandScope(context, ref, pane: pane);
    final s = MacStyle.of(context);
    final one = scope.one;
    final count = scope.files.length;
    return ColoredBox(
      color: s.preview,
      child: Padding(
        padding: const EdgeInsets.all(Space.x4),
        child: one == null
            ? Center(
                child: Text(
                  count == 0 ? 'Nothing selected' : '$count items selected',
                  textAlign: TextAlign.center,
                  style: s.text(13, color: s.previewLabel),
                ),
              )
            : ListView(
                children: [
                  Center(
                    child: MacFileIcon(file: one.file, size: MacSizes.iconBox),
                  ),
                  const SizedBox(height: Space.x3),
                  MacName(
                    one.file.name,
                    lines: 3,
                    style: s.text(13, weight: FontWeight.w600),
                  ),
                  for (final (label, value) in [
                    ('Kind', macKind(one.file)),
                    ('Size', macSize(one.file)),
                    ('Modified', macDate(context, one.file.modTime)),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(top: Space.x2),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$label  ',
                              style: TextStyle(color: s.previewLabel),
                            ),
                            TextSpan(text: value),
                          ],
                        ),
                        style: s.text(11, color: s.previewValue),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

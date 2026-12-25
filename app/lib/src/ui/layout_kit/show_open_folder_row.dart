import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/layout_options.dart';
import '../theme/tokens.dart';

/// The switch for [LayoutOptions.showOpenFolder], for a layout whose side bar is
/// a tree.
class ShowOpenFolderSettingsRow extends ConsumerWidget {
  const ShowOpenFolderSettingsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x4),
      child: MergeSemantics(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Show the open folder in the side bar',
                    style: TextStyle(color: c.text, fontSize: 13),
                  ),
                  Text(
                    'The side bar opens down to the folder you are in. What you '
                    'opened there yourself stays open.',
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.x2),
            Switch(
              value: ref.watch(
                layoutOptionsProvider.select((o) => o.showOpenFolder),
              ),
              onChanged: (on) => ref
                  .read(layoutOptionsProvider.notifier)
                  .change((o) => o.copyWith(showOpenFolder: on)),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/explorer_places.dart';
import '../../state/layout_options.dart';
import '../theme/tokens.dart';
import 'explorer_side.dart';

/// The switch for the group [kExplorerPlaces], on Windows only.
class ExplorerPlacesSettingsRow extends ConsumerWidget {
  const ExplorerPlacesSettingsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(explorerPlacesReaderProvider) == null) {
      return const SizedBox();
    }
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
                    'Show “$kExplorerPlaces” in the navigation pane',
                    style: TextStyle(color: c.text, fontSize: 13),
                  ),
                  Text(
                    'The Quick access of Windows Explorer, and the folders of '
                    'OneDrive and other cloud programs. You change it in '
                    'Explorer, and Airclone follows.',
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.x2),
            Switch(
              value: ref.watch(
                layoutOptionsProvider.select((o) => o.explorerPlaces),
              ),
              onChanged: (on) => ref
                  .read(layoutOptionsProvider.notifier)
                  .change((o) => o.copyWith(explorerPlaces: on)),
            ),
          ],
        ),
      ),
    );
  }
}

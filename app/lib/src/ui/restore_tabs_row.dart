import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/restore_tabs.dart';
import '../state/app_layout.dart';
import 'theme/tokens.dart';

/// The switch for [restoreTabsProvider] in Appearance settings.
class RestoreTabsSettingsRow extends ConsumerWidget {
  const RestoreTabsSettingsRow({super.key});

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
                    'Continue where I left off',
                    style: TextStyle(color: c.text, fontSize: 13),
                  ),
                  Text(
                    ref.watch(chosenLayoutProvider) == AppLayout.airclone
                        ? 'When Airclone starts, open the last folder.'
                        : 'When Airclone starts, open the folders, tabs and '
                              'split views of last time.',
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.x2),
            Switch(
              value: ref.watch(restoreTabsProvider),
              onChanged: ref.read(restoreTabsProvider.notifier).set,
            ),
          ],
        ),
      ),
    );
  }
}

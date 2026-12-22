import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/app_commands.dart';
import '../layout_kit/transfers.dart';
import 'mac_button.dart';
import 'mac_icons.dart';

/// The transfers in the toolbar.
///
/// Stand-in: opens and closes the list under the files.
class MacTransfersButton extends ConsumerWidget {
  const MacTransfersButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final text = ref.watch(transferSummaryProvider).text;
    final scope = CommandScope(context, ref);
    return MacCapsule(
      children: [
        MacToolbarButton(
          glyph: Glyph.transfers,
          label: 'Transfers',
          tooltip: text.isEmpty ? null : text,
          on: AppCommands.transfersPanel.isOn!(scope),
          onPressed: () =>
              AppCommands.transfersPanel.call(CommandScope(context, ref)),
        ),
      ],
    );
  }
}

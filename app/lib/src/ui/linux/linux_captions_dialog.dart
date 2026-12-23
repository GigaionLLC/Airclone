import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/linux_options.dart';
import '../commands/app_commands.dart';
import 'linux_dialog.dart';

/// What stands under the names in the grid, in the order of this list. A change
/// shows at once. For `linuxSpec`.
Future<void> showLinuxCaptions(CommandScope s) => showLinuxDialog<void>(
  s,
  label: 'Captions',
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final on = ref.watch(linuxOptionsProvider.select((o) => o.captions));
      return LinuxChoices(
        title: 'Captions',
        text: 'What stands under the names in the grid.',
        children: [
          for (final c in LinuxCaption.values)
            LinuxSwitchRow(
              label: c.label,
              on: on.contains(c),
              autofocus: c == LinuxCaption.values.first,
              onChanged: (show) => ref
                  .read(linuxOptionsProvider.notifier)
                  .change(
                    (o) => o.copyWith(
                      captions: [
                        for (final x in LinuxCaption.values)
                          if (x == c ? show : o.captions.contains(x)) x,
                      ],
                    ),
                  ),
            ),
        ],
      );
    },
  ),
);

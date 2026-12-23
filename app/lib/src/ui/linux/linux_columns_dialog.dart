import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/linux_options.dart';
import '../commands/app_commands.dart';
import 'linux_dialog.dart';

/// Which columns the list has beside the name. A change shows at once. For
/// `linuxSpec`.
Future<void> showLinuxColumns(CommandScope s) => showLinuxDialog<void>(
  s,
  label: 'Visible columns',
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final on = ref.watch(linuxOptionsProvider.select((o) => o.columns));
      return LinuxChoices(
        title: 'Visible columns',
        text:
            'What the list shows beside the name. Where there is little room, '
            'size and date stand under the name.',
        children: [
          for (final c in LinuxColumn.values)
            LinuxSwitchRow(
              label: c.label,
              on: on.contains(c),
              autofocus: c == LinuxColumn.values.first,
              onChanged: (show) => ref
                  .read(linuxOptionsProvider.notifier)
                  .change(
                    (o) => o.copyWith(
                      columns: {
                        for (final x in LinuxColumn.values)
                          if (x == c ? show : o.columns.contains(x)) x,
                      },
                    ),
                  ),
            ),
        ],
      );
    },
  ),
);

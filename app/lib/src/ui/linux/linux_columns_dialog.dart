import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/linux_options.dart';
import '../commands/app_commands.dart';

/// Which columns the list has beside the name. A change shows at once. For
/// `linuxSpec`.
///
/// Stand-in: a plain dialog.
Future<void> showLinuxColumns(CommandScope s) => showDialog<void>(
  context: s.context,
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final on = ref.watch(linuxOptionsProvider).columns;
      return AlertDialog(
        title: const Text('Visible columns'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final c in LinuxColumn.values)
                SwitchListTile(
                  title: Text(c.label),
                  value: on.contains(c),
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
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      );
    },
  ),
);

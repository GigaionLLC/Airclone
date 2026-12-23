import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/linux_options.dart';
import '../commands/app_commands.dart';

/// What stands under the names in the grid. A change shows at once. For
/// `linuxSpec`.
///
/// Stand-in: a plain dialog, in which the lines keep one order.
Future<void> showLinuxCaptions(CommandScope s) => showDialog<void>(
  context: s.context,
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final on = ref.watch(linuxOptionsProvider).captions;
      return AlertDialog(
        title: const Text('Captions'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final c in LinuxCaption.values)
                SwitchListTile(
                  title: Text(c.label),
                  value: on.contains(c),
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

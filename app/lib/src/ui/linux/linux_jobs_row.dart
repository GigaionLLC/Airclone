/// The running jobs, in the side bar and, while that is not on the screen, as a
/// button. One of the two is always in sight: a job, a failure or a limit must
/// never be hidden by the size of the window.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/app_commands.dart';
import '../layout_kit/transfers.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_sidebar_row.dart';
import 'linux_style.dart';

/// At the bottom of the side bar. Nothing while there is nothing to say.
///
/// Stand-in: says nothing of a bandwidth limit or of the engine, and opens the
/// list under the files instead of a bubble.
class LinuxJobsRow extends ConsumerWidget {
  const LinuxJobsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(transferSummaryProvider).text;
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: LinuxSizes.sidebarInset),
      child: LinuxSidebarRow(
        glyph: Glyph.transfers,
        label: text,
        onTap: () =>
            AppCommands.transfersPanel.call(CommandScope(context, ref)),
      ),
    );
  }
}

/// The same small, for the header and for the strip at the bottom. Nothing while
/// there is nothing to say.
class LinuxJobsButton extends ConsumerWidget {
  const LinuxJobsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(transferSummaryProvider).text;
    if (text.isEmpty) return const SizedBox.shrink();
    return LinuxButton(
      glyph: Glyph.transfers,
      label: text,
      onPressed: () =>
          AppCommands.transfersPanel.call(CommandScope(context, ref)),
    );
  }
}

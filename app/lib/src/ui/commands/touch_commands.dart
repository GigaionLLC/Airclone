import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/jobs_controller.dart';
import 'app_commands.dart';

/// Shared commands for a form where items are first picked with a finger, and
/// then something is done with them: that ends the selection.
abstract final class TouchCommands {
  /// The console where there is no room for it below the files: under the same
  /// name it gets a tab to itself.
  static final console = consoleWhen((_) => true);

  static AppCommand consoleWhen(bool Function(CommandScope s) when) =>
      AppCommand(
        id: AppCommands.consoleTab.id,
        label: AppCommands.console.label,
        icon: AppCommands.consoleTab.icon,
        applies: (s) => when(s) && AppCommands.consoleTab.applies(s),
        run: AppCommands.consoleTab.run,
      );

  /// Ends the selection, which has done its work, and says what comes next:
  /// there is no paste button in sight. [next] tells where it is.
  static AppCommand staging(AppCommand base, String did, String next) =>
      AppCommand(
        id: base.id,
        label: base.label,
        icon: base.icon,
        blocked: base.blocked,
        run: (s) {
          final n = _count(s.files.length);
          base.run!(s);
          s.controller.clearSelection();
          _show(ScaffoldMessenger.maybeOf(s.context), '$did $n. $next');
        },
      );

  static String _count(int n) => n == 1 ? '1 item' : '$n items';

  static void _show(ScaffoldMessengerState? messages, String text) => messages
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// The places of [to], which is "Copy to" or "Move to". Once one is chosen
  /// and the transfer is there, the selection ends: it has done its work.
  static List<List<AppCommand>> send(CommandScope s, AppCommand to) => [
    for (final group in to.children!(s))
      [for (final c in group) _sending(c, move: to == AppCommands.moveTo)],
  ];

  static AppCommand _sending(AppCommand base, {required bool move}) =>
      AppCommand(
        id: base.id,
        label: base.label,
        icon: base.icon,
        detail: base.detail,
        blocked: base.blocked,
        run: (s) async {
          final ctrl = s.controller;
          // The view it was started from may be gone by the time it is done.
          final messages = ScaffoldMessenger.maybeOf(s.context);
          final tab = ctrl.currentTab;
          final picked = s.state.selected;
          final last = s.ref.read(jobsControllerProvider).lastOrNull?.id;
          var started = false;
          final all = ProviderScope.containerOf(s.context);
          final jobs = all.listen(jobsControllerProvider, (_, now) {
            final job = now.lastOrNull;
            if (started || job == null || job.id == last) return;
            started = true;
            if (identical(ctrl.currentTab, tab) &&
                setEquals(s.ref.read(paneProvider(s.pane)).selected, picked)) {
              ctrl.clearSelection();
            }
          });
          try {
            await base.run!(s);
          } finally {
            jobs.close();
          }
          // Counted now: some may have been left out for their names.
          final sent = [
            for (final job in all.read(jobsControllerProvider))
              if (last == null || job.id > last) job,
          ];
          if (sent.isEmpty) return;
          // The one before the last / or : is the folder.
          final where = sent.first.dest.replaceFirst(
            RegExp(r'[/:][^/:]*$'),
            '',
          );
          _show(
            messages,
            '${move ? 'Moving' : 'Copying'} ${_count(sent.length)} to $where.',
          );
        },
      );
}

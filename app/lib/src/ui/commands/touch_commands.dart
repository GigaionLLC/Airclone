import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/jobs_controller.dart';
import 'app_commands.dart';

/// Shared commands for a form where items are first picked with a finger, and
/// then something is done with them: that ends the selection.
abstract final class TouchCommands {
  /// Ends the selection, which has done its work, and says what comes next:
  /// there is no paste button in sight. [next] tells where it is.
  static AppCommand staging(AppCommand base, String did, String next) =>
      AppCommand(
        id: base.id,
        label: base.label,
        icon: base.icon,
        blocked: base.blocked,
        run: (s) {
          final n = _items(s);
          base.run!(s);
          s.controller.clearSelection();
          _say(s, '$did $n. $next');
        },
      );

  static String _items(CommandScope s) =>
      s.files.length == 1 ? '1 item' : '${s.files.length} items';

  static void _say(CommandScope s, String text) =>
      ScaffoldMessenger.maybeOf(s.context)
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
          final n = _items(s);
          final ctrl = s.controller;
          final tab = ctrl.currentTab;
          final picked = s.state.selected;
          final last = s.ref.read(jobsControllerProvider).lastOrNull?.id;
          var started = false;
          final jobs = ProviderScope.containerOf(s.context).listen(
            jobsControllerProvider,
            (_, all) {
              final job = all.lastOrNull;
              if (started || job == null || job.id == last) return;
              started = true;
              if (identical(ctrl.currentTab, tab) &&
                  setEquals(
                    s.ref.read(paneProvider(s.pane)).selected,
                    picked,
                  )) {
                ctrl.clearSelection();
              }
              // The one before the last / or : is the folder.
              final to = job.dest.replaceFirst(RegExp(r'[/:][^/:]*$'), '');
              _say(s, '${move ? 'Moving' : 'Copying'} $n to $to.');
            },
          );
          try {
            await base.run!(s);
          } finally {
            jobs.close();
          }
        },
      );
}

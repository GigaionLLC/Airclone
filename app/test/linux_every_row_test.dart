/// Presses every row of every menu of the Linux Style layout, submenus too, and
/// answers no question: nothing may break, and nothing may be written or deleted
/// by a single press.
library;

import 'dart:async';

import 'package:airclone/src/state/replacement_check.dart';
import 'package:airclone/src/state/archive_command.dart';
import 'package:airclone/src/state/archive_service.dart';
import 'package:airclone/src/ui/layout_kit/menu.dart';
import 'package:airclone/src/ui/linux/linux_menus.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// What each menu is about.
final _menus = <String, (LinuxMenu, CommandScope Function(Shell shell))>{
  'a file': (LinuxMenu.item, (s) => s.scope()),
  'an archive': (LinuxMenu.item, (s) => s.scope()),
  'a folder': (LinuxMenu.item, (s) => s.scope()),
  'several': (LinuxMenu.item, (s) => s.scope()),
  'empty space': (LinuxMenu.empty, (s) => s.scope(background: true)),
  'the open folder': (LinuxMenu.folder, (s) => s.scope(background: true)),
  'the view': (LinuxMenu.view, (s) => s.scope()),
  'the app': (LinuxMenu.main, (s) => s.scope()),
  'a remote': (
    LinuxMenu.place,
    (s) => s.scope(place: const CommandPlace(PlaceKind.cloud, kBox)),
  ),
  'a disk': (
    LinuxMenu.place,
    (s) => s.scope(place: CommandPlace(PlaceKind.disk, kDisk.remote)),
  ),
  'a tab': (LinuxMenu.tab, (s) => s.scope(clickedTab: 1)),
};

const _picked = {
  'a file': {'Notes.txt'},
  'an archive': {'Backup.zip'},
  'a folder': {'Budget'},
  'several': {'Notes.txt', 'Budget', 'Song.mp3'},
};

/// The real one starts rclone.
class _Archives extends ArchiveService {
  _Archives(super.ref);
  @override
  Future<String> listContents(ArchiveCommand cmd) async => 'inside.txt';
  @override
  Future<int> runJob(
    ArchiveCommand cmd, {
    bool replaces = false,
    ReplacementCheck? approval,
  }) async => 0;
}

/// It fetches the file and hands it to the system.
const _leavesTheApp = {'Open in another app\u2026'};

/// The rows that can be pressed, as the names on the way to them.
List<List<String>> _paths(List<KitMenuEntry> rows) => [
  for (final r in rows)
    if (r is KitMenuItem && r.blocked == null)
      if (_leavesTheApp.contains(r.label))
        ...const <List<String>>[]
      else if (r.children case final below?)
        for (final path in _paths(below())) [r.label, ...path]
      else
        [r.label],
];

void main() {
  for (final MapEntry(key: about, value: (menu, scope)) in _menus.entries) {
    testWidgets('every row of the menu of $about', (t) async {
      Future<Shell> pump() async {
        final shell = await pumpLinux(
          t,
          client: linuxSample(),
          overrides: [archiveServiceProvider.overrideWith(_Archives.new)],
        );
        await shell.pane(0).navigateTo('Projects');
        await t.pumpAndSettle();
        await shell.press(_K.keyT, ctrl: true);
        shell.pane(0).setSelection(_picked[about] ?? const {'Plan.md'});
        await t.pumpAndSettle();
        return shell;
      }

      var shell = await pump();
      final all = _paths(linuxMenuRows(scope(shell), linuxMenuGroups(menu)));
      expect(all, isNotEmpty);
      for (final path in all) {
        shell = await pump();
        shell.client.calls.clear();
        final s = scope(shell);
        unawaited(showLinuxMenu(s.context, menu, s, at: const Offset(400, 60)));
        await t.pumpAndSettle();
        for (final name in path) {
          final row = find.text(name).last;
          await t.ensureVisible(row);
          await t.tap(row);
          await t.pumpAndSettle(
            const Duration(milliseconds: 100),
            EnginePhase.sendSemanticsUpdate,
            const Duration(seconds: 20),
          );
        }
        if (const {
          'Move to\u2026',
          'Copy to\u2026',
          'Duplicate',
        }.contains(path[path.length > 1 ? path.length - 2 : 0])) {
          // One for each item, from the folder it is in.
          expect(
            {
              for (final (_, p) in shell.client.calls)
                if (p case {'srcFs': final fs, 'srcRemote': final from})
                  '$fs$from',
            },
            path.last == 'Choose a folder\u2026'
                ? isEmpty
                : {for (final name in _picked[about]!) 'work:Projects/$name'},
            reason: path.join(' > '),
          );
        } else {
          expect(shell.client.writes, isEmpty, reason: path.join(' > '));
        }
        expect(t.takeException(), isNull, reason: path.join(' > '));
        // Whatever window it opened can be left.
        for (var i = 0; i < 3; i++) {
          await shell.press(_K.escape);
        }
        // Its own button is the only way out of this one.
        if (path.last == 'Find duplicate files\u2026') {
          await t.tap(find.byIcon(Icons.close).last);
          await t.pumpAndSettle();
        }
        expect(find.byType(Dialog), findsNothing, reason: path.join(' > '));
        expect(t.takeException(), isNull, reason: 'left $path');
        await t.pumpWidget(const SizedBox());
        await t.pumpAndSettle();
      }
    }, variant: shellPlatform);
  }
}

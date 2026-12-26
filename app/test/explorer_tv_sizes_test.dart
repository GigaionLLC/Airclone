/// Every page of the television form at 960 x 540, light and dark, at normal and
/// at twice the text size, and whether everything the app can do has a place in
/// it. With `--dart-define=shots=true` it leaves pictures of all of them.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/thumbnail_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_menu_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_tv_menu.dart';
import 'package:airclone/src/ui/explorer/explorer_tv_shell.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_names.dart';
import 'support/tv_remote.dart';

const _jobs = [
  Job(
    id: 1,
    type: JobType.copy,
    source: 'box:Photos/Summer',
    dest: 'work:Backup/Summer',
    status: JobStatus.success,
    bytes: 100,
    total: 100,
  ),
  Job(
    id: 2,
    type: JobType.move,
    source: 'work:Films/A very long film name that goes on and on.mkv',
    dest: 'X:/Films/A very long film name that goes on and on.mkv',
    status: JobStatus.failed,
    error: 'dial tcp: i/o timeout',
  ),
  Job(
    id: 3,
    type: JobType.copy,
    source: 'work:Films/Third film.mp4',
    dest: 'box:Films/Third film.mp4',
    status: JobStatus.running,
    bytes: 450 << 20,
    total: 1000 << 20,
    speedBps: 12.0 * (1 << 20),
  ),
];

void main() {
  for (final brightness in Brightness.values) {
    for (final text in const [1.0, 2.0]) {
      testWidgets(
        'every page, ${brightness.name}, ${(text * 100).round()}% text',
        (t) async {
          final r = await TvRemote.start(t, brightness: brightness, text: text);
          Future<void> shot(String page) =>
              r.shot('${brightness.name}_${text.round()}00_$page');

          // Not through the engine, which would finish them at once.
          final jobs = r.container.read(jobsControllerProvider.notifier);
          // ignore: invalid_use_of_protected_member
          jobs.state = _jobs;
          await r.settle();
          r.expectFocus('at the start');
          await shot('this_pc');
          await r.goTo('Add a remote');
          await r.left();
          await r.goTo('work');
          await r.menu();
          await shot('place_menu');
          await r.walk(LogicalKeyboardKey.arrowDown);
          await r.back();
          await r.ok();
          await r.down();
          await shot('files');
          await r.goTo('Budget');
          await r.menu();
          await shot('item_menu');
          await r.walk(LogicalKeyboardKey.arrowDown);
          await r.ok();
          await r.goTo('View');
          await r.ok();
          await shot('view_menu');
          await r.goTo('Pictures');
          await r.ok();
          await shot('pictures');
          await r.menu();
          await r.goTo('Properties');
          await r.ok();
          await shot('details');
          await r.walk(LogicalKeyboardKey.arrowDown);
          await r.back();
          await r.menu();
          await r.goTo('Select');
          await r.ok();
          await shot('selected');
          await r.up(3);
          await r.goTo('Actions');
          await r.back();
          await r.goTo('Search');
          await r.ok();
          t.testTextInput.enterText('nothing like this');
          await r.settle();
          await shot('no_matches');
          await r.down(2);
          await r.back();
          await r.back();
          await r.left();
          await r.goTo('Transfers');
          await shot('rail');
          await r.ok();
          expect(r.at, startsWith('Copying Third film.mp4'));
          await shot('transfers');
          await r.walk(LogicalKeyboardKey.arrowDown);
          await r.left();
          await r.goTo('Settings');
          await r.ok();
          await shot('settings');
          final seen = await r.walk(LogicalKeyboardKey.arrowDown);
          expect(seen.length, greaterThan(8), reason: 'to its end: $seen');
          await shot('settings_end');
          await r.back();
          r.expectFocus('back on the files');
          await endTv(t);
        },
        variant: tvPlatform,
      );
    }
  }

  testWidgets('everything the app can do has a place', (t) async {
    final r = await TvRemote.start(t);
    r.client.features = {'PublicLink': true, 'CleanUp': true, 'Move': true};
    final reached = <String>{};
    void take(List<ExplorerMenuEntry> rows) {
      for (final row in explorerTvRows(rows).whereType<ExplorerMenuItem>()) {
        reached.add(row.label);
        if (row.children case final children?) take(children());
      }
    }

    // Read off the panels as they open, This PC first.
    Future<void> open(Future<void> Function() by) async {
      await by();
      take(
        t.widget<ExplorerTvMenuPanel>(find.byType(ExplorerTvMenuPanel)).rows,
      );
      await r.back();
    }

    await open(r.menu); // a folder of this television
    await r.goTo('Disk');
    await open(r.menu);
    await r.goTo('work');
    await open(r.menu);
    await r.ok();
    await r.settle();
    await open(r.menu); // a folder
    // Something on the clipboard and a second tab, for what needs them.
    await r.goTo('Budget');
    await r.menu();
    await r.goTo(RegExp(r'Copy$'));
    await r.ok();
    await open(r.menu); // a file, and from there the folder it is in
    await r.goTo('Films');
    await r.menu();
    await r.goTo('Open in new tab');
    await r.ok();
    await r.back(); // nothing to go back to in a new tab
    await r.menu();
    await r.goTo('This folder');
    await r.ok();
    await r.goTo('Pin to');
    await r.ok();
    await open(r.menu);

    final home = t.state<ConsumerState<HomeScreen>>(find.byType(HomeScreen));
    final s = CommandScope(home.context, home.ref);
    // On the rail or a button in sight, or without a use here; see
    // explorer_tv_commands.dart.
    final elsewhere = {
      AppCommands.settings: 'on the rail',
      AppCommands.showTransfers: 'on the rail',
      AppCommands.transfersPanel: 'on the rail',
      AppCommands.navPane: 'the rail is always there',
      AppCommands.back: 'the Back key',
      AppCommands.selectNone: 'the Back key, and a button',
      AppCommands.palette: 'for a keyboard',
      AppCommands.keyboardHelp: 'for a keyboard',
      AppCommands.editAddress: 'for a keyboard',
      AppCommands.sort: 'Sort by',
      AppCommands.show: 'its three parts are listed here',
      AppCommands.details: 'Properties',
      AppCommands.consoleTab: 'Console, which is a tab here',
      AppCommands.previewPane: 'Preview fills the screen here',
      AppCommands.transfer: 'its parts are in the menus themselves',
      AppCommands.pasteInto: 'Paste',
      AppCommands.thumbnails: 'its parts are under View',
      ThumbnailCommands.scope: 'only says which place it is about',
      ThumbnailCommands.never: 'in Settings',
      AppCommands.searchSubfolders: 'a switch under the search',
      AppCommands.share: 'Get public link',
      AppCommands.consoleTab: 'Console, which is a tab here',
      AppCommands.copyToOther: 'only one side is seen at a time',
      AppCommands.moveToOther: 'only one side is seen at a time',
      AppCommands.compare: 'only while split',
      // Explorer has another way to do these, on every device.
      AppCommands.moveHere: 'Cut, then Paste',
      AppCommands.duplicate: 'Copy, then Paste',
      AppCommands.getInfo: 'Properties',
      AppCommands.goToFolder: 'for a keyboard',
      AppCommands.nextTab: 'Tabs',
      AppCommands.previousTab: 'Tabs',
      AppCommands.preview: 'Open',
      AppCommands.deleteForGood: 'Delete, which has no bin there',
      AppCommands.groupBy: 'for rows under a mouse',
      for (final g in AppCommands.groupings) g: 'for rows under a mouse',
      AppCommands.compactView: 'for a mouse',
      AppCommands.checkBoxes: 'for a mouse',
      AppCommands.extensions: 'on every other device',
      for (final v in AppCommands.views) v: 'Rows and Pictures',
    };
    // Each needs something that is not set up in this test.
    final notNow = {
      AppCommands.saveQuick,
      AppCommands.disconnectQuick,
      AppCommands.forward,
      AppCommands.reopenTab,
      AppCommands.undo,
      AppCommands.closeTabsRight,
      AppCommands.showInFolder,
      AppCommands.showThumbnail,
      AppCommands.openWith,
      AppCommands.reveal,
      AppCommands.extractHere,
      AppCommands.extractTo,
      AppCommands.listArchive,
      AppCommands.signInAgain,
      AppCommands.syncToHere,
      AppCommands.uploadFile,
    };
    final missing = [
      for (final c in AppCommands.all)
        if (c.isIn(s.spec) &&
            !elsewhere.containsKey(c) &&
            !notNow.contains(c) &&
            !reached.contains(explorerCommandLabel(c, s)) &&
            !reached.any((l) => l == c.label(s)))
          c.id,
    ];
    expect(missing, isEmpty, reason: 'reached: $reached');
    expect(find.byType(ExplorerTvShell), findsOneWidget);
    await endTv(t);
  }, variant: tvPlatform);
}

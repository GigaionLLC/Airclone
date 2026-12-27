/// macOS Style on a television, with a remote control and nothing else. Every key
/// checks that something on screen has the focus and that the ring is around it;
/// see [TvRemote.expectFocus].
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/assistant_section.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/thumbnail_commands.dart';
import 'package:airclone/src/ui/console_pane.dart';
import 'package:airclone/src/ui/engine_gate.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/layout_kit/back.dart';
import 'package:airclone/src/ui/layout_kit/kit_tv_app.dart';
import 'package:airclone/src/ui/layout_kit/kit_tv_details.dart';
import 'package:airclone/src/ui/layout_kit/kit_tv_menu.dart';
import 'package:airclone/src/ui/layout_kit/kit_tv_transfers.dart';
import 'package:airclone/src/ui/layout_kit/menu.dart';
import 'package:airclone/src/ui/mac/mac_menus.dart';
import 'package:airclone/src/ui/mac/mac_shell.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/tv_remote.dart';

const _down = LogicalKeyboardKey.arrowDown;
final _menu = find.byType(KitTvMenuPanel);

void _tv(String name, Future<void> Function(TvRemote r) body) =>
    testWidgets(name, (t) async {
      await body(await TvRemote.start(t, layout: AppLayout.mac));
      // Nothing that floats was left for Back to close.
      expect(KitFloats.instance.isEmpty, isTrue);
      await endTv(t);
    }, variant: tvPlatform);

/// From the start: the files of the remote called work.
Future<void> _work(TvRemote r) async {
  await r.left();
  await r.goTo('work');
  await r.ok();
  expect(r.pane.remote?.name, 'work');
}

void main() {
  for (final where in ['a folder', 'the start page']) {
    testWidgets('$where: the word about a transfer does not cover what has the '
        'focus', (t) async {
      final r = await TvRemote.start(t, layout: AppLayout.explorer);
      if (where == 'a folder') {
        await r.goTo('work');
        await r.ok();
        await r.goTo('Meeting notes 3.md');
      } else {
        await r.down(8);
      }
      final at = r.at;
      final id = r.container
          .read(jobsControllerProvider.notifier)
          .add(type: JobType.copy, source: 'work:a.mkv', dest: 'box:a.mkv');
      expect(id, isNotNull);
      await r.settle();
      final line = find.byKey(const ValueKey('tv-transfer-line'));
      expect(line, findsOneWidget);
      expect(r.at, at);
      expect(r.rect.bottom, lessThanOrEqualTo(t.getRect(line).top), reason: at);
      await endTv(t);
    }, variant: tvPlatform);
  }

  for (final layout in [AppLayout.airclone, AppLayout.explorer]) {
    testWidgets('${layout.name}: Down passes over no switch in Settings, and '
        'the words are those of a television', (t) async {
      final r = await TvRemote.start(t, layout: layout);
      await r.left();
      await r.goTo('Settings');
      await r.ok();
      if (layout == AppLayout.airclone) await r.right();
      final reached = <Switch>{};
      for (var i = 0; i < 80; i++) {
        final before = FocusManager.instance.primaryFocus;
        await r.down();
        final now = FocusManager.instance.primaryFocus!;
        if (now == before) break;
        final on = now.context!.findAncestorWidgetOfExactType<Switch>();
        if (on != null) reached.add(on);
      }
      final all = t
          .widgetList<Switch>(find.byType(Switch, skipOffstage: false))
          .where((s) => s.onChanged != null);
      // Only on a computer, as the one that runs this test: no television has it.
      final notHere = t.widgetList<Switch>(
        find.descendant(
          of: find.byType(AssistantSection, skipOffstage: false),
          matching: find.byType(Switch, skipOffstage: false),
          skipOffstage: false,
        ),
      );
      expect(all, isNotEmpty);
      expect(reached, containsAll(all.toSet().difference(notHere.toSet())));
      expect(find.text('On this TV', skipOffstage: false), findsOneWidget);
      expect(find.text('On this computer', skipOffstage: false), findsNothing);
      await endTv(t);
    }, variant: tvPlatform);
  }

  _tv('starts on the first tile, and Back leaves the app', (r) async {
    expect(find.byType(KitTvApp), findsOneWidget);
    expect(find.byType(MacShell), findsNothing);
    expect(r.at, startsWith('box'));
    r.expectFocus('at the start');
    expect(await r.back(), isFalse);
  });

  _tv('every place on the rail is reached and opens', (r) async {
    await r.left();
    expect(r.at, 'This TV');
    expect(await r.walk(_down), [
      'This TV',
      'Projects',
      'box',
      'work',
      'Disk (X:)',
      'Transfers',
      'Settings',
    ]);
    await r.ok();
    expect(find.byType(SettingsContent), findsOneWidget);
    await r.left();
    await r.up();
    await r.ok();
    expect(find.byType(KitTvTransfers), findsOneWidget);
    expect(r.at, 'No Transfers');
    // Back from both pages at once is the files, then the end.
    expect(await r.back(), isTrue);
    expect(find.byType(KitTvTransfers), findsNothing);
    for (final place in ['Projects', 'box', 'work', 'Disk (X:)']) {
      await r.left();
      await r.goTo(place);
      await r.ok();
      expect(r.pane.remote?.name, place);
      expect(r.at, startsWith('Films'), reason: 'on its first file');
    }
    await r.left();
    expect(r.at, 'Disk (X:)', reason: 'Left goes to where one is');
    await r.right();
    expect(r.at, startsWith('Films'));
  });

  _tv('every tile of the start page is reached with the arrows', (r) async {
    for (final tile in ['work', 'Add Remote', 'Disk (X:)', 'Projects', 'box']) {
      await r.goTo(tile);
    }
    await r.up();
    expect(r.at, 'Split');
    await r.right();
    expect(r.at, 'More');
  });

  _tv('browsing goes in and back out, onto what one came from', (r) async {
    await _work(r);
    await r.down();
    await r.ok();
    expect(r.pane.path, 'Holiday photos');
    expect(r.at, startsWith('Beach 1.txt'));
    await r.back();
    expect(r.at, startsWith('Holiday photos'));
    await r.back();
    expect(r.pane.remote, isNull);
    expect(r.at, startsWith('work'));
    expect(await r.back(), isFalse);
  });

  _tv('the menu opens in three ways, and Back closes one level', (r) async {
    await _work(r);
    await r.goTo('Budget');
    for (final open in [r.menu, r.holdOk, r.right]) {
      await open();
      expect(_menu, findsOneWidget);
      expect(r.at, 'Open', reason: 'the held key must not go on');
      open == r.right ? await r.left() : await r.back();
      expect(_menu, findsNothing);
      expect(r.at, startsWith('Budget'));
    }
    await r.menu();
    await r.goTo('Copy To');
    await r.right();
    expect(_menu, findsNWidgets(2));
    await r.back();
    expect(_menu, findsOneWidget);
    expect(r.at, 'Copy To');
    await r.back();
    expect(r.at, startsWith('Budget'));
  });

  _tv('a delete says that it is for good, and starts on Cancel', (r) async {
    await _work(r);
    await r.goTo('Meeting notes 3.md');
    Future<void> ask() async {
      await r.menu();
      expect(find.textContaining('Trash'), findsNothing);
      await r.goTo('Delete\u2026');
      await r.ok();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('permanently deletes'), findsOneWidget);
      expect(r.at, 'Cancel');
    }

    await ask();
    await r.back();
    expect(r.at, startsWith('Meeting notes 3.md'));
    await ask();
    await r.ok();
    expect(r.client.writes, isEmpty);
    await ask();
    await r.goTo('Delete');
    r.client.folders![''] = [
      for (final e in tvFolders()['']!)
        if (e['Name'] != 'Meeting notes 3.md') e,
    ];
    await r.ok();
    expect(r.client.writes, ['operations/deletefile']);
    expect(find.text('Meeting notes 3.md'), findsNothing);
    expect(r.at, startsWith('Meeting notes 4.md'));
  });

  _tv('copies to another remote, and shows the transfer', (r) async {
    await _work(r);
    await r.goTo('Budget');
    await r.menu();
    await r.goTo('Copy To');
    await r.ok();
    await r.goTo('box');
    await r.ok();
    if (find.byType(Dialog).evaluate().isNotEmpty ||
        find.byType(AlertDialog).evaluate().isNotEmpty) {
      await r.goTo('Replace');
      await r.ok();
    }
    final sent = r.client.sent('operations/copyfile').single;
    expect((sent['srcFs'], sent['dstFs']), ('work:', 'box:'));
    expect(r.at, startsWith('Budget'));
    await r.left();
    await r.goTo('Transfers');
    await r.ok();
    expect(r.at, contains('Budget 2026.xlsx'));
    await r.ok();
    expect(_menu, findsOneWidget);
    await r.back();
    await r.back();
    expect(r.at, startsWith('Budget'));
  });

  _tv('a transfer that starts is a line without the focus', (r) async {
    await _work(r);
    final line = find.byKey(const ValueKey('tv-transfer-line'));
    final at = r.at;
    final jobs = r.container.read(jobsControllerProvider.notifier);
    final id = jobs
        .add(type: JobType.copy, source: 'work:a.mkv', dest: 'box:a.mkv')
        .id;
    jobs.update(id, bytes: 45, total: 100);
    await r.settle();
    expect(line, findsOneWidget);
    expect(find.text('Copying a.mkv, 45%'), findsOneWidget);
    expect(r.at, at);
    r.expectFocus('with the line');
    await r.down();
    expect(r.at, startsWith('Holiday photos'));
    const notice = 'Without the 1 link in it: inner.';
    jobs.update(id, notice: notice);
    jobs.markDone(id, JobStatus.success);
    await r.settle(80);
    expect(
      find.descendant(of: line, matching: find.text(notice)),
      findsOneWidget,
    );
    await r.left();
    await r.goTo('Transfers');
    await r.ok();
    expect(find.text(notice), findsOneWidget);
    expect(r.at, contains(notice));
    await r.back();
  });

  _tv('a view that is not there becomes the nearest one', (r) async {
    await _work(r);
    final ctrl = r.container.read(paneProvider(0).notifier);
    for (final (mode, to) in [
      (ViewMode.columns, ViewMode.list),
      (ViewMode.tree, ViewMode.list),
      (ViewMode.gallery, ViewMode.grid),
    ]) {
      ctrl.setViewMode(mode);
      await r.settle();
      await r.goTo('Holiday');
      await r.ok();
      expect(r.pane.viewMode, to, reason: 'after $mode');
      r.expectFocus('in $to');
      await r.back();
      expect(r.at, startsWith('Holiday'));
    }
    // It is remembered, and rows come back from the menu.
    await r.menu();
    await r.goTo('This Folder');
    await r.ok();
    await r.goTo('View');
    await r.ok();
    expect(r.at, 'as Icons, on');
    await r.goTo('as List');
    await r.ok();
    expect(r.pane.viewMode, ViewMode.list);
    expect(r.at, startsWith('Holiday'));
  });

  _tv('Get Info comes over the files and leaves nothing selected', (r) async {
    await _work(r);
    await r.goTo('Films');
    await r.menu();
    await r.goTo('Get Info');
    await r.ok();
    expect(find.byType(KitTvDetails), findsOneWidget);
    expect(r.at, 'Done');
    expect(find.text('Kind'), findsOneWidget);
    await r.down();
    expect(r.at, 'Work out');
    await r.ok();
    expect(r.client.sent('operations/size'), hasLength(1));
    r.expectFocus('with the size there');
    await r.back();
    expect(find.byType(KitTvDetails), findsNothing);
    expect(r.pane.hasSelection, isFalse);
    expect(r.at, startsWith('Films'));
    // Left leads out of it too.
    await r.menu();
    await r.goTo('Get Info');
    await r.ok();
    await r.left();
    expect(find.byType(KitTvDetails), findsNothing);
    expect(r.at, startsWith('Films'));
  });

  _tv('selects several, and copies and pastes them', (r) async {
    await _work(r);
    await r.goTo('Meeting notes 1.md');
    await r.menu();
    await r.goTo('Select');
    await r.ok();
    await r.down();
    await r.ok();
    expect(r.pane.selected, {'Meeting notes 1.md', 'Meeting notes 2.md'});
    await r.menu();
    expect(find.text('2 items'), findsOneWidget);
    await r.goTo(RegExp(r'Copy$'));
    await r.ok();
    expect(r.container.read(clipboardControllerProvider).files, hasLength(2));
    // Back ends the selection before it leaves the folder.
    await r.back();
    expect(r.pane.hasSelection, isFalse);
    expect(r.pane.remote?.name, 'work');
    await r.goTo('Nothing yet');
    await r.ok();
    await r.goTo('Paste');
    await r.ok();
    await r.settle(10);
    expect(
      r.client.writes.where((w) => w == 'operations/copyfile'),
      hasLength(2),
    );
  });

  _tv('a new folder and a new name are asked for', (r) async {
    await _work(r);
    await r.goTo('Nothing yet');
    await r.ok();
    expect(r.at, startsWith('This folder is empty'));
    await r.ok();
    expect(r.at, 'New Folder');
    await r.ok();
    expect(r.at, 'a text field');
    await r.back();
    await r.back();
    await r.goTo('Budget');
    await r.menu();
    await r.goTo('Rename');
    await r.ok();
    expect(r.at, 'a text field');
    r.t.testTextInput.enterText('Budget 2027.xlsx');
    await r.settle();
    await r.goTo('Rename');
    await r.ok();
    expect(r.client.writes, ['operations/movefile']);
    expect(r.at, startsWith('Budget'));
  });

  _tv('search opens only when asked, and Back leaves it', (r) async {
    await _work(r);
    await r.up();
    await r.goTo('Search');
    expect(find.byType(EditableText), findsNothing);
    await r.ok();
    expect(r.at, 'a text field');
    r.t.testTextInput.enterText('notes 4');
    await r.settle();
    await r.goTo('Meeting notes 40.md');
    await r.back();
    expect(r.pane.filter, '');
    await r.back();
    expect(r.pane.search.open, isFalse);
    expect(r.at, startsWith('Meeting notes 40.md'));
  });

  _tv('the keys of a keyboard open nothing a remote cannot leave', (r) async {
    await _work(r);
    await r.goTo('Budget');
    r.container.read(paneProvider(0).notifier).selectOnly('Budget 2026.xlsx');
    await r.settle();
    for (final key in [
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.keyI,
      LogicalKeyboardKey.keyY,
      LogicalKeyboardKey.keyG,
      LogicalKeyboardKey.f6,
    ]) {
      for (final control in [false, true]) {
        if (control) {
          await r.t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        }
        await r.press(key);
        if (control) await r.t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(KitFloats.instance.isEmpty, isTrue, reason: '$key $control');
        expect(r.at, startsWith('Budget'), reason: '$key $control');
      }
    }
    await r.back();
  });

  _tv('tabs open, change and close from the menu', (r) async {
    await _work(r);
    await r.menu();
    await r.goTo('Open in New Tab');
    await r.ok();
    expect(r.pane.path, 'Films');
    expect(find.textContaining('Tab 2 of 2'), findsOneWidget);
    await r.up();
    await r.goTo('More');
    await r.ok();
    await r.goTo('Tabs: 2 open');
    await r.ok();
    await r.goTo('Close Tab');
    await r.ok();
    expect(r.container.read(windowTabsProvider).tabs, hasLength(1));
    r.expectFocus('after closing a tab');
  });

  _tv('an engine that stops can be started again, and a console left', (
    r,
  ) async {
    await _work(r);
    final engine = r.container.read(engineControllerProvider.notifier);
    final running = r.container.read(engineControllerProvider);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    void become(EngineUi to) => engine.state = to;
    become(const EngineUi(phase: EnginePhase.error, message: 'It stopped'));
    await r.settle();
    expect(find.byType(EngineGate), findsOneWidget);
    r.expectFocus('with the engine down');
    become(running);
    await r.settle();
    r.expectFocus('with the engine back');
    await r.goTo('More');
    await r.ok();
    await r.goTo('Console');
    await r.ok();
    expect(find.byType(ConsolePane), findsOneWidget);
    expect(await r.back(), isTrue);
    expect(find.byType(ConsolePane), findsNothing);
    expect(r.pane.remote?.name, 'work');
  });

  _tv('goes to Windows Style in Settings, and back', (r) async {
    await r.left();
    await r.goTo('Settings');
    await r.ok();
    // The list of the layouts is the first thing there.
    await r.ok();
    await r.goTo('Windows Style');
    await r.ok();
    await r.settle();
    expect(find.byType(ExplorerShell), findsOneWidget);
    r.expectFocus('in Windows Style');
    // The row of macOS Style in that list is not joined to this layout yet.
    await r.container
        .read(savedLayoutsProvider.notifier)
        .set(DeviceForm.tv, AppLayout.mac);
    await r.settle();
    expect(find.byType(KitTvApp), findsOneWidget);
    r.expectFocus('back in macOS Style');
    // What a command shows beside the files comes over them here again.
    await r.left();
    await r.goTo('work');
    await r.ok();
    await r.menu();
    await r.goTo('Get Info');
    await r.ok();
    expect(find.byType(KitTvDetails), findsOneWidget);
    await r.back();
  });

  _tv('everything the app can do has a place', (r) async {
    r.client.features = {'PublicLink': true, 'CleanUp': true, 'Move': true};
    final reached = <String>{};
    void take(List<KitMenuEntry> rows) {
      for (final row in kitTvRows(rows).whereType<KitMenuItem>()) {
        reached.add(row.label);
        if (row.children case final children?) take(children());
      }
    }

    // Read off the panels as they open, the start page first.
    Future<void> open(Future<void> Function() by) async {
      await by();
      take(r.t.widget<KitTvMenuPanel>(_menu).rows);
      await r.back();
    }

    await r.goTo('More');
    await open(r.ok); // the start page
    await r.goTo('Projects');
    await open(r.menu);
    await r.goTo('Disk');
    await open(r.menu);
    await r.goTo('work');
    await open(r.menu);
    await r.ok();
    await open(r.menu); // a folder
    await r.goTo('Budget');
    await r.menu();
    await r.goTo(RegExp(r'Copy$'));
    await r.ok();
    await open(r.menu); // a file, and from there the folder it is in
    await r.goTo('Films');
    await r.menu();
    await r.goTo('Open in New Tab');
    await r.ok();
    await r.back(); // nothing to go back to in a new tab
    await open(r.menu);
    await open(() async {
      await r.menu();
      await r.goTo('This Folder');
      await r.ok();
      await r.back();
    });

    final home = r.t.state<ConsumerState<HomeScreen>>(find.byType(HomeScreen));
    final s = CommandScope(home.context, home.ref);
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
      AppCommands.goToFolder: 'for a keyboard',
      AppCommands.nextRegion: 'for a keyboard',
      AppCommands.previousRegion: 'for a keyboard',
      AppCommands.search: 'Search This Folder',
      AppCommands.searchSubfolders: 'a switch under the search',
      AppCommands.groupBy: 'in Windows Style only',
      for (final g in AppCommands.groupings) g: 'in Windows Style only',
      AppCommands.newMenu: 'Add, and New Folder beside it',
      AppCommands.show: 'its parts are not here',
      AppCommands.details: 'Get Info',
      AppCommands.consoleTab: 'Console, which is a tab here',
      AppCommands.properties: 'Get Info',
      AppCommands.previewPane: 'the preview fills the screen here',
      AppCommands.pathBar: 'under the title',
      AppCommands.statusBar: 'the title',
      AppCommands.transfer: 'its parts are in the menus themselves',
      AppCommands.pasteInto: 'Paste',
      AppCommands.thumbnails: 'its parts are under View',
      ThumbnailCommands.scope: 'only says which place it is about',
      ThumbnailCommands.never: 'in Settings',
      AppCommands.share: 'Get Public Link',
      AppCommands.refresh: 'Reload',
      AppCommands.copyTo: 'Copy To',
      AppCommands.moveTo: 'Move To',
      AppCommands.compress: 'Compress',
      AppCommands.setSyncSource: 'Set as Sync Source',
      AppCommands.copyToOther: 'only one side is seen at a time',
      AppCommands.moveToOther: 'only one side is seen at a time',
      AppCommands.compare: 'only while split',
      AppCommands.nextTab: 'Tabs',
      AppCommands.previousTab: 'Tabs',
      AppCommands.preview: 'Open',
      AppCommands.open: 'Open',
      AppCommands.deleteForGood: 'Delete, which has no bin there',
      AppCommands.view: 'as List and as Icons',
      for (final v in AppCommands.views) v: 'as List and as Icons',
    };
    // Each needs something that is not set up in this test.
    final notNow = {
      AppCommands.saveQuick,
      AppCommands.disconnectQuick,
      AppCommands.moveHere,
      AppCommands.forward,
      AppCommands.undo,
      AppCommands.reopenTab,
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
            !reached.contains(macCommandLabel(c, s)))
          c.id,
    ];
    expect(missing, isEmpty, reason: 'reached: $reached');
    // The ones above that this form words itself.
    expect(
      reached,
      containsAll([
        'Get Info',
        'Search This Folder',
        'Copy To',
        'Move To',
        'Reload',
        if (subprocessAllowedHere) 'Compress\u2026',
        'Add',
        'New Folder',
        'Set as Sync Source',
      ]),
    );
  });
}

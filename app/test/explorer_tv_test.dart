/// The television form of the Explorer layout with a remote control and nothing
/// else, in the whole app as it starts on a television. Every key checks that
/// something on screen has the focus and that the ring is around it; see
/// [TvRemote.expectFocus].
library;

import 'dart:collection';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_tv_menu.dart';
import 'package:airclone/src/ui/explorer/explorer_tv_transfers.dart';
import 'package:airclone/src/ui/linux/linux_tv.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/tv.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/tv_remote.dart';

const _down = LogicalKeyboardKey.arrowDown;

/// What a film opens in, which has no name of its own outside its file.
final _quickLook = find.byWidgetPredicate(
  (w) => '${w.runtimeType}' == '_QuickLook',
);

/// A remote that answers nothing but an error.
class _Broken extends MapBase<String, List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>>? operator [](Object? key) =>
      throw Exception('dial tcp: i/o timeout');
  @override
  void operator []=(String key, List<Map<String, dynamic>> value) {}
  @override
  void clear() {}
  @override
  Iterable<String> get keys => const [];
  @override
  List<Map<String, dynamic>>? remove(Object? key) => null;
}

void tvTest(String name, Future<void> Function(TvRemote r) body) =>
    testWidgets(name, (t) async {
      await body(await TvRemote.start(t));
      await endTv(t);
    }, variant: tvPlatform);

/// From the start: the files of the remote called work.
Future<void> _openWork(TvRemote r) async {
  await r.left();
  await r.goTo('work');
  await r.ok();
  expect(r.pane.remote?.name, 'work');
}

void main() {
  tvTest('starts on the first tile, and Back leaves the app', (r) async {
    expect(find.byType(TvShell), findsOneWidget);
    expect(find.byType(ExplorerShell), findsOneWidget);
    expect(r.at, 'Projects');
    r.expectFocus('at the start');
    await r.shot('home_dark');
    expect(await r.back(), isFalse);
  });

  tvTest('every place on the rail is reached and opens', (r) async {
    await r.left();
    expect(r.at, 'This TV');
    expect(await r.walk(_down), [
      'This TV',
      'Projects',
      'box',
      'work',
      'Transfers',
      'Settings',
    ]);
    await r.ok();
    expect(find.byType(SettingsContent), findsOneWidget);
    await r.left();
    expect(r.at, 'Settings', reason: 'Left goes to where one is');
    await r.up();
    await r.ok();
    expect(find.byType(ExplorerTvTransfers), findsOneWidget);
    expect(r.at, 'No transfers');
    // Back from both pages at once is the files, then the end.
    expect(await r.back(), isTrue);
    expect(find.byType(ExplorerTvTransfers), findsNothing);
    expect(r.at, 'Projects');
    for (final place in ['Projects', 'box', 'work']) {
      await r.left();
      await r.goTo(place);
      await r.ok();
      expect(r.pane.remote?.name, place);
      expect(r.at, startsWith('Films'), reason: 'on its first file');
    }
    await r.left();
    expect(r.at, 'work');
    await r.right();
    expect(r.at, startsWith('Films'));
  });

  tvTest('browsing goes in and back out, onto what one came from', (r) async {
    await r.goTo('work');
    await r.ok();
    expect(r.at, startsWith('Films'));
    await r.down();
    expect(r.at, startsWith('Holiday photos'));
    await r.ok();
    expect(r.pane.path, 'Holiday photos');
    expect(r.at, startsWith('Beach 1.txt'));
    await r.back();
    expect(r.pane.path, '');
    expect(r.at, startsWith('Holiday photos'));
    await r.back();
    expect(r.pane.remote, isNull);
    expect(r.at, startsWith('work'));
    expect(await r.back(), isFalse);
  });

  tvTest('Down goes through a long folder and stays in it', (r) async {
    await _openWork(r);
    final seen = await r.walk(_down);
    expect(seen, hasLength(44));
    expect(seen.last, startsWith('Meeting notes 40.md'));
    await r.press(LogicalKeyboardKey.channelUp);
    expect(r.at, startsWith('Meeting notes 35.md'));
    // The buttons above are far away, but not their commands.
    await r.menu();
    await r.goTo('This folder');
    await r.right();
    await r.goTo('Search this folder');
    await r.back();
    expect(r.at, 'This folder');
    await r.back();
    expect(r.at, startsWith('Meeting notes 35.md'));
    // Away and back is on the same row, also after a refresh.
    await r.left();
    await r.right();
    expect(r.at, startsWith('Meeting notes 35.md'));
    await r.menu();
    await r.goTo('This folder');
    await r.ok();
    await r.goTo('Refresh');
    await r.ok();
    expect(r.at, startsWith('Meeting notes 35.md'));
  });

  tvTest('the menu opens by Menu, by holding OK and by Right', (r) async {
    await _openWork(r);
    await r.goTo('Budget');
    for (final open in [r.menu, r.holdOk, r.right]) {
      await open();
      expect(find.byType(ExplorerTvMenuPanel), findsOneWidget);
      expect(r.at, 'Open', reason: 'the held key must not go on');
      expect(find.text('Budget 2026.xlsx'), findsNWidgets(2));
      open == r.right ? await r.left() : await r.back();
      expect(find.byType(ExplorerTvMenuPanel), findsNothing);
      expect(r.at, startsWith('Budget'));
    }
    expect(r.pane.hasSelection, isFalse);
    // Each submenu closes on its own.
    await r.menu();
    await r.goTo('Copy to');
    await r.right();
    expect(r.at, 'Choose a folder\u2026');
    expect(find.byType(ExplorerTvMenuPanel), findsNWidgets(2));
    await r.shot('copy_to');
    await r.back();
    expect(find.byType(ExplorerTvMenuPanel), findsOneWidget);
    expect(r.at, startsWith('Copy to'));
  });

  tvTest('copies a file to another remote, and shows the transfer', (r) async {
    await _openWork(r);
    await r.goTo('Budget');
    await r.menu();
    await r.goTo('Copy to');
    await r.ok();
    await r.goTo('box');
    await r.ok();
    await r.shot('copy_question');
    // It asks when something is already there with that name: the same tree is
    // served for every remote.
    if (find.byType(Dialog).evaluate().isNotEmpty ||
        find.byType(AlertDialog).evaluate().isNotEmpty) {
      await r.goTo('Replace');
      await r.ok();
    }
    final sent = r.client.sent('operations/copyfile').single;
    expect(sent['srcFs'], 'work:');
    expect(sent['dstFs'], 'box:');
    expect(r.at, startsWith('Budget'));
    await r.left();
    await r.goTo('Transfers');
    await r.ok();
    expect(r.at, contains('Budget 2026.xlsx'));
    await r.shot('transfers_real');
    await r.ok();
    expect(find.byType(ExplorerTvMenuPanel), findsOneWidget);
    await r.back();
    await r.back();
    expect(r.at, startsWith('Budget'));
  });

  tvTest('deletes after a question, and stays in the list', (r) async {
    await _openWork(r);
    await r.goTo('Meeting notes 3.md');
    Future<void> ask() async {
      await r.menu();
      await r.goTo('Delete');
      await r.ok();
      expect(find.byType(AlertDialog), findsOneWidget);
    }

    await ask();
    await r.shot('delete_question');
    await r.back();
    expect(find.byType(AlertDialog), findsNothing);
    expect(r.at, startsWith('Meeting notes 3.md'));
    expect(r.client.writes, isEmpty);

    await ask();
    await r.goTo('Cancel');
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
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Meeting notes 3.md'), findsNothing);
    expect(r.at, startsWith('Meeting notes 4.md'));
  });

  tvTest('OK and Play open a film, and Back returns to it', (r) async {
    await _openWork(r);
    await r.ok();
    await r.goTo('Third film');
    for (final key in [
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.mediaPlayPause,
    ]) {
      await r.t.sendKeyEvent(key);
      await r.t.pump(const Duration(milliseconds: 400));
      // A test has no player to load. What the remote does once it plays is in
      // tv_player_keys_test and tv_video_controls_test.
      r.t.takeException();
      expect(_quickLook, findsOneWidget);
      expect(find.textContaining('Third film.mp4'), findsWidgets);
      await r.back();
      expect(_quickLook, findsNothing);
      expect(r.at, startsWith('Third film'));
    }
  });

  tvTest('changes a setting, then goes to another style', (r) async {
    await r.left();
    await r.goTo('Settings');
    await r.ok();
    r.expectFocus('in Settings');
    await r.shot('settings');
    await r.goTo('Dark');
    await r.ok();
    expect(
      Theme.of(r.t.element(find.byType(SettingsContent))).brightness,
      Brightness.dark,
    );
    await r.goTo('Light');
    await r.ok();
    expect(
      Theme.of(r.t.element(find.byType(SettingsContent))).brightness,
      Brightness.light,
    );
    await r.shot('settings_light');
    await r.goTo('Windows Style (like Windows Explorer)');
    await r.ok();
    // The design from before is not offered to who has another one.
    expect(find.text('Airclone'), findsNothing);
    await r.goTo('Linux Style (like Nautilus)');
    await r.ok();
    await r.settle();
    expect(find.byType(ExplorerShell), findsNothing);
    expect(find.byType(LinuxTvOr), findsOneWidget);
    r.expectFocus('in Linux Style');
    await r.down();
    // A page of the other layout must not be left for Back to close.
    expect(await r.back(), isFalse);
  });

  tvTest('the questions with more in them can be used and left', (r) async {
    await r.goTo('Add a remote');
    await r.ok();
    r.expectFocus('in Add a remote');
    await r.walk(_down, most: 12);
    await r.back();
    expect(r.at, 'Add a remote');

    await r.goTo('Quick Connect');
    await r.ok();
    r.expectFocus('in Quick Connect');
    await r.walk(_down, most: 12);
    await r.back();
    expect(r.at, 'Quick Connect');

    await _openWork(r);
    await r.goTo('Budget');
    await r.menu();
    await r.goTo('Copy to');
    await r.ok();
    await r.ok();
    r.expectFocus('in the folder picker');
    await r.shot('folder_picker');
    final seen = await r.walk(_down, most: 30);
    expect(seen.length, greaterThan(2), reason: '$seen');
    // Out of it however deep that went.
    for (var i = 0; i < 6 && !r.at.startsWith('Budget'); i++) {
      await r.back();
    }
    expect(r.at, startsWith('Budget'));
    expect(r.client.writes, isEmpty);
  });

  tvTest('a transfer that starts says so in a line without the focus', (
    r,
  ) async {
    await _openWork(r);
    final line = find.byKey(const ValueKey('tv-transfer-line'));
    expect(line, findsNothing);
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
    await r.shot('transfer_line');
    await r.down();
    expect(r.at, startsWith('Holiday photos'));
    await r.left();
    await r.goTo('Transfers, 45%');
    await r.ok();
    expect(find.byType(ExplorerTvTransfers), findsOneWidget);
    expect(line, findsNothing);
    await r.back();
    expect(line, findsNothing, reason: 'it was seen');
    jobs.markDone(id, JobStatus.success);
    await r.settle();
  });

  tvTest('a running transfer is cancelled from its menu', (r) async {
    final jobs = r.container.read(jobsControllerProvider.notifier);
    // ignore: invalid_use_of_protected_member
    jobs.state = const [
      Job(
        id: 7,
        type: JobType.copy,
        source: 'work:a.mkv',
        dest: 'box:a.mkv',
        status: JobStatus.running,
        bytes: 45,
        total: 100,
      ),
    ];
    await r.settle();
    await r.left();
    await r.goTo('Transfers, 45%');
    await r.ok();
    await r.ok();
    expect(r.at, 'Cancel');
    await r.ok();
    expect(
      r.container.read(jobsControllerProvider).single.status,
      JobStatus.canceled,
    );
    expect(r.at, startsWith('Canceled copying a.mkv'));
  });

  tvTest('details scroll to what is under the buttons', (r) async {
    r.t.platformDispatcher.textScaleFactorTestValue = 2;
    await _openWork(r);
    await r.goTo('Budget');
    await r.menu();
    await r.goTo('Properties');
    await r.ok();
    final fact = find.text('Date modified');
    expect(r.t.getRect(fact).top, greaterThan(kTvScreen.height - 27));
    await r.down(8);
    expect(r.t.getRect(fact).bottom, lessThan(kTvScreen.height - 27));
    // By way of the button beside it, when there is one.
    await r.left();
    if (find.byType(ExplorerDetailsPane).evaluate().isNotEmpty) await r.left();
    expect(find.byType(ExplorerDetailsPane), findsNothing);
  });

  tvTest('an empty folder has something to do', (r) async {
    await _openWork(r);
    await r.goTo('Nothing yet');
    await r.ok();
    expect(r.at, startsWith('This folder is empty'));
    await r.shot('empty');
    await r.ok();
    await r.goTo('New');
    await r.ok();
    expect(r.at, 'Folder');
    await r.ok();
    expect(r.at, 'a text field', reason: 'the name was asked for');
    await r.shot('new_folder');
    await r.down();
    expect(r.at, isNot('a text field'));
    await r.back();
    expect(find.byType(ExplorerTvMenuPanel), findsNothing);
    expect(r.at, startsWith('This folder is empty'));
    await r.back();
    expect(r.at, startsWith('Nothing yet'));
  });

  tvTest('search opens only when asked, and Back leaves it', (r) async {
    await _openWork(r);
    await r.up();
    await r.goTo('Search');
    expect(find.byType(EditableText), findsNothing);
    await r.ok();
    expect(r.at, 'a text field');
    r.t.testTextInput.enterText('notes 4');
    await r.settle();
    expect(r.at, 'a text field', reason: 'typing goes on');
    await r.shot('search');
    await r.goTo('Meeting notes 4.md');
    await r.goTo('Search subfolders');
    await r.goTo('Meeting notes 40.md');
    await r.back();
    expect(r.pane.filter, '');
    await r.back();
    expect(r.pane.search.open, isFalse);
    expect(r.at, startsWith('Meeting notes 40.md'));
  });

  tvTest('selects several, and copies and pastes them', (r) async {
    await _openWork(r);
    await r.goTo('Meeting notes 1.md');
    await r.menu();
    await r.goTo('Select');
    await r.ok();
    expect(r.pane.selected, {'Meeting notes 1.md'});
    await r.down();
    await r.ok();
    expect(r.pane.selected, {'Meeting notes 1.md', 'Meeting notes 2.md'});
    await r.shot('selected');
    await r.menu();
    expect(find.text('2 items'), findsOneWidget);
    await r.goTo('Copy');
    if (r.at != 'Copy') await r.goTo(RegExp(r'Copy$'));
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

  tvTest('renames in a question whose field lets go', (r) async {
    await _openWork(r);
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

  tvTest('properties come over the files and leave nothing selected', (
    r,
  ) async {
    await _openWork(r);
    await r.goTo('Budget');
    await r.menu();
    await r.goTo('Properties');
    await r.ok();
    expect(find.byType(ExplorerDetailsPane), findsOneWidget);
    await r.shot('details');
    await r.walk(_down);
    await r.back();
    expect(find.byType(ExplorerDetailsPane), findsNothing);
    expect(r.pane.hasSelection, isFalse);
    expect(r.at, startsWith('Budget'));
    expect(r.pane.remote?.name, 'work');
  });

  tvTest('pictures: all four arrows, and Menu for the menu', (r) async {
    await _openWork(r);
    await r.goTo('Holiday');
    await r.ok();
    await r.menu();
    await r.goTo('This folder');
    await r.ok();
    await r.goTo('View');
    await r.ok();
    expect(r.at, 'Rows, on');
    await r.goTo('Pictures');
    await r.ok();
    expect(r.at, startsWith('Beach 1.txt'));
    await r.shot('pictures');
    await r.right();
    expect(r.at, startsWith('Beach 2.txt'));
    await r.down();
    expect(r.at, startsWith('Beach 6.txt'));
    await r.left();
    await r.left();
    expect(r.at, 'work', reason: 'at the edge Left goes to the rail');
    await r.right();
    expect(r.at, startsWith('Beach 5.txt'));
    await r.menu();
    expect(find.byType(ExplorerTvMenuPanel), findsOneWidget);
  });

  tvTest('tabs open, change and close from the menu', (r) async {
    await _openWork(r);
    await r.menu();
    await r.goTo('Open in new tab');
    await r.ok();
    expect(r.pane.path, 'Films');
    expect(r.at, startsWith('A quiet film'));
    expect(find.textContaining('Tab 2 of 2'), findsOneWidget);
    Future<void> tabs() async {
      await r.up();
      await r.goTo('More');
      await r.ok();
      await r.goTo('Tabs: 2 open');
      await r.ok();
    }

    await tabs();
    await r.goTo('work');
    await r.ok();
    expect(r.pane.path, '');
    await tabs();
    await r.goTo('Close tab');
    await r.ok();
    expect(r.container.read(windowTabsProvider).tabs, hasLength(1));
    expect(r.pane.path, 'Films');
    r.expectFocus('after closing a tab');
  });

  tvTest('a folder that fails can be tried again', (r) async {
    await _openWork(r);
    final ctrl = r.container.read(paneProvider(0).notifier);
    final good = r.client.folders;
    r.client.folders = _Broken();
    await r.ok();
    expect(ctrl.canBack, isTrue);
    r.expectFocus('on a failed folder');
    await r.shot('failed');
    r.client.folders = good;
    await r.goTo('Try again');
    await r.ok();
    expect(r.at, startsWith('A quiet film'));
  });
}

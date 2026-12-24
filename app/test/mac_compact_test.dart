/// The macOS Style on a phone and in any very narrow window.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/bucket_folders.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/google_sign_in.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/recent_locations.dart';
import 'package:airclone/src/state/transfers_list.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/layout_kit/transfers_strip.dart';
import 'package:airclone/src/ui/mac/mac_entries.dart';
import 'package:airclone/src/ui/mac/mac_compact_browse.dart';
import 'package:airclone/src/ui/mac/mac_compact_row.dart';
import 'package:airclone/src/ui/mac/mac_compact_sheet.dart';
import 'package:airclone/src/ui/mac/mac_compact_shell.dart';
import 'package:airclone/src/ui/mac/mac_icon_view.dart';
import 'package:airclone/src/ui/mac/mac_info.dart';
import 'package:airclone/src/ui/mac/mac_search_field.dart';
import 'package:airclone/src/ui/mac/mac_touch_select.dart';
import 'package:airclone/src/ui/mac/mac_transfers_popover.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/mac_touch_rig.dart';
import 'support/shell_harness.dart';
import 'support/whole_names.dart';

Finder _button(String name) => find.bySemanticsLabel(name).hitTestable();
Finder _line(String label) =>
    find.byWidgetPredicate((w) => w is MacPlaceLine && w.label == label);

/// The system's Back.
Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder what) async {
  await t.tap(what);
  await t.pumpAndSettle();
}

/// Opens the "..." menu and chooses the rows [words], one below the other.
Future<void> _more(WidgetTester t, List<String> words) async {
  await _tap(t, _button('More').first);
  for (final w in words) {
    if (find.text(w).evaluate().isEmpty) {
      await t.scrollUntilVisible(
        find.text(w),
        60,
        scrollable: find
            .descendant(
              of: find.byType(MacSheetMenu),
              matching: find.byType(Scrollable),
            )
            .last,
      );
    }
    await t.ensureVisible(find.text(w));
    await t.pumpAndSettle();
    await _tap(t, find.text(w));
  }
}

class _Jobs extends JobsController {
  @override
  List<Job> build() => const [];

  void put(List<Job> jobs) => state = jobs;
}

Job _job(JobStatus status) => Job(
  id: 1,
  type: JobType.copy,
  source: 'work:beta.txt',
  dest: 'box:beta.txt',
  status: status,
  rcMethod: 'operations/copyfile',
  rcParams: const {},
);

/// Storage without folders. `Photos` is a bucket.
class _Bucket extends FilesClient {
  _Bucket() {
    features = {'BucketBased': true, 'CanHaveEmptyDirectories': false};
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async =>
      method == 'config/get' ? {'type': 's3'} : super.rpc(method, params);
}

void main() {
  setUpAll(loadNameFonts);

  testWidgets('Browse has every place, and the way goes there and back', (
    t,
  ) async {
    final shell = await pumpMacTouch(t, open: null);
    expect(find.byType(MacCompactBrowse), findsOneWidget);
    for (final title in ['Browse', 'Cloud', 'Locations']) {
      expect(find.text(title), findsWidgets, reason: title);
    }
    expect(_line('Disk (X:)'), findsOneWidget);
    expect(_line('Add a remote\u2026'), findsOneWidget);
    await _tap(t, _line('work'));
    expect(shell.state(0).remote, kDrive);
    expect(namesOf(t).first, 'Archive');
    await shell.tapFile('Photos');
    expect(shell.state(0).path, 'Photos');
    await shell.tapFile('2025');
    expect(shell.state(0).path, 'Photos/2025');
    // The button goes to the folder above, by its name.
    await _tap(t, _button('Back to Photos'));
    expect(shell.state(0).path, 'Photos');
    await _tap(t, _button('Back to work'));
    await _tap(t, _button('Back to Browse'));
    expect(find.byType(MacCompactBrowse), findsOneWidget);
    // Folded away, a group stays so.
    await _tap(t, find.text('Cloud'));
    expect(_line('work'), findsNothing);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('the bar has its names, and Recents only when they are on', (
    t,
  ) async {
    final shell = await pumpMacTouch(t);
    expect(find.text('Browse'), findsWidgets);
    expect(find.text('Transfers'), findsOneWidget);
    expect(find.text('Recents'), findsNothing);
    await shell.container.read(recentsEnabledProvider.notifier).set(true);
    await t.pumpAndSettle();
    await shell.tapFile('Photos');
    await _tap(t, find.text('Recents'));
    expect(find.byType(MacCompactRecents), findsOneWidget);
    expect(_line('Photos'), findsOneWidget);
    // Back leaves the page, not the folder.
    await _back(t);
    expect(find.byType(MacCompactRecents), findsNothing);
    expect(shell.state(0).path, 'Photos');
    await shell.pane(0).goTo(kBox, '');
    await t.pumpAndSettle();
    await _tap(t, find.text('Recents'));
    await _tap(t, _line('Photos'));
    expect((shell.state(0).remote, shell.state(0).path), (kDrive, 'Photos'));
    // Switched off, the page goes as well.
    await _tap(t, find.text('Recents'));
    await shell.container.read(recentsEnabledProvider.notifier).set(false);
    await t.pumpAndSettle();
    expect(find.byType(MacCompactRecents), findsNothing);
    expect(find.text('Recents'), findsNothing);
  }, variant: shellPlatform);

  testWidgets('"..." has the views without columns, the order, and Settings', (
    t,
  ) async {
    final shell = await pumpMacTouch(t);
    await _tap(t, _button('More').first);
    for (final row in ['Select', 'New Folder', 'as Icons', 'as List']) {
      expect(find.text(row), findsOneWidget, reason: row);
    }
    expect(find.text('as Columns'), findsNothing);
    expect(find.text('as Gallery'), findsNothing);
    await _tap(t, find.text('as Icons'));
    expect(find.byType(MacIconTile), findsWidgets);
    await _more(t, ['Sort By', 'Size']);
    expect(shell.state(0).sortKey.name, 'size');
    await _more(t, ['as List']);
    expect(find.byType(MacCompactRow), findsWidgets);
    // All that the wide form has is one step further, and Back goes a step back.
    await _more(t, ['More', 'View']);
    expect(find.text('Photos by Date'), findsOneWidget);
    expect(find.textContaining('Sidebar'), findsNothing);
    await _back(t);
    expect(find.text('File'), findsOneWidget);
    await _back(t);
    await _back(t);
    expect(find.byType(MacSheetMenu), findsNothing);
    expect(shell.state(0).remote, kDrive);

    // In sight, without scrolling.
    await _tap(t, _button('More').first);
    await _tap(t, find.text('Settings\u2026').hitTestable());
    expect(find.byType(SettingsContent), findsOneWidget);
    await _back(t);
    expect(find.byType(SettingsContent), findsNothing);
    // On the first page it has a button of its own.
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    await _tap(t, _button('Settings'));
    expect(find.byType(SettingsContent), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('columns become a list in a narrow window, and come back', (
    t,
  ) async {
    final shell = await pumpMacTouch(
      t,
      form: DeviceForm.desktop,
      size: const Size(1100, 800),
    );
    shell.pane(0).setViewMode(ViewMode.columns);
    await t.pumpAndSettle();
    await shell.resize(const Size(500, 800));
    expect(shell.state(0).viewMode, ViewMode.list);
    expect(find.byType(MacCompactRow), findsWidgets);
    // Not by a key either.
    await shell.press(LogicalKeyboardKey.digit3, ctrl: true);
    expect(shell.state(0).viewMode, ViewMode.list);
    await shell.resize(const Size(1100, 800));
    expect(shell.state(0).viewMode, ViewMode.columns);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  group('Select mode', () {
    testWidgets('a tap picks, the bar acts, and Delete says what and that it '
        'is for good', (t) async {
      final shell = await pumpMacTouch(t);
      await _more(t, ['Select']);
      expect(find.text('Select items'), findsOneWidget);
      // Nothing is picked, so nothing can be deleted.
      await _tap(t, find.text('Delete'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Select something first'), findsOneWidget);
      await shell.tapFile('Archive');
      await shell.tapFile('beta.txt');
      await shell.tapFile('Archive');
      expect(shell.state(0).selected, {'beta.txt'});
      expect(shell.state(0).path, isEmpty);
      for (final word in ['Copy', 'Move', 'Delete', 'More']) {
        expect(find.text(word), findsOneWidget, reason: word);
      }
      expect(find.text('Browse'), findsNothing);
      await _tap(t, find.text('Delete'));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('beta.txt'),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('permanently'),
        ),
        findsWidgets,
      );
      expect(shell.gone, isEmpty);
      (shell.client as FilesClient).folders!['']!.removeWhere(
        (e) => e['Name'] == 'beta.txt',
      );
      await _tap(t, find.widgetWithText(FilledButton, 'Delete'));
      expect(shell.gone, ['work:beta.txt']);
      // It has done its work.
      expect(shell.picks, isFalse);
      expect(find.text('Transfers'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('Back, Done and another folder end it', (t) async {
      final shell = await pumpMacTouch(t);
      await _more(t, ['Select']);
      await shell.tapFile('beta.txt');
      await _back(t);
      expect(shell.picks, isFalse);
      expect(shell.state(0).selected, isEmpty);
      expect(shell.state(0).remote, kDrive);

      await _more(t, ['Select']);
      await _tap(t, find.text('Select All'));
      expect(shell.state(0).selectionCount, 7);
      await _tap(t, find.text('Select None'));
      expect(shell.picks, isTrue);
      await _tap(t, find.text('Done'));
      expect(shell.picks, isFalse);

      await _more(t, ['Select']);
      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      expect(shell.picks, isFalse);
      await shell.pane(0).back();
      await t.pumpAndSettle();
      expect(shell.picks, isFalse, reason: 'and not again on coming back');
    }, variant: shellPlatform);

    testWidgets('files that were copied go into another folder, by "Paste"', (
      t,
    ) async {
      final shell = await pumpMacTouch(t);
      await _more(t, ['Select']);
      await shell.tapFile('beta.txt');
      await _tap(t, find.text('More'));
      await _tap(t, find.text('Copy "beta.txt"'));
      expect(shell.picks, isFalse);
      expect(find.textContaining('choose Paste'), findsOneWidget);
      await shell.tapFile('Archive');
      await _more(t, ['Paste']);
      final to = [
        for (final (m, p) in shell.client.calls)
          if (m.contains('copy')) '${p['dstFs']}${p['dstRemote']}',
      ];
      expect(to, ['work:Archive/beta.txt']);
    }, variant: shellPlatform);
  });

  testWidgets('holding an item opens its menu, which is about that item', (
    t,
  ) async {
    final shell = await pumpMacTouch(t);
    await shell.hold('beta.txt');
    expect(find.byType(MacSheetMenu), findsOneWidget);
    expect(shell.state(0).selected, isEmpty);
    await _tap(t, find.text('Get Info'));
    expect(find.byType(MacInfoPanel), findsOneWidget);
    expect(find.textContaining('beta.txt'), findsWidgets);
    await _back(t);
    await shell.hold('beta.txt');
    await _tap(t, find.text('Delete\u2026'));
    await _tap(t, find.widgetWithText(FilledButton, 'Delete'));
    expect(shell.gone, ['work:beta.txt']);
  }, variant: shellPlatform);

  testWidgets('a swipe over a row does nothing, whichever way', (t) async {
    final shell = await pumpMacTouch(t);
    for (final by in [-300.0, 300.0]) {
      await t.fling(rowOf('beta.txt'), Offset(by, 0), 2000);
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(shell.client.writes, isEmpty);
      expect(shell.state(0).path, isEmpty);
      expect(namesOf(t), contains('beta.txt'));
    }
  }, variant: shellPlatform);

  testWidgets('Rename and New Folder ask in a dialog, with the line about '
      'storage without folders', (t) async {
    final shell = await pumpMacTouch(t, client: _Bucket());
    await shell.tapFile('Photos');
    await _more(t, ['New Folder']);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(kFolderKeeperNote), findsOneWidget);
    await _back(t);
    await shell.hold('one.jpg');
    await _tap(t, find.text('Rename'));
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'first.jpg');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    final p = shell.client.sent('operations/movefile').single;
    expect(
      (p['srcRemote'], p['dstRemote']),
      ('Photos/one.jpg', 'Photos/first.jpg'),
    );
    expect(shell.picks, isFalse);
  }, variant: shellPlatform);

  testWidgets('Back: the menu, the search, the folder, the tab', (t) async {
    final shell = await pumpMacTouch(t);
    shell.container
        .read(windowTabsProvider.notifier)
        .openNew(remote: kBox, path: 'Photos');
    await t.pumpAndSettle();
    await shell.tapFile('2025');
    await t.tap(find.byType(MacSearchField));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'zz');
    await t.pumpAndSettle();
    expect(namesOf(t), isEmpty);
    await _back(t);
    expect(namesOf(t), ['beach.jpg']);
    expect(find.text('Cancel'), findsOneWidget);
    await _back(t);
    expect(find.text('Cancel'), findsNothing);
    expect(shell.state(0).path, 'Photos/2025');
    await shell.hold('beach.jpg');
    await _back(t);
    expect(find.byType(MacSheetMenu), findsNothing);
    await _back(t);
    expect(shell.state(0).path, 'Photos');
    // Where a tab was opened, it goes up to the first page.
    for (var i = 0; i < 2 && shell.state(0).remote != null; i++) {
      await _back(t);
    }
    expect(shell.state(0).remote, isNull);
    await _back(t);
    expect(shell.state(0).remote, kDrive, reason: 'the tab before this one');
  }, variant: shellPlatform);

  testWidgets('tabs are kept, and the button says how many', (t) async {
    final shell = await pumpMacTouch(t);
    expect(find.bySemanticsLabel(RegExp('tabs')), findsNothing);
    await _more(t, ['New Tab']);
    expect(find.byType(MacCompactBrowse), findsOneWidget);
    await _tap(t, _button('2 tabs'));
    await _tap(t, find.text('work').last);
    expect(shell.state(0).remote, kDrive);
    await _tap(t, _button('2 tabs'));
    await _tap(t, _button('Close Computer'));
    expect(shell.container.read(windowTabsProvider).tabs, hasLength(1));
  }, variant: shellPlatform);

  testWidgets('a tab with two sides, and the way to the other', (t) async {
    final shell = await pumpMacTouch(t, dual: true);
    expect(shell.state(1).remote, kBox);
    expect(find.byType(MacCompactRow), findsWidgets);
    await _tap(t, _button('box, side 2 of 2'));
    expect(shell.container.read(activePaneProvider), 1);
    await _tap(
      t,
      find
          .byWidgetPredicate(
            (w) => w is MacItemSemantics && w.item.name == 'Photos',
          )
          .last,
    );
    expect((shell.state(0).path, shell.state(1).path), ('', 'Photos'));
  }, variant: shellPlatform);

  testWidgets('transfers open by themselves, with the check box, and the whole '
      'list is a page', (t) async {
    final jobs = _Jobs();
    final shell = await pumpMacTouch(
      t,
      overrides: [jobsControllerProvider.overrideWith(() => jobs)],
    );
    expect(find.text(kOpenTransfersLabel), findsNothing);
    jobs.put([_job(JobStatus.running)]);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(KitTransfersStrip), findsOneWidget);
    expect(find.text(kOpenTransfersLabel), findsOneWidget);
    await t.tap(find.text('Show all'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(MacTransfersPopover), findsOneWidget);
    expect(find.text(kOpenTransfersLabel), findsOneWidget);
    // No key of the files works behind it.
    shell.pane(0).selectOnly('beta.txt');
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    await t.binding.handlePopRoute();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(MacTransfersPopover), findsNothing);
    expect(shell.state(0).remote, kDrive);
    jobs.put([_job(JobStatus.success)]);
    await t.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('pulled down, the folder is listed again, also an empty one', (
    t,
  ) async {
    final client = FilesClient();
    final shell = await pumpMacTouch(t, client: client);
    int listed(String path) =>
        client.sent('operations/list').where((p) => p['remote'] == path).length;
    final before = listed('');
    client.folders!['']!.add(file('new.txt'));
    await t.fling(rowOf('Photos'), const Offset(0, 400), 1200);
    await t.pumpAndSettle();
    expect(listed(''), before + 1);
    expect(namesOf(t), contains('new.txt'));
    await shell.tapFile('Archive');
    final empty = listed('Archive');
    await t.fling(find.text('Empty folder'), const Offset(0, 300), 1200);
    await t.pumpAndSettle();
    expect(listed('Archive'), empty + 1);
  }, variant: shellPlatform);

  testWidgets('the title scrolls away and the bar takes it, a tap on it shows '
      'the folders above', (t) async {
    final client = FilesClient()
      ..folders!['Photos/2025'] = [
        for (var i = 0; i < 40; i++) file('Photos/2025/p$i.jpg'),
      ];
    final shell = await pumpMacTouch(t, client: client, textScale: 1);
    await shell.pane(0).goTo(kDrive, 'Photos/2025');
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('title')), findsNothing);
    // Under the title too, one can scroll.
    await t.dragFrom(t.getCenter(find.text('2025')), const Offset(0, -300));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('title')), findsOneWidget);
    expect(find.text('p0.jpg').hitTestable(), findsNothing);
    await _tap(t, find.byKey(const ValueKey('title')));
    await _tap(t, find.text('work').last);
    expect(shell.state(0).path, isEmpty);
    await shell.tapFile('Photos');
    await t.tapAt(t.getCenter(find.text('Photos')));
    await t.pumpAndSettle();
    expect(find.text('Go to'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('one tap on the search is enough to type, in the middle of it', (
    t,
  ) async {
    await pumpMacTouch(t, textScale: 1);
    final field = find.byType(MacSearchField);
    await t.tap(field);
    await t.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget);
    expect(t.testTextInput.isVisible, isTrue);
    t.testTextInput.enterText('beta');
    await t.pumpAndSettle();
    expect(namesOf(t), ['beta.txt']);
    final text = t.getRect(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    expect(text.center.dy, moreOrLessEquals(t.getCenter(field).dy, epsilon: 1));
    // Where it looks: the sheet says what it is about.
    await _tap(t, _button('Where to search'));
    expect(
      find.descendant(
        of: find.byType(MacSheetTitle),
        matching: find.text('Where to search'),
      ),
      findsOneWidget,
    );
  }, variant: shellPlatform);

  testWidgets('the keyboard on the screen takes the bar away, not the search', (
    t,
  ) async {
    for (final size in [kPhone, kPhoneLow]) {
      final shell = await pumpMacTouch(t, size: size, textScale: 1);
      if (size == kPhoneLow) await _tap(t, _button('Search'));
      await t.tap(find.byType(TextField));
      t.view.viewInsets = FakeViewPadding(bottom: size.height * .5);
      await t.pumpAndSettle();
      expect(find.text('Transfers'), findsNothing);
      final field = t.getRect(find.byType(MacSearchField));
      expect(field.bottom, lessThan(size.height * .5));
      await t.enterText(find.byType(TextField), 'beta');
      await t.pumpAndSettle();
      expect(namesOf(t), ['beta.txt']);
      expect(t.getRect(rowOf('beta.txt')).top, lessThan(size.height * .5));
      await _tap(t, find.text('Cancel'));
      t.view.viewInsets = FakeViewPadding.zero;
      await t.pumpAndSettle();
      expect(find.text('Transfers'), findsOneWidget);
      expect(shell.state(0).filter, isEmpty);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets('clear of what the system covers', (t) async {
    t.view
      ..padding = const FakeViewPadding(top: 40, bottom: 34)
      ..viewPadding = const FakeViewPadding(top: 40, bottom: 34);
    addTearDown(t.view.reset);
    final shell = await pumpMacTouch(t);
    expect(t.getRect(_button('More').first).top, greaterThanOrEqualTo(40));
    expect(
      t.getRect(find.text('Transfers')).bottom,
      lessThanOrEqualTo(800 - 34),
    );
    await shell.hold('beta.txt');
    final last = find.descendant(
      of: find.byType(MacSheetMenu),
      matching: find.byType(ListView),
    );
    expect(t.getRect(last).bottom, lessThanOrEqualTo(800 - 34));
  }, variant: shellPlatform);

  testWidgets('messages float above the bar', (t) async {
    final shell = await pumpMacTouch(t);
    ScaffoldMessenger.of(
      t.element(find.byType(MacCompactShell)),
    ).showSnackBar(const SnackBar(content: Text('Hello')));
    await t.pumpAndSettle();
    expect(
      t.getRect(find.text('Hello')).bottom,
      lessThan(t.getRect(find.text('Transfers')).top),
    );
    expect(shell.state(0).remote, kDrive);
  }, variant: shellPlatform);

  testWidgets('everything to press is 48 high on Android and has a name', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final shell = await pumpMacTouch(t, textScale: 1);
    Future<void> check(String what) async {
      await expectLater(
        t,
        meetsGuideline(androidTapTargetGuideline),
        reason: what,
      );
      await expectLater(
        t,
        meetsGuideline(labeledTapTargetGuideline),
        reason: what,
      );
    }

    await check('a folder');
    await shell.hold('beta.txt');
    await check('a menu');
    await _back(t);
    await _more(t, ['Select']);
    await shell.tapFile('beta.txt');
    await check('Select mode');
    await _back(t);
    await _more(t, ['as Icons']);
    await check('icons');
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    await check('Browse');
    shell.container.read(transfersListProvider.notifier).open();
    await t.pumpAndSettle();
    await check('Transfers');
    handle.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a screen reader opens, and gets to the menu', (t) async {
    final handle = t.ensureSemantics();
    final shell = await pumpMacTouch(t);
    final row = find.bySemanticsLabel(RegExp(r'^beta\.txt'));
    t.semantics.longPress(find.semantics.byLabel(RegExp(r'^beta\.txt')));
    await t.pumpAndSettle();
    expect(find.byType(MacSheetMenu), findsOneWidget);
    await _back(t);
    expect(row, findsOneWidget);
    t.semantics.tap(find.semantics.byLabel(RegExp('^Photos')));
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Photos');
    handle.dispose();
  }, variant: shellPlatform);

  testWidgets('the name of a remote is whole in every bar and title', (
    t,
  ) async {
    for (final scale in [1.0, 2.0]) {
      for (final size in [kPhone, kPhoneLow]) {
        final shell = await pumpMacTouch(t, size: size, textScale: scale);
        final Remote remote = kLongRemotes.first;
        await shell.pane(0).goTo(remote, '');
        await t.pumpAndSettle();
        void check(String where) {
          expect(t.takeException(), isNull, reason: where);
          expectWholeNames(t, names: [remote.name], where: '$where $size');
        }

        check('at its top');
        await shell.pane(0).goTo(remote, 'Photos');
        await t.pumpAndSettle();
        if (size == kPhone) check('in a folder');
        await _tap(t, _button('More').first);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      }
    }
  }, variant: shellPlatform);

  testWidgets('right to left', (t) async {
    final shell = await pumpMacTouch(t, direction: TextDirection.rtl);
    expect(t.getRect(_button('Back to Browse')).right, greaterThan(300));
    expect(t.getRect(_button('More').first).left, lessThan(60));
    final row = t.getRect(rowOf('beta.txt'));
    expect(t.getRect(rowText('beta.txt')).right, greaterThan(row.center.dx));
    await _more(t, ['Select']);
    await shell.tapFile('beta.txt');
    expect(shell.state(0).selected, {'beta.txt'});
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('what Google says about its sign-in stands below the files', (
    t,
  ) async {
    await pumpMacTouch(
      t,
      overrides: [
        showsGoogleNoticeProvider.overrideWith((_, name) => name == 'work'),
      ],
    );
    final bar = t.getRect(find.textContaining('Your own sign-in avoids'));
    expect(bar.top, greaterThan(t.getRect(rowOf('Photos')).bottom));
    expect(bar.bottom, lessThan(t.getRect(find.text('Transfers')).top));
  }, variant: shellPlatform);

  testWidgets('found in the subfolders: where it is, and a tap opens it', (
    t,
  ) async {
    final shell = await pumpMacTouch(t);
    await _tap(t, find.byType(TextField));
    await t.enterText(find.byType(TextField), '2025');
    await t.pumpAndSettle();
    await _tap(t, find.textContaining('Search subfolders for'));
    // Paths count as well, so what is in it comes after it.
    expect(namesOf(t), ['2025', 'beach.jpg']);
    expect(find.text('Photos'), findsWidgets);
    // They are taken one at a time.
    MacTouchCommands.select.call(shell.scope());
    await t.pumpAndSettle();
    expect(shell.picks, isFalse);
    await shell.tapFile('2025');
    expect(shell.state(0).path, 'Photos/2025');
    expect(namesOf(t), ['beach.jpg']);
    expect(find.text('Cancel'), findsNothing);
  }, variant: shellPlatform);

  testWidgets('a folder that fails says why, and can be tried again', (
    t,
  ) async {
    final client = FilesClient()..failList = {'Photos': 'quota exceeded'};
    final shell = await pumpMacTouch(t, client: client);
    await shell.tapFile('Photos');
    expect(find.text('Cannot show Photos'), findsOneWidget);
    client.failList = {};
    await _tap(t, find.text('Try again'));
    expect(namesOf(t), hasLength(3));
  }, variant: shellPlatform);

  group('a narrow window with a mouse', () {
    Future<Shell> narrow(WidgetTester t) =>
        pumpMacTouch(t, form: DeviceForm.desktop, size: const Size(420, 800));

    Future<void> click(
      WidgetTester t,
      Offset at, {
      int buttons = kPrimaryButton,
      int times = 1,
    }) async {
      final mouse = await t.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: buttons,
      );
      for (var i = 0; i < times; i++) {
        await mouse.down(at, timeStamp: Duration(milliseconds: 1000 + 90 * i));
        await mouse.up(timeStamp: Duration(milliseconds: 1000 + 90 * i));
      }
      await mouse.removePointer();
      await t.pumpAndSettle();
    }

    testWidgets('a click selects, a second one opens, the right button has '
        'the menu, and the keys work', (t) async {
      final shell = await narrow(t);
      await click(t, t.getCenter(rowOf('beta.txt')));
      expect(shell.state(0).selected, {'beta.txt'});
      expect(find.text('Done'), findsNothing);
      await click(
        t,
        t.getCenter(rowOf('alpha.pdf')),
        buttons: kSecondaryButton,
      );
      expect(find.byType(MacSheetMenu), findsNothing);
      expect(find.text('Get Info'), findsOneWidget);
      await shell.press(LogicalKeyboardKey.escape);
      await shell.press(LogicalKeyboardKey.delete);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('beta.txt'),
        ),
        findsWidgets,
      );
      await shell.press(LogicalKeyboardKey.escape);
      await click(t, t.getCenter(rowOf('Photos')), times: 2);
      expect(shell.state(0).path, 'Photos');
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);

    testWidgets('Enter renames where the name is', (t) async {
      final shell = await narrow(t);
      await click(t, t.getCenter(rowOf('beta.txt')));
      await shell.press(LogicalKeyboardKey.enter);
      expect(find.byType(KitRenameField), findsOneWidget);
      await t.enterText(find.byType(KitRenameField), 'gamma.txt');
      await shell.press(LogicalKeyboardKey.enter);
      final p = shell.client.sent('operations/movefile').single;
      expect((p['srcRemote'], p['dstRemote']), ('beta.txt', 'gamma.txt'));
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);

    testWidgets('from wide to narrow and back nothing is lost', (t) async {
      final shell = await pumpMacTouch(
        t,
        form: DeviceForm.desktop,
        size: const Size(1200, 800),
      );
      await shell.pane(0).goTo(kDrive, 'Photos');
      shell.container.read(windowTabsProvider.notifier).openNew(remote: kBox);
      await t.pumpAndSettle();
      shell.pane(0).selectOnly('beta.txt');
      AppCommands.navPane.call(shell.scope());
      for (final width in [500.0, 700.0, 380.0, 1200.0]) {
        await shell.resize(Size(width, 700));
        expect(t.takeException(), isNull, reason: '$width');
        final s = shell.state(0);
        expect(s.remote, kBox);
        expect({...s.selected, ...s.tree.selected}, {'beta.txt'});
        expect(shell.container.read(windowTabsProvider).tabs, hasLength(2));
      }
    }, variant: shellPlatform);
  });
}

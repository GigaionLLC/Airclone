/// The Linux Style layout used as a person uses it, from one part to the next:
/// what one part does must arrive in the others, and every file operation must
/// hit the item that was on the screen.
library;

import 'package:airclone/src/state/archive_command.dart';
import 'package:airclone/src/state/archive_service.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:airclone/src/ui/linux/linux_header.dart';
import 'package:airclone/src/ui/linux/linux_path_field.dart';
import 'package:airclone/src/ui/linux/linux_properties.dart';
import 'package:airclone/src/ui/linux/linux_search_field.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone/src/ui/linux/linux_tabs.dart';
import 'package:airclone/src/ui/shortcuts_dialog.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// The real one starts rclone.
class _Archives extends ArchiveService {
  _Archives(super.ref);
  @override
  Future<String> listContents(ArchiveCommand cmd) async => 'inside.txt';
}

/// Forgets what was deleted, as a remote does.
class _Client extends LinuxFilesClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/deletefile' || method == 'operations/purge') {
      for (final rows in folders!.values) {
        rows.removeWhere((e) => e['Path'] == params!['remote']);
      }
    }
    return super.rpc(method, params);
  }
}

extension on Shell {
  WidgetTester get t => tester;

  Finder inside(Type part, String text) =>
      find.descendant(of: find.byType(part), matching: find.text(text));

  /// Presses the rows [names] of an open menu, one after another.
  Future<void> choose(List<String> names) async {
    for (final name in names) {
      await t.tap(find.text(name).last);
      await t.pumpAndSettle();
    }
  }

  Future<void> menu(String path, List<String> names) async {
    await click(path, buttons: kSecondaryButton);
    await choose(names);
  }

  Finder get emptySpace => find.byType(LinuxFileArea);

  Future<void> emptyMenu(List<String> names) async {
    await clickAt(
      t.getBottomLeft(emptySpace) + const Offset(8, -8),
      buttons: kSecondaryButton,
    );
    await choose(names);
  }

  /// The keyboard is on the files.
  bool get onFiles =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<LinuxFileArea>() !=
      null;

  List<String> get moved => [
    for (final p in client.sent('operations/movefile'))
      '${p['srcFs']}${p['srcRemote']} > ${p['dstFs']}${p['dstRemote']}',
  ];
}

void main() {
  Future<Shell> pump(WidgetTester t, {bool dual = false, Size? size}) =>
      pumpLinux(
        t,
        client: _Client()..folders = linuxFiles().folders,
        dual: dual,
        size: size ?? const Size(1280, 800),
        overrides: [archiveServiceProvider.overrideWith(_Archives.new)],
      );

  testWidgets(
    'by mouse: into a folder, delete there from the menu, and back by '
    'the path',
    (t) async {
      final shell = await pump(t);
      await shell.click('Beach', times: 2);
      expect(shell.names, ['Beach/apple.txt', 'Beach/Deep', 'Beach/sand.txt']);
      expect(shell.onFiles, isTrue);
      // apple.txt is in the folder above too.
      await shell.menu('Beach/apple.txt', ['Delete\u2026']);
      expect(shell.deleted, isEmpty);
      await shell.sayYes();
      expect(shell.deleted, ['deletefile Beach/apple.txt']);
      // The next one is selected, and the keyboard is on it.
      expect(shell.selected, {'Deep'});
      expect(shell.onFiles, isTrue);
      await t.tap(shell.inside(LinuxPathField, 'work'));
      await t.pumpAndSettle();
      expect(shell.state(0).path, '');
      // The folder one came from is, and Enter goes into it again.
      expect(shell.selected, {'Beach'});
      await shell.press(_K.enter);
      expect(shell.state(0).path, 'Beach');
    },
    variant: shellPlatform,
  );

  testWidgets('cut from the menu, and paste by the menus into the folder they '
      'name', (t) async {
    final shell = await pump(t);
    await shell.click('dune.txt');
    // Another one than the selected: that is what is cut.
    await shell.menu('apple.txt', ['Cut']);
    expect(shell.selected, {'apple.txt'});
    await shell.click('Trip', times: 2);
    expect(shell.state(0).path, 'Trip');
    await shell.emptyMenu(['Paste into "Trip"']);
    expect(shell.moved, ['work:apple.txt > work:Trip/apple.txt']);
    shell.client.calls.clear();
    await shell.press(_K.arrowUp, alt: true);
    await shell.click('coast.jpg');
    await shell.press(_K.keyX, ctrl: true);
    // Into a folder that was only right-clicked, not the open one.
    await shell.menu('Beach', ['Paste into "Beach"']);
    expect(shell.moved, ['work:coast.jpg > work:Beach/coast.jpg']);
  }, variant: shellPlatform);

  testWidgets('a new folder and a rename from the menus go where one is', (
    t,
  ) async {
    final shell = await pump(t);
    await shell.click('Beach', times: 2);
    await shell.press(_K.f10);
    await shell.choose(['New', 'Folder']);
    await t.enterText(find.byType(TextField).last, 'Fresh');
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(
      [for (final p in shell.client.sent('operations/mkdir')) p['remote']],
      ['Beach/Fresh'],
    );
    await shell.menu('Beach/sand.txt', ['Rename\u2026']);
    await t.enterText(find.byType(TextField).last, 'shore.txt');
    await t.pumpAndSettle();
    await shell.press(_K.enter);
    expect(shell.moved, ['work:Beach/sand.txt > work:Beach/shore.txt']);
    // That Enter opened nothing.
    expect(shell.state(0).path, 'Beach');
    expect(find.byType(Dialog), findsNothing);
    expect(shell.onFiles, isTrue);
  }, variant: shellPlatform);

  testWidgets('search, Down, Delete: the result, in its own folder', (t) async {
    final shell = await pump(t);
    await shell.type(_K.keyA, 'a');
    await t.tap(shell.inside(LinuxSearchField, 'With subfolders'));
    await t.pumpAndSettle();
    await shell.press(_K.escape);
    expect(find.byType(LinuxSearchField), findsNothing);
    await shell.type(_K.keyA, 'a');
    await shell.press(_K.arrowDown);
    expect(shell.onFiles, isTrue);
    await shell.press(_K.arrowDown);
    expect(shell.selected, {'Beach'});
    await shell.press(_K.delete);
    await shell.press(_K.enter);
    // The keyboard is on Cancel.
    expect(shell.deleted, isEmpty);
    expect(shell.state(0).filter, 'a');
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, ['purge Beach']);
    await shell.press(_K.escape);
    expect(shell.state(0).filter, '');
    expect(shell.names, isNot(contains('Beach')));
  }, variant: shellPlatform);

  testWidgets('the preview steps, deletes what it shows, and leaves the '
      'selection there', (t) async {
    final shell = await pump(t);
    await shell.click('apple.txt');
    await shell.press(_K.space);
    expect(find.textContaining('1 of 7'), findsOneWidget);
    await shell.press(_K.arrowRight);
    await shell.press(_K.arrowRight);
    expect(shell.selected, {'coast.jpg'});
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, ['deletefile coast.jpg']);
    expect(find.textContaining('3 of 6'), findsOneWidget);
    expect(shell.selected, {'dune.txt'});
    await shell.press(_K.escape);
    expect(shell.selected, {'dune.txt'});
    expect(shell.onFiles, isTrue);
    await shell.press(_K.arrowDown);
    expect(shell.selected, {'Trip'});
  }, variant: shellPlatform);

  testWidgets('Enter on an archive says what is in it', (t) async {
    final shell = await pump(t);
    shell.client.folders![''] = [linuxEntry('old.zip')];
    await shell.press(_K.f5);
    await shell.click('old.zip', times: 2);
    expect(find.text('inside.txt'), findsOneWidget);
    await shell.press(_K.escape);
    await shell.press(_K.enter);
    expect(find.text('inside.txt'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets(
    'tabs: a folder behind, keys between them, close and bring back',
    (t) async {
      final shell = await pump(t);
      WindowTabsState tabs() => shell.container.read(windowTabsProvider);
      await shell.click('Beach', buttons: kMiddleMouseButton);
      expect((tabs().tabs.length, tabs().current), (2, 0));
      expect(shell.state(0).path, '');
      await shell.press(_K.digit2, alt: true);
      expect(shell.state(0).path, 'Beach');
      expect(shell.onFiles, isTrue);
      // A selection belongs to its tab: Delete hits the one in front.
      await shell.click('Beach/apple.txt');
      await shell.press(_K.digit1, alt: true);
      await shell.click('dune.txt');
      await shell.press(_K.pageDown, ctrl: true);
      expect(shell.selected, {'apple.txt'});
      await shell.press(_K.delete);
      await shell.sayYes();
      expect(shell.deleted, ['deletefile Beach/apple.txt']);
      await t.tap(
        find.descendant(
          of: find.byType(LinuxTabs),
          matching: find.byTooltip('Close Beach'),
        ),
      );
      await t.pumpAndSettle();
      expect(shell.state(0).path, '');
      expect(find.byTooltip('Close work'), findsNothing);
      await shell.press(_K.keyT, ctrl: true, shift: true);
      expect(shell.state(0).path, 'Beach');
    },
    variant: shellPlatform,
  );

  testWidgets('a place in the side bar, then the keys are for its files', (
    t,
  ) async {
    final shell = await pump(t);
    await t.tap(shell.inside(LinuxSidebar, 'box'));
    await t.pumpAndSettle();
    expect(shell.state(0).remote, kBox);
    expect(shell.onFiles, isTrue);
    await shell.press(_K.arrowDown);
    expect(shell.selected, {'apple.txt'});
    await shell.press(_K.delete);
    await shell.sayYes();
    final sent = shell.client.sent('operations/deletefile').single;
    expect((sent['fs'], sent['remote']), ('box:', 'apple.txt'));
    await shell.press(_K.arrowLeft, alt: true);
    expect(shell.state(0).remote, kDrive);
  }, variant: shellPlatform);

  testWidgets('folders open in place: Delete and Properties are about the row, '
      'Paste about the open folder', (t) async {
    final shell = await pump(t);
    await t.tap(find.byTooltip('View menu'));
    await t.pumpAndSettle();
    await shell.choose(['Open folders in place']);
    expect(shell.state(0).viewMode, ViewMode.tree);
    await shell.click('Beach');
    await shell.press(_K.arrowRight);
    await shell.click('Beach/apple.txt');
    await shell.press(_K.enter, alt: true);
    expect(shell.inside(LinuxProperties, 'work:Beach'), findsOneWidget);
    await shell.press(_K.escape);
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, ['deletefile Beach/apple.txt']);
    expect(shell.selected, {'Beach/Deep'});
    await shell.click('Beach/sand.txt');
    await shell.press(_K.keyC, ctrl: true);
    await shell.press(_K.keyV, ctrl: true);
    final sent = shell.client.sent('operations/copyfile').single;
    expect(
      (sent['srcRemote'], sent['dstRemote']),
      ('Beach/sand.txt', 'sand.txt'),
    );
  }, variant: shellPlatform);

  testWidgets('the order of the view menu is the order on the screen', (
    t,
  ) async {
    final shell = await pump(t);
    Future<List<String>> after(String row) async {
      await t.tap(find.byTooltip('View menu'));
      await t.pumpAndSettle();
      await shell.choose([row]);
      return shell.names;
    }

    expect(shell.names, [
      'apple.txt',
      'Beach',
      'coast.jpg',
      'dune.txt',
      'Trip',
      'zebra.pdf',
      '.profile',
    ]);
    expect((await after('Z-A')).first, 'zebra.pdf');
    expect((await after('Folders before files')).take(2), ['Trip', 'Beach']);
    expect((await after('A-Z')).take(3), ['Beach', 'Trip', 'apple.txt']);
    expect(await after('Show hidden files'), isNot(contains('.profile')));
    // What is not on the screen is not selected, and so not deleted.
    await shell.press(_K.keyA, ctrl: true);
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, hasLength(6));
    expect(shell.deleted, isNot(contains('deletefile .profile')));
  }, variant: shellPlatform);

  testWidgets('split: the side that was clicked is the one that is meant', (
    t,
  ) async {
    final shell = await pump(t, dual: true);
    final second = find.byType(LinuxFileArea).at(1);
    Finder row(String path) =>
        find.descendant(of: second, matching: shell.item(path));
    await t.tapAt(
      t.getTopLeft(row('dune.txt')) + const Offset(60, 12),
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(shell.container.read(activePaneProvider), 1);
    expect(shell.inside(LinuxPathField, 'box'), findsOneWidget);
    await shell.press(_K.delete);
    await shell.sayYes();
    final sent = shell.client.sent('operations/deletefile').single;
    expect((sent['fs'], sent['remote']), ('box:', 'dune.txt'));
    // The search is that side's too.
    await shell.type(_K.keyZ, 'z');
    expect((shell.state(0).filter, shell.state(1).filter), ('', 'z'));
  }, variant: shellPlatform);

  testWidgets('F6 goes round, also while a search without a word is open', (
    t,
  ) async {
    final shell = await pump(t);
    String part() {
      final at = FocusManager.instance.primaryFocus!.context!;
      return at.findAncestorWidgetOfExactType<LinuxHeader>() != null
          ? 'header'
          : at.findAncestorWidgetOfExactType<LinuxSidebar>() != null
          ? 'side bar'
          : at.findAncestorWidgetOfExactType<LinuxFileArea>() != null
          ? 'files'
          : 'nowhere';
    }

    Future<List<String>> round({bool back = false}) async => [
      for (var i = 0; i < 3; i++)
        await () async {
          await shell.press(_K.f6, shift: back);
          return part();
        }(),
    ];

    expect(part(), 'files');
    expect(await round(), ['side bar', 'header', 'files']);
    expect(await round(back: true), ['header', 'side bar', 'files']);
    await shell.press(_K.keyF, ctrl: true);
    expect(part(), 'header');
    expect(await round(), ['files', 'side bar', 'header']);
    expect(find.byType(LinuxSearchField), findsNothing);
  }, variant: shellPlatform);

  testWidgets('a menu stands in the middle under its button', (t) async {
    final shell = await pump(t);
    final button = find.byTooltip('Main menu');
    await t.tap(button);
    await t.pumpAndSettle();
    final row = find.ancestor(
      of: find.text('New tab'),
      matching: find.byType(IntrinsicWidth),
    );
    expect(
      t.getCenter(row).dx,
      moreOrLessEquals(t.getCenter(button).dx, epsilon: 1),
    );
    expect(find.byType(KitMenuPanel), findsOneWidget);
    await shell.press(_K.escape);
    expect(find.text('New tab'), findsNothing);
  }, variant: shellPlatform);

  testWidgets('no key stands beside a row about a place that was only clicked; '
      'the list of keys has those of the files', (t) async {
    final shell = await pump(t);
    await t.tapAt(
      t.getCenter(shell.inside(LinuxSidebar, 'box')),
      buttons: kSecondaryButton,
    );
    await t.pumpAndSettle();
    expect(find.text('Pin to Bookmarks'), findsOneWidget);
    expect(find.text('Ctrl+D'), findsNothing);
    await shell.press(_K.escape);
    final keys = {
      for (final (_, lines) in layoutShortcuts(shell.scope()))
        for (final (keys, what) in lines) '$keys: $what',
    };
    expect(
      keys,
      containsAll([
        'Type a letter: Search this folder',
        'Ctrl+Space: Select or deselect',
        'Shift+F10: Open the menu',
        'Esc: End the search',
      ]),
    );
    expect(keys, isNot(contains('Esc: Select none')));
    expect(keys, isNot(contains('Type a name: Go to it')));
  }, variant: shellPlatform);

  testWidgets('683 wide with text at 200%: nothing is cut off, searching or '
      'not', (t) async {
    final shell = await pumpLinux(
      t,
      client: linuxFiles(),
      size: const Size(1280, 700),
      textScale: 1, // About 200% of real letters.
    );
    // A window that comes from wide stays wide down to the edge.
    await shell.resize(const Size(683, 700));
    expect(find.byType(LinuxHeader), findsOneWidget);
    await shell.grid();
    await shell.type(_K.keyA, 'a');
    expect(t.takeException(), isNull);
    await shell.press(_K.escape);
    await shell.press(_K.keyT, ctrl: true);
    await shell.click('apple.txt');
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);
}

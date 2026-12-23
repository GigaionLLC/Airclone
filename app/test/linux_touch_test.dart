/// Fingers in the Linux Style layout, on a phone and a tablet: what a tap, a long
/// press and the buttons do, and which file a delete, a copy or a rename hits.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/linux/linux_message.dart' show linuxTheme;
import 'package:airclone/src/ui/linux/linux_rename_bubble.dart';
import 'package:airclone/src/ui/linux/linux_sheets.dart';
import 'package:airclone/src/ui/linux/linux_touch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

/// Answers a search through the subfolders too.
class _Client extends LinuxFilesClient {
  _Client() {
    folders = linuxFiles().folders;
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/list' &&
        (params?['opt'] as Map?)?['recurse'] == true) {
      return {
        'list': [for (final files in folders!.values) ...files],
      };
    }
    return super.rpc(method, params);
  }
}

const _forms = [
  (DeviceForm.phone, Size(360, 720)),
  (DeviceForm.phone, Size(720, 360)),
  (DeviceForm.tablet, Size(768, 1024)),
];

Future<void> _tap(WidgetTester t, Finder f) async {
  // The files hear of it, not the row that is painted there.
  await t.tap(f, warnIfMissed: false);
  await t.pumpAndSettle();
}

/// The button at the end of the row.
Future<void> _rowMenu(Shell s, String path) async {
  final row = s.tester.getRect(s.item(path));
  await s.tester.tapAt(Offset(row.right - 20, row.center.dy));
  await s.tester.pumpAndSettle();
}

Future<void> _hold(Shell s, String path) async {
  await s.tester.longPress(s.item(path), warnIfMissed: false);
  await s.tester.pumpAndSettle();
}

/// A row of a menu, which a sheet may have to be scrolled to.
Future<void> _choose(WidgetTester t, String label) async {
  final sheet = find.byType(LinuxMenuSheet);
  if (sheet.evaluate().isNotEmpty) {
    await t.scrollUntilVisible(
      find.descendant(of: sheet, matching: find.text(label)),
      100,
      scrollable: find.descendant(of: sheet, matching: find.byType(Scrollable)),
    );
    await t.pumpAndSettle();
  }
  await _tap(t, find.text(label).last);
}

Future<void> _yes(WidgetTester t) =>
    _tap(t, find.widgetWithText(FilledButton, 'Delete').last);

void main() {
  testWidgets('tablet: a menu of the strip points at its button', (t) async {
    final shell = await pumpLinux(
      t,
      size: const Size(1024, 1366),
      device: DeviceForm.tablet,
      client: linuxFiles(),
    );
    await _hold(shell, 'apple.txt');
    for (final id in ['copyTo', 'moveTo', 'more']) {
      final button = find.byKey(ValueKey('picked $id'));
      await _tap(t, button);
      final arrow = find.byWidgetPredicate(
        (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_Arrow',
      );
      final at = t.getCenter(arrow).dx;
      final to = t.getRect(button);
      expect(at, inExclusiveRange(to.left, to.right), reason: id);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(arrow, findsNothing);
      expect(shell.selected, {'apple.txt'});
    }
  }, variant: shellPlatform);

  for (final (device, size) in _forms) {
    final name = '${device.name} ${size.width.round()} wide';
    Future<Shell> pump(WidgetTester t) =>
        pumpLinux(t, size: size, device: device, client: linuxFiles());

    testWidgets('$name: a tap opens, a long press selects, taps add', (
      t,
    ) async {
      final shell = await pump(t);
      expect(find.byType(LinuxPickedActions), findsNothing);
      await _hold(shell, 'apple.txt');
      expect(shell.selected, {'apple.txt'});
      expect(find.byType(LinuxPickedActions), findsOneWidget);
      await _tap(t, shell.item('Beach'));
      expect(shell.selected, {'apple.txt', 'Beach'});
      expect(shell.state(0).path, '');
      await _tap(t, shell.item('apple.txt'));
      await _tap(t, shell.item('Beach'));
      expect(shell.selected, isEmpty);
      expect(find.byType(LinuxPickedActions), findsNothing);
      await _tap(t, shell.item('Beach'));
      expect(shell.state(0).path, 'Beach');
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('$name: Delete in the strip takes what is selected, after a '
        'yes', (t) async {
      final shell = await pump(t);
      await _tap(t, shell.item('Beach'));
      await _hold(shell, 'Beach/apple.txt');
      await _tap(t, find.byKey(const ValueKey('picked delete')));
      expect(shell.deleted, isEmpty);
      await _yes(t);
      expect(shell.deleted, ['deletefile Beach/apple.txt']);
    }, variant: shellPlatform);

    testWidgets('$name: the button of a row is about that row, and selects '
        'nothing', (t) async {
      final shell = await pump(t);
      await _tap(t, shell.item('Beach'));
      await _rowMenu(shell, 'Beach/sand.txt');
      expect(shell.selected, isEmpty);
      await _choose(t, 'Delete\u2026');
      expect(shell.deleted, isEmpty);
      await _yes(t);
      expect(shell.deleted, ['deletefile Beach/sand.txt']);
    }, variant: shellPlatform);

    testWidgets(
      '$name: Copy and Cut end the selection and say what comes next, '
      'and a tap opens the folder to paste in',
      (t) async {
        final shell = await pump(t);
        for (final (verb, did) in [('Copy', 'Copied'), ('Cut', 'Cut')]) {
          await _hold(shell, 'apple.txt');
          await _tap(t, find.byKey(const ValueKey('picked more')));
          await _choose(t, verb);
          expect(shell.selected, isEmpty);
          expect(find.byType(LinuxPickedActions), findsNothing);
          expect(find.textContaining('$did 1 item. '), findsOneWidget);
          expect(
            shell.container.read(clipboardControllerProvider).isCut,
            verb == 'Cut',
            reason: verb,
          );
          ScaffoldMessenger.of(t.element(shell.item('Beach'))).clearSnackBars();
          await t.pumpAndSettle();
        }
        await _tap(t, shell.item('Beach'));
        expect(shell.state(0).path, 'Beach');
      },
      variant: shellPlatform,
    );

    testWidgets('$name: a message leaves the buttons below free', (t) async {
      final shell = await pump(t);
      await _hold(shell, 'apple.txt');
      // The shell of these tests is without the theme of the layout.
      final edge = linuxTheme(ThemeData(), device).snackBarTheme.insetPadding!;
      expect(
        edge.bottom,
        greaterThan(
          t.getSize(find.byKey(const ValueKey('picked delete'))).height,
        ),
      );
    }, variant: shellPlatform);

    testWidgets('$name: "Select items" begins without holding, and ends', (
      t,
    ) async {
      final shell = await pump(t);
      Future<void> begin() async {
        await _tap(t, find.bySemanticsLabel('Folder menu'));
        await _choose(t, 'Select items');
      }

      await begin();
      expect(find.byType(LinuxPickedActions), findsOneWidget);
      expect(find.text('Select items'), findsOneWidget);
      // Nothing can be done to nothing.
      await _tap(t, find.byKey(const ValueKey('picked delete')));
      await _tap(t, find.byKey(const ValueKey('picked more')));
      expect(find.byType(LinuxMenuSheet), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      // A folder is selected and not opened, and let go of again.
      await _tap(t, shell.item('Beach'));
      expect(shell.selected, {'Beach'});
      expect(shell.state(0).path, '');
      await _tap(t, shell.item('Beach'));
      expect(shell.selected, isEmpty);
      expect(find.byType(LinuxPickedActions), findsOneWidget);
      await _tap(t, find.bySemanticsLabel('End the selection'));
      expect(find.byType(LinuxPickedActions), findsNothing);

      // The system's Back ends it, and goes nowhere.
      await begin();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(LinuxPickedActions), findsNothing);
      expect(shell.state(0).remote, kDrive);
      // So does another folder.
      await begin();
      await shell.pane(0).navigateTo('Beach');
      await t.pumpAndSettle();
      expect(find.byType(LinuxPickedActions), findsNothing);
      await _tap(t, shell.item('Beach/Deep'));
      expect(shell.state(0).path, 'Beach/Deep');
    }, variant: shellPlatform);

    testWidgets('$name: a finger is about what it came down on', (t) async {
      final shell = await pump(t);
      final client = shell.client;
      void files(List<Map<String, dynamic>> now) =>
          client.folders = {...client.folders!, '': now};
      final before = client.folders!['']!;
      final more = [linuxEntry('aaa', dir: true), ...before];
      final apple = t.getCenter(shell.item('apple.txt'));

      // Held, while another item comes under it.
      var finger = await t.startGesture(apple);
      await t.pump(const Duration(milliseconds: 100));
      files(more);
      await shell.pane(0).refresh();
      await t.pump(const Duration(milliseconds: 100));
      expect(t.getCenter(shell.item('aaa')).dy, closeTo(apple.dy, 1));
      await t.pump(const Duration(milliseconds: 600));
      await finger.up();
      await t.pumpAndSettle();
      expect(shell.selected, {'apple.txt'});
      await _tap(t, find.bySemanticsLabel('End the selection'));

      // Held, while it goes away: nothing else is taken, nor a menu opened.
      finger = await t.startGesture(t.getCenter(shell.item('aaa')));
      await t.pump(const Duration(milliseconds: 100));
      files(before);
      await shell.pane(0).refresh();
      await t.pump(const Duration(milliseconds: 700));
      await finger.up();
      await t.pumpAndSettle();
      expect(shell.selected, isEmpty);
      expect(find.byType(LinuxMenuSheet), findsNothing);
      expect(find.byType(KitMenuPanel), findsNothing);

      // The button of a row, while another row comes under the finger.
      final row = t.getRect(shell.item('dune.txt'));
      finger = await t.startGesture(Offset(row.right - 20, row.center.dy));
      files([
        for (final f in before)
          if (f['Name'] != 'dune.txt') f,
      ]);
      await shell.pane(0).refresh();
      await t.pump();
      await finger.up();
      await t.pumpAndSettle();
      expect(find.byType(LinuxMenuSheet), findsNothing);
      expect(find.byType(KitMenuPanel), findsNothing);

      // A tap that begins before another folder is drawn opens nothing in it.
      await shell.pane(0).navigateTo('Beach');
      await t.pumpAndSettle();
      final sand = t.getCenter(shell.item('Beach/Deep'));
      shell.pane(0).back().ignore();
      await t.tapAt(sand);
      await t.pumpAndSettle();
      expect(shell.state(0).path, '');
      expect(client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('$name: everything is large enough for a finger and has a '
        'name', (t) async {
      final handle = t.ensureSemantics();
      final shell = await pump(t);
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

      await check('files');
      await _hold(shell, 'apple.txt');
      await check('selection');
      await _tap(t, find.bySemanticsLabel('End the selection'));
      if (device == DeviceForm.phone) {
        await _tap(t, find.bySemanticsLabel('Sidebar'));
        await check('side bar');
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        await _tap(t, find.bySemanticsLabel('1 tab'));
        await check('tabs');
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      await _tap(t, find.bySemanticsLabel('Folder menu'));
      await check('menu');
      handle.dispose();
    }, variant: shellPlatform);

    testWidgets('$name: with a selection there is no such button: the end of a '
        'row adds it', (t) async {
      final shell = await pump(t);
      await _hold(shell, 'apple.txt');
      final row = t.getRect(shell.item('dune.txt'));
      await t.tapAt(Offset(row.right - 20, row.center.dy));
      await t.pumpAndSettle();
      expect(find.byType(LinuxMenuSheet), findsNothing);
      expect(shell.selected, {'apple.txt', 'dune.txt'});
    }, variant: shellPlatform);
  }

  testWidgets(
    'nothing is selected by itself: not the folder one came from, not '
    'the next file after a delete, not a first result',
    (t) async {
      final shell = await pumpLinux(
        t,
        size: const Size(360, 720),
        device: DeviceForm.phone,
        client: linuxFiles(),
      );
      await _tap(t, shell.item('Beach'));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(shell.state(0).path, '');
      expect(shell.selected, isEmpty);
      // So a tap opens, and does not add.
      await _tap(t, shell.item('Beach'));
      expect(shell.state(0).path, 'Beach');

      await _hold(shell, 'Beach/apple.txt');
      await _tap(t, find.byKey(const ValueKey('picked delete')));
      shell.client.folders!['Beach']!.removeAt(0);
      await _yes(t);
      expect(shell.item('Beach/apple.txt'), findsNothing);
      expect(shell.item('Beach/sand.txt'), findsOneWidget);
      expect(shell.selected, isEmpty);
      expect(find.byType(LinuxPickedActions), findsNothing);
      expect(shell.deleted, ['deletefile Beach/apple.txt']);

      AppCommands.search.call(shell.scope());
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, 'sand');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(shell.names, ['Beach/sand.txt']);
      expect(shell.selected, isEmpty);
    },
    variant: shellPlatform,
  );

  testWidgets('the storage of a phone is not called a computer', (t) async {
    await pumpLinux(
      t,
      size: const Size(360, 720),
      device: DeviceForm.phone,
      client: linuxFiles(),
      open: null,
    );
    expect(find.text('This phone'), findsOneWidget);
    expect(find.text('This computer'), findsNothing);
  }, variant: shellPlatform);

  testWidgets('More, cut and paste: into the folder that is open', (t) async {
    final shell = await pumpLinux(
      t,
      size: const Size(360, 720),
      device: DeviceForm.phone,
      client: linuxFiles(),
    );
    await _hold(shell, 'dune.txt');
    await _tap(t, find.byKey(const ValueKey('picked more')));
    expect(
      find.descendant(
        of: find.byType(LinuxMenuSheet),
        matching: find.text('dune.txt'),
      ),
      findsOneWidget,
    );
    await _choose(t, 'Cut');
    final clip = shell.container.read(clipboardControllerProvider);
    expect((clip.isCut, clip.parentPath), (true, ''));
    expect([for (final f in clip.files) f.name], ['dune.txt']);
    expect(shell.selected, isEmpty);
    await _tap(t, shell.item('Trip'));
    await _tap(t, find.bySemanticsLabel('Folder menu'));
    await _choose(t, 'Paste into "Trip"');
    await t.pumpAndSettle();
    final moved = shell.client.sent('operations/movefile').single;
    expect(
      (moved['srcRemote'], moved['dstRemote']),
      ('dune.txt', 'Trip/dune.txt'),
    );
  }, variant: shellPlatform);

  testWidgets('rename is a sheet, and renames that file', (t) async {
    final shell = await pumpLinux(
      t,
      size: const Size(360, 720),
      device: DeviceForm.phone,
      client: linuxFiles(),
    );
    await _tap(t, shell.item('Beach'));
    await _hold(shell, 'Beach/sand.txt');
    AppCommands.rename.call(shell.scope());
    await t.pumpAndSettle();
    final form = find.byType(LinuxRenameForm);
    expect(t.getRect(form).bottom, 720);
    // Above the keyboard on the screen.
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    expect(t.getRect(form).bottom, lessThanOrEqualTo(420));
    await t.enterText(
      find.descendant(of: form, matching: find.byType(TextField)),
      'stone.txt',
    );
    await t.pumpAndSettle();
    await _tap(t, find.widgetWithText(TextButton, 'Rename'));
    expect(form, findsNothing);
    final sent = shell.client.sent('operations/movefile').single;
    expect(
      (sent['srcRemote'], sent['dstRemote']),
      ('Beach/sand.txt', 'Beach/stone.txt'),
    );
    expect(shell.state(0).path, 'Beach');
  }, variant: shellPlatform);

  testWidgets('a result of a search: tap opens, held it is its own menu', (
    t,
  ) async {
    final shell = await pumpLinux(
      t,
      size: const Size(360, 720),
      device: DeviceForm.phone,
      client: _Client(),
    );
    AppCommands.search.call(shell.scope());
    await t.pumpAndSettle();
    shell.pane(0)
      ..setFilter('apple')
      ..setSearchScope(SearchScope.subfolders);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(shell.names, ['apple.txt', 'Beach/apple.txt']);
    // Both are called apple.txt, and the first result is the selected one.
    await _hold(shell, 'Beach/apple.txt');
    expect(find.byType(LinuxMenuSheet), findsOneWidget);
    await _choose(t, 'Delete\u2026');
    await _yes(t);
    expect(shell.deleted, ['deletefile Beach/apple.txt']);
  }, variant: shellPlatform);

  testWidgets('a mouse in a narrow window: the button is a right click', (
    t,
  ) async {
    final shell = await pumpLinux(
      t,
      size: const Size(400, 700),
      client: linuxFiles(),
    );
    shell.pane(0).setSelection({'apple.txt', 'coast.jpg'});
    await t.pumpAndSettle();
    expect(find.byType(LinuxPickedActions), findsNothing);
    final row = t.getRect(shell.item('dune.txt'));
    await shell.clickAt(Offset(row.right - 10, row.center.dy));
    expect(shell.selected, {'dune.txt'});
    expect(find.byType(LinuxMenuSheet), findsNothing);
    await _tap(t, find.text('Delete\u2026'));
    await _yes(t);
    expect(shell.deleted, ['deletefile dune.txt']);
  }, variant: shellPlatform);
}

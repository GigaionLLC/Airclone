/// The narrow form of the Linux Style layout: a phone, and any window up to 682
/// wide. Its strips, the side bar over the files, sheets, tab cards, the
/// system's Back, and that turning the device loses nothing.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/jobs_dock.dart' show TransfersTabBody;
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/linux/linux_bottom_bar.dart';
import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:airclone/src/ui/linux/linux_header.dart';
import 'package:airclone/src/ui/linux/linux_list_row.dart';
import 'package:airclone/src/ui/linux/linux_narrow_shell.dart';
import 'package:airclone/src/ui/linux/linux_pill.dart';
import 'package:airclone/src/ui/linux/linux_properties.dart';
import 'package:airclone/src/ui/linux/linux_sheets.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone/src/ui/linux/linux_sidebar_overlay.dart';
import 'package:airclone/src/ui/linux/linux_style.dart';
import 'package:airclone/src/ui/linux/linux_tab_overview.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

Future<Shell> _phone(
  WidgetTester t, {
  Size size = const Size(360, 720),
  ShellClient? client,
}) => pumpLinux(
  t,
  size: size,
  device: DeviceForm.phone,
  client: client ?? linuxFiles(),
);

Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

int _listed(Shell s) => s.client.sent('operations/list').length;

void main() {
  for (final width in const [320.0, 360.0, 400.0, 682.0]) {
    testWidgets('$width wide: path on top, the rest at the bottom', (t) async {
      final shell = await pumpLinux(
        t,
        size: Size(width, 700),
        client: linuxFiles(),
      );
      expect(find.byType(LinuxNarrowShell), findsOneWidget);
      expect(find.byType(LinuxSidebar), findsNothing);
      expect(t.getRect(find.byType(LinuxHeader)).size, Size(width, 46));
      final bar = t.getRect(find.byType(LinuxBottomBar));
      expect((bar.bottom, bar.width, bar.height), (700, width, 46));
      for (final name in ['Back', 'Forward', '1 tab', 'View menu']) {
        expect(
          bar.contains(t.getCenter(find.bySemanticsLabel(name))),
          isTrue,
          reason: name,
        );
      }
      shell.pane(0).selectOnly('dune.txt');
      await t.pumpAndSettle();
      final pill = t.getRect(find.byType(LinuxPill));
      expect(pill.bottom, bar.top - 4);
    }, variant: shellPlatform);
  }

  testWidgets('683 wide the side bar is beside the files', (t) async {
    await pumpLinux(t, size: const Size(683, 700), client: linuxFiles());
    expect(find.byType(LinuxNarrowShell), findsNothing);
    expect(find.byType(LinuxSidebar), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('size and date stand under the name', (t) async {
    final shell = await pumpLinux(
      t,
      size: const Size(400, 700),
      client: linuxFiles(),
    );
    final row = t.widget<LinuxListRow>(shell.item('apple.txt'));
    expect(row.fit.columns, isEmpty);
    expect(row.fit.below, hasLength(2));
  }, variant: shellPlatform);

  testWidgets('a low window has one row for everything', (t) async {
    await _phone(t, size: const Size(720, 360));
    expect(find.byType(LinuxBottomBar), findsNothing);
    final header = t.getRect(find.byType(LinuxHeader));
    for (final name in ['Back', 'Forward', '1 tab', 'View menu', 'Sidebar']) {
      expect(
        header.contains(t.getCenter(find.bySemanticsLabel(name))),
        isTrue,
        reason: name,
      );
    }
  }, variant: shellPlatform);

  group('the side bar over the files', () {
    testWidgets('button, F9, Escape, and a press beside it', (t) async {
      final shell = await pumpLinux(
        t,
        size: const Size(400, 700),
        client: linuxFiles(),
      );
      await t.tap(find.bySemanticsLabel('Sidebar'));
      await t.pumpAndSettle();
      expect(
        t.getRect(find.byType(LinuxSidebar)),
        const Rect.fromLTWH(0, 0, 280, 700),
      );
      await shell.press(_K.escape);
      expect(find.byType(LinuxSidebar), findsNothing);
      await shell.press(_K.f9);
      expect(find.byType(LinuxSidebar), findsOneWidget);
      await shell.press(_K.f9);
      expect(find.byType(LinuxSidebar), findsNothing);
      await shell.press(_K.f9);
      // On a file, which does not hear of it.
      await t.tapAt(const Offset(340, 160));
      await t.pumpAndSettle();
      expect(find.byType(LinuxSidebar), findsNothing);
      expect(shell.selected, isEmpty);
      expect(shell.state(0).path, '');
      // The one of a wide window stays as it was.
      expect(shell.container.read(sidebarVisibleProvider), isTrue);
    }, variant: shellPlatform);

    testWidgets('with the keyboard in it Delete touches no file', (t) async {
      final shell = await pumpLinux(
        t,
        size: const Size(400, 700),
        client: linuxFiles(),
      );
      shell.pane(0).selectOnly('dune.txt');
      await t.pumpAndSettle();
      await shell.press(_K.f9);
      await shell.press(_K.delete);
      expect(find.text('Cancel'), findsNothing);
      await shell.press(_K.arrowDown);
      await shell.press(_K.delete);
      expect(find.text('Cancel'), findsNothing);
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('a place that is opened closes it', (t) async {
      final shell = await _phone(t);
      await t.tap(find.bySemanticsLabel('Sidebar'));
      await t.pumpAndSettle();
      await t.tap(
        find.descendant(
          of: find.byType(LinuxSidebar),
          matching: find.text('box'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(LinuxSidebar), findsNothing);
      expect(shell.state(0).remote, kBox);
    }, variant: shellPlatform);

    for (final rtl in const [false, true]) {
      testWidgets('a finger pulls it in and out, ${rtl ? 'rtl' : 'ltr'}', (
        t,
      ) async {
        final shell = await pumpLinux(t, size: const Size(1000, 700));
        // One of its own over the window, to have the direction. There can be
        // no two of the side bar.
        shell.set(sidebarVisibleProvider, false);
        await t.pumpAndSettle();
        shell.container
            .read(sidePanesProvider.notifier)
            .arrange(floating: {SidePane.navigation});
        final entry = OverlayEntry(
          builder: (_) => Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: const LinuxScope(
              input: LinuxInput.touch,
              child: LinuxSidebarOverlay(
                key: ValueKey('over'),
                width: 280,
                child: Material(child: SizedBox.expand()),
              ),
            ),
          ),
        );
        Overlay.of(shell.scope().context, rootOverlay: true).insert(entry);
        await t.pumpAndSettle();
        final sidebar = find.descendant(
          of: find.byKey(const ValueKey('over')),
          matching: find.byType(LinuxSidebar),
        );
        final way = rtl ? -1.0 : 1.0;
        await t.dragFrom(Offset(rtl ? 995 : 5, 400), Offset(200 * way, 0));
        await t.pumpAndSettle();
        expect(sidebar, findsOneWidget);
        expect(
          shell.container.read(sidePanesProvider).open,
          SidePane.navigation,
        );
        final at = t.getRect(sidebar);
        expect((at.left, at.right), rtl ? (720.0, 1000.0) : (0.0, 280.0));
        // Not far enough: it stays.
        await t.dragFrom(at.center, Offset(-60 * way, 0));
        await t.pumpAndSettle();
        expect(t.getRect(sidebar), at);
        await t.dragFrom(at.center, Offset(-220 * way, 0));
        await t.pumpAndSettle();
        expect(sidebar, findsNothing);
        expect(shell.container.read(sidePanesProvider).open, isNull);
        entry.remove();
        await t.pumpAndSettle();
      }, variant: shellPlatform);
    }

    testWidgets('a wide window later has it beside the files again', (t) async {
      final shell = await pumpLinux(
        t,
        size: const Size(400, 700),
        client: linuxFiles(),
      );
      await shell.press(_K.f9);
      await shell.resize(const Size(1000, 700));
      expect(find.byType(LinuxSidebar), findsOneWidget);
      expect(shell.container.read(sidePanesProvider).open, isNull);
      await shell.resize(const Size(400, 700));
      expect(find.byType(LinuxSidebar), findsNothing);
    }, variant: shellPlatform);
  });

  testWidgets('menus and properties are sheets with a name on top', (t) async {
    final shell = await _phone(t);
    await t.tap(find.bySemanticsLabel('Folder menu'));
    await t.pumpAndSettle();
    expect(find.byType(LinuxMenuSheet), findsOneWidget);
    expect(find.byType(KitMenuPanel), findsNothing);
    expect(t.getRect(find.byType(LinuxMenuSheet)).bottom, 720);
    // A submenu stands in its place, and Back goes out of that first.
    await t.tap(find.text('New'));
    await t.pumpAndSettle();
    expect(find.textContaining('older'), findsWidgets);
    expect(find.text('Refresh'), findsNothing);
    await _back(t);
    expect(find.text('Refresh'), findsOneWidget);
    await _back(t);
    expect(find.byType(LinuxMenuSheet), findsNothing);

    AppCommands.getInfo.call(shell.scope());
    await t.pumpAndSettle();
    final card = t.getRect(find.byType(LinuxProperties));
    expect((card.left, card.right, card.bottom), (0, 360, 720));
    await _back(t);
    expect(find.byType(LinuxProperties), findsNothing);
    expect(shell.state(0).remote, kDrive);
  }, variant: shellPlatform);

  testWidgets('Settings is a page of its own on a phone, until Back', (
    t,
  ) async {
    await _phone(t);
    await t.tap(find.bySemanticsLabel('Main menu'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Settings'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(LinuxMenuSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Settings'));
    await t.pumpAndSettle();
    expect(find.byType(SettingsDialog), findsNothing);
    final page = find.byType(SettingsContent);
    expect(page, findsOneWidget);
    expect(t.getSize(page).width, greaterThan(320));
    await _back(t);
    expect(page, findsNothing);
  }, variant: shellPlatform);

  testWidgets('the details pane is the properties here', (t) async {
    final shell = await _phone(t);
    AppCommands.details.call(shell.scope());
    await t.pumpAndSettle();
    expect(find.byType(LinuxProperties), findsOneWidget);
    expect(shell.container.read(sidePanesProvider).open, isNull);
  }, variant: shellPlatform);

  testWidgets('the whole list of jobs lies over the files, until Back', (
    t,
  ) async {
    final shell = await _phone(t);
    shell.set(jobsDockExpandedProvider, true);
    await t.pumpAndSettle();
    expect(find.byType(TransfersTabBody), findsOneWidget);
    await _back(t);
    expect(find.byType(TransfersTabBody), findsNothing);
    expect(shell.state(0).remote, kDrive);
  }, variant: shellPlatform);

  group('tab cards', () {
    testWidgets('two in a row, nothing is listed for them', (t) async {
      final shell = await _phone(t);
      final win = shell.container.read(windowTabsProvider.notifier);
      win.openNew(remote: kDrive, path: 'Beach', background: true);
      await t.pumpAndSettle();
      final before = _listed(shell);
      await t.tap(find.bySemanticsLabel('2 tabs'));
      await t.pumpAndSettle();
      expect(find.byType(LinuxTabOverview), findsOneWidget);
      final a = t.getRect(find.bySemanticsLabel('work'));
      final b = t.getRect(find.bySemanticsLabel('Beach'));
      expect(a.top, b.top);
      expect(a.right, lessThan(b.left));
      expect(_listed(shell), before);

      await t.tap(find.bySemanticsLabel('Beach'));
      await t.pumpAndSettle();
      expect(find.byType(LinuxTabOverview), findsNothing);
      expect(shell.state(0).path, 'Beach');
    }, variant: shellPlatform);

    testWidgets('x closes that tab, New tab opens one, Back changes nothing', (
      t,
    ) async {
      final shell = await _phone(t);
      final win = shell.container.read(windowTabsProvider.notifier);
      final all = shell.container;
      List<String> labels() => [
        for (final tab in all.read(windowTabsProvider).tabs) tab.label,
      ];
      win
        ..openNew(remote: kDrive, path: 'Beach', background: true)
        ..openNew(remote: kDrive, path: 'Trip', background: true);
      await t.pumpAndSettle();
      MoreCommands.tabOverview.call(shell.scope());
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Close Beach'));
      await t.pumpAndSettle();
      expect(labels(), ['work', 'Trip']);
      await _back(t);
      expect(find.byType(LinuxTabOverview), findsNothing);
      expect(shell.container.read(windowTabsProvider).current, 0);
      MoreCommands.tabOverview.call(shell.scope());
      await t.pumpAndSettle();
      await t.tap(find.text('New tab'));
      await t.pumpAndSettle();
      expect(find.byType(LinuxTabOverview), findsNothing);
      expect(labels(), hasLength(3));
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);
  });

  testWidgets('Back: selection, search, the way back, all locations, the tab '
      'before', (t) async {
    final shell = await _phone(t);
    final win = shell.container.read(windowTabsProvider.notifier);
    win.openNew(remote: kDrive);
    await t.pumpAndSettle();
    await shell.pane(0).navigateTo('Beach');
    await t.pumpAndSettle();
    AppCommands.search.call(shell.scope());
    await t.pumpAndSettle();
    shell.pane(0).setFilter('sand');
    await t.pumpAndSettle();
    shell.pane(0).setSelection({'sand.txt'});
    await t.pumpAndSettle();
    await _back(t);
    expect(shell.selected, isEmpty);
    expect(shell.state(0).filter, 'sand');
    for (var i = 0; i < 3 && shell.state(0).search.open; i++) {
      await _back(t);
    }
    expect(shell.state(0).filter, '');
    expect(shell.state(0).path, 'Beach');
    await _back(t);
    expect(shell.state(0).path, '');
    expect(shell.state(0).remote, kDrive);
    await _back(t);
    expect(shell.state(0).remote, isNull);
    expect(shell.container.read(windowTabsProvider).current, 1);
    await _back(t);
    expect(shell.container.read(windowTabsProvider).current, 0);
  }, variant: shellPlatform);

  testWidgets('Back leaves a search that was opened with a finger', (t) async {
    final shell = await _phone(t);
    await shell.pane(0).navigateTo('Beach');
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel(RegExp('^Search this folder')).first);
    await t.pumpAndSettle();
    t.testTextInput.enterText('sand');
    await t.pumpAndSettle();
    expect(shell.state(0).filter, 'sand');
    await _back(t);
    expect((shell.state(0).filter, shell.state(0).path), ('', 'Beach'));
    await _back(t);
    expect(shell.state(0).search.open, isFalse);
    expect(t.testTextInput.isVisible, isFalse);
    expect(shell.state(0).path, 'Beach');
    await _back(t);
    expect(shell.state(0).path, '');
  }, variant: shellPlatform);

  testWidgets('turning, and a keyboard on the screen, keep everything', (
    t,
  ) async {
    final shell = await _phone(t, client: linuxManyFiles(200));
    shell.pane(0).selectOnly('file 120.txt');
    await t.pumpAndSettle();
    final before = _listed(shell);
    await shell.resize(const Size(720, 360));
    await shell.resize(const Size(360, 720));
    expect(shell.selected, {'file 120.txt'});
    expect(_listed(shell), before);
    shell.pane(0).clearSelection();
    await t.pumpAndSettle();
    expect(find.byType(LinuxBottomBar), findsOneWidget);
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    expect(find.byType(LinuxBottomBar), findsNothing);
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pumpAndSettle();
    expect(find.byType(LinuxBottomBar), findsOneWidget);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('a split is stacked, then one side with a press for the other', (
    t,
  ) async {
    final shell = await pumpLinux(
      t,
      size: const Size(1280, 800),
      client: linuxFiles(),
      dual: true,
    );
    await shell.resize(const Size(400, 700));
    expect(t.takeException(), isNull);
    expect(find.byType(LinuxFileArea), findsNWidgets(2));
    await shell.resize(const Size(400, 320));
    expect(t.takeException(), isNull);
    expect(find.byType(LinuxFileArea), findsOneWidget);
    await t.tap(
      find.descendant(
        of: find.byKey(const ValueKey('names')),
        matching: find.text('box'),
      ),
    );
    await t.pumpAndSettle();
    expect(shell.container.read(activePaneProvider), 1);
  }, variant: shellPlatform);
}

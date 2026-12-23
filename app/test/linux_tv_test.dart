/// Linux Style on a television, before it is in `linuxSpec`: that spec with the
/// lines that join it. What the form does with a remote control is in
/// `mac_tv_test` and `kit_tv_safety_test`.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/layout_kit/kit_tv_details.dart';
import 'package:airclone/src/ui/layout_kit/kit_tv_menu.dart';
import 'package:airclone/src/ui/layouts/layout_page.dart';
import 'package:airclone/src/ui/layouts/layout_spec.dart';
import 'package:airclone/src/ui/linux/linux_shell.dart';
import 'package:airclone/src/ui/linux/linux_tv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/tv_pages.dart';
import 'support/tv_remote.dart';
import 'support/whole_names.dart';

void main() {
  final own = layoutSpecs[AppLayout.linux]!;
  setUpAll(
    () => layoutSpecs[AppLayout.linux] = LayoutSpec(
      keys: own.keys,
      shell: () => const LayoutPage(child: LinuxTvOr(child: LinuxShell())),
      forms: {...own.forms, DeviceForm.tv},
      windowTabs: own.windowTabs,
      parts: own.parts,
      namesBin: own.namesBin,
      enter: own.enter,
      leave: own.leave,
      tvText: LinuxTvStyle.otherText,
      sidebarName: own.sidebarName,
      favoritesName: own.favoritesName,
    ),
  );
  tearDownAll(() => layoutSpecs[AppLayout.linux] = own);

  testTvPages(
    AppLayout.linux,
    thisFolder: 'This folder',
    rows: 'List',
    pictures: 'Grid',
    info: 'Properties',
  );

  testWidgets('its places and its menu have the order of this layout', (
    t,
  ) async {
    final r = await TvRemote.start(t, layout: AppLayout.linux);
    await r.left();
    expect(await r.walk(LogicalKeyboardKey.arrowDown), [
      'All locations',
      'Projects',
      'box',
      'work',
      'Disk (X:)',
      'Transfers',
      'Settings',
    ]);
    await r.goTo('work');
    await r.ok();
    await r.goTo('Budget');
    await r.menu();
    final seen = await r.walk(LogicalKeyboardKey.arrowDown);
    expect(seen.first, 'Open');
    expect(seen.sublist(seen.length - 2), ['Delete\u2026', 'Properties']);
    await r.ok();
    expect(find.byType(KitTvDetails), findsOneWidget);
    await r.back();
    expect(r.at, startsWith('Budget'));
    await r.menu();
    await r.goTo('Delete');
    await r.ok();
    expect(find.textContaining('permanently deletes'), findsOneWidget);
    expect(r.at, 'Cancel');
    await r.ok();
    expect(r.client.writes, isEmpty);
    // OK in the menu does what OK on the folder does.
    await r.goTo('Holiday');
    await r.menu();
    await r.ok();
    expect(find.byType(KitTvMenuPanel), findsNothing);
    expect(r.pane.path, 'Holiday photos');
    await endTv(t);
  }, variant: tvPlatform);

  testWidgets('the whole name of a remote, on the start page and the rail', (
    t,
  ) async {
    for (final text in const [1.0, 2.0]) {
      final r = await TvRemote.start(
        t,
        layout: AppLayout.linux,
        text: text,
        screen: const Size(960, 3000),
        overrides: [remotesProvider.overrideWith((_) => kLongRemotes)],
      );
      expectWholeNames(t, where: 'at ${text * 100}%');
      r.expectFocus('with long names');
      await endTv(t);
    }
  }, variant: tvPlatform);
}

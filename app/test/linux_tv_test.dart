/// Linux Style on a television: its places, words and menus. What the form does
/// with a remote control is in `mac_tv_test` and `kit_tv_safety_test`.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/layout_kit/kit_tv_details.dart';
import 'package:airclone/src/ui/layout_kit/kit_tv_menu.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shell_harness.dart' show kDrive;
import 'support/tv_pages.dart';
import 'support/tv_remote.dart';
import 'support/whole_names.dart';

void main() {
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

  for (final layout in [AppLayout.linux, AppLayout.mac]) {
    for (final moved in [false, true]) {
      testWidgets('${layout.name}: remotes that come later take the focus from '
          '"Add a remote", ${moved ? 'not once a key was pressed' : 'at the '
                    'start'}', (t) async {
        final remotes = Completer<List<Remote>>();
        final r = await TvRemote.start(
          t,
          layout: layout,
          overrides: [remotesProvider.overrideWith((_) => remotes.future)],
        );
        expect(r.at, startsWith('Add'));
        final add = r.at;
        if (moved) {
          await r.press(LogicalKeyboardKey.arrowDown);
          await r.press(LogicalKeyboardKey.arrowUp);
          expect(r.at, add);
        }
        remotes.complete([kDrive]);
        await r.settle();
        expect(r.at, moved ? add : startsWith(kDrive.name));
        await endTv(t);
      }, variant: tvPlatform);
    }
  }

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

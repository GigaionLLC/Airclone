/// The whole macOS Style window at three widths, light and dark, in every view
/// and with everything that opens over it. The pictures go to
/// `build/explorer_shots/mac_window_*.png`, to compare with the measured values;
/// nothing may overflow in any of them.
library;

import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/mac/mac_sidebar_row.dart';
import 'package:airclone/src/ui/mac/mac_toolbar.dart';
import 'package:airclone/src/ui/mac/mac_transfers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_columns_rig.dart' show ColumnRig;
import 'support/mac_files.dart';
import 'support/mac_pictures.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadMacFonts();
  });

  for (final dark in [false, true]) {
    for (final size in const [
      Size(1280, 800),
      Size(1000, 700),
      Size(700, 600),
    ]) {
      final look = '${size.width.round()}_${dark ? 'dark' : 'light'}';
      testWidgets(
        'pictures, $look',
        (t) => withPictures(t, () async {
          final shell = await pumpMac(
            t,
            client: pictureClient(),
            textScale: 1,
            size: size,
            brightness: dark ? Brightness.dark : Brightness.light,
            overrides: [jobsControllerProvider.overrideWith(PictureJobs.new)],
          );
          final wide = size.width > 1200;
          final pane = shell.pane(0);
          Future<void> shot(String name) async {
            await picturesArrive(t);
            expect(t.takeException(), isNull, reason: name);
            await macShot(t, 'window_${look}_$name');
          }

          Future<void> menu(Finder of) async {
            await t.tapAt(
              t.getCenter(of),
              kind: PointerDeviceKind.mouse,
              buttons: kSecondaryButton,
            );
            await t.pumpAndSettle();
          }

          final pins = shell.container.read(bookmarksProvider.notifier);
          for (final p in ['Documents', 'Photos/2026']) {
            pins.add(
              Bookmark(name: 'work', type: 'drive', fs: 'work:', path: p),
            );
          }
          await pane.expandNode('Photos');
          await t.pumpAndSettle();
          await clickFile(t, 'Invoice 9.pdf');
          await shot('list');
          await clickFile(t, 'Budget 2026.xlsx', right: true);
          await shot('menu_item');
          await shell.press(LogicalKeyboardKey.escape);
          if (wide) {
            await t.tap(find.text('Name'), buttons: kSecondaryButton);
            await t.pumpAndSettle();
            await shot('menu_header');
            await shell.press(LogicalKeyboardKey.escape);
            final row = find.byWidgetPredicate(
              (w) => w is MacSidebarRow && w.label == 'box',
            );
            await menu(row);
            await shot('menu_place');
            await shell.press(LogicalKeyboardKey.escape);
          }
          await t.tap(find.byType(MacMoreButton));
          await t.pumpAndSettle();
          await t.tap(find.text('View').last);
          await t.pumpAndSettle();
          await shot('menu_more');
          await shell.press(LogicalKeyboardKey.escape);
          await shell.press(LogicalKeyboardKey.escape);
          shell.container.read(macTransfersOpenProvider.notifier).state = true;
          await t.pumpAndSettle();
          await shot('transfers');
          shell.container.read(macTransfersOpenProvider.notifier).state = false;
          await t.pumpAndSettle();
          if (size.width < 960) {
            AppCommands.navPane.call(shell.scope());
            await t.pumpAndSettle();
            await shot('drawer');
            await shell.press(LogicalKeyboardKey.escape);
          }

          await pane.goTo(kDrive, 'Photos/2026');
          AppCommands.viewIcons.call(shell.scope());
          await t.pumpAndSettle();
          pane.setSelection({'dune.jpg', 'harbor at dawn.jpg'});
          await shot('icons');
          AppCommands.viewOneLarge.call(shell.scope());
          await picturesArrive(t);
          pane.selectOnly('lake.jpg');
          await shot('gallery');

          AppCommands.viewColumns.call(shell.scope());
          await pane.goTo(kDrive, '');
          await picturesArrive(t);
          await shell.click('Photos', of: 'work');
          await shell.click('2026', of: 'Photos');
          await shot('columns_folder');
          await shell.click('garden.jpg', of: '2026');
          await shot('columns');
          shell.set(previewPaneVisibleProvider, true);
          await shot('columns_preview');
          await shell.press(LogicalKeyboardKey.space);
          await shot('quick_look');
          await shell.press(LogicalKeyboardKey.space);
          shell.set(previewPaneVisibleProvider, false);
          await picturesArrive(t);
          await shell.press(LogicalKeyboardKey.keyI, ctrl: true);
          await shot('info');
          await shell.press(LogicalKeyboardKey.escape);

          final tabs = shell.container.read(windowTabsProvider.notifier);
          tabs.openNew(remote: kBox);
          await t.pumpAndSettle();
          tabs.openNew();
          await t.pumpAndSettle();
          await shot('start_tabs');
          tabs.select(shell.container.read(windowTabsProvider).tabs.first.id);
          await t.pumpAndSettle();
          await pane.goTo(kDrive, '');
          AppCommands.viewFolders.call(shell.scope());
          pane.setFilter('a');
          pane.setSearchScope(SearchScope.subfolders);
          await t.pumpAndSettle();
          await shell.press(LogicalKeyboardKey.arrowDown);
          await shot('results');
          pane.closeSearch();
          await t.pumpAndSettle();
          AppCommands.splitView.call(shell.scope());
          await t.pumpAndSettle();
          await shell.pane(1).goTo(kBox, 'Photos');
          await t.pumpAndSettle();
          await shot('split');
        }),
        variant: shellPlatform,
      );
    }
  }

  for (final (name, dark, text) in [
    ('behind_light', false, 1.0),
    ('behind_dark', true, 1.0),
    ('large_light', false, 2.0),
  ]) {
    testWidgets(
      'pictures, $name',
      (t) => withPictures(t, () async {
        final shell = await pumpMac(
          t,
          client: pictureClient(),
          textScale: text,
          size: const Size(1100, 720),
          brightness: dark ? Brightness.dark : Brightness.light,
          prefs: {'mac_enter_hint_seen': false},
        );
        shell.set(previewPaneVisibleProvider, true);
        shell.pane(0).selectOnly('backup.zip');
        if (text == 1) {
          await t.binding.defaultBinaryMessenger.handlePlatformMessage(
            'flutter/lifecycle',
            const StringCodec().encodeMessage('AppLifecycleState.inactive'),
            (_) {},
          );
          addTearDown(
            () => t.binding.defaultBinaryMessenger.handlePlatformMessage(
              'flutter/lifecycle',
              const StringCodec().encodeMessage('AppLifecycleState.resumed'),
              (_) {},
            ),
          );
        }
        await picturesArrive(t);
        expect(t.takeException(), isNull);
        await macShot(t, 'window_$name');
      }),
      variant: shellPlatform,
    );
  }
}

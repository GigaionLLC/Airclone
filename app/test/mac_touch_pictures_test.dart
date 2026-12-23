/// Pictures of the phone and tablet forms, to look at. They go to
/// `build/explorer_shots`.
library;

import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/transfers_list.dart';
import 'package:airclone/src/ui/mac/mac_touch_select.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_pictures.dart';
import 'support/mac_rig.dart';
import 'support/mac_touch_rig.dart';
import 'support/shell_harness.dart';

void main() {
  setUpAll(loadMacFonts);

  for (final (name, size) in [
    ('phone', kPhone),
    ('phone_low', kPhoneLow),
    ('phone_tall', kPhoneTall),
    ('tablet', kTablet),
    ('tablet_low', kTabletLow),
  ]) {
    for (final brightness in Brightness.values) {
      for (final text in [1.0, 2.0]) {
        final id = '${name}_${brightness.name}_${(text * 100).round()}';
        testWidgets('pictures $id', (t) async {
          await withPictures(t, () async {
            final shell = await pumpMacTouch(
              t,
              size: size,
              brightness: brightness,
              textScale: text,
              open: null,
              client: pictureClient(),
              prefs: {'recents_enabled': true},
              overrides: [jobsControllerProvider.overrideWith(PictureJobs.new)],
            );
            Future<void> shot(String what) async {
              await picturesArrive(t);
              final wrong = t.takeException();
              expect(
                wrong,
                isNull,
                reason: wrong is FlutterError
                    ? wrong.toStringDeep()
                    : '$id $what',
              );
              await macShot(t, 'touch_${id}_$what');
            }

            shell.container
                .read(bookmarksProvider.notifier)
                .add(
                  const Bookmark(
                    name: 'work',
                    type: 'drive',
                    fs: 'work:',
                    path: 'Projects/site',
                  ),
                );
            await t.pumpAndSettle();
            await shot('1_start');
            final pane = shell.pane(0);
            await pane.goTo(kDrive, '');
            pane.setViewMode(ViewMode.list);
            await shot('2_list');
            await shell.hold(
              size.height < 400 || text > 1 ? 'Documents' : 'Budget 2026.xlsx',
            );
            await shot('3_menu');
            // Not a tap beside it: with large text it can fill the screen.
            await t.binding.handlePopRoute();
            await t.pumpAndSettle();
            shell.container.read(macSelectingProvider(0).notifier).start();
            await t.pumpAndSettle();
            await shell.tapFile('Music');
            await shell.tapFile('Documents');
            await shot('4_select');
            macStopPicking(shell.scope().ref, 0);
            await pane.goTo(kDrive, 'Photos/2026');
            pane.setViewMode(ViewMode.grid);
            await shot('5_icons');
            if (size.shortestSide < 600) {
              await t.tap(find.bySemanticsLabel('More').first);
              await shot('7_more');
              await t.binding.handlePopRoute();
              await t.pumpAndSettle();
            } else {
              await pane.goTo(kDrive, '');
              pane.setViewMode(ViewMode.columns);
              pane.clickInColumns('Photos');
              await t.pumpAndSettle();
              pane.clickInColumns('Photos/2026');
              await shot('7_columns');
            }
            shell.container.read(transfersListProvider.notifier).open();
            await shot('6_transfers');
            // Pictures that are still on their way.
            await t.pumpWidget(const SizedBox());
            await t.pump(const Duration(seconds: 30));
          });
        }, variant: shellPlatform);
      }
    }
  }
}

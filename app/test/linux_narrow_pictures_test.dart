/// The narrow form of the Linux Style layout, on phones, tablets and in small
/// windows, in the states one meets there. Nothing may be cut off or lie under the
/// bars of the system in any of them. With `--dart-define=shots=true` it leaves a
/// picture of each in `build/explorer_shots/linux_narrow_*.png`.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/transfers_list.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/layout_kit/transfers_open.dart';
import 'package:airclone/src/ui/linux/linux_button.dart';
import 'package:airclone/src/ui/linux/linux_jobs_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';
import 'support/whole_names.dart' show kLongNames, kLongRemotes;

const _shots = bool.fromEnvironment('shots');

class _Jobs extends JobsController {
  @override
  List<Job> build() => const [];
}

final _photos = Remote(
  name: 'photos-drive',
  type: 'drive',
  fs: 'photos-drive:',
  sharesGoogleSignIn: true,
);

/// What the system keeps for itself at the edges.
const _bars = FakeViewPadding(top: 24, bottom: 20);
const _notch = FakeViewPadding(left: 36, right: 24, bottom: 16);

const _forms = [
  ('phone', DeviceForm.phone, Size(360, 800), _bars),
  ('phone_small', DeviceForm.phone, Size(320, 568), FakeViewPadding.zero),
  ('phone_side', DeviceForm.phone, Size(800, 360), _notch),
  ('phone_side_small', DeviceForm.phone, Size(568, 320), FakeViewPadding.zero),
  ('window', DeviceForm.desktop, Size(400, 800), FakeViewPadding.zero),
  ('window_least', DeviceForm.desktop, Size(360, 294), FakeViewPadding.zero),
  ('tablet', DeviceForm.tablet, Size(768, 1024), _bars),
  ('tablet_side', DeviceForm.tablet, Size(1024, 768), _bars),
  ('tablet_part', DeviceForm.tablet, Size(507, 768), _bars),
];

void main() {
  if (_shots) setUpAll(loadLinuxFonts);

  for (final (name, device, size, bars) in _forms) {
    for (final (look, b, scale, direction) in [
      ('light', Brightness.light, 1.0, TextDirection.ltr),
      ('dark', Brightness.dark, 1.0, TextDirection.ltr),
      ('light_200', Brightness.light, 2.0, TextDirection.ltr),
      ('dark_200', Brightness.dark, 2.0, TextDirection.ltr),
      ('rtl', Brightness.light, 1.0, TextDirection.rtl),
    ]) {
      testWidgets('$name, $look', (t) async {
        final shell = await pumpLinux(
          t,
          size: size,
          device: device,
          brightness: b,
          open: null,
          client: linuxSample(),
          textScale: _shots ? scale : scale / 2,
          direction: direction,
          overrides: [
            jobsControllerProvider.overrideWith(_Jobs.new),
            remotesProvider.overrideWith((_) => [_photos, ...kLongRemotes]),
          ],
        );
        t.view
          ..viewPadding = bars
          ..padding = bars;
        await t.pumpAndSettle();
        final safe = Rect.fromLTRB(
          bars.left,
          bars.top,
          size.width - bars.right,
          size.height - bars.bottom,
        ).inflate(.1);
        Future<void> shot(String what) async {
          // Not until it is quiet: a bar without an end never is.
          for (var i = 0; i < 5; i++) {
            await t.pump(const Duration(milliseconds: 200));
          }
          final wrong = t.takeException();
          expect(
            wrong is FlutterError ? wrong.toStringDeep() : wrong,
            isNull,
            reason: what,
          );
          for (final e in find.byType(LinuxButton).hitTestable().evaluate()) {
            final box = e.renderObject! as RenderBox;
            final at = box.localToGlobal(Offset.zero) & box.size;
            expect(
              safe.expandToInclude(at),
              safe,
              reason: '$what: ${(e.widget as LinuxButton).label} at $at',
            );
          }
          if (_shots) await linuxShot(t, 'narrow_${name}_${what}_$look');
        }

        final finger = device != DeviceForm.desktop;
        await shot('places');
        await shell.pane(0).goTo(_photos, '');
        await shell.pane(0).goTo(kLongRemotes[1], '');
        await shot('top');
        await shell.pane(0).navigateTo('Projects');
        shell.pane(0).clearSelection();
        await shot('list');
        MoreCommands.folderMenu.call(shell.scope());
        await shot('menu');
        await t.binding.handlePopRoute();
        await shot('menu_gone');
        AppCommands.viewIcons.call(shell.scope());
        await shot('grid');
        shell.pane(0).setSelection({'Notes.txt', 'Photo 1.jpg'});
        await shot('picked');
        if (finger) {
          await t.tap(find.byKey(const ValueKey('picked more')));
          await shot('more');
          await t.binding.handlePopRoute();
          await shot('more_gone');
          shell.pane(0).clearSelection();
          AppCommands.viewFolders.call(shell.scope());
          await t.pumpAndSettle();
          shell.pane(0).selectOnly('Photo 1.jpg');
          await shot('picked_list');
        }
        shell.pane(0).selectOnly('Photo 1.jpg');
        await t.pump();
        AppCommands.getInfo.call(shell.scope());
        await shot('properties');
        await t.binding.handlePopRoute();
        await shot('properties_gone');
        AppCommands.rename.call(shell.scope());
        await shot('rename');
        await t.binding.handlePopRoute();
        await shot('rename_gone');
        AppCommands.delete.call(shell.scope());
        await shot('question');
        // Nothing has a bin here.
        expect(find.textContaining('permanently'), findsWidgets);
        await t.binding.handlePopRoute();
        shell.pane(0).clearSelection();
        final jobs = shell.container.read(jobsControllerProvider.notifier);
        for (final f in ['Film.mp4', 'Song.mp3']) {
          final job = jobs.add(
            type: JobType.copy,
            source: '${kLongNames[1]}:Projects/$f',
            dest: '${kLongNames[2]}:$f',
          );
          jobs.update(job.id, bytes: 9 << 20, total: 24 << 20, speedBps: 2e6);
        }
        await shot('transfers');
        // It opened by itself, unless that would leave none of the files.
        final large = scale > 1 && _shots;
        expect(
          find.byType(KitOpenTransfersSwitch),
          large && size.height < 436 ? findsNothing : findsOneWidget,
        );
        shell.container.read(transfersListProvider.notifier).close();
        await t.pump();
        if (find.byType(LinuxJobsButton).evaluate().isNotEmpty) {
          await t.tap(find.byType(LinuxJobsButton));
          await shot('jobs');
          await t.binding.handlePopRoute();
          await shot('jobs_gone');
        }
        if (size.width < 700 || device == DeviceForm.phone) {
          await shell.press(LogicalKeyboardKey.f9);
          await shot('sidebar');
          await t.binding.handlePopRoute();
          await shot('sidebar_gone');
        }
        shell.container.read(windowTabsProvider.notifier)
          ..openNew(remote: _photos)
          ..openNew(remote: kLongRemotes[2], path: 'Projects/Budget');
        await shot('tabs_open');
        MoreCommands.tabOverview.call(shell.scope());
        await shot('tabs');
        await t.binding.handlePopRoute();
        await shot('tabs_gone');
        AppCommands.search.call(shell.scope());
        await shot('search');
        await shell.pane(0).goTo(_photos, 'Projects');
        await shot('notice');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 7));
      }, variant: shellPlatform);
    }
  }
}

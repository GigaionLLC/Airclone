/// The narrow form of the Linux Style layout, on phones, tablets and in small
/// windows, in the states one meets there. Nothing may be cut off in any of
/// them. With `--dart-define=shots=true` it leaves a picture of each in
/// `build/explorer_shots/linux_narrow_*.png`.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/linux/linux_jobs_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

const _shots = bool.fromEnvironment('shots');
const _mb = 1024 * 1024;

class _Jobs extends JobsController {
  @override
  List<Job> build() => const [
    Job(
      id: 1,
      type: JobType.copy,
      source: 'work:Projects/Film.mp4',
      dest: 'box:Backup/Film.mp4',
      status: JobStatus.running,
      bytes: 30 * _mb,
      total: 80 * _mb,
      speedBps: 2.0 * _mb,
      jobid: 100,
      rcMethod: 'operations/copyfile',
      rcParams: {},
    ),
  ];
}

const _forms = [
  ('phone', DeviceForm.phone, Size(390, 844)),
  ('phone_small', DeviceForm.phone, Size(320, 568)),
  ('phone_side', DeviceForm.phone, Size(844, 390)),
  ('phone_side_small', DeviceForm.phone, Size(568, 320)),
  ('window', DeviceForm.desktop, Size(400, 800)),
  ('window_least', DeviceForm.desktop, Size(360, 294)),
  ('tablet', DeviceForm.tablet, Size(768, 1024)),
  ('tablet_side', DeviceForm.tablet, Size(1024, 768)),
  ('tablet_part', DeviceForm.tablet, Size(507, 768)),
];

void main() {
  if (_shots) setUpAll(loadLinuxFonts);

  for (final (name, device, size) in _forms) {
    for (final (look, b, scale) in [
      ('light', Brightness.light, 1.0),
      ('dark', Brightness.dark, 1.0),
      ('large', Brightness.light, 2.0),
    ]) {
      testWidgets('$name, $look', (t) async {
        final shell = await pumpLinux(
          t,
          size: size,
          device: device,
          brightness: b,
          client: linuxSample(),
          textScale: _shots ? scale : scale / 2,
          overrides: [jobsControllerProvider.overrideWith(_Jobs.new)],
        );
        Future<void> shot(String what) async {
          // Not until it is quiet: a bar without an end never is.
          await t.pump(const Duration(milliseconds: 400));
          await t.pump(const Duration(milliseconds: 400));
          final wrong = t.takeException();
          expect(
            wrong is FlutterError ? wrong.toStringDeep() : wrong,
            isNull,
            reason: what,
          );
          if (_shots) await linuxShot(t, 'narrow_${name}_${what}_$look');
        }

        final finger = device != DeviceForm.desktop;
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
        }
        shell.pane(0).selectOnly('Photo 1.jpg');
        await t.pump();
        AppCommands.getInfo.call(shell.scope());
        await shot('properties');
        await t.binding.handlePopRoute();
        await shot('properties_gone');
        shell.pane(0).clearSelection();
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
          ..openNew(remote: kBox)
          ..openNew(remote: kDrive, path: 'Projects/Budget');
        await shot('tabs_open');
        MoreCommands.tabOverview.call(shell.scope());
        await shot('tabs');
        await t.binding.handlePopRoute();
        await shot('tabs_gone');
        AppCommands.search.call(shell.scope());
        await shot('search');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      }, variant: shellPlatform);
    }
  }
}

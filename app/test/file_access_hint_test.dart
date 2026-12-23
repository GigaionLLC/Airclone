/// Without "All files access" Android lists the folders of a device but leaves
/// out most of the files in them. Every layout says so where that shows.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/android_native.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/ui/engine_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_touch_rig.dart' show FakeDevice;
import 'support/shell_harness.dart';
import 'support/tv_remote.dart';

const _storage = Remote(
  name: 'Internal storage',
  type: 'local',
  fs: '/storage/emulated/0/',
  isLocal: true,
);

final _denied = StateProvider<bool>((_) => true);

void main() {
  for (final layout in [AppLayout.explorer, AppLayout.mac, AppLayout.linux]) {
    testWidgets('${layout.name}, television', (t) async {
      final r = await TvRemote.start(
        t,
        layout: layout,
        overrides: [
          needsFileAccessProvider.overrideWith((ref) => ref.watch(_denied)),
        ],
      );
      final hint = find.byType(StorageAccessBanner);
      expect(hint, findsOneWidget, reason: 'the start page');
      await r.container.read(paneProvider(0).notifier).open(_storage);
      await r.settle();
      expect(hint, findsOneWidget, reason: 'a folder of the device');
      // The files come first, and Up from them reaches it.
      final first = r.at;
      await r.up();
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<StorageAccessBanner>(),
        isNotNull,
        reason: 'on ${r.at}',
      );
      await r.down();
      expect(r.at, first);
      r.container.read(_denied.notifier).state = false;
      await r.settle();
      expect(hint, findsNothing);
      expect(r.at, first);
      await endTv(t);
    }, variant: tvPlatform);
  }

  for (final layout in ['explorer', 'mac', 'linux']) {
    for (final (form, size) in const [
      (DeviceForm.phone, Size(400, 850)),
      (DeviceForm.tablet, Size(1280, 800)),
      (DeviceForm.tablet, Size(800, 1280)),
    ]) {
      testWidgets('$layout, ${form.name} ${size.width.round()} wide', (
        t,
      ) async {
        final shell = await pumpShell(
          t,
          size: size,
          open: null,
          prefs: {
            'show_experimental_layouts': true,
            'layout_${form.name}': layout,
          },
          overrides: [
            deviceFormProvider.overrideWith(() => FakeDevice(form)),
            needsFileAccessProvider.overrideWith((ref) => ref.watch(_denied)),
          ],
        );
        final hint = find.byType(StorageAccessBanner);
        expect(hint, findsOneWidget, reason: 'the start page');
        await shell.pane(0).open(_storage);
        await t.pumpAndSettle();
        expect(hint, findsOneWidget, reason: 'a folder of the device');
        expect(t.getSize(hint).height, greaterThanOrEqualTo(48));
        await shell.pane(0).open(kDrive);
        await t.pumpAndSettle();
        expect(hint, findsNothing, reason: 'a remote');

        // Allowed: the folder is read again, now with its files.
        await shell.pane(0).open(_storage);
        await t.pumpAndSettle();
        shell.client.calls.clear();
        shell.set(_denied, false);
        await t.pumpAndSettle();
        expect(hint, findsNothing);
        expect(
          shell.client.calls.map((c) => c.$1),
          contains('operations/list'),
        );
        expect(t.takeException(), isNull);
      }, variant: shellPlatform);
    }
  }
}

/// The whole app while a stick is plugged in and pulled out. Windows only: it
/// has disks with letters nowhere else.
@TestOn('windows')
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_info.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/windows_disks.dart';
import 'package:airclone/src/state/windows_task_scheduler.dart';
import 'package:airclone/src/ui/app.dart';
import 'package:airclone/src/ui/destination_picker.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_shot.dart' show leaveDropTargetsUnanswered;
import 'support/shell_harness.dart' show ShellClient, kDrive, shellPlatform;

/// The roots of disks answer as [there] says; everything else is real.
final class _Disks extends IOOverrides {
  final there = <String>{'C:/'};

  /// How often a root was asked in the way that makes the window wait.
  int waited = 0;

  @override
  Directory createDirectory(String path) => RegExp(r'^[A-Z]:/$').hasMatch(path)
      ? _Root(this, path)
      : super.createDirectory(path);
}

class _Root implements Directory {
  _Root(this.disks, this.path);
  final _Disks disks;
  @override
  final String path;

  @override
  bool existsSync() {
    disks.waited++;
    return disks.there.contains(path);
  }

  @override
  Future<bool> exists() async => disks.there.contains(path);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: ShellClient());

  @override
  Future<void> bootstrap() async {}
}

class _NoLocations extends UserLocations {
  @override
  List<LocalLocation> build() => const [];
}

void main() {
  for (final layout in AppLayout.values) {
    testWidgets('a stick shows up and goes (${layout.name})', (t) async {
      final disks = _Disks();
      final before = IOOverrides.current;
      IOOverrides.global = disks;
      addTearDown(() => IOOverrides.global = before);
      leaveDropTargetsUnanswered();
      SharedPreferences.setMockInitialValues({
        'show_experimental_layouts': true,
        'mac_enter_hint_seen': true,
      });
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = .5;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            engineControllerProvider.overrideWith(_Engine.new),
            remotesProvider.overrideWith((_) => const <Remote>[kDrive]),
            diskVolumeProvider.overrideWithValue(
              (_) async => (serial: 1, removable: false),
            ),
            userLocationsProvider.overrideWith(_NoLocations.new),
            appVersionProvider.overrideWith((_) => '9.9.9'),
            windowsTaskSchedulerProvider.overrideWithValue(
              WindowsTaskScheduler(
                runner: (_, _) async => ProcessResult(0, 1, '', ''),
              ),
            ),
            layoutPreferencesProvider.overrideWithValue(
              await loadLayoutPreferences(),
            ),
          ],
          child: const AircloneApp(),
        ),
      );
      final home = find.byType(HomeScreen);
      await ProviderScope.containerOf(
        t.element(home),
      ).read(savedLayoutsProvider.notifier).set(DeviceForm.desktop, layout);
      Future<void> settle() async {
        for (var i = 0; i < 30; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      final stick = find.textContaining('(E:)');
      await settle();
      expect(find.textContaining('(C:)'), findsWidgets);
      expect(stick, findsNothing);

      disks.there.add('E:/');
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await settle();
      expect(stick, findsWidgets, reason: 'the side bar and the start page');

      showDestinationPicker(t.element(home));
      await settle();
      final picker = find.descendant(of: find.byType(Dialog), matching: stick);
      expect(picker, findsOneWidget);
      disks.there.remove('E:/');
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await settle();
      expect(picker, findsNothing);
      expect(stick, findsNothing);
      expect(disks.waited, 0, reason: 'the window never waits for a disk');
    }, variant: shellPlatform);
  }
}

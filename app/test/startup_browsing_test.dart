import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/engine_gate.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/linux/linux_shell.dart';
import 'package:airclone/src/ui/linux/linux_places_page.dart';
import 'package:airclone/src/ui/mac/mac_shell.dart';
import 'package:airclone/src/ui/mac/mac_start_page.dart';
import 'package:airclone/src/ui/mobile_home.dart';
import 'package:airclone/src/ui/shell/classic_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

class _StartingEngine extends EngineController {
  @override
  EngineUi build() => const EngineUi(phase: EnginePhase.locating);

  @override
  Future<void> bootstrap() async {}

  void phase(EnginePhase phase, {ShellClient? client}) {
    state = EngineUi(phase: phase, client: client);
  }
}

class _Form extends DeviceFormController {
  _Form(this.form);
  final DeviceForm form;

  @override
  DeviceForm build() => form;
}

void main() {
  for (final (layout, form, size, shell) in [
    ('airclone', DeviceForm.desktop, const Size(1280, 800), ClassicShell),
    ('explorer', DeviceForm.desktop, const Size(1280, 800), ExplorerShell),
    ('mac', DeviceForm.desktop, const Size(1280, 800), MacShell),
    ('linux', DeviceForm.desktop, const Size(1280, 800), LinuxShell),
    ('airclone', DeviceForm.phone, const Size(390, 800), MobileHomeScreen),
    ('explorer', DeviceForm.tablet, const Size(1024, 800), ExplorerShell),
    ('explorer', DeviceForm.tv, const Size(960, 540), ExplorerShell),
  ]) {
    testWidgets('$layout on $form browses locally before rclone', (
      tester,
    ) async {
      final temp = Directory.systemTemp.createTempSync('airclone-local-start-');
      addTearDown(() => temp.deleteSync(recursive: true));
      File('${temp.path}/early.txt').writeAsStringSync('sample');
      final local = Remote(
        name: 'Local sample',
        type: 'local',
        fs: temp.path.replaceAll('\\', '/'),
        isLocal: true,
      );
      final engine = _StartingEngine();
      final client = ShellClient()
        ..folders = {
          '': [
            {'Name': 'early.txt', 'Path': 'early.txt', 'IsDir': false},
          ],
        };
      await pumpApp(
        tester,
        size: size,
        prefs: {
          'layout_${form.name}': layout,
          'show_experimental_layouts': true,
          'look_intro_seen': 1000000,
        },
        overrides: [
          engineControllerProvider.overrideWith(() => engine),
          deviceFormProvider.overrideWith(() => _Form(form)),
          remotesProvider.overrideWith((_) => const []),
        ],
      );
      if (layout == 'mac') expect(find.byType(MacStartPage), findsOneWidget);
      if (layout == 'linux') {
        expect(find.byType(LinuxPlacesPage), findsOneWidget);
      }
      await tester.pump();
      await tester.pump();
      expect(find.byType(shell), findsOneWidget);
      expect(find.byType(EngineGate), findsNothing);

      final home = tester.state<ConsumerState<HomeScreen>>(
        find.byType(HomeScreen),
      );
      final ref = home.ref;
      final pane = ref.read(browserAProvider.notifier);
      await tester.runAsync(() => pane.open(local));
      await tester.pump();
      expect(ref.read(browserAProvider).entries.single.name, 'early.txt');
      pane.selectOnly('early.txt');
      await tester.pump();
      expect(
        selectionGroups(
          ref.read(browserAProvider),
        ).expand((group) => group.files).map((entry) => entry.name),
        ['early.txt'],
      );
      final context = home.context;
      final scope = CommandScope(context, ref, pane: 0);
      for (final command in [
        AppCommands.copy,
        AppCommands.delete,
        AppCommands.rename,
      ]) {
        expect(command.blocked(scope), isNotNull);
        await command.call(scope);
      }
      expect(client.writes, isEmpty);
      expect(File('${temp.path}/early.txt').readAsStringSync(), 'sample');

      final tab = pane.currentTab;
      engine.phase(EnginePhase.ready, client: client);
      await tester.pump();
      await tester.pump();
      expect(
        selectionGroups(
          ref.read(browserAProvider),
        ).expand((group) => group.files).map((entry) => entry.name),
        ['early.txt'],
      );
      expect(pane.currentTab, tab);
      expect(client.sent('operations/list'), isNotEmpty);
      expect(find.byType(EngineGate), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('classic starts in its saved local folder before rclone', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('airclone-start-saved-');
    addTearDown(() => temp.deleteSync(recursive: true));
    File('${temp.path}/saved.txt').writeAsStringSync('local startup');
    final saved = jsonEncode({
      'current': 0,
      'tabs': [
        {
          'a': {
            'name': 'Saved',
            'type': 'local',
            'fs': temp.path.replaceAll('\\', '/'),
            'isLocal': true,
            'path': '',
          },
        },
      ],
    });
    await pumpApp(
      tester,
      prefs: {
        'look_intro_seen': 1000000,
        'restore_tabs': true,
        'classic_start_folder_v1': saved,
      },
      overrides: [engineControllerProvider.overrideWith(_StartingEngine.new)],
    );
    final home = tester.state<ConsumerState<HomeScreen>>(
      find.byType(HomeScreen),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump();
      if (home.ref.read(browserAProvider).entries.isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(home.ref.read(browserAProvider).entries.single.name, 'saved.txt');
    expect(find.byType(EngineGate), findsNothing);
  });

  testWidgets(
    'slow start uses a status line and actionable phases keep the gate',
    (tester) async {
      final engine = _StartingEngine();
      await pumpApp(
        tester,
        prefs: const {'look_intro_seen': 1000000},
        overrides: [engineControllerProvider.overrideWith(() => engine)],
      );
      expect(find.byType(EngineGate), findsNothing);
      expect(find.text('Still starting the engine…'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(EngineGate), findsNothing);
      expect(find.text('Still starting the engine…'), findsOneWidget);
      for (final (phase, title) in [
        (EnginePhase.needsPassword, 'Unlock your config'),
        (EnginePhase.notInstalled, 'Set up the rclone engine'),
        (EnginePhase.error, 'Engine error'),
      ]) {
        engine.phase(phase);
        await tester.pump();
        expect(find.byType(EngineGate), findsOneWidget);
        expect(find.text(title), findsOneWidget);
        expect(find.text('Still starting the engine…'), findsNothing);
      }
    },
  );
}

/// The menus and the small windows of the Linux Style layout in light and dark.
/// With `--dart-define=shots=true` it leaves pictures of them in
/// `build/explorer_shots/`.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/linux/linux_captions_dialog.dart';
import 'package:airclone/src/ui/linux/linux_columns_dialog.dart';
import 'package:airclone/src/ui/linux/linux_menus.dart';
import 'package:airclone/src/ui/linux/linux_pattern_dialog.dart';
import 'package:airclone/src/ui/linux/linux_preview.dart';
import 'package:airclone/src/ui/linux/linux_properties.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_look_client.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

const _shots = bool.fromEnvironment('shots');

void main() {
  if (_shots) setUpAll(loadLinuxFonts);
  for (final look in Brightness.values) {
    testWidgets('all of them, ${look.name}', (t) async {
      final client = LookClient()
        ..features = {'PublicLink': true, 'CleanUp': true}
        ..kept = {'btime': '2026-02-01T12:00:00Z', 'mode': '100644'};
      final shell = await pumpLinux(
        t,
        brightness: look,
        textScale: _shots ? 1 : 0.5,
        client: client,
      );
      Future<void> shot(String name, void Function() open) async {
        open();
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: name);
        if (_shots) await linuxShot(t, '${look.name}_$name');
        await shell.press(LogicalKeyboardKey.escape);
      }

      void menu(LinuxMenu which, {bool background = false}) {
        final s = shell.scope(background: background);
        unawaited(
          showLinuxMenu(s.context, which, s, at: const Offset(560, 120)),
        );
      }

      shell.pane(0).selectOnly('a.txt');
      await t.pumpAndSettle();
      await shot('menu_file', () => menu(LinuxMenu.item));
      await shot('menu_empty', () => menu(LinuxMenu.empty, background: true));
      await shot('menu_folder', () => showLinuxFolderMenu(shell.scope()));
      await shot('menu_view', () => menu(LinuxMenu.view));
      await shot('properties', () => showLinuxProperties(shell.scope()));
      await shot('preview', () => showLinuxPreview(shell.scope()));
      shell.pane(0).selectOnly('Photos');
      await t.pumpAndSettle();
      await shot('menu_item_folder', () => menu(LinuxMenu.item));
      await shot('properties_folder', () => showLinuxProperties(shell.scope()));
      await shot('preview_folder', () => showLinuxPreview(shell.scope()));
      await shot(
        'properties_place',
        () => showLinuxProperties(
          shell.scope(place: const CommandPlace(PlaceKind.cloud, kBox)),
        ),
      );
      shell.pane(0).selectAll();
      await t.pumpAndSettle();
      await shot('properties_many', () => showLinuxProperties(shell.scope()));
      await shot('columns', () => showLinuxColumns(shell.scope()));
      await shot('pattern', () => showLinuxPattern(shell.scope()));
      shell.pane(0).setViewMode(ViewMode.grid);
      await t.pumpAndSettle();
      await shot('captions', () => showLinuxCaptions(shell.scope()));
    }, variant: shellPlatform);
  }
}

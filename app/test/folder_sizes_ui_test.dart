import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/folder_sizes.dart';
import 'package:airclone/src/ui/column_header.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/folder_size_cell.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_shot.dart';
import 'support/shell_harness.dart';

class _Form extends DeviceFormController {
  _Form(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

class _Engine extends ShellClient {
  Completer<void>? hold;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? args,
  ]) async {
    if (method == 'operations/size') {
      calls.add((method, args!));
      await hold?.future;
      return {'count': 2, 'bytes': 8192, 'sizeless': 0};
    }
    return super.rpc(method, args);
  }
}

Future<void> _picture(WidgetTester t, Size size, String name) async {
  final folder = Platform.environment['AIRCLONE_UNDO_PICTURES'];
  if (folder == null) return;
  await t.runAsync(() async {
    final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & size);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  const photos = (remote: kDrive, path: 'Photos');
  const parent = (remote: kDrive, path: '');
  for (final (layout, skin) in const [
    (AppLayout.airclone, Skin.airclone),
    (AppLayout.explorer, Skin.windows),
    (AppLayout.mac, Skin.macos),
    (AppLayout.linux, Skin.gnome),
  ]) {
    for (final (form, size) in const [
      (DeviceForm.desktop, Size(1280, 800)),
      (DeviceForm.phone, Size(390, 840)),
      (DeviceForm.tablet, Size(1024, 768)),
      (DeviceForm.tv, Size(1280, 720)),
    ]) {
      testWidgets('${layout.name} ${form.name} shows a requested size', (
        t,
      ) async {
        final shots = Platform.environment.containsKey(
          'AIRCLONE_UNDO_PICTURES',
        );
        if (shots) await loadExplorerFonts();
        final client = _Engine();
        final prefs = {
          'show_experimental_layouts': true,
          'mac_enter_hint_seen': true,
          'layout_${form.name}': layout.name,
        };
        SharedPreferences.setMockInitialValues(prefs);
        final shell = await pumpShell(
          t,
          skin: skin,
          size: size,
          prefs: prefs,
          client: client,
          textScale: shots ? 1 : 0.5,
          overrides: [
            layoutPreferencesProvider.overrideWithValue(
              await loadLayoutPreferences(),
            ),
            deviceFormProvider.overrideWith(() => _Form(form)),
          ],
        );
        final home = t.element(find.byType(HomeScreen));
        final scope = CommandScope(
          home,
          home as WidgetRef,
          pane: 0,
          background: true,
        );
        if (layout == AppLayout.explorer) AppCommands.viewDetails.call(scope);
        shell.pane(0).setViewMode(ViewMode.list);
        await t.pumpAndSettle();
        expect(client.sent('operations/size'), isEmpty);
        expect(shownFolders(shell.state(0)), [photos]);
        final sizes = shell.container.read(folderSizesProvider.notifier);
        await sizes.calculateAll(parent, [photos]);
        await t.pumpAndSettle();
        expect(client.sent('operations/size'), hasLength(1));
        expect(shell.container.read(folderSizesProvider)[photos]?.bytes, 8192);
        expect(find.byType(FolderSizeCell), findsWidgets);
        expect(find.text('8.0 KB'), findsWidgets);
        await _picture(t, size, 'sizes-${layout.name}-${form.name}');
      }, variant: shellPlatform);
    }
  }

  testWidgets('bulk counts stop and never publish a result after a refresh', (
    t,
  ) async {
    final client = _Engine()..hold = Completer<void>();
    final shell = await pumpShell(t, client: client);
    final sizes = shell.container.read(folderSizesProvider.notifier);
    final done = sizes.calculateAll(parent, [
      photos,
      (remote: kDrive, path: 'Old'),
    ]);
    await t.pump();
    expect(client.sent('operations/size'), hasLength(1));
    sizes.invalidate(kDrive.fs, 'Photos');
    client.hold!.complete();
    await done;
    expect(client.sent('operations/size'), hasLength(1));
    expect(shell.container.read(folderSizesProvider)[photos], isNull);
  }, variant: shellPlatform);

  testWidgets('size order changes on sort, not as sizes arrive', (t) async {
    final client = _Engine();
    client.folders = {
      '': [
        {'Name': 'Alpha', 'Path': 'Alpha', 'IsDir': true},
        {'Name': 'Photos', 'Path': 'Photos', 'IsDir': true},
      ],
    };
    final shell = await pumpShell(t, client: client);
    final pane = shell.pane(0);
    pane.setSort(SortKey.size, ascending: true);
    final sizes = shell.container.read(folderSizesProvider.notifier);
    await sizes.calculateAll(parent, [photos]);
    await t.pumpAndSettle();
    expect(shell.state(0).entries.map((f) => f.name), ['Alpha', 'Photos']);
    pane.setSort(SortKey.size, ascending: true);
    expect(shell.state(0).entries.map((f) => f.name), ['Photos', 'Alpha']);
  }, variant: shellPlatform);
}

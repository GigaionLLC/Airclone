import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/file_undo.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/context_menu.dart';
import 'package:airclone/src/ui/explorer/explorer_menu_commands.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/linux/linux_menus.dart';
import 'package:airclone/src/ui/mac/mac_menus.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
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

final _action = UndoAction(
  rename: true,
  items: [
    UndoItem(
      (remote: kDrive, path: 'draft.txt'),
      (remote: kDrive, path: 'alpha.txt'),
      UndoRecord(
        RcloneFile(
          name: 'alpha.txt',
          path: 'alpha.txt',
          isDir: false,
          size: 2048,
        ),
      ),
    ),
  ],
);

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
  const label = 'Undo rename of "alpha.txt"';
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
      testWidgets('${layout.name} ${form.name} offers undo', (t) async {
        final shots = Platform.environment.containsKey(
          'AIRCLONE_UNDO_PICTURES',
        );
        if (shots) await loadExplorerFonts();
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
          textScale: shots ? 1 : 0.5,
          overrides: [
            layoutPreferencesProvider.overrideWithValue(
              await loadLayoutPreferences(),
            ),
            deviceFormProvider.overrideWith(() => _Form(form)),
          ],
        );
        final home = t.element(find.byType(HomeScreen));
        final ref = home as WidgetRef;
        final scope = CommandScope(home, ref, pane: 0, background: true);
        expect(AppCommands.undo.applies(scope), isFalse);
        final history = shell.container.read(undoHistoryProvider.notifier);
        history.remember(_action, history.generation);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.pump(const Duration(milliseconds: 350));
        expect(AppCommands.undo.label(scope), label);
        expect(AppCommands.undo.applies(scope), isTrue);
        expect(scope.spec.keys.wordsOf('undo').join(' '), contains('Z'));

        if (form == DeviceForm.desktop) {
          const at = Offset(700, 340);
          switch (layout) {
            case AppLayout.airclone:
              unawaited(
                showEmptyContextMenu(
                  home,
                  at,
                  canPaste: false,
                  undoLabel: label,
                ),
              );
            case AppLayout.explorer:
              unawaited(showExplorerFolderMenu(home, ref, pane: 0, at: at));
            case AppLayout.mac:
              unawaited(showMacMenu(home, MacMenu.folder, scope, at: at));
            case AppLayout.linux:
              unawaited(showLinuxMenu(home, LinuxMenu.empty, scope, at: at));
          }
          await t.pumpAndSettle();
          expect(find.text(label), findsOneWidget);
        } else if (form == DeviceForm.tv) {
          // A remote cannot reach a button in a message, so it says where to go.
          final own = layout == AppLayout.airclone;
          expect(find.byType(SnackBarAction), findsNothing);
          expect(
            find.textContaining(
              'Undo is in the ${own ? 'Tools or More' : 'More'} menu.',
            ),
            findsOneWidget,
          );
          await t.tap(find.text(own ? 'Tools' : 'More').first);
          await t.pumpAndSettle();
          expect(find.text(label), findsOneWidget);
        } else {
          expect(find.widgetWithText(SnackBarAction, 'Undo'), findsOneWidget);
        }
        await _picture(t, size, 'undo-${layout.name}-${form.name}');
      }, variant: shellPlatform);
    }
  }
}

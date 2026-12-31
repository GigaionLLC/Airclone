/// The Delete key, Ctrl+C, F2 and the inspector act on the active pane, so
/// clicking a file has to make its pane the active one. Written for the
/// remaining styles, here Windows Style in its list, grid and tree views.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (viewName, view) in [
    ('list', ExplorerView.details),
    ('grid', ExplorerView.large),
    ('tree', ExplorerView.tree),
  ]) {
    for (final (buttonName, button) in [
      ('primary', kPrimaryButton),
      ('secondary', kSecondaryButton),
    ]) {
      testWidgets(
        'clicking a file activates its pane ($viewName, $buttonName)',
        (t) async {
          final shell = await pumpShell(
            t,
            dual: true,
            open: null,
            size: const Size(1800, 900),
            prefs: const {
              'layout_desktop': 'explorer',
              'show_experimental_layouts': true,
            },
          );
          final c = shell.container;
          await shell.pane(0).open(kDrive);
          await shell.pane(1).open(kBox);
          c.read(explorerViewProvider.notifier)
            ..choose(0, view)
            ..choose(1, view);
          c.read(activePaneProvider.notifier).state = 0;
          await t.pumpAndSettle();

          final right = find.byType(ExplorerFileArea).at(1);
          await t.tap(
            find.descendant(of: right, matching: find.text('alpha.txt')),
            buttons: button,
            kind: PointerDeviceKind.mouse,
          );
          await t.pump(const Duration(seconds: 1));
          expect(c.read(activePaneProvider), 1);
          await t.pumpWidget(const SizedBox());
        },
        variant: shellPlatform,
      );
    }
  }
}

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Pane extends BrowserController {
  _Pane(this.file, this.view);
  final String file;
  final ViewMode view;
  @override
  BrowserState build() => BrowserState(
    remote: const Remote(name: 'r', type: 'drive', fs: 'r:'),
    entries: [RcloneFile(name: file, path: file, isDir: false, size: 1)],
    viewMode: view,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // The Delete key, Ctrl+C, F2 and the inspector act on the active pane, so
  // clicking a file has to make its pane the active one. Otherwise Delete asks
  // about a file on the other side.
  for (final view in [ViewMode.list, ViewMode.grid, ViewMode.tree]) {
    for (final button in [kPrimaryButton, kSecondaryButton]) {
      testWidgets('clicking a file activates its pane ($view, $button)', (
        t,
      ) async {
        t.view.physicalSize = const Size(1800, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final c = ProviderContainer(
          overrides: [
            browserAProvider.overrideWith(() => _Pane('left.txt', view)),
            browserBProvider.overrideWith(() => _Pane('right.txt', view)),
          ],
        );
        addTearDown(c.dispose);
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(
                body: Row(
                  children: [
                    Expanded(child: BrowserPane(index: 0)),
                    Expanded(child: BrowserPane(index: 1)),
                  ],
                ),
              ),
            ),
          ),
        );
        await t.pump();
        expect(c.read(activePaneProvider), 0);
        await t.tap(find.text('right.txt'), buttons: button);
        await t.pump(const Duration(seconds: 1));
        expect(c.read(activePaneProvider), 1);
      });
    }
  }
}

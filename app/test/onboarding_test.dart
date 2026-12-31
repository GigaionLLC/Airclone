/// First start without any cloud: the start page offers a way to add one, in
/// each of the remaining styles. The old shared shell's question is now every
/// style's start page.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final layout in [
    AppLayout.explorer,
    if (AppLayout.mac.isInBuild) AppLayout.mac,
    AppLayout.linux,
  ]) {
    testWidgets('${layout.name}: first run without any cloud offers Add a '
        'remote', (t) async {
      await pumpShell(
        t,
        open: null,
        prefs: {
          'layout_desktop': layout.name,
          'show_experimental_layouts': true,
        },
        overrides: [
          remotesProvider.overrideWith((_) async => const []),
          drivesProvider.overrideWithValue(const []),
        ],
      );
      expect(find.textContaining('Add a remote').hitTestable(), findsWidgets);
      expect(find.text('Connect your first remote'), findsNothing);
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);

    testWidgets('${layout.name}: with a cloud configured, it shows on the '
        'start page with the way to add another', (t) async {
      await pumpShell(
        t,
        open: null,
        prefs: {
          'layout_desktop': layout.name,
          'show_experimental_layouts': true,
        },
      );
      expect(find.text('work').hitTestable(), findsWidgets);
      expect(find.textContaining('Add a remote').hitTestable(), findsWidgets);
      expect(find.text('Connect your first remote'), findsNothing);
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);
  }
}

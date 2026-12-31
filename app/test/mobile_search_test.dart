/// Search on a phone in Windows Style's compact form: the search button opens
/// the box in the header, and the system Back steps out of the search before it
/// navigates anywhere. The old shared shell's test moved to a remaining style.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

Map<String, dynamic> _entry(String path) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': false,
  'Size': 1,
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('search button opens the box; Back clears it step by step', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final client = ShellClient()
      ..folders = {
        '': [],
        'Movies': [_entry('holiday.mp4'), _entry('work.txt')],
      };
    final shell = await pumpShell(
      tester,
      size: const Size(400, 800),
      open: null,
      client: client,
      prefs: const {
        'layout_phone': 'explorer',
        'show_experimental_layouts': true,
      },
      overrides: [
        deviceFormProvider.overrideWith(() => _Device(DeviceForm.phone)),
      ],
    );
    final c = shell.container;
    await shell.pane(0).open(kDrive);
    await shell.pane(0).navigateTo('Movies');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close search'), findsNothing);
    expect(c.read(browserAProvider).search.open, isFalse);

    await tester.tap(find.byTooltip('Search Movies'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close search'), findsOneWidget);
    expect(c.read(browserAProvider).search.open, isTrue);
    // Focus lands IN the field, not on a neighbour of the vanished button.
    expect(c.read(paneFilterFocusProvider(0)).hasFocus, isTrue);

    await tester.enterText(find.byType(TextField), 'holi');
    await tester.pumpAndSettle();
    expect(find.text('holiday.mp4'), findsOneWidget);
    expect(find.text('work.txt'), findsNothing);
    expect(find.text('Search subfolders for "holi"'), findsOneWidget);

    // Back #1 clears the text, #2 closes the box, #3 finally goes up.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(c.read(browserAProvider).filter, isEmpty);
    expect(c.read(browserAProvider).search.open, isTrue);
    expect(find.byTooltip('Close search'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(c.read(browserAProvider).search.open, isFalse);
    expect(find.byTooltip('Close search'), findsNothing);
    expect(c.read(browserAProvider).path, 'Movies');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(c.read(browserAProvider).path, isEmpty);
    await tester.pumpWidget(const SizedBox());
  }, variant: shellPlatform);
}

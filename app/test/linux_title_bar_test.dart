/// The two strips of the Linux Style layout as the title bar of a Windows
/// window: each has an empty part of its own that moves the window.
library;

import 'package:airclone/src/state/title_bar.dart';
import 'package:airclone/src/ui/linux/linux_header.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone/src/ui/window_buttons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shell_harness.dart';

const _channel = MethodChannel('airclone/window');

void main() {
  testWidgets('both strips are the bar, and both move the window', (t) async {
    final calls = <MethodCall>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      calls.add(call);
      return call.method == 'setTitleBar' ? {'enabled': call.arguments} : null;
    });
    await pumpApp(
      t,
      prefs: const {
        'layout_desktop': 'linux',
        'show_experimental_layouts': true,
      },
      overrides: [titleBarSupportedProvider.overrideWithValue(true)],
    );
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final regions =
        calls.lastWhere((c) => c.method == 'setTitleBarRegions').arguments
            as Map;
    final drag = (regions['drag'] as List).cast<int>();
    expect(drag, hasLength(16));
    final sidebar = t.getRect(find.byType(LinuxSidebar));
    final header = t.getRect(find.byType(LinuxHeader));
    // Beside the two buttons of the side bar, over the height of the strip.
    expect(drag.sublist(0, 4), [40, 0, sidebar.right.round() - 40, 46]);
    // Before the buttons of the window.
    final end = (header.right - WindowButtons.width).round();
    expect(drag.sublist(4, 8), [end - 24, 0, end, 46]);
    // Over and under the buttons and the path.
    final start = header.left.round();
    expect(drag.sublist(8, 12), [start, 0, end - 24, 6]);
    expect(drag.sublist(12), [start, 40, end - 24, 46]);
    expect(header.top, 0);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);
}

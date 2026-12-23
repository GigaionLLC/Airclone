/// The measured values of the macOS Style layout, and that a contrast theme and
/// large text make them readable.
library;

import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<MacStyle> _style(
  WidgetTester t, {
  bool dark = false,
  bool window = true,
  bool list = true,
  MacInput input = MacInput.mouse,
  bool contrast = false,
  double text = 1,
}) async {
  late MacStyle style;
  await t.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        highContrast: contrast,
        textScaler: TextScaler.linear(text),
      ),
      child: Theme(
        data: AppTheme.build(
          Skin.macos,
          dark ? Brightness.dark : Brightness.light,
        ),
        child: MacScope(
          windowActive: window,
          listActive: list,
          input: input,
          child: Builder(
            builder: (context) {
              style = MacStyle.of(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    ),
  );
  return style;
}

void main() {
  testWidgets('the selection is blue only where commands act', (t) async {
    const blue = Color(0xFF0064E1);
    const grey = Color(0xFFDCDCDD);
    var s = await _style(t);
    expect((s.selection, s.onSelection), (blue, Colors.white));
    expect(s.openPath, grey);
    s = await _style(t, list: false);
    expect((s.selection, s.onSelection), (grey, s.name));
    s = await _style(t, window: false);
    expect((s.selection, s.onSelection), (grey, s.name));
    s = await _style(t, dark: true, window: false);
    expect(s.selection, const Color(0xFF464646));
  });

  testWidgets('a window behind another is flat and grey', (t) async {
    final on = await _style(t);
    final off = await _style(t, window: false);
    expect((on.capsule, on.capsuleFloats), (const Color(0xFFFCFCFC), true));
    expect((off.capsule, off.capsuleFloats), (const Color(0xFFF0F0F0), false));
    expect(on.favoriteIcon, const Color(0xFF0070F5));
    expect(off.favoriteIcon, off.locationIcon);
    expect(off.name, on.name);
    // The side bar is darker than the files in light, and lighter in dark.
    final dark = await _style(t, dark: true);
    double light(Color c) => c.computeLuminance();
    expect(light(on.sidebar), lessThan(light(on.content)));
    expect(light(dark.sidebar), greaterThan(light(dark.content)));
  });

  testWidgets('sizes: as measured, for a finger, on a television, and with '
      'large text', (t) async {
    var z = (await _style(t)).size;
    expect(
      [
        z.toolbar,
        z.capsule,
        z.sidebarRow,
        z.listRow,
        z.listHeader,
        z.columnRow,
        z.bar,
        z.menuRow,
        z.tabTrack,
        z.strip,
        z.grip,
      ],
      [52, 36, 32, 20, 28, 22, 28, 24, 28, 105, 8],
    );
    for (final (input, least) in [
      (MacInput.touch, MacSizes.finger),
      (MacInput.tv, 56.0),
    ]) {
      z = (await _style(t, input: input)).size;
      expect(
        [z.sidebarRow, z.listRow, z.columnRow, z.menuRow],
        [least, least, least, least],
      );
    }
    z = (await _style(t, text: 2)).size;
    // A 13 px text takes about 17 px, and 34 at twice the size.
    expect(z.listRow, greaterThanOrEqualTo(35));
    expect(z.bar, greaterThanOrEqualTo(35));
  });

  testWidgets('a contrast theme has no pale text', (t) async {
    for (final dark in [false, true]) {
      for (final window in [true, false]) {
        final s = await _style(t, dark: dark, window: window, contrast: true);
        for (final (what, text, behind) in [
          ('title', s.title, s.toolbar),
          ('glyph', s.glyph, s.capsule),
          ('side bar', s.sidebarText, s.sidebar),
          ('selected place', s.sidebarSelectedText, s.sidebarSelection),
          ('section', s.sectionTitle, s.sidebar),
          ('detail', s.detail, s.content),
          ('selected', s.onSelection, s.selection),
          ('bars', s.barText, s.bar),
          ('preview', s.previewLabel, s.preview),
          ('menu', s.name, s.menu),
        ]) {
          expect(
            macContrast(text, behind),
            greaterThanOrEqualTo(4.5),
            reason: '$what, dark $dark, window $window',
          );
        }
      }
    }
  });
}

/// The measured values of the Linux Style layout, that its texts can be read,
/// and which form a window gets.
library;

import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/linux_options.dart';
import 'package:airclone/src/ui/linux/linux_fit.dart';
import 'package:airclone/src/ui/linux/linux_item.dart';
import 'package:airclone/src/ui/linux/linux_pattern_dialog.dart';
import 'package:airclone/src/ui/linux/linux_spec.dart';
import 'package:airclone/src/ui/linux/linux_style.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<T> _in<T>(
  WidgetTester t,
  T Function(BuildContext context) read, {
  bool dark = false,
  bool active = true,
  bool floats = false,
  LinuxInput input = LinuxInput.mouse,
  bool contrast = false,
  double text = 1,
}) async {
  late T out;
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            highContrast: contrast,
            textScaler: TextScaler.linear(text),
          ),
          child: LinuxScope(
            windowActive: active,
            sidebarFloats: floats,
            input: input,
            child: Builder(
              builder: (context) {
                out = read(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return out;
}

RcloneFile _file(String name, {bool dir = false, int size = 1}) =>
    RcloneFile.fromJson({
      'Name': name,
      'Path': name,
      'IsDir': dir,
      'Size': dir ? -1 : size,
    });

void main() {
  test('texts and frames can be told from what is behind them', () {
    for (final c in [
      LinuxColors.light,
      LinuxColors.dark,
      LinuxColors.light.contrast,
      LinuxColors.dark.contrast,
    ]) {
      for (final behind in [c.content, c.selected, c.field, c.menu]) {
        expect(linuxContrast(c.text, behind), greaterThan(7));
        expect(linuxContrast(c.second, behind), greaterThan(4.5));
        expect(linuxContrast(c.dangerText, c.danger), greaterThan(4.5));
      }
      for (final behind in [c.sidebar, c.sidebarOpen, c.sidebarOver]) {
        expect(linuxContrast(c.sidebarText, behind), greaterThan(7));
      }
      expect(linuxContrast(Colors.white, c.accentButton), greaterThan(4.5));
      expect(linuxContrast(Colors.white, c.message), greaterThan(4.5));
      for (final behind in [c.content, c.selected]) {
        expect(linuxContrast(c.fileFrame, behind), greaterThanOrEqualTo(3));
      }
    }
  });

  testWidgets('a window behind another: pale strips, the same selection', (
    t,
  ) async {
    final on = await _in(t, LinuxStyle.of);
    final off = await _in(t, LinuxStyle.of, active: false);
    final over = await _in(t, LinuxStyle.of, floats: true);
    expect(on.sidebar, const Color(0xFFEBEBED));
    expect(off.sidebar, const Color(0xFFF2F2F4));
    expect(over.sidebar, const Color(0xFFFAFAFB));
    expect(
      (on.field, off.field),
      (const Color(0xFFEBEBEB), const Color(0xFFF5F5F5)),
    );
    expect(off.color.selected, on.color.selected);
    final dark = await _in(t, LinuxStyle.of, dark: true);
    expect(dark.color.content, const Color(0xFF1D1D20));
  });

  testWidgets('sizes: measured, for a finger, on a television, large text', (
    t,
  ) async {
    final mouse = (await _in(t, LinuxStyle.of)).size;
    expect((mouse.strip, mouse.button, mouse.sidebarRow), (46, 34, 36));
    expect((mouse.tabStrip, mouse.tab, mouse.menuRow), (40, 34, 32));
    expect(
      [
        for (final i in [16.0, 32.0, 64.0]) mouse.listRow(i),
      ],
      [24, 44, 76],
    );
    expect(
      [
        for (final i in [16.0, 32.0, 64.0])
          mouse.listRow(i) + LinuxSizes.listGap(i),
      ],
      [28, 52, 84],
    );
    final touch = (await _in(t, LinuxStyle.of, input: LinuxInput.touch)).size;
    for (final size in [
      touch.button,
      touch.sidebarRow,
      touch.tab,
      touch.menuRow,
      touch.jobsRow,
      touch.listRow(16),
    ]) {
      expect(size, greaterThanOrEqualTo(48));
    }
    final tv = (await _in(t, LinuxStyle.of, input: LinuxInput.tv)).size;
    expect((tv.sidebarRow, tv.listRow(32)), (56, 56));
    final large = (await _in(t, LinuxStyle.of, text: 2)).size;
    for (final row in [large.sidebarRow, large.menuRow, large.listRow(16)]) {
      expect(row, greaterThan(2 * LinuxStyle.textSize));
    }
  });

  group('which form', () {
    LinuxFit fit(
      double w, {
      double h = 800,
      DeviceForm on = DeviceForm.desktop,
      LinuxFit? was,
    }) => LinuxFit.of(Size(w, h), on, was: was);

    test('narrow up to 682, and no flicker', () {
      expect(fit(682).form, LinuxForm.narrow);
      expect(fit(683).form, LinuxForm.wide);
      final narrow = fit(682);
      expect(fit(700, was: narrow).form, LinuxForm.narrow);
      expect(fit(706, was: narrow).form, LinuxForm.narrow);
      expect(fit(707, was: narrow).form, LinuxForm.wide);
      expect(fit(683, was: fit(900)).form, LinuxForm.wide);
      expect((fit(400, h: 479).low, fit(400, h: 480).low), (true, false));
    });

    test('by device', () {
      final phone = fit(900, h: 400, on: DeviceForm.phone);
      expect((phone.form, phone.input), (LinuxForm.narrow, LinuxInput.touch));
      expect(fit(1280, on: DeviceForm.tv).form, LinuxForm.tv);
      expect(fit(1024, on: DeviceForm.tablet).input, LinuxInput.touch);
      expect(fit(1024, on: DeviceForm.web).input, LinuxInput.mouse);
    });

    test('two panes from 960, and a side bar of a fifth', () {
      expect((fit(959).splits, fit(960).splits), (false, true));
      expect(
        [
          for (final w in [700.0, 1000.0, 1280.0, 1600.0]) fit(w).sidebar(0),
        ],
        [180, 200, 256, 280],
      );
      expect(fit(1280).sidebar(220), 220);
      expect(fit(1280).sidebar(900), 420);
      // Wider for long names, and never at the cost of the files.
      expect(fit(1280).sidebar(0, names: 270), 270);
      expect(fit(1280).sidebar(0, names: 900), 300);
      expect(fit(700).sidebar(0, names: 900), 260);
      expect(fit(1280).sidebar(200, names: 900), 200);
    });
  });

  testWidgets('a long name loses its middle, never its ending', (t) async {
    const name = 'A very long name of a file from the beach at noon (2).jpeg';
    final style = LinuxStyle.of;
    final (one, two, whole) = await _in(t, (c) {
      String cut(double room, [int lines = 1]) => linuxShortName(
        c,
        name,
        style: style(c).body,
        room: room,
        lines: lines,
      );
      return (cut(260), cut(260, 2), cut(4000));
    });
    expect(whole, name);
    for (final short in [one, two]) {
      expect(short, startsWith('A'));
      expect(short, endsWith('.jpeg'));
      expect(short, contains('\u2026'));
    }
    expect(two.length, greaterThan(one.length));
    // No sign is cut in two.
    final signs = await _in(
      t,
      (c) => linuxShortName(
        c,
        '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}' * 12,
        style: style(c).body,
        room: 90,
      ),
    );
    expect(
      signs.replaceAll('\u{1F468}\u200D\u{1F469}\u200D\u{1F467}', ''),
      '\u2026',
    );
  });

  testWidgets('dates in words, or in full', (t) async {
    final now = DateTime(2026, 5, 20, 12);
    final (words, full) = await _in(t, (c) {
      String on(DateTime? d, {bool full = false}) =>
          linuxDate(c, d, now: now, full: full);
      return (
        [
          on(DateTime(2026, 5, 20, 10, 10)),
          on(DateTime(2026, 5, 19, 23)),
          on(DateTime(2026, 5, 17)),
          on(DateTime(2026, 5, 13)),
          on(DateTime(2026, 5, 21)),
          on(null),
        ],
        on(DateTime(2026, 5, 20, 10, 10), full: true),
      );
    });
    expect(words, [
      'Today 10:10 AM',
      'Yesterday 11:00 PM',
      '3 days ago',
      'May 13, 2026',
      'May 21, 2026',
      '',
    ]);
    expect(full, 'May 20, 2026 10:10 AM');
  });

  test('sizes that are not known are not 0', () {
    expect(linuxSize(_file('a', size: -1)), '');
    expect(linuxSize(_file('d', dir: true)), '');
    expect(linuxSelectionText([]), '');
    expect(
      linuxSelectionText([_file('dune.jpg', size: 2048)]),
      '"dune.jpg" selected (2.0 KB)',
    );
    expect(linuxSelectionText([_file('Beach', dir: true)]), '"Beach" selected');
    expect(
      linuxSelectionText([
        _file('Beach', dir: true),
        _file('a', size: 2048),
        _file('b', size: -1),
      ]),
      '1 folder selected, 2 other items selected (at least 2.0 KB)',
    );
  });

  test('patterns: * and ?, and every other sign is itself', () {
    expect(linuxMatches('Photo.JPG', '*.jpg'), isTrue);
    expect(linuxMatches('Photo.jpg.txt', '*.jpg'), isFalse);
    expect(linuxMatches('file01.txt', 'file??.txt'), isTrue);
    expect(linuxMatches('file1.txt', 'file??.txt'), isFalse);
    expect(linuxMatches('axtxt', 'a.txt'), isFalse);
    expect(linuxMatches('a (1)+[b].txt', 'a (1)+[b]*'), isTrue);
    // Nothing typed must never take everything.
    expect(linuxMatches('a', ''), isFalse);
    expect(linuxMatches('a', '  '), isFalse);
  });

  test('choices are kept, and an odd one is as if never made', () {
    const chosen = LinuxOptions(
      foldersFirst: true,
      foldersOpen: true,
      captions: [LinuxCaption.modified, LinuxCaption.size],
      columns: {LinuxColumn.type},
      fullDates: true,
    );
    expect(LinuxOptions.fromJson(chosen.toJson()), chosen);
    expect(LinuxOptions.fromJson(const {}), const LinuxOptions());
    expect(
      LinuxOptions.fromJson(const {
        'foldersFirst': 'yes',
        'columns': ['size', 'gone'],
        'captions': 3,
      }),
      const LinuxOptions(columns: {LinuxColumn.size}),
    );
  });

  test('the nearest step', () {
    final (:grid, :list) = linuxIconSteps;
    expect(grid.nearest(112), 96);
    expect(grid.nearest(180), 168);
    expect(list.nearest(20), 16);
  });
}

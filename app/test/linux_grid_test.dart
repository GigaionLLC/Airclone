/// The grid of Linux Style: its measures, its sizes and its keys.
library;

import 'package:airclone/src/state/linux_options.dart';
import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:airclone/src/ui/linux/linux_fit.dart';
import 'package:airclone/src/ui/linux/linux_grid_tile.dart';
import 'package:airclone/src/ui/linux/linux_items_layout.dart';
import 'package:airclone/src/ui/linux/linux_style.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

void main() {
  test('as many columns as measured, in all eight cases', () {
    double files(double window) => window <= LinuxFit.lastNarrow
        ? window
        : window - (window / 5).clamp(180, 280);
    for (final (window, icon, columns) in const [
      (1280.0, 48.0, 9),
      (1280.0, 64.0, 8),
      (1280.0, 96.0, 6),
      (1280.0, 168.0, 4),
      (1280.0, 256.0, 3),
      (1000.0, 96.0, 5),
      (700.0, 96.0, 3),
      (400.0, 96.0, 2),
    ]) {
      final l = LinuxItemsLayout.grid(
        files(window),
        Size(icon + LinuxSizes.tileMoreWidth, icon + 54),
      );
      expect(l.columns, columns, reason: '$window, $icon');
    }
  });

  test('a point, a box and the drawing agree, in both directions', () {
    for (final rtl in [false, true]) {
      final l = LinuxItemsLayout.grid(
        1023,
        const Size(144, 150),
        rightToLeft: rtl,
      );
      for (var i = 0; i < 20; i++) {
        final r = l.rect(i);
        expect(r.width, 144);
        expect(l.indexAt(r.center, 20), i);
        expect(l.inside(r.deflate(1), 20), [i]);
        // Beside a tile is empty space, where a box begins.
        expect(l.indexAt(r.centerLeft - const Offset(4, 0), 20), isNull);
      }
      expect(l.rect(0).left < l.rect(1).left, !rtl);
      expect(l.inside(l.rect(0).expandToInclude(l.rect(8)), 20), [
        0, 1, 2, 6, 7, 8, //
      ]);
    }
    expect(
      LinuxItemsLayout.grid(90, const Size(144, 150)).rect(0).width,
      lessThanOrEqualTo(90),
    );
  });

  testWidgets('a tile is 144 by 132, and higher by a line of name', (t) async {
    final shell = await pumpLinux(
      t,
      textScale: 1,
      client: LinuxFilesClient()
        ..folders = {
          '': [linuxEntry('a.txt'), linuxEntry('${'long name ' * 9}.txt')],
        },
    );
    await shell.grid();
    expect(t.getSize(shell.item('a.txt')), const Size(144, 132));
    final area = t.getTopLeft(find.byType(LinuxFileArea));
    expect(t.getTopLeft(shell.item('a.txt')).dy - area.dy, 18);
    final long = shell.names.last;
    expect(t.getSize(shell.item(long)).height, 150);
    await shell.click(long);
    expect(t.getSize(shell.item(long)).height, 168);
    // Its ending is always there.
    final shown = t.widget<Text>(
      find.descendant(of: shell.item(long), matching: find.byType(Text)),
    );
    expect(shown.data, endsWith('.txt'));
  }, variant: shellPlatform);

  testWidgets('Ctrl and the wheel change the size, never the view', (t) async {
    final shell = await pumpLinux(t, client: linuxManyFiles(300));
    await shell.grid();
    double icon() =>
        t.widget<LinuxGridTile>(find.byType(LinuxGridTile).first).icon;
    Future<void> wheel(double by) async {
      final at = t.getCenter(find.byType(LinuxFileArea));
      final mouse = TestPointer(7, PointerDeviceKind.mouse)..hover(at);
      await t.sendKeyDownEvent(_K.controlLeft);
      await t.sendEventToBinding(mouse.scroll(Offset(0, by)));
      await t.sendKeyUpEvent(_K.controlLeft);
      await t.pumpAndSettle();
    }

    expect(icon(), 96);
    // The one with the keyboard stays in sight.
    await shell.press(_K.end);
    for (final size in [168.0, 256.0, 256.0]) {
      await wheel(-100);
      expect(icon(), size);
      expect(shell.names, contains('file 299.txt'));
    }
    for (final size in [168.0, 96.0, 64.0, 48.0, 48.0]) {
      await wheel(100);
      expect(icon(), size);
      expect(shell.names, contains('file 299.txt'));
    }
    await shell.press(_K.digit1, ctrl: true);
    await wheel(100);
    expect(find.byType(LinuxGridTile), findsNothing);
    await shell.grid();
    expect(icon(), 48);
  }, variant: shellPlatform);

  testWidgets('captions stand under the name, and make room', (t) async {
    final shell = await pumpLinux(t, client: linuxFiles(), textScale: 1);
    await shell.grid();
    await shell.options(
      (o) => o.copyWith(captions: [LinuxCaption.type, LinuxCaption.size]),
    );
    Finder inTile(String text) =>
        find.descendant(of: shell.item('coast.jpg'), matching: find.text(text));
    expect(inTile('2.0 KB'), findsOneWidget);
    expect(t.getSize(shell.item('Trip')).height, 168);
    // A size that is not known is not 0.
    expect(
      find.descendant(
        of: shell.item('zebra.pdf'),
        matching: find.textContaining('B'),
      ),
      findsNothing,
    );
  }, variant: shellPlatform);

  testWidgets('twice as large text, and names of every kind', (t) async {
    const names = [
      '\u6d77\u8fb9\u7684\u7167\u7247\u548c\u5f88\u957f\u5f88\u957f\u7684\u540d'
          '\u5b57\u4e00\u4e8c\u4e09\u56db\u4e94\u516d.jpg',
      '\u0635\u0648\u0631 \u0627\u0644\u0634\u0627\u0637\u0626.jpg',
      '\u{1F468}\u200d\u{1F469}\u200d\u{1F467}\u{1F3D6}\u{1F3D6}\u{1F3D6}.png',
    ];
    final shell = await pumpLinux(
      t,
      textScale: 2,
      client: LinuxFilesClient()
        ..folders = {
          '': [for (final n in names) linuxEntry(n)],
        },
    );
    // Of the layout the app starts in.
    t.takeException();
    await shell.resize(const Size(1300, 900));
    expect(t.takeException(), isNull);
    expect(shell.names.toSet(), names.toSet());
    await shell.grid();
    expect(t.takeException(), isNull);
    expect(shell.names.toSet(), names.toSet());
    await shell.click(names.first);
    expect(shell.selected, {names.first});
  }, variant: shellPlatform);
}

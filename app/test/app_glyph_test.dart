import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:airclone/src/ui/explorer/explorer_command_icons.dart';
import 'package:airclone/src/ui/icons/app_art.dart';
import 'package:airclone/src/ui/icons/app_glyph.dart';
import 'package:airclone/src/ui/icons/command_glyphs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ByteData> _pixels(
  CustomPainter painter,
  int px,
  double ratio,
  int pad,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..translate(pad.toDouble(), pad.toDouble())
    ..scale(ratio);
  painter.paint(canvas, Size.square(px / ratio));
  final wide = px + 2 * pad;
  final image = await recorder.endRecording().toImage(wide, wide);
  final bytes = await image.toByteData();
  image.dispose();
  return bytes!;
}

/// How much of each pixel [painter] covers, 0 to 255, in a square of [px]
/// device pixels with [pad] empty ones around it.
Future<Uint8List> _ink(
  CustomPainter painter,
  int px, {
  double ratio = 1,
  int pad = 0,
}) async {
  final bytes = await _pixels(painter, px, ratio, pad);
  return Uint8List.fromList([
    for (var i = 3; i < bytes.lengthInBytes; i += 4) bytes.getUint8(i),
  ]);
}

GlyphPainter _glyph(
  Glyph g,
  GlyphStyle style, {
  double ratio = 1,
  bool flip = false,
  bool bold = false,
}) => GlyphPainter(
  g,
  color: const Color(0xFF000000),
  style: style,
  pixelRatio: ratio,
  flip: flip,
  bold: bold,
);

/// The pixels with ink, as left, top, right and bottom.
Rect _bounds(Uint8List ink) {
  final wide = math.sqrt(ink.length).round();
  var (l, t, r, b) = (wide, wide, 0, 0);
  for (var i = 0; i < ink.length; i++) {
    if (ink[i] < 8) continue;
    final (x, y) = (i % wide, i ~/ wide);
    l = math.min(l, x);
    t = math.min(t, y);
    r = math.max(r, x + 1);
    b = math.max(b, y + 1);
  }
  return Rect.fromLTRB(l + 0.0, t + 0.0, r + 0.0, b + 0.0);
}

/// What is wrong with [box], the ink of a picture of [px] with 4 around it.
String? _outside(Rect box, int px, double atLeast) {
  if (box.longestSide < px * atLeast) return 'too small: $box';
  final fits =
      box.left >= 4 &&
      box.top >= 4 &&
      box.right <= px + 4 &&
      box.bottom <= px + 4;
  return fits ? null : 'outside its square: $box';
}

/// How different two pictures are, as a part of the ink in both.
double _apart(Uint8List a, Uint8List b) {
  var apart = 0, all = 0;
  for (var i = 0; i < a.length; i++) {
    apart += (a[i] - b[i]).abs();
    all += a[i] + b[i];
  }
  return all == 0 ? 0 : apart / all;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final style in GlyphStyle.values) {
    group('${style.name} glyphs', () {
      testWidgets('draw, and stay in their square', (t) async {
        final wrong = <String>[];
        await t.runAsync(() async {
          for (final (size, ratio) in const [
            (12, 1.0),
            (16, 1.0),
            (20, 1.0),
            (20, 1.25),
            (16, 1.5),
            (24, 2.0),
            (64, 1.0),
          ]) {
            final px = (size * ratio).round();
            for (final g in Glyph.values) {
              for (final bold in const [false, true]) {
                final box = _bounds(
                  await _ink(
                    _glyph(g, style, ratio: ratio, bold: bold),
                    px,
                    ratio: ratio,
                    pad: 4,
                  ),
                );
                if (_outside(box, px, .3) case final why?) {
                  wrong.add('${g.name} at $size x $ratio, bold $bold, $why');
                }
              }
            }
          }
        });
        expect(wrong, isEmpty);
      });

      testWidgets('sit in the middle of their square', (t) async {
        await t.runAsync(() async {
          for (final g in Glyph.values) {
            final box = _bounds(await _ink(_glyph(g, style), 96));
            expect(box.center.dx, closeTo(48, 6), reason: '${g.name} $box');
            expect(box.center.dy, closeTo(48, 6), reason: '${g.name} $box');
          }
        });
      });

      testWidgets('are all different, also when small', (t) async {
        final wrong = <String>[];
        await t.runAsync(() async {
          for (final px in const [16, 48]) {
            final ink = [
              for (final g in Glyph.values) await _ink(_glyph(g, style), px),
            ];
            for (var a = 0; a < ink.length; a++) {
              for (var b = a + 1; b < ink.length; b++) {
                final apart = _apart(ink[a], ink[b]);
                if (apart > .05) continue;
                // At that weight its arrow is close to a plus. It is a command
                // of menus alone, and the menus of that layout have no icons.
                if (style == GlyphStyle.bold &&
                    Glyph.values[b] == Glyph.showInFolder) {
                  continue;
                }
                wrong.add(
                  '${Glyph.values[a].name} and ${Glyph.values[b].name} '
                  'at $px: $apart',
                );
              }
            }
          }
        });
        expect(wrong, isEmpty);
      });
    });
  }

  testWidgets('straight lines fall on whole pixels', (t) async {
    await t.runAsync(() async {
      for (final (size, ratio) in const [
        (16, 1.0),
        (20, 1.0),
        (16, 1.25),
        (16, 2.0),
        (20, 1.25),
      ]) {
        final px = (size * ratio).round();
        final ink = await _ink(
          _glyph(Glyph.windowMaximize, GlyphStyle.sharp, ratio: ratio),
          px,
          ratio: ratio,
        );
        // Straight through the middle: each side has full pixels, and only a
        // light edge beside them where a line is not a whole number wide.
        final row = ink.sublist(px ~/ 2 * px, (px ~/ 2 + 1) * px);
        final full = row.where((v) => v >= 251).length;
        expect(full, greaterThanOrEqualTo(2), reason: '$size x $ratio: $row');
        expect(
          row.where((v) => v > 64 && v < 251),
          isEmpty,
          reason: '$size x $ratio: $row',
        );
      }
    });
  });

  testWidgets('an icon between two pixels is moved onto whole ones', (t) async {
    for (final ratio in const [1.0, 1.25, 1.5, 2.0]) {
      t.view.devicePixelRatio = ratio;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        RepaintBoundary(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              // The second boundary is a row of a list, itself off the pixels.
              child: Padding(
                padding: const EdgeInsets.only(left: 3.3, top: 2.7),
                child: RepaintBoundary(
                  child: Padding(
                    padding: const EdgeInsets.all(5.5),
                    child: AppGlyph(
                      Glyph.windowMaximize,
                      size: 16 / ratio,
                      color: const Color(0xFF000000),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final ink = <int>[];
      const wide = 40;
      await t.runAsync(() async {
        final image =
            await (t.renderObject(find.byType(RepaintBoundary).first)
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: ratio);
        final bytes = (await image.toByteData())!;
        for (var y = 0; y < wide; y++) {
          for (var x = 0; x < wide; x++) {
            ink.add(bytes.getUint8((y * image.width + x) * 4 + 3));
          }
        }
        image.dispose();
      });
      // Of 16 pixels, each side is one whole pixel; only the corners are soft.
      expect(
        ink.where((v) => v > 8 && v < 247).length,
        lessThanOrEqualTo(12),
        reason: 'at $ratio',
      );
      expect(ink.where((v) => v >= 247).length, greaterThan(24));
    }
  });

  testWidgets('flipping mirrors the picture', (t) async {
    await t.runAsync(() async {
      for (final g in Glyph.values.where((g) => g.mirrors)) {
        final plain = await _ink(_glyph(g, GlyphStyle.sharp), 24);
        final flipped = await _ink(_glyph(g, GlyphStyle.sharp, flip: true), 24);
        final back = Uint8List.fromList([
          for (var i = 0; i < flipped.length; i++)
            flipped[i ~/ 24 * 24 + 23 - i % 24],
        ]);
        expect(_apart(plain, back), lessThan(.02), reason: g.name);
        expect(_apart(plain, flipped), greaterThan(.03), reason: g.name);
      }
    });
  });

  group('AppGlyph', () {
    GlyphPainter painter(WidgetTester t) =>
        t
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.byType(AppGlyph),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as GlyphPainter;

    Widget app(
      Widget child, {
      TextDirection direction = TextDirection.ltr,
      bool contrast = false,
    }) => MediaQuery(
      data: MediaQueryData(devicePixelRatio: 1.5, highContrast: contrast),
      child: Directionality(
        textDirection: direction,
        child: Center(child: child),
      ),
    );

    testWidgets('takes size, color and style from around it', (t) async {
      await t.pumpWidget(
        app(
          const GlyphStyleScope(
            style: GlyphStyle.soft,
            child: IconTheme(
              data: IconThemeData(
                size: 18,
                color: Color(0xFF112233),
                opacity: .5,
              ),
              child: AppGlyph(Glyph.copy),
            ),
          ),
        ),
      );
      expect(t.getSize(find.byType(AppGlyph)), const Size.square(18));
      expect(painter(t).style, GlyphStyle.soft);
      expect(painter(t).pixelRatio, 1.5);
      expect(painter(t).color.a, closeTo(.5, .01));
    });

    testWidgets('turns around only what points somewhere', (t) async {
      for (final (glyph, direction, flip) in const [
        (Glyph.arrowLeft, TextDirection.ltr, false),
        (Glyph.arrowLeft, TextDirection.rtl, true),
        (Glyph.search, TextDirection.rtl, false),
        (Glyph.check, TextDirection.rtl, false),
      ]) {
        await t.pumpWidget(app(AppGlyph(glyph), direction: direction));
        expect(painter(t).flip, flip, reason: '${glyph.name} $direction');
      }
    });

    testWidgets('is one heavier color in high contrast', (t) async {
      const glyph = AppGlyph(Glyph.copy, accent: Color(0xFF0000FF));
      await t.pumpWidget(app(glyph));
      expect(painter(t).accent, const Color(0xFF0000FF));
      expect(painter(t).bold, isFalse);
      await t.pumpWidget(app(glyph, contrast: true));
      expect(painter(t).accent, isNull);
      expect(painter(t).bold, isTrue);
    });

    testWidgets('says its label, and nothing without one', (t) async {
      final semantics = t.ensureSemantics();
      await t.pumpWidget(
        app(const AppGlyph(Glyph.eject, semanticLabel: 'Eject')),
      );
      expect(find.bySemanticsLabel('Eject'), findsOneWidget);
      semantics.dispose();
    });

    test('shares the shapes between icons of one size', () {
      expect(
        GlyphPainter.pathsFor(Glyph.folder, GlyphStyle.sharp, 16),
        same(GlyphPainter.pathsFor(Glyph.folder, GlyphStyle.sharp, 16)),
      );
    });
  });

  testWidgets('art draws in both styles, in its square, all different', (
    t,
  ) async {
    final wrong = <String>[];
    await t.runAsync(() async {
      for (final style in GlyphStyle.values) {
        for (final px in const [12, 16, 20, 25, 32, 48, 96, 256]) {
          final all = <Uint8List>[];
          for (final a in Art.values) {
            final painter = ArtPainter(a, style: style, mark: 'docx');
            final box = _bounds(await _ink(painter, px, pad: 4));
            if (_outside(box, px, .7) case final why?) {
              wrong.add('${a.name} ${style.name} at $px, $why');
            }
            final colors = await _pixels(painter, px, 1, 0);
            all.add(colors.buffer.asUint8List());
          }
          for (var a = 0; a < all.length; a++) {
            for (var b = a + 1; b < all.length; b++) {
              if (_apart(all[a], all[b]) > .02) continue;
              wrong.add(
                '${Art.values[a].name} and ${Art.values[b].name} '
                '${style.name} at $px: ${_apart(all[a], all[b])}',
              );
            }
          }
        }
      }
    });
    expect(wrong, isEmpty);
  });

  testWidgets('AppArt has its size, and its label', (t) async {
    final semantics = t.ensureSemantics();
    await t.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: AppArt(Art.cloud, size: 40, semanticLabel: 'Remote'),
        ),
      ),
    );
    expect(t.getSize(find.byType(AppArt)), const Size.square(40));
    expect(find.bySemanticsLabel('Remote'), findsOneWidget);
    semantics.dispose();
  });

  test('every command with an icon has a glyph', () {
    // Windows Style has these to itself, and icons of another set.
    const own = {
      ...{'openFile', 'groupBy', 'view.content'},
      ...{'compactView', 'checkBoxes', 'extensions'},
    };
    expect(
      kExplorerCommandIcons.keys
          .where((id) => !kCommandGlyphs.containsKey(id))
          .toSet(),
      own,
    );
  });
}

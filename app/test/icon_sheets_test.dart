/// Contact sheets of our own icons, written to `build/icon_sheets`, to look at
/// while drawing them.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:airclone/src/ui/icons/app_art.dart';
import 'package:airclone/src/ui/icons/app_glyph.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_shot.dart';

const _light = (
  name: 'light',
  back: Color(0xFFF9F9F9),
  ink: Color(0xFF1F1F1F),
  accent: Color(0xFF0F6CBD),
  quiet: Color(0xFF777777),
);
const _dark = (
  name: 'dark',
  back: Color(0xFF2B2B2B),
  ink: Color(0xFFF0F0F0),
  accent: Color(0xFF6CB8F6),
  quiet: Color(0xFF9A9A9A),
);

void _text(Canvas c, String s, Offset at, Color color, double width) {
  final p = TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(fontFamily: 'Segoe UI', fontSize: 10, color: color),
    ),
    textAlign: TextAlign.center,
    maxLines: 1,
    ellipsis: '…',
    textDirection: TextDirection.ltr,
  )..layout(minWidth: width, maxWidth: width);
  p.paint(c, at);
  p.dispose();
}

Future<void> _save(
  String name,
  int width,
  int height,
  void Function(Canvas) draw,
) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File('build/icon_sheets/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
  image.dispose();
  picture.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('glyph sheets', (t) async {
    await loadExplorerFonts();
    await t.runAsync(() async {
      for (final size in const [16, 20, 24, 32, 48, 96]) {
        for (final style in GlyphStyle.values) {
          for (final look in const [_light, _dark]) {
            final cell = math.max(84, size + 24);
            const columns = 14;
            final rows = (Glyph.values.length / columns).ceil();
            final high = size + 30;
            await _save(
              'glyphs_${size}_${style.name}_${look.name}',
              columns * cell,
              rows * high,
              (c) {
                c.drawColor(look.back, BlendMode.src);
                for (final g in Glyph.values) {
                  final x = g.index % columns * cell;
                  final y = g.index ~/ columns * high + 8;
                  c.save();
                  c.translate((x + (cell - size) ~/ 2).toDouble(), y + 0.0);
                  GlyphPainter(
                    g,
                    color: look.ink,
                    accent: look.accent,
                    style: style,
                  ).paint(c, Size.square(size.toDouble()));
                  c.restore();
                  _text(
                    c,
                    g.name,
                    Offset(x.toDouble(), y + size + 3.0),
                    look.quiet,
                    cell.toDouble(),
                  );
                }
              },
            );
          }
        }
      }
    });
  });

  // As a high-contrast theme shows them: heavier, and in one color.
  testWidgets('contrast sheet', (t) async {
    await loadExplorerFonts();
    await t.runAsync(() async {
      const columns = 28, cell = 40;
      final rows = (Glyph.values.length / columns).ceil();
      await _save('glyphs_24_contrast', columns * cell, rows * cell * 2, (c) {
        for (final (i, (back, ink)) in const [
          (Color(0xFF000000), Color(0xFFFFFF00)),
          (Color(0xFFFFFFFF), Color(0xFF000000)),
        ].indexed) {
          final top = i * rows * cell + 0.0;
          c.drawRect(
            Rect.fromLTWH(0, top, columns * cell + 0.0, rows * cell + 0.0),
            Paint()..color = back,
          );
          for (final g in Glyph.values) {
            c.save();
            c.translate(
              g.index % columns * cell + 8.0,
              top + g.index ~/ columns * cell + 8,
            );
            GlyphPainter(
              g,
              color: ink,
              bold: true,
            ).paint(c, const Size.square(24));
            c.restore();
          }
        }
      });
    });
  });

  // Small sizes with every pixel enlarged: sharp above, soft below.
  testWidgets('zoomed sheets', (t) async {
    await loadExplorerFonts();
    await t.runAsync(() async {
      const zoom = 5;
      // 25 and 30 are what 20 becomes at 125% and 150%.
      for (final size in const [16, 20, 24, 25, 30, 32]) {
        const columns = 14;
        final all = Glyph.values.length;
        final cellW = size * zoom + 12, cellH = 2 * size * zoom + 26;
        final per = columns * 4;
        for (var page = 0; page * per < all; page++) {
          final some = Glyph.values.skip(page * per).take(per).toList();
          final images = <(int, int, ui.Image)>[];
          for (final (i, g) in some.indexed) {
            for (final style in GlyphStyle.values) {
              final r = ui.PictureRecorder();
              GlyphPainter(
                g,
                color: _light.ink,
                accent: _light.accent,
                style: style,
              ).paint(Canvas(r), Size.square(size.toDouble()));
              images.add((
                i,
                style.index,
                await r.endRecording().toImage(size, size),
              ));
            }
          }
          await _save('zoom_${size}_$page', columns * cellW, 4 * cellH, (c) {
            c.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
            for (final (i, s, image) in images) {
              final x = i % columns * cellW + 6.0;
              final y = i ~/ columns * cellH + 4.0 + s * (size * zoom + 4);
              final to = Rect.fromLTWH(
                x,
                y,
                size * zoom + 0.0,
                size * zoom + 0.0,
              );
              c.drawRect(to, Paint()..color = const Color(0xFFF0F0F0));
              c.drawImageRect(
                image,
                Rect.fromLTWH(0, 0, size + 0.0, size + 0.0),
                to,
                Paint()..filterQuality = FilterQuality.none,
              );
              if (s == 1) {
                _text(
                  c,
                  some[i].name,
                  Offset(x - 6, y + size * zoom),
                  _light.quiet,
                  cellW + 0.0,
                );
              }
            }
          });
        }
      }
    });
  });

  testWidgets('art sheets', (t) async {
    await loadExplorerFonts();
    await t.runAsync(() async {
      const sizes = [16, 20, 24, 32, 48, 96];
      final wide = sizes.fold(0, (a, s) => a + s + 16) + 110;
      for (final style in GlyphStyle.values) {
        for (final look in const [_light, _dark]) {
          const across = 3;
          final rows = (Art.values.length / across).ceil();
          await _save(
            'art_${style.name}_${look.name}',
            wide * across,
            rows * 108,
            (c) {
              c.drawColor(
                look == _light
                    ? const Color(0xFFFFFFFF)
                    : const Color(0xFF191919),
                BlendMode.src,
              );
              for (final a in Art.values) {
                var x = a.index % across * wide + 8.0;
                final y = a.index ~/ across * 108 + 6.0;
                for (final s in sizes) {
                  c.save();
                  c.translate(x, y + (96 - s) ~/ 2);
                  ArtPainter(
                    a,
                    style: style,
                    mark: switch (a) {
                      Art.document => 'pdf',
                      Art.sheet => 'xlsx',
                      _ => '',
                    },
                    tint: a == Art.document ? const Color(0xFFD13B36) : null,
                    fontFamily: 'Segoe UI',
                  ).paint(c, Size.square(s.toDouble()));
                  c.restore();
                  x += s + 16;
                }
                _text(c, a.name, Offset(x - 10, y + 42), look.quiet, 100);
              }
            },
          );
        }
      }
      // Every pixel of the small ones, enlarged.
      const zoom = 5;
      for (final size in const [16, 20, 24]) {
        final images = <ui.Image>[];
        for (final style in GlyphStyle.values) {
          for (final a in Art.values) {
            final r = ui.PictureRecorder();
            ArtPainter(
              a,
              style: style,
            ).paint(Canvas(r), Size.square(size.toDouble()));
            images.add(await r.endRecording().toImage(size, size));
          }
        }
        final cell = size * zoom + 10.0;
        await _save('art_zoom_$size', (cell * 11).round(), (cell * 4).round(), (
          c,
        ) {
          c.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
          for (final (i, image) in images.indexed) {
            final n = i % Art.values.length, s = i ~/ Art.values.length;
            c.drawImageRect(
              image,
              Rect.fromLTWH(0, 0, size + 0.0, size + 0.0),
              Rect.fromLTWH(
                n % 11 * cell + 5,
                (n ~/ 11 + s * 2) * cell + 5,
                size * zoom + 0.0,
                size * zoom + 0.0,
              ),
              Paint()..filterQuality = FilterQuality.none,
            );
          }
        });
      }
    });
  });
}

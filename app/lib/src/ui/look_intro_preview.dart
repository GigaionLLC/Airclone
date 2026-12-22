/// Small drawn pictures of the layouts and skins, for "Choose how Airclone
/// looks". Painted with the skin's own colors rather than stored as images, so
/// they are always right in light and dark and cost next to nothing.
library;

import 'package:flutter/material.dart';

import '../state/device_form.dart';
import 'theme/tokens.dart';

/// Draws one layout. A new layout brings its own, named in its row of
/// `kLookRows` (state/look_intro.dart).
typedef LookDrawing = void Function(LookSketch s);

/// The width and height of a picture, in the units a [LookDrawing] draws in:
/// about the shape of the screen it stands for.
Size lookSketchSize(DeviceForm form) => switch (form) {
  DeviceForm.desktop || DeviceForm.web => const Size(160, 100),
  DeviceForm.tablet => const Size(136, 100),
  DeviceForm.phone => const Size(70, 118),
  DeviceForm.tv => const Size(160, 90),
};

/// What a [LookDrawing] draws on, and in which colors.
class LookSketch {
  LookSketch(
    this._canvas, {
    required this.form,
    required this.skin,
    required this.c,
  }) : w = lookSketchSize(form).width,
       h = lookSketchSize(form).height;

  final Canvas _canvas;
  final DeviceForm form;
  final Skin skin;
  final AircloneColors c;
  final double w;
  final double h;
  final _paint = Paint();

  SkinChrome get chrome => SkinChrome.of(skin);
  bool get dividers => SkinTokens.of(skin).rowDividers;

  void box(
    double x,
    double y,
    double width,
    double height,
    Color color, {
    double r = 0,
    bool outline = false,
  }) {
    _paint
      ..color = color
      ..style = outline ? PaintingStyle.stroke : PaintingStyle.fill
      ..strokeWidth = 1;
    _canvas.drawRRect(
      RRect.fromLTRBR(x, y, x + width, y + height, Radius.circular(r)),
      _paint,
    );
  }

  void dot(double x, double y, Color color, [double r = 1.6]) {
    _paint
      ..color = color
      ..style = PaintingStyle.fill;
    _canvas.drawCircle(Offset(x, y), r, _paint);
  }

  /// A line of text, centred on [y].
  void text(
    double x,
    double y,
    double width, {
    Color? color,
    double size = 2,
  }) => box(x, y - size / 2, width, size, color ?? c.textFaint, r: size / 2);

  void lineBelow(double y, [double from = 0, double? to]) =>
      box(from, y - 0.5, (to ?? w) - from, 0.5, c.border);

  /// A folder, or any other thing to open.
  void icon(double x, double y, double size) => box(
    x,
    y - size * 0.4,
    size,
    size * 0.8,
    c.primary.withValues(alpha: 0.75),
    r: size * 0.18,
  );

  /// How much of a drive is in use, or how far a transfer is.
  void meter(double x, double y, double width, double part, {double size = 2}) {
    box(x, y, width, size, c.border, r: size / 2);
    box(x, y, width * part, size, c.primary, r: size / 2);
  }
}

// -- The Airclone layout ------------------------------------------------------

/// A sidebar beside the files, with transfers below. Tabs along the bottom on a
/// phone, down the side on a television.
void drawAircloneLayout(LookSketch s) => switch (s.form) {
  DeviceForm.phone => _aircloneCompact(s),
  DeviceForm.tv => _aircloneTv(s),
  _ => _aircloneWide(s),
};

void _aircloneWide(LookSketch s) {
  final c = s.c;
  final chrome = s.chrome;
  const side = 38.0;
  s.box(0, 0, s.w, s.h, c.surfaceRaised);

  // The app's own bar.
  s.box(0, 0, s.w, 10, chrome.compactBranding ? c.surface : c.surfaceRaised);
  if (!chrome.compactBranding) {
    s.dot(6, 5, c.primary, 2.4);
    s.text(11, 5, 18, color: c.text);
  } else {
    s.dot(6, 5, c.textMuted);
  }
  for (var i = 0; i < 4; i++) {
    s.dot(s.w - 6 - i * 6, 5, c.textMuted, 1.4);
  }
  s.lineBelow(10);

  // The toolbar: over everything, or only over the files.
  final over = chrome.toolbarAboveSidebar;
  final left = over ? 0.0 : side;
  final bar = chrome.unifiedToolbar ? 11.0 : 20.0;
  s.box(left, 10, s.w - left, bar, c.surface);
  for (var i = 0; i < 3; i++) {
    s.dot(left + 6 + i * 5, 15.5, c.textMuted, 1.3);
  }
  s.box(left + 20, 12.5, s.w - left - 52, 6, c.surfaceSunken, r: 2);
  s.text(left + 23, 15.5, 16, color: c.textMuted);
  s.box(s.w - 29, 12.5, 25, 6, c.surfaceSunken, r: 2);
  if (!chrome.unifiedToolbar) {
    s.dot(left + 6, 25, c.primary);
    for (var i = 0; i < 4; i++) {
      s.text(left + 11 + i * 12, 25, 8);
    }
  }
  s.lineBelow(10 + bar, left);

  // Locations.
  final top = over ? 10 + bar : 10.0;
  s.box(0, top, side, s.h - top - 6, c.surface);
  s.text(5, top + 5, 14);
  for (var i = 0; i < 4; i++) {
    final y = top + 12 + i * 7.5;
    final on = i == 0;
    final solid = chrome.sidebarSelection == SidebarSelection.accentFillPill;
    if (on) {
      switch (chrome.sidebarSelection) {
        case SidebarSelection.leftAccentBar:
          s.box(0, y - 3.2, side, 6.4, c.primary.withValues(alpha: 0.14));
          s.box(0, y - 3.2, 1.4, 6.4, c.primary);
        case SidebarSelection.roundedPill:
          s.box(
            2,
            y - 3.2,
            side - 4,
            6.4,
            c.primary.withValues(alpha: 0.18),
            r: 2,
          );
        case SidebarSelection.accentFillPill:
          s.box(2, y - 3.2, side - 4, 6.4, c.primary, r: 2);
      }
    }
    final ink = on && solid ? c.onPrimary : c.textMuted;
    s.dot(7, y, on && solid ? c.onPrimary : c.primary);
    s.text(11, y, 14 + (i * 5) % 8, color: ink);
  }
  s.box(side - 0.5, top, 0.5, s.h - top - 6, c.border);

  // The files, one line each.
  final files = 10 + bar;
  s.text(side + 6, files + 4.5, 14);
  s.text(s.w - 34, files + 4.5, 8);
  s.text(s.w - 16, files + 4.5, 10);
  s.lineBelow(files + 8, side);
  const dock = 17.0;
  final end = s.h - 6 - dock;
  for (var i = 0; files + 12.5 + i * 7 < end - 2; i++) {
    final y = files + 12.5 + i * 7;
    if (i == 1) {
      s.box(
        side + 2,
        y - 3,
        s.w - side - 4,
        6,
        c.primary.withValues(alpha: 0.16),
        r: SkinTokens.of(s.skin).selectionRadius / 3,
      );
    }
    s.icon(side + 5, y, 4.4);
    s.text(side + 12, y, 24 + (i * 11) % 18, color: c.textMuted);
    s.text(s.w - 34, y, 6);
    s.text(s.w - 16, y, 9);
    if (s.dividers) s.lineBelow(y + 3.5, side);
  }

  // Transfers, then the status bar.
  s.box(side, end, s.w - side, dock, c.surface);
  s.lineBelow(end, side);
  s.text(side + 5, end + 5, 16, color: c.text);
  s.meter(side + 5, end + 10, s.w - side - 12, 0.6);
  s.box(0, s.h - 6, s.w, 6, c.surface);
  s.lineBelow(s.h - 6);
  s.dot(5, s.h - 3, c.success, 1.2);
  s.text(8, s.h - 3, 22, size: 1.6);
}

void _aircloneCompact(LookSketch s) {
  final c = s.c;
  s.box(0, 0, s.w, s.h, c.surface);
  s.dot(8, 9, c.primary, 3);
  s.text(14, 9, 24, color: c.text, size: 3);
  s.text(6, 20, 16);
  for (var i = 0; i < 5; i++) {
    final y = 30 + i * 14.0;
    s.icon(6, y, 8);
    s.text(18, y - 2, 20 + (i * 9) % 14, color: c.text, size: 2.4);
    s.text(18, y + 2.6, 14, size: 1.8);
    s.lineBelow(y + 7, 6, s.w - 6);
  }
  s.box(0, s.h - 17, s.w, 17, c.surfaceRaised);
  s.lineBelow(s.h - 17);
  for (var i = 0; i < 3; i++) {
    final x = s.w * (i * 2 + 1) / 6;
    if (i == 0) {
      s.box(x - 7, s.h - 14, 14, 7, c.primary.withValues(alpha: 0.25), r: 3.5);
    }
    s.dot(x, s.h - 10.5, i == 0 ? c.primary : c.textMuted, 2);
    s.text(x - 5, s.h - 4, 10, color: i == 0 ? c.text : c.textFaint, size: 1.6);
  }
}

void _aircloneTv(LookSketch s) {
  final c = s.c;
  s.box(0, 0, s.w, s.h, c.surface);
  for (var i = 0; i < 3; i++) {
    final y = 16 + i * 17.0;
    if (i == 0) {
      s.box(8, y - 7, 20, 15, c.primary.withValues(alpha: 0.2), r: 3);
    }
    s.dot(18, y - 1.5, i == 0 ? c.primary : c.textMuted, 2.6);
    s.text(12, y + 4.5, 12, color: i == 0 ? c.text : c.textMuted);
  }
  for (var i = 0; i < 5; i++) {
    final y = 15 + i * 14.5;
    if (i == 0) {
      s.box(35, y - 6, s.w - 43, 12, c.primary, r: 2.5, outline: true);
    }
    s.icon(39, y, 8);
    s.text(52, y - 2, 34 + (i * 13) % 26, color: c.text, size: 2.6);
    s.text(52, y + 2.8, 22, size: 1.8);
  }
}

// -- The Explorer layout ------------------------------------------------------

/// Tabs on top, then address, commands, and places beside large tiles. On a
/// phone the commands are along the bottom; a television has a rail of places.
void drawExplorerLayout(LookSketch s) => switch (s.form) {
  DeviceForm.phone => _explorerCompact(s),
  DeviceForm.tv => _explorerTv(s),
  _ => _explorerWide(s),
};

void _explorerWide(LookSketch s) {
  final c = s.c;
  const side = 38.0;
  // Tabs.
  s.box(0, 0, s.w, s.h, c.surfaceRaised);
  s.box(0, 0, s.w, 10, c.surfaceSunken);
  s.box(3, 2, 36, 10, c.surfaceRaised, r: 2.5);
  s.dot(8, 6.2, c.primary);
  s.text(12, 6.2, 16, color: c.text);
  s.text(46, 6.2, 18);
  s.text(s.w > 140 ? 74 : 70, 6.2, 5);
  s.box(0, 10, s.w, 24, c.surfaceRaised);
  // Back, forward, up; address; search.
  for (var i = 0; i < 3; i++) {
    s.dot(6 + i * 6, 16, i == 0 ? c.text : c.textFaint, 1.4);
  }
  s.box(22, 12.5, s.w - 62, 7, c.surface, r: 2);
  s.box(22, 12.5, s.w - 62, 7, c.border, r: 2, outline: true);
  s.dot(26, 16, c.primary, 1.4);
  s.text(30, 16, 14, color: c.textMuted);
  s.text(47, 16, 18, color: c.textMuted);
  s.box(s.w - 36, 12.5, 32, 7, c.surface, r: 2);
  s.box(s.w - 36, 12.5, 32, 7, c.border, r: 2, outline: true);
  s.text(s.w - 33, 16, 12);
  // Commands.
  s.dot(6, 27, c.primary);
  s.text(9.5, 27, 8, color: c.text);
  for (var i = 0; i < 6; i++) {
    s.dot(25 + i * 6.5, 27, c.textMuted, 1.4);
  }
  s.text(66, 27, 9, color: c.textMuted);
  s.text(80, 27, 9, color: c.textMuted);
  s.text(94, 27, 13, color: c.textMuted);
  s.lineBelow(34);
  // Places.
  s.text(8, 41, 16, color: c.textMuted);
  s.box(2, 46, side - 4, 6.4, c.primary.withValues(alpha: 0.2), r: 1.6);
  s.box(2, 47.2, 1.2, 4, c.primary);
  s.dot(8, 49.2, c.primary);
  s.text(12, 49.2, 14, color: c.text);
  for (var i = 0; i < 4; i++) {
    final y = 57.5 + i * 7.5;
    s.dot(12, y, c.primary, 1.4);
    s.text(16, y, 11 + (i * 5) % 8, color: c.textMuted);
  }
  s.box(side - 0.5, 34, 0.5, s.h - 40, c.border);
  // This PC: groups of tiles, each with how full it is.
  final room = (s.w - side - 12) / 2;
  for (var row = 0; row < 2; row++) {
    final y = 40 + row * 27.0;
    s.text(side + 5, y, 18, color: c.text);
    for (var i = 0; i < 2; i++) {
      final x = side + 5 + i * (room + 2);
      s.icon(x, y + 12, 10);
      s.text(x + 13, y + 8, room - 26, color: c.textMuted);
      s.meter(x + 13, y + 11.5, room - 16, 0.35 + 0.2 * ((row + i) % 3));
      s.text(x + 13, y + 17, room - 22, size: 1.6);
    }
  }
  // Status bar, with the transfers in it.
  s.box(0, s.h - 6, s.w, 6, c.surface);
  s.lineBelow(s.h - 6);
  s.text(4, s.h - 3, 12, size: 1.6);
  s.text(s.w - 46, s.h - 3, 18, size: 1.6);
  s.meter(s.w - 25, s.h - 3.8, 18, 0.5, size: 1.6);
}

void _explorerCompact(LookSketch s) {
  final c = s.c;
  s.box(0, 0, s.w, s.h, c.surface);
  s.box(0, 0, s.w, 15, c.surfaceRaised);
  for (var i = 0; i < 3; i++) {
    s.text(5, 5.5 + i * 2.6, 6, color: c.textMuted, size: 1);
  }
  s.text(15, 8, 20, color: c.text, size: 3);
  s.dot(s.w - 20, 8, c.textMuted, 2.2);
  s.box(s.w - 11.5, 4.8, 6.5, 6.5, c.textMuted, r: 1.6, outline: true);
  s.lineBelow(15);
  for (var i = 0; i < 4; i++) {
    final y = 21 + i * 20.0;
    s.box(4, y - 2, s.w - 8, 17, c.surfaceRaised, r: 2.5);
    s.icon(8, y + 6.5, 10);
    s.text(22, y + 2.5, 18 + (i * 9) % 14, color: c.text, size: 2.4);
    s.meter(22, y + 6, s.w - 32, 0.3 + 0.15 * i);
    s.text(22, y + 11.5, 20, size: 1.8);
  }
  s.box(0, s.h - 14, s.w, 14, c.surfaceRaised);
  s.lineBelow(s.h - 14);
  for (var i = 0; i < 5; i++) {
    final x = s.w * (i * 2 + 1) / 10;
    s.dot(x, s.h - 9, i == 0 ? c.primary : c.textMuted, 1.9);
    s.text(x - 4, s.h - 4, 8, size: 1.5);
  }
}

void _explorerTv(LookSketch s) {
  final c = s.c;
  s.box(0, 0, s.w, s.h, c.surface);
  for (var i = 0; i < 5; i++) {
    final y = 13 + i * 13.0;
    if (i == 0) {
      s.box(8, y - 5, 36, 10, c.primary.withValues(alpha: 0.2), r: 2.5);
    }
    s.dot(14, y, i == 0 ? c.primary : c.textMuted, 2.2);
    s.text(
      19,
      y,
      14 + (i * 5) % 9,
      color: i == 0 ? c.text : c.textMuted,
      size: 2.4,
    );
  }
  s.text(52, 11, 28, color: c.text, size: 3);
  for (var i = 0; i < 6; i++) {
    final x = 52 + (i % 3) * 34.0;
    final y = 18 + (i ~/ 3) * 32.0;
    s.box(x, y, 31, 28, c.surfaceRaised, r: 2.5);
    if (i == 0) s.box(x, y, 31, 28, c.primary, r: 2.5, outline: true);
    s.icon(x + 9.5, y + 9, 12);
    s.text(x + 5, y + 18, 16 + (i * 5) % 6, color: c.text, size: 2.4);
    s.meter(x + 5, y + 22, 21, 0.3 + 0.1 * i);
  }
}

// -- On screen ----------------------------------------------------------------

/// The picture of a layout, [height] high, in the colors of [skin].
class LookPreviewPicture extends StatelessWidget {
  const LookPreviewPicture({
    super.key,
    required this.drawing,
    required this.form,
    required this.skin,
    required this.height,
  });

  final LookDrawing drawing;
  final DeviceForm form;
  final Skin skin;
  final double height;

  @override
  Widget build(BuildContext context) {
    final size = lookSketchSize(form);
    return SizedBox(
      width: height * size.aspectRatio,
      height: height,
      child: CustomPaint(
        painter: _LookPainter(
          drawing: drawing,
          form: form,
          skin: skin,
          brightness: Theme.of(context).brightness,
        ),
      ),
    );
  }
}

class _LookPainter extends CustomPainter {
  const _LookPainter({
    required this.drawing,
    required this.form,
    required this.skin,
    required this.brightness,
  });

  final LookDrawing drawing;
  final DeviceForm form;
  final Skin skin;
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Size size) {
    final c = AircloneColors.forSkin(skin, brightness);
    final units = lookSketchSize(form);
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(Radii.sm),
    );
    canvas
      ..save()
      ..clipRRect(frame)
      ..scale(size.width / units.width, size.height / units.height);
    drawing(LookSketch(canvas, form: form, skin: skin, c: c));
    canvas
      ..restore()
      ..drawRRect(
        frame.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = c.borderStrong,
      );
  }

  @override
  bool shouldRepaint(_LookPainter old) =>
      old.drawing != drawing ||
      old.form != form ||
      old.skin != skin ||
      old.brightness != brightness;
}

/// A skin in a few strokes: its background, a sidebar with something selected
/// the way that skin selects it, and lines of text.
void drawSkinSwatch(LookSketch s) {
  final c = s.c;
  final chrome = s.chrome;
  final solid = chrome.sidebarSelection == SidebarSelection.accentFillPill;
  final inset = chrome.sidebarSelection == SidebarSelection.leftAccentBar
      ? 0.0
      : 5.0;
  s.box(0, 0, s.w, s.h, c.surfaceRaised);
  s.box(0, 0, 62, s.h, c.surface);
  s.box(61, 0, 1, s.h, c.border);
  s.box(
    inset,
    36,
    62 - inset * 2,
    24,
    solid ? c.primary : c.primary.withValues(alpha: 0.2),
    r: inset,
  );
  if (!solid) {
    s.box(inset, inset == 0 ? 36 : 42, 4, inset == 0 ? 24 : 12, c.primary);
  }
  s.text(14, 20, 34, size: 6);
  s.text(14, 48, 34, size: 6, color: solid ? c.onPrimary : c.text);
  s.text(14, 76, 34, size: 6);
  for (var i = 0; i < 3; i++) {
    s.icon(74, 20 + i * 28, 14);
    s.text(96, 20 + i * 28, 50 - i * 9, size: 6, color: c.text);
  }
}

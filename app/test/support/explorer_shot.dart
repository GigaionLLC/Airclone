/// Pictures of the Explorer layout's regions, to look at while building them.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drop targets ask the native side for the engine. In a test nobody is there,
/// and that call fails as soon as real time passes, in whichever test runs by
/// then. This leaves it unanswered instead.
void leaveDropTargetsUnanswered() => TestDefaultBinaryMessengerBinding
    .instance
    .defaultBinaryMessenger
    .setMockMethodCallHandler(
      const MethodChannel('dev.irondash.engine_context'),
      (_) => Completer<Object?>().future,
    );

/// Loads real fonts, so a picture shows text and icons rather than boxes. Text
/// needs a Windows machine; elsewhere it stays boxes and nothing fails.
Future<void> loadExplorerFonts() async {
  leaveDropTargetsUnanswered();
  final text = File(r'C:\Windows\Fonts\segoeui.ttf');
  if (text.existsSync()) {
    final bytes = ByteData.sublistView(text.readAsBytesSync());
    for (final family in [
      'Segoe UI',
      'Segoe UI Variable Text',
      'SF Pro Text',
      'Adwaita Sans',
    ]) {
      await (FontLoader(family)..addFont(Future.value(bytes))).load();
    }
  }
  final fonts = await rootBundle.loadStructuredData<List<(String, String)>>(
    'FontManifest.json',
    (json) async => [
      for (final m in RegExp(
        r'"family":"([^"]+)","fonts":\[\{[^\]]*?"asset":"([^"]+)"',
      ).allMatches(json))
        (m[1]!, m[2]!),
    ],
  );
  for (final (family, asset) in fonts) {
    await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
  }
}

/// Writes the first [RepaintBoundary] on screen (so wrap the whole app in one)
/// to `build/explorer_shots/[name].png`. With [whole] it is the window with
/// everything over it, such as sheets and dialogs.
Future<void> explorerShot(
  WidgetTester t,
  String name, {
  bool whole = false,
}) async {
  final view = t.binding.renderViews.first;
  final boundary = t.renderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  await t.runAsync(() async {
    final image = whole
        ? await (view.debugLayer! as OffsetLayer).toImage(
            Offset.zero & view.size,
          )
        : await boundary.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('build/explorer_shots/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

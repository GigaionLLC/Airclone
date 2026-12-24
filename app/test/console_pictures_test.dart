/// The console below the files in each look, light and dark, in a split window
/// and in the narrowest window that has its button. Nothing may be cut off.
///
/// With `--dart-define=CONSOLE_SHOTS=<folder>` it leaves a picture of each in
/// that folder, which has to be outside of the repository.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/console_pane.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/console_rig.dart';
import 'support/linux_rig.dart' show loadLinuxFonts;
import 'support/mac_rig.dart' show loadMacFonts;
import 'support/shell_harness.dart';

const _folder = String.fromEnvironment('CONSOLE_SHOTS');
const _wanted = _folder != '';

const _looks = {
  'airclone': 'airclone-style',
  'explorer': 'windows-style',
  'mac': 'macos-style',
  'linux': 'linux-style',
};

Future<void> _fonts() async {
  await loadLinuxFonts();
  await loadMacFonts();
  final mono = File(r'C:\Windows\Fonts\consola.ttf');
  if (!mono.existsSync()) return;
  final bytes = ByteData.sublistView(mono.readAsBytesSync());
  await (FontLoader('monospace')..addFont(Future.value(bytes))).load();
}

Future<void> _shot(WidgetTester t, String name) async {
  expect(t.takeException(), isNull, reason: name);
  if (!_wanted) return;
  final view = t.binding.renderViews.first;
  await t.runAsync(() async {
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      Offset.zero & view.size,
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$_folder/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

ConsoleClient _client() => ConsoleClient()
  ..prints = const [
    '          -1 2026-08-14 12:20:00        -1 Coast',
    '          -1 2026-08-21 09:05:00        -1 Mountains',
  ];

void main() {
  if (_wanted) setUpAll(_fonts);
  // Text as wide as real text is, see [pumpShell].
  const text = _wanted ? 1.0 : 0.5;

  Future<void> shadows(Future<void> Function() body) async {
    debugDisableShadows = !_wanted;
    try {
      await body();
    } finally {
      debugDisableShadows = true;
    }
  }

  for (final MapEntry(key: look, value: name) in _looks.entries) {
    for (final b in Brightness.values) {
      testWidgets('$name, ${b.name}', (t) async {
        await shadows(() async {
          final shell = await pumpConsole(
            t,
            look,
            client: _client(),
            brightness: b,
            textScale: text,
          );
          await t.tap(consoleButton);
          await t.pumpAndSettle();
          await shell.enter('lsd');
          await t.enterText(consoleInput(), 'size');
          await t.pump();
          // The suggestions would lie over the output.
          await shell.keys(LogicalKeyboardKey.escape);
          await _shot(t, '$name-${b.name}');
          if (b == Brightness.light) {
            await t.enterText(consoleInput(), 'purge');
            await t.pump();
            await shell.keys(LogicalKeyboardKey.escape);
            await _shot(t, '$name-needs-a-path');
          }
        });
      }, variant: shellPlatform);
    }

    testWidgets('$name, split', (t) async {
      await shadows(() async {
        final shell = await pumpConsole(
          t,
          look,
          client: _client(),
          textScale: text,
          dual: true,
          path: 'Family',
        );
        await shell.pane(1).open(kPhotos, path: 'Trips/2026');
        shell.set(activePaneProvider, 1);
        await t.pumpAndSettle();
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        await shell.enter('lsd');
        await t.enterText(consoleInput(), 'ls');
        await t.pump();
        await shell.keys(LogicalKeyboardKey.escape);
        await _shot(t, '$name-split');
      });
    }, variant: shellPlatform);

    // As it looks while somebody types, with the suggestions open and a folder
    // whose path takes more than one line.
    testWidgets('$name, typing', (t) async {
      const long =
          'Family pictures of the long summer/Trips to the coast and the '
          'islands/2026 with everybody';
      await shadows(() async {
        final shell = await pumpConsole(
          t,
          look,
          client: _client()..folders = {...photoFolders, long: const []},
          textScale: text,
          dual: true,
          size: const Size(1280, 720),
        );
        await shell.pane(1).open(kPhotos, path: long);
        shell.set(activePaneProvider, 1);
        await t.pumpAndSettle();
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        await t.enterText(consoleInput(), 'size');
        await t.pump();
        await _shot(t, '$name-typing-in-a-long-folder');
        await t.enterText(consoleInput(), 'purge');
        await t.pump();
        await _shot(t, '$name-typing-purge-in-a-long-folder');
      });
    }, variant: shellPlatform);

    testWidgets('$name, a low window', (t) async {
      await shadows(() async {
        final shell = await pumpConsole(
          t,
          look,
          client: _client(),
          textScale: text,
          size: const Size(1280, 640),
        );
        shell.set(jobsDockExpandedProvider, true);
        await t.pumpAndSettle();
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        await shell.enter('lsd');
        await _shot(t, '$name-low-window-640px');
      });
    }, variant: shellPlatform);

    testWidgets('$name, narrowest with the button', (t) async {
      await shadows(() async {
        final shell = await pumpConsole(
          t,
          look,
          client: _client(),
          textScale: text,
        );
        var width = 1280.0;
        while (width > 500) {
          await shell.resize(Size(width - 10, 700));
          if (consoleButton.evaluate().isEmpty) break;
          width -= 10;
        }
        expect(width, lessThanOrEqualTo(750), reason: 'a medium window has it');
        // Some layouts change a little later on the way back.
        await shell.resize(const Size(1280, 700));
        await shell.resize(Size(width, 700));
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        expect(find.byType(ConsolePane), findsOneWidget);
        await shell.enter('lsd');
        await _shot(t, '$name-narrowest-${width.round()}px');
      });
    }, variant: shellPlatform);
  }
}

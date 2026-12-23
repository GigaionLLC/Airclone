import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/mac/mac_gallery_view.dart';
import 'package:airclone/src/ui/preview_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _mb = 1024 * 1024;

FilesClient _client() => FilesClient()
  ..folders = {
    '': [
      file('Trips', dir: true),
      file('a.txt'),
      file('b.txt'),
      file('c.txt'),
      file('d.txt'),
      file('huge.txt', size: 50 * _mb),
      file('movie.mp4', size: _mb),
      file('song.mp3', size: _mb),
      file('unsized.txt', size: -1),
      file('z.zip', size: _mb),
    ],
    'Trips': [],
  };

/// The preview goes on loading here: nobody answers it.
Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<Shell> _gallery(WidgetTester t, FilesClient client) async {
  final shell = await pumpMac(t, client: client);
  AppCommands.viewOneLarge.call(shell.scope());
  await _settle(t);
  expect(shell.state(0).viewMode, ViewMode.gallery);
  expect(find.byType(MacGalleryStrip), findsOneWidget);
  return shell;
}

String? _previewed(WidgetTester t) =>
    switch (find.byType(PreviewContent).evaluate().toList()) {
      [final e] => (e.widget as PreviewContent).file.name,
      _ => null,
    };

void main() {
  testWidgets('the arrows step, and what they run past is not loaded', (
    t,
  ) async {
    final shell = await _gallery(t, _client());
    shell.pane(0).selectOnly('a.txt');
    await _settle(t);
    expect(_previewed(t), 'a.txt');
    for (final next in ['b.txt', 'c.txt', 'd.txt']) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump(const Duration(milliseconds: 50));
      expect(shell.state(0).selected, {next});
      expect(_previewed(t), 'a.txt');
    }
    await t.pump(const Duration(milliseconds: 210));
    expect(_previewed(t), 'd.txt');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await _settle(t);
    expect(_previewed(t), 'c.txt');
  }, variant: shellPlatform);

  testWidgets('a card for folders and archives, and a button before a large '
      'download or a player', (t) async {
    final shell = await _gallery(t, _client());
    for (final (name, button) in [
      ('Trips', null),
      ('z.zip', null),
      ('huge.txt', 'Show preview'),
      ('unsized.txt', 'Show preview'),
      ('movie.mp4', 'Play'),
      ('song.mp3', 'Play'),
    ]) {
      shell.pane(0).selectOnly(name);
      await _settle(t);
      expect(_previewed(t), isNull, reason: name);
      final buttons = find.descendant(
        of: find.byType(MacBigPreview),
        matching: find.byType(OutlinedButton),
      );
      expect(buttons, button == null ? findsNothing : findsOneWidget);
      if (button != null) expect(find.text(button), findsOneWidget);
    }
    shell.pane(0).selectOnly('huge.txt');
    await _settle(t);
    await t.tap(find.text('Show preview'));
    await _settle(t);
    expect(_previewed(t), 'huge.txt');
    // Another one is asked about again.
    shell.pane(0).selectOnly('unsized.txt');
    await _settle(t);
    expect(_previewed(t), isNull);
  }, variant: shellPlatform);

  testWidgets('it shows the first and selects nothing by itself', (t) async {
    final shell = await _gallery(t, _client());
    expect(shell.state(0).hasSelection, isFalse);
    expect(
      find.descendant(
        of: find.byType(MacBigPreview),
        matching: find.text('Trips'),
      ),
      findsOneWidget,
    );
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await _settle(t);
    expect(find.byType(Dialog), findsNothing);
  }, variant: shellPlatform);

  testWidgets('a refresh keeps the preview that is there', (t) async {
    final client = _client();
    final shell = await _gallery(t, client);
    shell.pane(0).selectOnly('a.txt');
    await _settle(t);
    final before = t.element(find.byType(PreviewContent));
    await shell.pane(0).refresh();
    await _settle(t);
    expect(t.element(find.byType(PreviewContent)), same(before));
    // One that is gone is not shown any longer.
    client.folders!['']!.removeWhere((e) => e['Name'] == 'a.txt');
    await shell.pane(0).refresh();
    await _settle(t);
    expect(_previewed(t), isNot('a.txt'));
  }, variant: shellPlatform);
}

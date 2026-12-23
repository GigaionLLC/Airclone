/// The preview pane of the macOS Style layout: what it says, and what it does
/// not load by itself.
library;

import 'dart:ui' show Tristate;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/mac/mac_look.dart';
import 'package:airclone/src/ui/mac/mac_preview.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/preview_dialog.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_look_client.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _mb = 1024 * 1024;

Finder _in(Finder what) =>
    find.descendant(of: find.byType(MacPreview), matching: what);

Future<Shell> _start(WidgetTester t, LookClient client, String select) async {
  final shell = await pumpMac(t, client: client);
  shell.set(previewPaneVisibleProvider, true);
  shell.pane(0).selectOnly(select);
  await _rest(t);
  return shell;
}

Future<void> _rest(WidgetTester t) async {
  await t.pump();
  await t.pump(MacStyle.keyWait);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a file, a folder, several, and nothing: its room stays', (
    t,
  ) async {
    final client = LookClient();
    final shell = await _start(t, client, 'a.txt');
    final room = t.getRect(find.byType(MacPreview));
    expect(room.width, MacSizes.preview);
    expect(_in(find.text('Text document - 2.0 KB')), findsOneWidget);
    expect(_in(find.text('Modified')), findsOneWidget);
    expect(_in(find.text('Where')), findsNothing);
    await t.tap(_in(find.text('Show More')));
    await t.pumpAndSettle();
    expect(_in(find.text('Where')), findsOneWidget);
    expect(client.looked, ['a.txt']);

    shell.pane(0).selectOnly('Photos');
    await _rest(t);
    expect(t.getRect(find.byType(MacPreview)), room);
    expect(_in(find.byType(PreviewContent)), findsNothing);
    // How large a folder is, only when asked.
    expect(client.sent('operations/size'), isEmpty);
    await t.tap(_in(find.text('Work Out')));
    await t.pumpAndSettle();
    expect(client.sent('operations/size').single['fs'], 'work:Photos');
    expect(_in(find.text('4.0 KB, 3 files')), findsOneWidget);

    shell.pane(0).toggleSelect('a.txt');
    shell.pane(0).toggleSelect('b.txt');
    await _rest(t);
    expect(_in(find.text('3 items selected')), findsOneWidget);
    // A folder has no size in a listing, so the total is not all of it.
    expect(_in(find.text('at least 4.0 KB')), findsWidgets);

    shell.pane(0).clearSelection();
    await _rest(t);
    expect(_in(find.text('Nothing selected')), findsOneWidget);
    expect(t.getRect(find.byType(MacPreview)), room);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('over 10 MB there is a button first, and not from a disk', (
    t,
  ) async {
    final client = LookClient({
      '': [
        LookClient.entry('large.txt', size: 11 * _mb),
        LookClient.entry('online.txt', size: -1),
        LookClient.entry('small.txt'),
      ],
    });
    final shell = await _start(t, client, 'large.txt');
    expect(client.looked, isEmpty);
    shell.pane(0).selectOnly('online.txt');
    await _rest(t);
    expect(client.looked, isEmpty);
    expect(_in(find.text('Load Preview')), findsOneWidget);
    expect(_in(find.textContaining('0 B')), findsNothing);
    shell.pane(0).selectOnly('large.txt');
    await _rest(t);
    await t.tap(_in(find.textContaining('Load Preview (11')));
    await t.pumpAndSettle();
    expect(client.looked, ['large.txt']);
    // Another one is not asked for with it.
    shell.pane(0).selectOnly('online.txt');
    await _rest(t);
    expect(client.looked, ['large.txt']);

    await shell.pane(0).goTo(kDisk.remote, '');
    shell.pane(0).selectOnly('large.txt');
    await _rest(t);
    expect(_in(find.byType(PreviewContent)), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('nothing plays by itself', (t) async {
    final client = LookClient({
      '': [
        for (final name in ['film.mp4', 'song.mp3']) LookClient.entry(name),
      ],
    });
    final shell = await _start(t, client, 'film.mp4');
    for (final name in ['film.mp4', 'song.mp3']) {
      shell.pane(0).selectOnly(name);
      await _rest(t);
      expect(_in(find.text('Play')), findsOneWidget, reason: name);
      expect(_in(find.byType(PreviewContent)), findsNothing);
    }
  }, variant: shellPlatform);

  testWidgets('a late answer goes nowhere, and a failed one says so', (
    t,
  ) async {
    final client = LookClient();
    final shell = await _start(t, client, 'a.txt');
    final first = t.element(find.byType(PreviewContent));
    shell.pane(0).selectOnly('b.txt');
    await t.pump();
    // The widget that waits for the answer about the first is gone at once.
    expect(first.mounted, isFalse);
    await _rest(t);
    final shown = t.widget<PreviewContent>(find.byType(PreviewContent));
    expect(shown.file.name, 'b.txt');
    // Every request fails in a test.
    expect(_in(find.textContaining('Could not')), findsWidgets);
  }, variant: shellPlatform);

  testWidgets('the gallery has the large picture itself', (t) async {
    final shell = await _start(t, LookClient(), 'a.txt');
    shell.pane(0).setViewMode(ViewMode.gallery);
    shell.pane(0).selectOnly('a.txt');
    await _rest(t);
    expect(_in(find.byType(MacLook)), findsNothing);
    expect(_in(find.text('Text document - 2.0 KB')), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('the buttons at the bottom are for what is selected now', (
    t,
  ) async {
    final shell = await _start(t, LookClient(), 'a.txt');
    await shell.pane(0).toggleExpand('Photos');
    shell.pane(0).selectTreeOnly('Photos/one.txt');
    await _rest(t);
    await t.tap(_in(find.text('Copy')));
    await t.pumpAndSettle();
    final clip = shell.container.read(clipboardControllerProvider);
    expect((clip.parentPath, clip.files.single.name), ('Photos', 'one.txt'));
    expect(clip.isCut, isFalse);
    // One that cannot be used says why.
    final share = t.getSemantics(_in(find.text('Share')));
    expect(share.flagsCollection.isEnabled, Tristate.isFalse);
    await t.tap(_in(find.text('More')));
    await t.pumpAndSettle();
    expect(find.text('Copy "one.txt"'), findsOneWidget);
  }, variant: shellPlatform);
}

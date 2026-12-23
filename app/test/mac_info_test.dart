/// Get Info in the macOS Style layout: it stays about what it was opened for,
/// and leaves out what the remote does not tell.
library;

import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/mac/mac_info.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_look_client.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

final _panel = find.byType(MacInfoPanel);

Finder _in(Finder what) => find.descendant(of: _panel, matching: what);

Future<void> _info(Shell shell) async {
  await keyboardInWindow(shell.tester);
  await shell.press(LogicalKeyboardKey.keyI, ctrl: true);
}

void main() {
  testWidgets('a file: what is known, the rest is left out', (t) async {
    final shell = await pumpMac(
      t,
      client: LookClient({
        '': [
          LookClient.entry('a.txt'),
          LookClient.entry('online.gdoc', size: -1)..remove('ModTime'),
        ],
      }),
    );
    shell.pane(0).selectOnly('a.txt');
    await _info(shell);
    for (final text in ['Kind:', 'Size:', 'Modified:', 'Where:', 'General']) {
      expect(_in(find.text(text)), findsOneWidget, reason: text);
    }
    // Folded until somebody wants it.
    expect(_in(find.text('Extension:')), findsNothing);
    await t.tap(_in(find.text('Name & Extension')));
    await t.pumpAndSettle();
    expect(_in(find.text('txt')), findsOneWidget);
    await t.tap(_in(find.text('General')));
    await t.pumpAndSettle();
    expect(_in(find.text('Kind:')), findsNothing);
    await t.tap(_in(find.text('General')));
    await shell.press(LogicalKeyboardKey.escape);
    expect(_panel, findsNothing);

    shell.pane(0).selectOnly('online.gdoc');
    await _info(shell);
    expect(_in(find.text('Kind:')), findsOneWidget);
    for (final text in ['Size:', 'Modified:', '0 B', 'Unknown']) {
      expect(_in(find.text(text)), findsNothing, reason: text);
    }
  }, variant: shellPlatform);

  testWidgets('it stays about its item, also when that is gone', (t) async {
    final shell = await pumpMac(t, client: LookClient());
    shell.pane(0).selectOnly('a.txt');
    await _info(shell);
    shell.pane(0).selectOnly('b.txt');
    await t.pumpAndSettle();
    expect(_in(find.bySemanticsLabel('a.txt')), findsWidgets);
    expect(_in(find.text('It is not there any more')), findsNothing);
    // The same one again is the same panel; another has its own.
    shell.pane(0).selectOnly('a.txt');
    AppCommands.getInfo.call(shell.scope());
    await t.pumpAndSettle();
    expect(_panel, findsOneWidget);
    shell.pane(0).selectOnly('b.txt');
    AppCommands.getInfo.call(shell.scope());
    await t.pumpAndSettle();
    expect(_panel, findsNWidgets(2));
    // A press brings one to the front, with the keyboard in it.
    String front() =>
        shell.container.read(macInfoProvider).last.picked.single.file.name;
    expect(front(), 'b.txt');
    await t.tapAt(t.getTopLeft(_panel.first) + const Offset(150, 12));
    await t.pump(kDoubleTapTimeout);
    await t.pumpAndSettle();
    expect(front(), 'a.txt');
    await shell.press(LogicalKeyboardKey.delete);
    expect(find.byType(Dialog), findsNothing);

    shell.client.folders!['']!.removeWhere((e) => e['Path'] == 'a.txt');
    await shell.pane(0).refresh();
    await t.pumpAndSettle();
    expect(_in(find.text('It is not there any more')), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('with the keyboard in it, no key reaches the files', (t) async {
    final shell = await pumpMac(t, client: LookClient());
    shell.pane(0).selectOnly('a.txt');
    await _info(shell);
    for (final key in [
      LogicalKeyboardKey.delete,
      LogicalKeyboardKey.f2,
      LogicalKeyboardKey.backspace,
    ]) {
      await shell.press(key);
      expect(find.byType(Dialog), findsNothing, reason: '$key');
    }
    await shell.press(LogicalKeyboardKey.delete, ctrl: true);
    expect(find.byType(Dialog), findsNothing);
    expect(shell.client.writes, isEmpty);
    await shell.press(LogicalKeyboardKey.escape);
    expect(_panel, findsNothing);
    // The files have it back.
    await shell.press(LogicalKeyboardKey.delete);
    expect(find.byType(Dialog), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('a folder, several, the open folder and a remote', (t) async {
    final client = LookClient()
      ..size = {'count': 2, 'bytes': 100, 'sizeless': 1};
    final shell = await pumpMac(t, client: client);
    Future<void> close() async {
      await shell.press(LogicalKeyboardKey.escape);
      expect(_panel, findsNothing);
    }

    shell.pane(0).selectOnly('Photos');
    await _info(shell);
    expect(client.sent('operations/size'), isEmpty);
    await t.tap(_in(find.text('Work Out')));
    await t.pumpAndSettle();
    expect(_in(find.textContaining('at least 100 B, 2 files')), findsOneWidget);
    await close();

    shell.pane(0).toggleSelect('a.txt');
    await _info(shell);
    expect(_in(find.text('Folders:')), findsOneWidget);
    expect(_in(find.text('at least 2.0 KB')), findsWidgets);
    await close();

    shell.pane(0).clearSelection();
    await _info(shell);
    expect(_in(find.text('Items:')), findsOneWidget);
    await close();

    AppCommands.preview.call(shell.scope());
    showMacInfo(shell.scope(place: const CommandPlace(PlaceKind.cloud, kBox)));
    await t.pumpAndSettle();
    expect(_in(find.text('Dropbox')), findsWidgets);
    expect(_in(find.text('Free:')), findsOneWidget);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);
}

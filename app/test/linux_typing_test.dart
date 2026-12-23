/// The search of the Linux Style layout, and that no key pressed in a text field
/// ever reaches the files.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/linux/linux_header.dart';
import 'package:airclone/src/ui/linux/linux_path_field.dart';
import 'package:airclone/src/ui/linux/linux_search_field.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 2048,
};

/// A scan of everything below a folder waits for [scan] when that is set.
class _Client extends ShellClient {
  Completer<void>? scan;
  int scans = 0;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final deep =
        method == 'operations/list' &&
        '${params?['opt']}'.contains('recurse: true');
    if (!deep) return super.rpc(method, params);
    scans++;
    await scan?.future;
    return {
      'list': [for (final all in folders!.values) ...all],
    };
  }
}

_Client _client() => _Client()
  ..folders = {
    '': [
      _entry('Album', dir: true),
      _entry('alpha.txt'),
      _entry('beta.txt'),
      _entry('gamma.txt'),
    ],
    'Album': [_entry('Album/dune.jpg'), _entry('Album/sea.jpg')],
  };

final _search = find.byType(LinuxSearchField);
final _path = find.byType(LinuxPathField);
final _searchText = find.descendant(
  of: _search,
  matching: find.byType(TextField),
);
final _pathText = find.descendant(of: _path, matching: find.byType(TextField));

String _in(WidgetTester t, Finder field) =>
    t.widget<TextField>(field).controller!.text;

Future<void> _letters(WidgetTester t, String word) async {
  for (final c in word.split('')) {
    final focused = FocusManager.instance.primaryFocus!.context;
    final typing =
        focused?.findAncestorWidgetOfExactType<EditableText>() != null ||
        focused?.widget is EditableText;
    if (typing) {
      // As the system does it: at the cursor, over what is selected.
      final edit = t.testTextInput;
      final now = t
          .state<EditableTextState>(
            find.byWidgetPredicate(
              (w) => w is EditableText && w.focusNode.hasFocus,
            ),
          )
          .textEditingValue;
      edit.updateEditingValue(
        TextEditingValue(
          text: now.text.replaceRange(
            now.selection.start,
            now.selection.end,
            c,
          ),
          selection: TextSelection.collapsed(offset: now.selection.start + 1),
        ),
      );
    } else {
      await t.sendKeyEvent(LogicalKeyboardKey(c.codeUnitAt(0)), character: c);
    }
    await t.pumpAndSettle();
  }
}

void main() {
  testWidgets('a letter opens the search and is the first in it', (t) async {
    final client = _client();
    final shell = await pumpLinux(t, client: client);
    expect(_search, findsNothing);
    final before = client.sent('operations/list').length;
    await _letters(t, 'bet');
    expect(_search, findsOneWidget);
    expect(_path, findsNothing);
    expect(_in(t, _searchText), 'bet');
    expect(shell.state(0).filter, 'bet');
    expect(
      [for (final f in shell.state(0).visibleEntries) f.name],
      ['beta.txt'],
    );
    expect(client.sent('operations/list').length, before);
    expect(client.scans, 0, reason: 'never by itself below this folder');
    // In the same place as the path.
    await shell.press(_K.escape);
    expect(_path, findsOneWidget);
    expect(shell.state(0).filter, '');
  }, variant: shellPlatform);

  testWidgets('Escape brings back what was selected', (t) async {
    final shell = await pumpLinux(t, client: _client());
    shell.pane(0).setSelection({'alpha.txt', 'gamma.txt'});
    await t.pumpAndSettle();
    await _letters(t, 'beta');
    // The first result is, so that Enter opens it.
    expect(shell.state(0).selected, {'beta.txt'});
    await shell.press(_K.escape);
    expect(shell.state(0).selected, {'alpha.txt', 'gamma.txt'});

    // What was found and picked stays instead.
    await _letters(t, 'a.txt');
    await shell.press(_K.arrowDown);
    await shell.press(_K.arrowDown);
    expect(shell.state(0).selected, {'beta.txt'});
    await shell.press(_K.escape);
    expect(shell.state(0).selected, {'beta.txt'});
    expect(shell.state(0).path, '');
  }, variant: shellPlatform);

  testWidgets('what is gone meanwhile is not selected again', (t) async {
    final client = _client();
    final shell = await pumpLinux(t, client: client);
    shell.pane(0).setSelection({'alpha.txt', 'gamma.txt'});
    await t.pumpAndSettle();
    await _letters(t, 'beta');
    client.folders![''] = [_entry('beta.txt'), _entry('gamma.txt')];
    await shell.pane(0).refresh();
    await t.pumpAndSettle();
    await shell.press(_K.escape);
    expect(shell.state(0).selected, {'gamma.txt'});
  }, variant: shellPlatform);

  testWidgets('every tab has a search of its own', (t) async {
    final shell = await pumpLinux(t, client: _client());
    shell.pane(0).selectOnly('gamma.txt');
    await t.pumpAndSettle();
    await _letters(t, 'al');
    await shell.press(_K.keyT, ctrl: true);
    expect(_search, findsNothing);
    shell.pane(0).selectOnly('alpha.txt');
    await shell.press(_K.tab, ctrl: true);
    expect(_in(t, _searchText), 'al');
    await shell.press(_K.keyF, ctrl: true);
    await shell.press(_K.escape);
    expect(shell.state(0).selected, {'gamma.txt'});
    expect(shell.container.read(windowTabsProvider).current, 0);
  }, variant: shellPlatform);

  testWidgets('Enter opens the first result', (t) async {
    final shell = await pumpLinux(t, client: _client());
    await _letters(t, 'alb');
    await shell.press(_K.enter);
    expect(shell.state(0).path, 'Album');
    expect(shell.state(0).filter, '');
    expect(_path, findsOneWidget);
    // The keyboard is on the files of the new folder.
    await shell.press(_K.keyA, ctrl: true);
    expect(shell.state(0).selected, {'dune.jpg', 'sea.jpg'});
    // Search is no step of the way back.
    await shell.press(_K.arrowLeft, alt: true);
    expect(shell.state(0).path, '');
    expect(shell.state(0).filter, '');
  }, variant: shellPlatform);

  testWidgets('nothing found: Enter goes on below, and Enter opens that', (
    t,
  ) async {
    final client = _client();
    final shell = await pumpLinux(t, client: client);
    await _letters(t, 'dune');
    expect(shell.state(0).visibleEntries, isEmpty);
    client.scan = Completer();
    await t.sendKeyEvent(_K.enter);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(shell.state(0).search.inSubfolders, isTrue);
    expect(client.scans, 1);
    // It can be stopped while it runs, and started again.
    await t.tap(find.byTooltip('Stop searching'));
    await t.pump();
    expect(shell.state(0).search.status, SearchScanStatus.cancelled);
    client.scan!.complete();
    client.scan = null;
    await t.pumpAndSettle();
    expect(shell.state(0).search.hits, isEmpty);
    await t.tap(find.byTooltip('Search again'));
    await t.pumpAndSettle();
    expect(shell.state(0).search.hits.single.absPath, 'Album/dune.jpg');
    await shell.press(_K.escape);
    expect(shell.state(0).search.inSubfolders, isFalse);
    expect(shell.state(0).path, '');
  }, variant: shellPlatform);

  testWidgets('one press looks below too, and another one no longer', (
    t,
  ) async {
    final client = _client();
    final shell = await pumpLinux(t, client: client);
    await _letters(t, 'se');
    await t.tap(
      find.descendant(of: _search, matching: find.text('With subfolders')),
    );
    await t.pumpAndSettle();
    expect(shell.state(0).search.hits.single.absPath, 'Album/sea.jpg');
    await t.tap(
      find.descendant(of: _search, matching: find.text('This folder')),
    );
    await t.pumpAndSettle();
    expect(shell.state(0).search.inSubfolders, isFalse);
    expect(shell.state(0).filter, 'se');
    // The keyboard never left the field.
    expect(t.widget<TextField>(_searchText).focusNode!.hasPrimaryFocus, isTrue);
    await t.tap(find.byTooltip('Clear the search'));
    await t.pumpAndSettle();
    expect(shell.state(0).filter, '');
    expect(_search, findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('the button opens it and ends it', (t) async {
    final shell = await pumpLinux(t, client: _client());
    await t.tap(find.byTooltip('Search this folder (Ctrl+F)'));
    await t.pumpAndSettle();
    expect(_search, findsOneWidget);
    await _letters(t, 'be');
    expect(shell.state(0).filter, 'be');
    await t.tap(find.byTooltip('End the search (Esc)'));
    await t.pumpAndSettle();
    expect(_search, findsNothing);
    expect(shell.state(0).filter, '');
    // Left without a word it goes by itself.
    await shell.press(_K.keyF, ctrl: true);
    expect(_search, findsOneWidget);
    await shell.press(_K.arrowDown);
    expect(_search, findsNothing);
  }, variant: shellPlatform);

  testWidgets('Down goes to the files, and more letters go on', (t) async {
    final shell = await pumpLinux(t, client: _client());
    await _letters(t, 'a');
    await shell.press(_K.arrowDown);
    expect(
      t.widget<TextField>(_searchText).focusNode!.hasPrimaryFocus,
      isFalse,
    );
    expect(_search, findsOneWidget);
    await _letters(t, 'lp');
    expect(shell.state(0).filter, 'alp');
    // Escape on the files ends it too.
    await shell.press(_K.arrowDown);
    await shell.press(_K.escape);
    expect(_search, findsNothing);
  }, variant: shellPlatform);

  testWidgets('not on All locations, and not with a key held down', (t) async {
    final shell = await pumpLinux(t, client: _client());
    await t.sendKeyDownEvent(_K.controlLeft);
    await t.sendKeyEvent(_K.keyJ, character: 'j');
    await t.sendKeyUpEvent(_K.controlLeft);
    await t.pumpAndSettle();
    expect(_search, findsNothing);
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    await _letters(t, 'a');
    expect(_search, findsNothing);
    expect(shell.state(0).filter, '');
    await shell.press(_K.keyF, ctrl: true);
    expect(_search, findsNothing);
  }, variant: shellPlatform);

  group('no key in a field is for the files:', () {
    for (final inPath in [true, false]) {
      testWidgets(inPath ? 'the path' : 'the search', (t) async {
        final client = _client();
        final shell = await pumpLinux(t, client: client);
        shell.pane(0).setSelection({'alpha.txt', 'beta.txt'});
        await t.pumpAndSettle();
        await shell.press(inPath ? _K.keyL : _K.keyF, ctrl: true);
        final field = inPath ? _pathText : _searchText;
        // The first result is selected with every change of the text, and what was
        // selected before is back when none is left. No key does more than that.
        final fine = [
          {'alpha.txt', 'beta.txt'},
          if (!inPath) {'alpha.txt'},
        ];
        await t.enterText(field, inPath ? 'work:x' : 'txt');
        await t.pumpAndSettle();
        expect(shell.state(0).selected, fine.last);
        for (final (key, ctrl, shift) in [
          (_K.home, false, false),
          (_K.delete, false, false),
          (_K.end, false, false),
          (_K.backspace, false, false),
          (_K.space, false, false),
          (_K.f2, false, false),
          (_K.delete, false, true),
          (_K.keyA, true, false),
          (_K.keyX, true, false),
          (_K.keyD, true, false),
          (_K.keyV, true, false),
          (_K.keyI, true, true),
          (_K.keyS, true, false),
          (_K.keyN, true, true),
        ]) {
          await shell.press(key, ctrl: ctrl, shift: shift);
          final why = '${key.keyLabel} ctrl $ctrl shift $shift';
          expect(
            find.byType(Dialog, skipOffstage: false),
            findsNothing,
            reason: why,
          );
          expect(
            shell.state(0).selected,
            anyOf([for (final f in fine) equals(f)]),
            reason: why,
          );
          expect(
            t.widget<TextField>(field).focusNode!.hasPrimaryFocus,
            isTrue,
            reason: why,
          );
        }
        expect(client.writes, isEmpty);
        expect(
          shell.container.read(clipboardControllerProvider).isEmpty,
          isTrue,
        );
        expect(shell.state(0).path, '');
      }, variant: shellPlatform);
    }

    testWidgets('a letter on a place searches, Delete there does nothing', (
      t,
    ) async {
      final client = _client();
      final shell = await pumpLinux(t, client: client);
      shell.pane(0).selectOnly('alpha.txt');
      await t.pumpAndSettle();
      Focus.of(
        t.element(
          find.descendant(
            of: find.byType(LinuxSidebar),
            matching: find.text('box'),
          ),
        ),
      ).requestFocus();
      await t.pumpAndSettle();
      await shell.press(_K.delete);
      expect(client.writes, isEmpty);
      expect(find.byType(LinuxHeader), findsOneWidget);
      await _letters(t, 'g');
      expect(shell.state(0).filter, 'g');
    }, variant: shellPlatform);
  });
}

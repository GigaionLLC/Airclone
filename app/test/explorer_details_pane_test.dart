/// The details pane of the Explorer layout, in the real window over an engine
/// that answers from memory.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/reconnect.dart';
import 'package:airclone/src/state/remote_about.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/layout_keys.dart';
import 'package:airclone/src/ui/explorer/explorer_command_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane_facts.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_menu_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_status_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_this_pc.dart';
import 'package:airclone/src/ui/inspector_panel.dart'
    show inspectorVisibleProvider;
import 'package:airclone/src/ui/shortcuts_dialog.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_shot.dart';
import 'support/shell_harness.dart';

const _on = <String, Object>{
  'layout_desktop': 'explorer',
  'show_experimental_layouts': true,
  'explorer_details': true,
};

final _details = find.byType(ExplorerDetailsPane);
final _files = find.byType(ExplorerFileArea);
final _pc = find.byType(ExplorerThisPc);

Finder _in(Finder region, String text) =>
    find.descendant(of: region, matching: find.text(text));
Finder _action(String id) => find.byKey(ValueKey('details $id'));

class _Client extends ShellClient {
  Completer<Map<String, dynamic>>? size;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/size') {
      calls.add((method, params ?? const {}));
      return size!.future;
    }
    if (method == 'operations/list' && failing.contains(params?['remote'])) {
      throw Exception(why);
    }
    return super.rpc(method, params);
  }

  final failing = <String>{};
  String why = 'dial tcp: lookup example.invalid: no such host';
}

/// Everything the pane says, label by label.
List<String> _said(WidgetTester t) => [
  for (final w in t.widgetList<Text>(
    find.descendant(of: _details, matching: find.byType(Text)),
  ))
    w.semanticsLabel ?? w.data!,
];

/// The value beside [label].
String _fact(WidgetTester t, String label) {
  final all = _said(t);
  return all[all.indexOf(label) + 1];
}

Map<String, dynamic> _entry(
  String path, {
  bool dir = false,
  int size = 2048,
  String? time = '2026-01-15T10:20:00Z',
}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : size,
  'ModTime': ?time,
};

final _tree = {
  '': [
    _entry('Archive', dir: true),
    _entry('Photos', dir: true),
    _entry('Budget 2026.xlsx', size: 29635584),
    _entry('notes.md'),
    _entry('online.gdoc', size: -1, time: null),
    _entry('song.mp3', size: 4096),
  ],
  'Photos': [_entry('Photos/one.txt'), _entry('Photos/2026', dir: true)],
  'Photos/2026': [_entry('Photos/2026/deep.txt')],
};

extension on Shell {
  Future<void> click(Finder what, {bool ctrl = false}) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(what, kind: PointerDeviceKind.mouse);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> show(ExplorerView view) async {
    container.read(explorerViewProvider.notifier).choose(0, view);
    await tester.pumpAndSettle();
  }
}

Future<(Shell, _Client)> _pump(
  WidgetTester t, {
  Remote? open = kDrive,
  Size size = const Size(1280, 900),
  Map<String, Object> prefs = _on,
  Brightness brightness = Brightness.light,
  double textScale = .5,
  List<Override> overrides = const [],
}) async {
  final client = _Client()..folders = _tree;
  final shell = await pumpShell(
    t,
    skin: Skin.windows,
    size: size,
    open: open,
    prefs: prefs,
    client: client,
    brightness: brightness,
    textScale: textScale,
    overrides: overrides,
  );
  await t.pumpAndSettle();
  return (shell, client);
}

void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (t) async {
      await body(t);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, variant: shellPlatform);

void main() {
  _test('one file: its type, size, date and place, and what to do with it', (
    t,
  ) async {
    final (shell, client) = await _pump(t);
    await shell.click(_in(_files, 'Budget 2026.xlsx'));
    expect(_in(_details, 'Budget 2026.xlsx'), findsOneWidget);
    expect(_fact(t, 'Type'), 'Excel spreadsheet');
    expect(_fact(t, 'Size'), '28 MB');
    expect(_fact(t, 'Date modified'), matches(r'^1/15/2026 \d+:20 [AP]M$'));
    expect(_fact(t, 'Location'), 'work:');
    expect(_fact(t, 'Stored on'), 'work (Google Drive)');
    for (final id in ['preview', 'download', 'copyPath', 'checksums']) {
      expect(_action(id), findsOneWidget, reason: id);
    }
    expect(_action('publicLink'), findsNothing, reason: 'it cannot');

    final copied = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    await shell.click(_action('copyPath'));
    expect(copied, ['work:Budget 2026.xlsx']);

    await shell.click(_in(_files, 'online.gdoc'));
    expect(_fact(t, 'Size'), 'Unknown');
    expect(_fact(t, 'Date modified'), 'Unknown');
    expect(client.writes, isEmpty);
  });

  _test('a folder has a size only once it is asked for', (t) async {
    final (shell, client) = await _pump(t);
    await shell.click(_in(_files, 'Photos'));
    expect(_fact(t, 'Type'), 'File folder');
    expect(client.sent('operations/size'), isEmpty);
    client.size = Completer();
    await t.tap(_in(_details, 'Work out'));
    await t.pump();
    expect(_in(_details, 'Adding up...'), findsOneWidget);
    expect(client.sent('operations/size').single['fs'], 'work:Photos');
    client.size!.complete({'count': 1234, 'bytes': 5 << 20, 'sizeless': 2});
    await t.pumpAndSettle();
    expect(_fact(t, 'Size'), 'at least 5.0 MB');
    expect(_in(_details, 'Adding up...'), findsNothing);
    expect(find.textContaining('1,234 files. Not counting 2 files'), findsOne);

    // Another folder has no answer, and a late one does not land on it.
    client.size = Completer();
    await shell.click(_in(_files, 'Archive'));
    await t.tap(_in(_details, 'Work out'));
    await t.pump();
    await t.tap(_in(_files, 'Photos'), kind: PointerDeviceKind.mouse);
    await t.pump();
    client.size!.completeError(Exception('no'));
    await t.pumpAndSettle();
    expect(_in(_details, 'Work out'), findsOneWidget);
    expect(_in(_details, 'Could not be worked out'), findsNothing);
  });

  _test('several: an honest total, and what they are', (t) async {
    final (shell, _) = await _pump(t);
    await shell.click(_in(_files, 'Photos'));
    for (final name in ['song.mp3', 'online.gdoc', 'notes.md']) {
      await shell.click(_in(_files, name), ctrl: true);
    }
    expect(_in(_details, '4 items selected'), findsOneWidget);
    expect(_fact(t, 'Total size'), 'at least 6.0 KB');
    expect(
      _in(_details, 'Not counting 1 folder and 1 file of unknown size'),
      findsOneWidget,
    );
    expect(_fact(t, 'Folders'), '1');
    expect(_fact(t, 'Music'), '1');
    expect(_action('open'), findsNothing);
    expect(_action('download'), findsOneWidget);
  });

  _test('nothing selected: the open folder, and never a made-up count', (
    t,
  ) async {
    final (shell, client) = await _pump(t);
    expect(_in(_details, 'work'), findsOneWidget);
    expect(_fact(t, 'Type'), 'Google Drive');
    expect(_fact(t, 'Items'), '6');
    expect(_fact(t, 'Files'), '4');
    expect(_fact(t, 'Space free'), '3.0 KB');
    await shell.pane(0).navigateTo('Photos');
    await t.pumpAndSettle();
    expect(_in(_details, 'Photos'), findsOneWidget);
    expect(_fact(t, 'Location'), 'work:');
    expect(_said(t), isNot(contains('Date modified')));
    client.failing.add('Archive');
    await shell.pane(0).navigateTo('Archive');
    await t.pumpAndSettle();
    expect(_fact(t, 'Items'), 'Not loaded');
    expect(_in(_details, 'Work out'), findsNothing);
  });

  _test('a sign-in that stopped working can be renewed from the card', (
    t,
  ) async {
    final (shell, client) = await _pump(
      t,
      overrides: [remoteUsesSignInProvider.overrideWith((_, _) => true)],
    );
    client
      ..why = 'oauth2: "invalid_grant" "Token has been expired or revoked."'
      ..failing.add('Archive');
    await shell.pane(0).navigateTo('Archive');
    await t.pumpAndSettle();
    expect(_in(_files, 'Cannot show Archive'), findsOneWidget);
    expect(
      _in(_files, 'The sign-in for work no longer works.'),
      findsOneWidget,
    );
    expect(_in(_files, 'Sign in again'), findsOneWidget);
    client.failing.clear();
    await shell.click(_in(_files, 'Try again'));
    expect(_in(_files, 'This folder is empty.'), findsOneWidget);
  });

  _test('the tree: an entry below the open folder', (t) async {
    final (shell, _) = await _pump(t);
    await shell.show(ExplorerView.tree);
    await shell.pane(0).expandNode('Photos');
    await t.pumpAndSettle();
    await shell.click(_in(_files, 'one.txt'));
    expect(_in(_details, 'one.txt'), findsOneWidget);
    expect(_fact(t, 'Location'), 'work:Photos');
  });

  _test('a tile on This PC reaches the pane, the bars and the keys', (t) async {
    final (shell, client) = await _pump(t, open: null);
    expect(_in(_details, 'This PC'), findsOneWidget);
    expect(_fact(t, 'Remotes'), '2');
    await shell.click(_in(_pc, 'work'));
    expect(_fact(t, 'Type'), 'Google Drive');
    expect(_fact(t, 'Space used'), '1.0 KB (25%)');
    expect(_fact(t, 'Total size'), '4.0 KB');
    expect(
      _in(find.byType(ExplorerStatusBar), '1 item selected'),
      findsOneWidget,
    );
    final bar = t.element(find.byType(ExplorerCommandBar));
    final scope = explorerScope(bar, bar as WidgetRef);
    expect(scope.place?.remote, kDrive);
    expect(AppCommands.copyPath.blocked(scope), isNull);
    expect(AppCommands.delete.blocked(scope), isNotNull);
    await shell.click(
      find.descendant(
        of: find.byType(ExplorerCommandBar),
        matching: find.byKey(const ValueKey('more')),
      ),
    );
    await shell.click(find.text('Selected item').last);
    expect(find.text('Test connection'), findsWidgets);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(client.writes, isEmpty);

    await shell.click(_action('open'));
    expect(shell.state(0).remote, kDrive);
    expect(
      shell.container.read(explorerPcPickedProvider(0)),
      isNull,
      reason: 'a tile that is not on screen is not what commands act on',
    );
  });

  _test('its width can be dragged, is kept, and gives way', (t) async {
    final (shell, _) = await _pump(
      t,
      prefs: {..._on, 'explorer_details_width': 340.0},
    );
    expect(t.getSize(_details).width, 340);
    final edge = t.getTopLeft(_details) + const Offset(3, 300);
    await t.dragFrom(edge, const Offset(40, 0), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(t.getSize(_details).width, 300);
    await t.dragFrom(
      t.getTopLeft(_details) + const Offset(3, 300),
      const Offset(-900, 0),
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(t.getSize(_details).width, ExplorerDetailsPane.maxWidth);
    final p = await SharedPreferences.getInstance();
    expect(p.getDouble('explorer_details_width'), 480);
    await shell.resize(const Size(961, 700));
    expect(t.getSize(_files).width, greaterThanOrEqualTo(320));
    await shell.resize(const Size(1280, 700));
    expect(t.getSize(_details).width, 480);
    await shell.click(find.byTooltip('Close details'));
    expect(_details, findsNothing);
    expect(shell.container.read(inspectorVisibleProvider), isFalse);
  });

  test('how full it is, as far as it says', () {
    List<String> says(RemoteAbout? a) => [
      for (final f in explorerSpaceFacts(AsyncData(a))) '$f',
    ];
    expect(says(null), ['Space: Not reported']);
    expect(says(const RemoteAbout()), ['Space: Not reported']);
    expect(says(const RemoteAbout(used: 2048)), ['Space used: 2.0 KB']);
    expect(says(const RemoteAbout(total: 4096, free: 1024)), [
      'Space used: 3.0 KB (75%)',
      'Space free: 1.0 KB',
      'Total size: 4.0 KB',
    ]);
    expect('${explorerSpaceFacts(const AsyncLoading())}', contains('Checking'));
  });

  _test('F1 has every key of every command, as the menus spell it', (t) async {
    await _pump(t);
    final page = t.element(find.byType(ExplorerShell));
    final scope = CommandScope(page, page as WidgetRef);
    final lines = [
      for (final (_, rows) in layoutShortcuts(scope))
        for (final (keys, _) in rows) keys,
    ];
    expect(lines.toSet(), hasLength(lines.length), reason: 'none twice');
    for (final c in AppCommands.all.where((c) => c.isIn(scope.spec))) {
      expect(lines, containsAll(explorerKeys.wordsOf(c.id)), reason: c.id);
    }
    expect(
      lines,
      containsAll(['Backspace', 'F4', 'Alt+D', 'F3', 'Alt+Shift+P', 'Ctrl+I']),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.f1);
    await t.pumpAndSettle();
    expect(find.text('Ctrl+Shift+N'), findsOneWidget);
    expect(find.text('Quick Look'), findsNothing);
  });

  for (final b in Brightness.values) {
    _test('pictures, ${b.name}', (t) async {
      await loadExplorerFonts();
      final (shell, client) = await _pump(
        t,
        brightness: b,
        textScale: 1,
        size: const Size(1280, 760),
      );
      Future<void> shot(String what) =>
          explorerShot(t, 'details_${what}_${b.name}');
      await shot('folder');
      await shell.click(_in(_files, 'Budget 2026.xlsx'));
      await shot('one');
      await shell.click(_in(_files, 'song.mp3'), ctrl: true);
      await shell.click(_in(_files, 'Photos'), ctrl: true);
      await shot('many');
      await shell.show(ExplorerView.tree);
      await shell.pane(0).expandNode('Photos');
      await shell.pane(0).expandNode('Photos/2026');
      await shell.pane(0).expandNode('Archive');
      await t.pumpAndSettle();
      await shell.click(_in(_files, 'one.txt'));
      await shot('tree');
      client.failing.add('Archive');
      await shell.pane(0).navigateTo('Archive');
      await t.pumpAndSettle();
      await shot('failed');
      shell.pane(0).goHome();
      await t.pumpAndSettle();
      await shell.click(_in(_pc, 'work'));
      await shot('this_pc');
    });
  }
}

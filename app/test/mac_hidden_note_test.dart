/// Whether macOS Style's list calls a folder empty that has only hidden files.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/mac/mac_list_row.dart';
import 'package:airclone/src/ui/mac/mac_status_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

FilesClient _client() => FilesClient()
  ..folders = {
    '': [
      file('.top', size: 1),
      file('bare', dir: true),
      file('stuff', dir: true),
      file('a.txt', size: 20),
    ],
    'bare': [],
    'stuff': [file('stuff/.env'), file('stuff/.git', dir: true)],
    'stuff/.git': [],
  };

Future<Shell> _open(WidgetTester t, String folder) async {
  final shell = await pumpMac(
    t,
    client: _client(),
    prefs: const {'layout_options_v1': '{"hiddenItems":false}'},
  );
  shell.pane(0).setViewMode(ViewMode.tree);
  await t.pumpAndSettle();
  await clickFile(t, folder);
  await shell.press(LogicalKeyboardKey.arrowRight);
  return shell;
}

List<String> _texts(WidgetTester t, Finder of) => [
  for (final w in t.widgetList<Text>(
    find.descendant(of: of, matching: find.byType(Text)),
  ))
    w.data ?? '',
];

void main() {
  testWidgets('control: one that has nothing is called empty', (t) async {
    await _open(t, 'bare');
    expect(_texts(t, find.byType(MacListNote)), ['Empty folder']);
  }, variant: shellPlatform);

  testWidgets('one with only hidden files says that it has them', (t) async {
    final shell = await _open(t, 'stuff');
    expect(shell.state(0).leftOutIn('stuff'), 2);
    final note = _texts(t, find.byType(MacListNote));
    final status = _texts(t, find.byType(MacStatusBar));
    // The delete it leads to, and all that the question says.
    await shell.press(LogicalKeyboardKey.delete);
    final asked = _texts(t, find.byType(AlertDialog));
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    final purged = [
      for (final (m, p) in shell.client.calls)
        if (m == 'operations/purge') p['remote'],
    ];
    expect(purged, ['stuff']);
    expect(asked.join(' '), isNot(contains('hidden')));
    expect(
      note.single,
      contains('hidden'),
      reason: 'status bar: $status; question: $asked; purged: $purged',
    );
  }, variant: shellPlatform);
}

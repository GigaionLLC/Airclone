/// The details panel has the date and time of a file in full.
/// Its list says only "3w".
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_look_client.dart' show LookClient;
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

void main() {
  testWidgets('the date is written out, also one in the future', (t) async {
    final shell = await pumpMac(
      t,
      client: LookClient({
        '': [
          LookClient.entry('old.txt'),
          {...LookClient.entry('later.txt'), 'ModTime': '2099-03-04T12:06:00Z'},
          {...LookClient.entry('none.txt'), 'ModTime': ''},
        ],
      }),
    );
    shell.set(inspectorVisibleProvider, true);
    shell.pane(0).setViewMode(ViewMode.grid);
    await t.pumpAndSettle();
    Future<String> modified(String name) async {
      shell.pane(0).selectOnly(name);
      await t.pumpAndSettle();
      final column = find.ancestor(
        of: find.descendant(
          of: find.byType(InspectorPanel),
          matching: find.text('Modified'),
        ),
        matching: find.byType(Column),
      );
      return t
          .widgetList<Text>(
            find.descendant(of: column.first, matching: find.byType(Text)),
          )
          .last
          .data!;
    }

    // How it is written depends on the computer the test runs on.
    final written = matches(r'^\d+\D+\d+\D+\d+.* \d+\D\d\d');
    expect(await modified('old.txt'), allOf(written, contains('26')));
    expect(await modified('later.txt'), allOf(written, contains('99')));
    expect(await modified('none.txt'), '—');
  }, variant: shellPlatform);
}

/// A server can call a new folder a success and make none.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/new_folder_action.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shell_harness.dart';

class _Client extends ShellClient {
  bool makes = false;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/mkdir' && makes) {
      folders = {
        '': [
          {'Name': 'Mine', 'Path': 'Mine', 'IsDir': true, 'Size': -1},
        ],
      };
    }
    return super.rpc(method, params);
  }
}

void main() {
  for (final makes in [false, true]) {
    testWidgets(makes ? 'one that is made is no news' : 'then it is said', (
      t,
    ) async {
      final shell = await pumpShell(t, client: _Client()..makes = makes);
      await shell.pane(0).goTo(kDrive, '');
      await t.pumpAndSettle();
      final home = t.element(find.byType(HomeScreen));
      final done = createFolderIn(home, home as WidgetRef, 0);
      await t.pumpAndSettle();
      await t.enterText(find.byType(EditableText).last, 'Mine');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await done;
      await t.pump();
      expect(shell.client.sent('operations/mkdir'), hasLength(1));
      expect(
        find.textContaining('"Mine" was not made'),
        makes ? findsNothing : findsOneWidget,
      );
      await t.pump(const Duration(seconds: 10));
      await t.pumpAndSettle();
    }, variant: shellPlatform);
  }
}

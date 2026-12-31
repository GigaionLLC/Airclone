import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/commands/file_actions.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

/// Lists one file and one folder at the top; the folder answers when told to.
class _Client extends ShellClient {
  final sub = Completer<Map<String, dynamic>>();

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/list') {
      final folder = params?['remote'];
      if (folder == 'Sub') return sub.future;
      if (folder == '') {
        return {
          'list': [
            {'Name': 'Sub', 'Path': 'Sub', 'IsDir': true, 'Size': -1},
            {'Name': 'a.txt', 'Path': 'a.txt', 'IsDir': false, 'Size': 1},
          ],
        };
      }
    }
    return super.rpc(method, params);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // Delete, cut and rename act on the active pane.
  testWidgets('"Open in other pane" does not take the active pane back from a '
      'user who has moved on', (t) async {
    final client = _Client();
    final shell = await pumpShell(t, dual: true, client: client);
    await shell.pane(0).open(kDrive);
    await shell.pane(1).open(kDrive);
    await t.pumpAndSettle();
    final home = t.element(find.byType(HomeScreen));
    unawaited(
      openInOtherPane(home as WidgetRef, 0, kDrive, 'Sub'),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(shell.container.read(activePaneProvider), 1);

    // The user goes back to the first pane while Sub still loads.
    shell.container.read(activePaneProvider.notifier).state = 0;
    client.sub.complete({'list': <Object>[]});
    await t.pumpAndSettle();
    expect(shell.container.read(activePaneProvider), 0);
    expect(shell.state(1).path, 'Sub');
  }, variant: shellPlatform);
}

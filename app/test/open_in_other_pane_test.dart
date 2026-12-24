import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// Lists one file and one folder at the top; the folder answers when told to.
class _Client implements RcloneClient {
  final sub = Completer<Map<String, dynamic>>();

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (params?['remote'] == 'Sub') return sub.future;
    return {
      'list': [
        {'Name': 'Sub', 'Path': 'Sub', 'IsDir': true, 'Size': -1},
        {'Name': 'a.txt', 'Path': 'a.txt', 'IsDir': false, 'Size': 1},
      ],
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // Delete, cut and rename act on the active pane.
  testWidgets('"Open in other pane" does not take the active pane back from a '
      'user who has moved on', (t) async {
    t.view
      ..physicalSize = const Size(1800, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final client = _Client();
    final c = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _FakeEngine(client)),
      ],
    );
    addTearDown(c.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
          home: const Scaffold(
            body: Row(
              children: [
                Expanded(child: BrowserPane(index: 0)),
                Expanded(child: BrowserPane(index: 1)),
              ],
            ),
          ),
        ),
      ),
    );
    const remote = Remote(name: 'gd', type: 'drive', fs: 'gd:');
    await c.read(browserAProvider.notifier).open(remote);
    await c.read(browserBProvider.notifier).open(remote);
    await t.pumpAndSettle();

    await t.tap(find.text('Sub').first, buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Open on the other side'));
    // The other pane shows a spinner, so there is nothing to settle for.
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(c.read(activePaneProvider), 1);

    await t.tap(find.text('a.txt').first);
    await t.pump(const Duration(seconds: 1));
    expect(c.read(activePaneProvider), 0);
    client.sub.complete({'list': <Object>[]});
    await t.pumpAndSettle();
    expect(c.read(browserBProvider).path, 'Sub');
    expect(c.read(activePaneProvider), 0);
  });
}

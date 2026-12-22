import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/sync_source.dart';
import 'package:airclone/src/ui/sync_here_action.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// A source whose top level can be listed but whose files cannot be counted.
class _Client implements RcloneClient {
  final called = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    called.add(method);
    if (method == 'operations/size') {
      throw RcloneException(
        method,
        'Get "https://jo:hunter2@host/a": connection lost',
      );
    }
    return {
      'list': [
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

  testWidgets(
    'a sync whose source cannot be counted runs nothing and says so',
    (t) async {
      t.view
        ..physicalSize = const Size(1400, 1200)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final client = _Client();
      final c = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        ],
      );
      addTearDown(c.dispose);
      c
          .read(syncSourceProvider.notifier)
          .mark(const Remote(name: 'src', type: 'drive', fs: 'src:'), 'Photos');
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => runMarkedSyncInto(
                    context,
                    ref,
                    destRemote: const Remote(
                      name: 'dst',
                      type: 'drive',
                      fs: 'dst:',
                    ),
                    destPath: 'Backup',
                    paneIndex: 0,
                  ),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Run'));
      await t.pumpAndSettle();
      await t.tap(find.text('Run sync'));
      await t.pumpAndSettle();

      expect(find.text('Nothing was synced'), findsOneWidget);
      expect(find.textContaining('connection lost'), findsOneWidget);
      expect(find.textContaining('hunter2'), findsNothing);
      expect(client.called.where((m) => m.startsWith('sync/')), isEmpty);
    },
  );
}

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/folder_tools.dart';
import 'package:airclone/src/ui/mobile_action_sheets.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

class _Client implements RcloneClient {
  final done = <String>[];
  final params = <String, Map<String, dynamic>?>{};
  Object? refuseWith;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    this.params[method] = params;
    if (method == 'operations/mkdir' || method == 'operations/copyurl') {
      if (refuseWith != null) throw refuseWith!;
      done.add('$method ${params!['remote']}');
    }
    return const {'list': <Object>[]};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
  void stop() => state = const EngineUi(phase: EnginePhase.starting);
}

const _remote = Remote(name: 'gd', type: 'drive', fs: 'gd:');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer make(_Client client) {
    final container = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _FakeEngine(client)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  void stop(ProviderContainer c) =>
      (c.read(engineControllerProvider.notifier) as _FakeEngine).stop();

  test('nothing is taken as done while the engine is down', () async {
    final client = _Client();
    final container = make(client);
    stop(container);
    final ops = container.read(fileOpsProvider);
    for (final op in [
      () => ops.newFolder(_remote, '', 'New'),
      () => ops.rename(_remote, 'a.txt', 'b.txt'),
      () => ops.copyUrl(_remote, '', 'https://example.com/a.zip'),
      // It used to answer "0 files, 0 B".
      () => ops.folderSize('gd:'),
    ]) {
      await expectLater(op(), throwsA(isA<RcloneException>()));
    }
    expect(client.done, isEmpty);
  });

  /// The pane, plus buttons for the two actions that start elsewhere.
  Future<ProviderContainer> pump(WidgetTester t, _Client client) async {
    t.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final container = make(client);
    await container.read(browserAProvider.notifier).open(_remote);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Column(
                children: [
                  TextButton(
                    onPressed: () => showCopyUrlDialog(context, ref, 0),
                    child: const Text('from url'),
                  ),
                  TextButton(
                    onPressed: () => showMobileCreateSheet(context, ref, 0),
                    child: const Text('sheet'),
                  ),
                  const Expanded(child: BrowserPane(index: 0)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return container;
  }

  Future<void> enter(WidgetTester t, String text) async {
    await t.enterText(find.byType(TextField).last, text);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
  }

  testWidgets('a new folder that was not made is reported', (t) async {
    final client = _Client();
    final container = await pump(t, client);
    await t.tapAt(const Offset(700, 600), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('New folder').last);
    await t.pumpAndSettle();
    stop(container);
    await enter(t, 'Trips');
    expect(
      find.text("Couldn't create Trips: Engine not ready"),
      findsOneWidget,
    );
  });

  testWidgets('and from the toolbar, with any other failure', (t) async {
    final client = _Client()
      ..refuseWith = RcloneException('operations/mkdir', 'read only');
    await pump(t, client);
    await t.tap(find.byTooltip('New folder').first);
    await t.pumpAndSettle();
    await enter(t, 'Trips');
    expect(
      find.text(
        "Couldn't create Trips: This place can only be read, not changed.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('and from the phone sheet', (t) async {
    final client = _Client()
      ..refuseWith = RcloneException('operations/mkdir', 'read only');
    await pump(t, client);
    await t.tap(find.text('sheet'));
    await t.pumpAndSettle();
    await t.tap(find.text('New folder').last);
    await t.pumpAndSettle();
    await enter(t, 'Trips');
    expect(
      find.text(
        "Couldn't create Trips: This place can only be read, not changed.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('an upload from a URL that did not run is not called done', (
    t,
  ) async {
    final container = await pump(t, _Client());
    await t.tap(find.text('from url'));
    await t.pumpAndSettle();
    stop(container);
    await enter(t, 'https://example.com/a.zip');
    expect(find.text('Uploaded from URL.'), findsNothing);
    expect(
      find.text("Couldn't upload from that URL: Engine not ready"),
      findsOneWidget,
    );
  });

  test('an upload from a URL never replaces a file of that name', () async {
    final client = _Client();
    await make(
      client,
    ).read(fileOpsProvider).copyUrl(_remote, 'in', 'https://example.com/a.zip');
    // The engine names the file itself, so only the engine can check.
    expect(client.params['operations/copyurl'], {
      'fs': 'gd:',
      'remote': 'in',
      'url': 'https://example.com/a.zip',
      'autoFilename': true,
      'noClobber': true,
    });
  });

  testWidgets('its failure carries no credentials', (t) async {
    final client = _Client()
      ..refuseWith = RcloneException(
        'operations/copyurl',
        'Get "https://jo:hunter2@host/a?X-Amz-Signature=abc123": EOF',
      );
    await pump(t, client);
    await t.tap(find.text('from url'));
    await t.pumpAndSettle();
    await enter(t, 'https://jo:hunter2@host/a');
    expect(find.textContaining("Couldn't upload"), findsOneWidget);
    expect(find.textContaining('hunter2'), findsNothing);
    expect(find.textContaining('abc123'), findsNothing);
  });
}

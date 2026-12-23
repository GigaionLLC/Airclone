import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/dedupe_dialog.dart';
import 'package:airclone/src/ui/folder_tools.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// Fails [failing] the way the engine does: quoting the request it made.
class _Client implements RcloneClient {
  String failing = '';
  bool folders = false;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == failing) {
      throw RcloneException(
        method,
        'Post "https://jo:hunter2@host/a?X-Amz-Signature=abc123": EOF',
      );
    }
    return {
      'list': [
        for (final n in ['a.txt', 'b.txt'])
          {
            'Name': n,
            'Path': n,
            'IsDir': folders,
            'Size': 1,
            'Hashes': {'md5': 'same'},
          },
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

const _remote = Remote(name: 'gd', type: 'drive', fs: 'gd:');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(WidgetTester t, _Client client) async {
    t.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final container = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _FakeEngine(client)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(browserAProvider.notifier).open(_remote);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Column(
                children: [
                  TextButton(
                    onPressed: () => confirmEmptyTrash(context, ref, 0),
                    child: const Text('trash'),
                  ),
                  TextButton(
                    onPressed: () => showDedupeDialog(
                      context,
                      client: client,
                      remote: _remote,
                      fs: 'gd:',
                      label: 'gd',
                      basePath: '',
                      onChanged: () async {},
                    ),
                    child: const Text('duplicates'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  void expectRedacted() {
    expect(find.textContaining('EOF'), findsOneWidget);
    expect(find.textContaining('hunter2'), findsNothing);
    expect(find.textContaining('abc123'), findsNothing);
  }

  group('a folder that cannot be listed', () {
    Future<BrowserController> pane(WidgetTester t, _Client client) async {
      t.view
        ..physicalSize = const Size(1400, 900)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final container = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        ],
      );
      addTearDown(container.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: BrowserPane(index: 0)),
          ),
        ),
      );
      final ctrl = container.read(browserAProvider.notifier);
      await ctrl.open(_remote);
      await t.pumpAndSettle();
      return ctrl;
    }

    testWidgets('at first', (t) async {
      await pane(t, _Client()..failing = 'operations/list');
      expectRedacted();
    });

    testWidgets('on a refresh', (t) async {
      final client = _Client();
      final ctrl = await pane(t, client);
      client.failing = 'operations/list';
      await ctrl.refresh();
      await t.pumpAndSettle();
      expect(find.text('a.txt'), findsOneWidget);
      // The bar says it in words; what the engine said is in the tooltip.
      expect(find.textContaining("Couldn't refresh"), findsOneWidget);
      final said = [
        for (final text in t.widgetList<Text>(find.byType(Text)))
          text.data ?? '',
        for (final tip in t.widgetList<Tooltip>(find.byType(Tooltip)))
          tip.message ?? '',
      ];
      expect(said, contains(contains('EOF')));
      for (final secret in ['hunter2', 'abc123']) {
        expect(said, isNot(contains(contains(secret))));
      }
    });

    testWidgets('in the tree', (t) async {
      final client = _Client()..folders = true;
      final ctrl = await pane(t, client);
      ctrl.setViewMode(ViewMode.tree);
      client.failing = 'operations/list';
      await ctrl.expandNode('a.txt');
      await t.pumpAndSettle();
      expectRedacted();
      for (final tip in t.widgetList<Tooltip>(find.byType(Tooltip))) {
        expect(tip.message ?? '', isNot(contains('hunter2')));
      }
    });
  });

  testWidgets('emptying the trash', (t) async {
    await pump(t, _Client()..failing = 'operations/cleanup');
    await tap(t, find.text('trash'));
    await tap(t, find.text('Empty'));
    expect(find.textContaining("Couldn't empty the trash"), findsOneWidget);
    expectRedacted();
  });

  testWidgets('scanning for duplicates', (t) async {
    final client = _Client();
    await pump(t, client);
    client.failing = 'operations/list';
    await tap(t, find.text('duplicates'));
    await tap(t, find.widgetWithText(OutlinedButton, 'Scan'));
    expectRedacted();
  });

  testWidgets('deleting duplicates, which still says so after the new scan', (
    t,
  ) async {
    await pump(t, _Client()..failing = 'operations/deletefile');
    await tap(t, find.text('duplicates'));
    await tap(t, find.widgetWithText(OutlinedButton, 'Scan'));
    await tap(t, find.widgetWithText(FilledButton, 'Delete 1'));
    await tap(t, find.widgetWithText(FilledButton, 'Delete 1').last);
    expect(find.textContaining('1 could not be removed'), findsOneWidget);
    expectRedacted();
  });
}

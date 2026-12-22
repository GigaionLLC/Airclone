/// What the status bar and the details panel say a selection adds up to when
/// some of it has no known size.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:airclone/src/ui/storage_breakdown.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

class _Client implements RcloneClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/list') {
      return {
        'list': [
          {'Name': 'album', 'Path': 'album', 'IsDir': true, 'Size': -1},
          {'Name': 'films', 'Path': 'films', 'IsDir': true, 'Size': -1},
          {'Name': 'a.bin', 'Path': 'a.bin', 'IsDir': false, 'Size': 2048},
          {'Name': 'b.bin', 'Path': 'b.bin', 'IsDir': false, 'Size': 1024},
          {'Name': 'note', 'Path': 'note', 'IsDir': false, 'Size': -1},
        ],
      };
    }
    if (method == 'operations/size') {
      // films holds a file the backend has no size for.
      return '${params?['fs']}'.contains('films')
          ? {'count': 2, 'bytes': 2048, 'sizeless': 1}
          : {'count': 1, 'bytes': 1024, 'sizeless': 0};
    }
    return {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _Client());
}

const _remote = Remote(name: 'gdrive', type: 'drive', fs: 'gdrive:');

void main() {
  late ProviderContainer container;

  Future<void> show(WidgetTester tester, Widget home) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(_FakeEngine.new),
        remotesProvider.overrideWith((ref) => const [_remote]),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: home),
      ),
    );
    await container.read(browserAProvider.notifier).open(_remote);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> select(WidgetTester tester, List<String> names) async {
    final ctrl = container.read(browserAProvider.notifier);
    ctrl.selectOnly(names.first);
    names.skip(1).forEach(ctrl.toggleSelect);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 10));
  }

  testWidgets('status bar', (tester) async {
    await show(tester, const HomeScreen());
    await select(tester, ['a.bin', 'b.bin']);
    expect(find.textContaining('2 selected · 3.0 KB'), findsOneWidget);

    await select(tester, ['a.bin', 'album']);
    expect(find.textContaining('2 selected · at least 2.0 KB'), findsOneWidget);

    await select(tester, ['album', 'films']);
    expect(find.text('5 items   ·   2 selected'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('details panel', (tester) async {
    await show(tester, const Scaffold(body: InspectorPanel()));
    await select(tester, ['a.bin', 'b.bin']);
    expect(find.text('Total 3.0 KB'), findsOneWidget);

    await select(tester, ['a.bin', 'album', 'films', 'note']);
    expect(find.text('Total at least 2.0 KB'), findsOneWidget);
    expect(
      find.text('Not counting 2 folders and 1 file of unknown size'),
      findsOneWidget,
    );

    await select(tester, ['album', 'films']);
    expect(find.text('Total size unknown'), findsOneWidget);
    expect(find.textContaining('0 B'), findsNothing);
    await stop(tester);
  });

  testWidgets('storage breakdown counts files without a size as missing', (
    tester,
  ) async {
    await show(
      tester,
      Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () => showStorageBreakdown(context, ref, 0),
          child: const Text('go'),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('2 folders · at least 3.0 KB total'), findsOneWidget);
    expect(find.text('at least 2.0 KB'), findsOneWidget);
    expect(find.text('1.0 KB'), findsOneWidget);
    await stop(tester);
  });
}

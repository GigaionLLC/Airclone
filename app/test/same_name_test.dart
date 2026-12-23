/// Google Drive allows two files, or two folders, with one name in one folder.
/// rclone addresses by path, so it cannot aim at one of them.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/dedupe_dialog.dart';
import 'package:airclone/src/ui/delete_action.dart';
import 'package:airclone/src/ui/quick_look.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// Folders end in `/`. Every file has the same content.
class _Client implements RcloneClient {
  _Client(this.paths);
  final List<String> paths;
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/list') {
      calls.add('$method ${params?['remote'] ?? params?['srcRemote'] ?? ''}');
      return const {};
    }
    return {
      'list': [
        for (final p in paths)
          {
            'Name': p.replaceAll('/', ''),
            'Path': p.replaceAll('/', ''),
            'IsDir': p.endsWith('/'),
            'Size': 1,
            'Hashes': {'md5': 'same'},
          },
      ],
    };
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      const ObjectRef('http://127.0.0.1:1/x', {});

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

  ProviderContainer make(_Client client) {
    final container = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _FakeEngine(client)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<void> pump(WidgetTester t, ProviderContainer c, Widget body) async {
    t.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
          home: Scaffold(body: body),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  final caution = find.textContaining("can't be told apart");

  Future<BrowserController> pane(WidgetTester t, _Client client) async {
    final container = make(client);
    final ctrl = container.read(browserAProvider.notifier);
    await ctrl.open(_remote);
    await pump(t, container, const BrowserPane(index: 0));
    return ctrl;
  }

  Future<void> menuDelete(WidgetTester t, Finder row) async {
    await t.tapAt(t.getCenter(row), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
  }

  testWidgets('deleting one of two says it may take the other', (t) async {
    await pane(t, _Client(['a.txt', 'a.txt', 'b.txt']));
    await menuDelete(t, find.text('a.txt').first);
    expect(find.text('Delete "a.txt"?'), findsOneWidget);
    expect(caution, findsOneWidget);
    expect(find.textContaining('Another file here'), findsOneWidget);
  });

  testWidgets('and so for a folder', (t) async {
    await pane(t, _Client(['Trip/', 'Trip/', 'b.txt']));
    await menuDelete(t, find.text('Trip').first);
    expect(find.textContaining('Another folder here'), findsOneWidget);
  });

  testWidgets('deleting both, or a name used once, says nothing', (t) async {
    // A file and a folder with one name are told apart.
    final client = _Client(['a.txt', 'a.txt', 'b/', 'b']);
    final ctrl = await pane(t, client);
    await menuDelete(t, find.text('b').first);
    expect(find.text('Cancel'), findsOneWidget);
    expect(caution, findsNothing);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    ctrl.selectOnly('a.txt'); // the selection goes by name: both rows
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    expect(find.text('Delete 2 files?'), findsOneWidget);
    expect(caution, findsNothing);
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    // Deleting several is a job, and those are polled.
    final container = ProviderScope.containerOf(
      t.element(find.byType(BrowserPane)),
    );
    await t.pumpWidget(const SizedBox());
    container.dispose();
    expect(client.calls.where((c) => c.contains('delete')), [
      'operations/deletefile a.txt',
      'operations/deletefile a.txt',
    ]);
  });

  testWidgets('Quick Look says it too, until only one is left', (t) async {
    final client = _Client([]);
    await pump(
      t,
      make(client),
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showQuickLook(context, _remote, '', [
            for (var i = 0; i < 2; i++)
              // Not const: two entries, as two rows of a listing are.
              RcloneFile(name: 'a.bin', path: 'a.bin', isDir: false, size: i),
          ], 0),
          child: const Text('open'),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    expect(caution, findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    expect(find.text('Delete "a.bin"?'), findsOneWidget);
    expect(caution, findsNothing);
  });

  test('a whole big folder is checked quickly', () {
    final files = [
      for (var i = 0; i < 50000; i++)
        RcloneFile(name: '$i', path: '$i', isDir: false),
    ];
    final clock = Stopwatch()..start();
    final shared = sharingNames([
      for (final f in files) (parentPath: '', file: f),
    ], (_) => [...files, files.first]);
    expect([for (final f in shared) f.name], ['0']);
    expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('renaming one of two is refused', () async {
    final client = _Client(['a.txt', 'a.txt']);
    await expectLater(
      make(client).read(fileOpsProvider).rename(_remote, 'a.txt', 'b.txt'),
      throwsA(
        isA<RcloneException>().having(
          (e) => e.message,
          'message',
          contains("can't be told apart"),
        ),
      ),
    );
    expect(client.calls, isEmpty);
  });

  testWidgets('Find duplicates leaves them out and says so', (t) async {
    final client = _Client(['a.txt', 'a.txt', 'b.txt', 'c.txt']);
    await pump(
      t,
      make(client),
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showDedupeDialog(
            context,
            client: client,
            remote: _remote,
            fs: 'gd:',
            label: 'gd',
            basePath: '',
            onChanged: () async {},
          ),
          child: const Text('open'),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Scan'));
    await t.pumpAndSettle();
    expect(find.text('a.txt'), findsNothing);
    expect(find.text('b.txt'), findsOneWidget);
    expect(find.text('c.txt'), findsOneWidget);
    expect(find.textContaining('2 files were left out'), findsOneWidget);
  });
}

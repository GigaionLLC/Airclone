import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/recent_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/task_kind.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/ui/backup_actions.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// Answers every folder at once, except on the slow remote, whose listings
/// wait for the test.
class _Client implements RcloneClient {
  final slow = <Completer<void>>[];

  void answerSlow() {
    for (final c in [...slow]) {
      if (!c.isCompleted) c.complete();
    }
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/list') return const {};
    if (params!['fs'] == 'slow:') {
      slow.add(Completer<void>());
      await slow.last.future;
    }
    return {
      'list': [
        {'Name': 'x.txt', 'Path': 'x.txt', 'IsDir': false, 'Size': 1},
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
  @override
  Future<void> bootstrap() async {}
}

class _Favorites extends BookmarksController {
  @override
  List<Bookmark> build() => const [
    Bookmark(name: 'slow', type: 'drive', fs: 'slow:', path: 'deep/photos'),
  ];
}

class _Recents extends RecentLocations {
  @override
  List<RecentLocation> build() => const [
    RecentLocation(remote: _slow, path: 'deep/work'),
  ];
}

const _slow = Remote(name: 'slow', type: 'drive', fs: 'slow:');
const _quick = Remote(name: 'quick', type: 'drive', fs: 'quick:');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer make(_Client client) {
    final container = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        bookmarksProvider.overrideWith(_Favorites.new),
        recentLocationsProvider.overrideWith(_Recents.new),
        remotesProvider.overrideWith((ref) async => const [_slow, _quick]),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<void> pump(WidgetTester t, ProviderContainer c, Widget home) async {
    t.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: AppTheme.light(), home: home),
      ),
    );
    await t.pump(const Duration(seconds: 1));
  }

  /// Two tabs, [first] on the quick remote. [open] opens a folder on the slow
  /// one in the second; the user goes back to the first before it answers.
  Future<void> check(
    WidgetTester t,
    ProviderContainer container,
    _Client client,
    BrowserController ctrl,
    String folder,
    Future<void> Function() open,
  ) async {
    await ctrl.open(_quick);
    ctrl.newTab();
    await t.pump();
    await open();
    ctrl.switchTab(0);
    client.answerSlow();
    await t.pump();
    client.answerSlow();
    await t.pump(const Duration(seconds: 1));
    expect(ctrl.state.remote, _quick);
    expect(ctrl.state.path, isEmpty);
    ctrl.switchTab(1);
    expect(ctrl.state.remote, _slow);
    expect(ctrl.state.path, folder);
    expect(ctrl.state.entries, isNotEmpty);
    // The page starts pollers, which must stop before the test ends.
    await t.pumpWidget(const SizedBox());
    container.dispose();
  }

  for (final (label, folder) in [
    ('slow/deep/photos', 'deep/photos'),
    ('slow/deep/work', 'deep/work'),
  ]) {
    testWidgets('$label from the command palette stays in its tab', (t) async {
      final client = _Client();
      final container = make(client);
      await pump(t, container, const HomeScreen());
      final ctrl = container.read(browserAProvider.notifier);
      await check(t, container, client, ctrl, folder, () async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.keyK);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pump(const Duration(seconds: 1));
        await t.enterText(find.byType(TextField).last, label);
        await t.pump();
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pump(const Duration(seconds: 1));
      });
    });
  }

  testWidgets('a backup opened for restore stays in its tab', (t) async {
    final client = _Client();
    final container = make(client);
    late WidgetRef ref;
    await pump(
      t,
      container,
      Consumer(
        builder: (_, r, _) {
          ref = r;
          return const SizedBox();
        },
      ),
    );
    final ctrl = container.read(browserBProvider.notifier);
    await check(t, container, client, ctrl, 'Backups/Docs', () async {
      unawaited(
        openBackupForRestore(
          ref,
          const TransferTask(
            id: '1',
            name: 'Back up Docs',
            srcFs: 'local:Docs',
            srcLabel: 'local:Docs',
            dstFs: 'slow:Backups/Docs',
            dstLabel: 'slow:Backups/Docs',
            options: TransferOptions(),
            kind: TaskKind.backup,
          ),
        ),
      );
      await t.pump();
    });
  });
}

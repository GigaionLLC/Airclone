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

/// Folders end in `/`.
const _paths = ['Docs/', 'Other/', 'a.txt', 'Docs/a.txt', 'Other/a.txt'];

class _Client implements RcloneClient {
  /// Listings of `Docs` wait here until the test completes it.
  Completer<void>? hold;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/list') return const {};
    final folder = params!['remote'] as String;
    final all = (params['opt'] as Map)['recurse'] == true;
    if (folder == 'Docs' && hold != null) await hold!.future;
    return {
      'list': [
        for (final p in _paths)
          if (p.replaceFirst(RegExp(r'/$'), '') case final bare
              when all || _parent(bare) == folder)
            {
              'Name': bare.split('/').last,
              'Path': bare,
              'IsDir': p.endsWith('/'),
              'Size': 1,
            },
      ],
    };
  }

  static String _parent(String p) =>
      p.contains('/') ? p.substring(0, p.lastIndexOf('/')) : '';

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

  /// Searches for `a.txt`, asks to be shown the one in Docs, does [meanwhile]
  /// while Docs is still loading, then lets it load.
  Future<BrowserController> show(
    WidgetTester t, {
    FutureOr<void> Function(BrowserController ctrl)? meanwhile,
  }) async {
    t.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final client = _Client();
    final container = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _FakeEngine(client)),
      ],
    );
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    await ctrl.open(_remote);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
          home: const Scaffold(body: BrowserPane(index: 0)),
        ),
      ),
    );
    ctrl
      ..setFilter('a.txt')
      ..setSearchScope(SearchScope.subfolders);
    await t.pumpAndSettle();
    final i = ctrl.state.search.hits.indexWhere((h) => h.parentPath == 'Docs');
    await t.tapAt(
      t.getCenter(find.text('a.txt').hitTestable().at(i + 1)),
      buttons: kSecondaryButton,
    );
    await t.pumpAndSettle();
    client.hold = Completer<void>();
    await t.tap(find.text('Show in folder'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(ctrl.state.path, 'Docs');
    await meanwhile?.call(ctrl);
    await t.pump();
    client.hold!.complete();
    await t.pumpAndSettle();
    return ctrl;
  }

  testWidgets('selects the file in its folder', (t) async {
    final ctrl = await show(t);
    expect(ctrl.state.path, 'Docs');
    expect(ctrl.state.selected, {'a.txt'});
  });

  testWidgets('not in a folder the user went to instead', (t) async {
    final ctrl = await show(t, meanwhile: (c) => c.navigateTo('Other'));
    expect(ctrl.state.path, 'Other');
    expect(ctrl.state.entries.single.name, 'a.txt');
    expect(ctrl.state.selected, isEmpty);
  });

  testWidgets('not in another tab', (t) async {
    final ctrl = await show(
      t,
      meanwhile: (c) async {
        c.newTab();
        await c.open(_remote);
      },
    );
    expect(ctrl.state.path, isEmpty);
    expect(ctrl.state.entries, hasLength(3));
    expect(ctrl.state.selected, isEmpty);
  });

  testWidgets('not a row the user has filtered out by then', (t) async {
    final ctrl = await show(t, meanwhile: (c) => c.setFilter('zzz'));
    expect(ctrl.state.selected, isEmpty);
    ctrl.setFilter('');
    expect(ctrl.state.selectedEntries, isEmpty);
  });

  test('a letter typed in the gallery selects nothing it hides', () async {
    final container = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _FakeEngine(_Client())),
      ],
    );
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    await ctrl.open(_remote);
    ctrl
      ..setViewMode(ViewMode.media)
      ..selectOnly('Docs');
    expect(ctrl.state.selectedEntries, isEmpty);
  });
}

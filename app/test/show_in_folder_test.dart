import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// A pane over the client, searching subfolders for `a.txt` and ready to be
  /// sent to the hit in `Docs`.
  ({ProviderContainer c, BrowserController ctrl, _Client client}) pane() {
    final client = _Client();
    final container = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _FakeEngine(client)),
      ],
    );
    addTearDown(container.dispose);
    final ctrl = container.read(browserAProvider.notifier);
    return (c: container, ctrl: ctrl, client: client);
  }

  Future<({ProviderContainer c, BrowserController ctrl, _Client client})> show(
    FutureOr<void> Function(BrowserController ctrl)? meanwhile,
  ) async {
    final p = pane();
    await p.ctrl.open(_remote);
    p.ctrl
      ..setFilter('a.txt')
      ..setSearchScope(SearchScope.subfolders);
    for (
      var i = 0;
      i < 400 && p.ctrl.state.search.status != SearchScanStatus.done;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(
      p.ctrl.state.search.hits.where((h) => h.parentPath == 'Docs'),
      isNotEmpty,
    );
    p.client.hold = Completer<void>();
    final show = p.ctrl.showEntry('Docs', 'a.txt');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(p.ctrl.state.path, 'Docs');
    await meanwhile?.call(p.ctrl);
    p.client.hold!.complete();
    await show;
    return p;
  }

  test('selects the file in its folder', () async {
    final p = await show(null);
    expect(p.ctrl.state.path, 'Docs');
    expect(p.ctrl.state.selected, {'a.txt'});
  });

  test('not in a folder the user went to instead', () async {
    final p = await show((c) => c.navigateTo('Other'));
    expect(p.ctrl.state.path, 'Other');
    expect(p.ctrl.state.entries.single.name, 'a.txt');
    expect(p.ctrl.state.selected, isEmpty);
  });

  test('not in another tab', () async {
    final p = await show((c) async {
      c.newTab();
      await c.open(_remote);
    });
    expect(p.ctrl.state.path, isEmpty);
    expect(p.ctrl.state.entries, hasLength(3));
    expect(p.ctrl.state.selected, isEmpty);
  });

  test('not a row the user has filtered out by then', () async {
    final p = await show((c) => c.setFilter('zzz'));
    expect(p.ctrl.state.selected, isEmpty);
    p.ctrl.setFilter('');
    expect(p.ctrl.state.selectedEntries, isEmpty);
  });

  test('a letter typed in the gallery selects nothing it hides', () async {
    final p = pane();
    await p.ctrl.open(_remote);
    p.ctrl
      ..setViewMode(ViewMode.media)
      ..selectOnly('Docs');
    expect(p.ctrl.state.selectedEntries, isEmpty);
  });
}

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/ui/selection_actions.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// Records deletes, refuses the names in [refuse], and lists what is left.
class _Client implements RcloneClient {
  _Client(this.items, {this.refuse = const {}});

  /// Name to whether it is a folder.
  final Map<String, bool> items;
  final Set<String> refuse;
  final deleted = <String>[];
  int lists = 0;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    switch (method) {
      case 'operations/list':
        lists++;
        return {
          'list': [
            for (final e in items.entries)
              {'Name': e.key, 'Path': e.key, 'IsDir': e.value, 'Size': 1},
          ],
        };
      case 'operations/purge' || 'operations/deletefile':
        final name = params!['remote'] as String;
        if (refuse.contains(name)) throw Exception('permission denied');
        expect(items[name], method == 'operations/purge');
        items.remove(name);
        deleted.add(name);
    }
    return const {};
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

const _remote = Remote(name: 'cloud', type: 'drive', fs: 'cloud:');

/// A real pane over [client], with all its items selected, and the shared
/// selection delete pressed.
Future<ProviderContainer> _pressDelete(
  WidgetTester t,
  _Client client,
) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final container = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _FakeEngine(client)),
    ],
  );
  final ctrl = container.read(browserAProvider.notifier);
  await ctrl.open(_remote);
  ctrl.selectAll();
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => selectionDelete(context, ref, 0),
              child: const Text('delete'),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text('delete'));
  await t.pumpAndSettle();
  return container;
}

Future<void> _confirm(WidgetTester t) async {
  await t.tap(find.widgetWithText(FilledButton, 'Delete'));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('one failure does not stop the rest, and is reported', (t) async {
    final client = _Client(
      {'a.txt': false, 'b.txt': false, 'c.txt': false},
      refuse: {'a.txt'},
    );
    final c = await _pressDelete(t, client);
    final before = client.lists;
    await _confirm(t);
    expect(t.takeException(), isNull);
    expect(client.deleted, ['b.txt', 'c.txt']);
    expect(client.lists, greaterThan(before));
    expect(find.textContaining("Couldn't delete a.txt"), findsOneWidget);
    expect(find.text('b.txt'), findsNothing);
    await t.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('the warning says when folders are in the selection', (t) async {
    final client = _Client({'Photos': true, 'a.txt': false, 'b.txt': false});
    final c = await _pressDelete(t, client);
    expect(find.textContaining('everything inside'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(client.deleted, isEmpty);
    await t.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('a files-only selection does not mention folders', (t) async {
    final client = _Client({'a.txt': false, 'b.txt': false});
    final c = await _pressDelete(t, client);
    expect(find.text('Delete 2 files?'), findsOneWidget);
    expect(find.textContaining('everything inside'), findsNothing);
    await _confirm(t);
    expect(client.deleted, ['a.txt', 'b.txt']);
    expect(find.textContaining("Couldn't"), findsNothing);
    await t.pumpWidget(const SizedBox());
    c.dispose();
  });
}

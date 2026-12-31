import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/ui/explorer/explorer_command_bar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

/// The invariant this file guards (tree-view plan §2.2, and the v0.5.0 race it
/// descends from): pane operations used to build their target as
/// `state.path + entry name`, so a listing that did not match `state.path`
/// produced a preview 404 and a copy that failed "object not found". A tree
/// holds MANY folders' listings at once while `state.path` stays the root — so
/// every operation started from a tree row must derive its path from that
/// row's own parent. These tests act on a row three levels deep and assert the
/// RPC that reaches rclone names the deep path while `state.path` is `''`.
///
/// Listings are answered per folder so the fake is a small filesystem:
///
///     /            A/
///     A/           B/  x.txt
///     A/B/         C/  y.txt
///     A/B/C/       deep.txt
class _TreeClient extends ShellClient {
  _TreeClient({this.otherRootNames = const [], this.xInAB = false});

  /// What the OTHER pane's remote lists at its root (collision fodder).
  final List<String> otherRootNames;

  /// Whether A/B also has an x.txt, beside y.txt.
  final bool xInAB;
  final log = <({String method, Map<String, dynamic>? params})>[];

  static const _fs = <String, List<Map<String, dynamic>>>{
    '': [
      {'Name': 'A', 'Path': 'A', 'IsDir': true, 'Size': -1},
    ],
    'A': [
      {'Name': 'B', 'Path': 'A/B', 'IsDir': true, 'Size': -1},
      {'Name': 'x.txt', 'Path': 'A/x.txt', 'IsDir': false, 'Size': 1},
    ],
    'A/B': [
      {'Name': 'C', 'Path': 'A/B/C', 'IsDir': true, 'Size': -1},
      {'Name': 'y.txt', 'Path': 'A/B/y.txt', 'IsDir': false, 'Size': 2},
    ],
    'A/B/C': [
      {'Name': 'deep.txt', 'Path': 'A/B/C/deep.txt', 'IsDir': false, 'Size': 3},
    ],
  };

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    log.add((method: method, params: params));
    switch (method) {
      case 'operations/list':
        if (params?['fs'] == 'box:') {
          return {
            'list': [
              for (final n in otherRootNames)
                {'Name': n, 'Path': n, 'IsDir': false, 'Size': 9},
            ],
          };
        }
        final path = (params?['remote'] ?? '') as String;
        return {
          'list': [
            ...(_fs[path] ?? const []),
            if (xInAB && path == 'A/B')
              {'Name': 'x.txt', 'Path': 'A/B/x.txt', 'IsDir': false, 'Size': 2},
          ],
        };
      case 'operations/movefile':
      case 'operations/copyfile':
      case 'operations/deletefile':
      case 'operations/purge':
        return const {};
      case 'job/status':
        return const {'finished': true, 'success': true};
    }
    return super.rpc(method, params);
  }
}

/// Pumps a full-width pane A rooted at [kDrive], switched to the tree view
/// with A, A/B and A/B/C expanded — so `deep.txt` is on screen three levels
/// below a `state.path` that is still the remote root.
Future<ProviderContainer> _pumpDeepTree(
  WidgetTester tester,
  _TreeClient client, {
  bool dual = false,
}) async {
  final shell = await pumpShell(
    tester,
    prefs: const {
      'layout_desktop': 'explorer',
      'show_experimental_layouts': true,
    },
    open: null,
    dual: dual,
    size: const Size(1400, 900),
    client: client,
  );
  final container = shell.container;
  final ctrl = container.read(browserAProvider.notifier);
  await ctrl.open(kDrive);
  container.read(explorerViewProvider.notifier).choose(0, ExplorerView.tree);
  await ctrl.expandNode('A');
  await ctrl.expandNode('A/B');
  await ctrl.expandNode('A/B/C');
  await tester.pumpAndSettle();
  expect(find.text('deep.txt'), findsOneWidget);
  expect(container.read(browserAProvider).path, '');
  return container;
}

Future<void> _unmount(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(const SizedBox());
}

/// Opens the right-click menu of the row named [name].
Future<void> _openRowMenu(WidgetTester tester, String name) async {
  await tester.tap(
    find.text(name).last,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'rename from a row three levels deep targets the row\'s own parent, '
    'not state.path',
    (tester) async {
      final client = _TreeClient();
      final container = await _pumpDeepTree(tester, client);

      await _openRowMenu(tester, 'deep.txt');
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'renamed.txt');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final mv = client.log.where((c) => c.method == 'operations/movefile');
      expect(mv, hasLength(1), reason: 'exactly one rename RPC');
      expect(mv.single.params!['srcRemote'], 'A/B/C/deep.txt');
      expect(mv.single.params!['dstRemote'], 'A/B/C/renamed.txt');
      // The rename re-listed the row's OWN folder, not the root.
      final relists = client.log
          .where((c) => c.method == 'operations/list')
          .map((c) => c.params!['remote'])
          .toList();
      expect(relists.last, 'A/B/C');
      await _unmount(tester, container);
    },
  );

  testWidgets('delete from a deep row deletes the deep path', (tester) async {
    final client = _TreeClient();
    final container = await _pumpDeepTree(tester, client);

    await _openRowMenu(tester, 'deep.txt');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    // The confirm dialog's commit button carries the same label.
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    final del = client.log.where((c) => c.method == 'operations/deletefile');
    expect(del, hasLength(1));
    expect(del.single.params!['remote'], 'A/B/C/deep.txt');
    // Never the root-relative name the old code would have built.
    expect(client.log.any((c) => c.params?['remote'] == 'deep.txt'), isFalse);
    await _unmount(tester, container);
  });

  Future<ProviderContainer> openDualTree(
    WidgetTester tester,
    _TreeClient client, {
    required List<String> selected,
  }) async {
    final container = await _pumpDeepTree(tester, client, dual: true);
    final ctrlB = container.read(browserBProvider.notifier);
    await ctrlB.open(kBox);
    await tester.pumpAndSettle();
    container.read(activePaneProvider.notifier).state = 0;
    final ctrl = container.read(browserAProvider.notifier);
    for (final path in selected) {
      ctrl.toggleTreeSelect(path);
    }
    await tester.pumpAndSettle();
    expect(container.read(browserAProvider).tree.selected, selected.toSet());
    return container;
  }

  Future<void> tapCopyToOther(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(ExplorerCommandBar),
        matching: find.byKey(const ValueKey('copyToOther')),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> copiesOf(_TreeClient client) => [
    for (final c in client.log.where((c) => c.method == 'operations/copyfile'))
      '${c.params!['srcRemote']} -> ${c.params!['dstRemote']}',
  ];

  List<Object?> copyConfigsOf(_TreeClient client) => [
    for (final c in client.log.where((c) => c.method == 'operations/copyfile'))
      c.params!['_config'],
  ];

  testWidgets(
    'a selection spanning two folders copies each from its own parent and '
    'asks once per source folder',
    (tester) async {
      // The other pane holds both names, so EACH group collides.
      final client = _TreeClient(otherRootNames: const ['x.txt', 'y.txt']);
      final container = await openDualTree(
        tester,
        client,
        selected: const ['A/x.txt', 'A/B/y.txt'],
      );

      await tapCopyToOther(tester);
      // One prompt per source folder (plan §4.D): group A first…
      expect(find.text('It already exists in the destination'), findsOneWidget);
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      // …then group A/B.
      expect(find.text('It already exists in the destination'), findsOneWidget);
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();

      final copies = copiesOf(client);
      expect(copies, ['A/x.txt -> x.txt', 'A/B/y.txt -> y.txt']);
      // Nothing was ever addressed relative to the root.
      expect(
        copies.any((s) => s.startsWith('x.txt') || s.startsWith('y.txt')),
        isFalse,
      );
      await _unmount(tester, container);
    },
  );

  testWidgets(
    'two files with one name from two folders: the second gets a name of its '
    'own without a question and nothing is replaced',
    (tester) async {
      // x.txt is NOT at the destination; A and A/B both have one.
      final client = _TreeClient(xInAB: true);
      final container = await openDualTree(
        tester,
        client,
        selected: const ['A/x.txt', 'A/B/x.txt'],
      );

      await tapCopyToOther(tester);
      expect(find.byType(AlertDialog), findsNothing);
      const only = {'IgnoreExisting': true};
      expect(
        copiesOf(client),
        unorderedEquals(['A/x.txt -> x.txt', 'A/B/x.txt -> x (2).txt']),
      );
      expect(copyConfigsOf(client), unorderedEquals([only, only]));
      await _unmount(tester, container);
    },
  );

  testWidgets('Left collapses the focused folder and Right re-expands it '
      'from the cache (plan §4.E)', (tester) async {
    final client = _TreeClient();
    final container = await _pumpDeepTree(tester, client);
    // Click the A row: selects it, puts the cursor on it, focuses the tree.
    await tester.tap(find.text('A'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(container.read(browserAProvider).tree.cursor, 'A');
    final listingsBefore = client.log
        .where((c) => c.method == 'operations/list')
        .length;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(
      container.read(browserAProvider).tree.expanded,
      isNot(contains('A')),
    );
    expect(find.text('deep.txt'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(container.read(browserAProvider).tree.expanded, contains('A'));
    expect(find.text('x.txt'), findsOneWidget);
    // Re-expanding came from the cache: no new listing.
    expect(
      client.log.where((c) => c.method == 'operations/list').length,
      listingsBefore,
    );
    await _unmount(tester, container);
  });

  testWidgets(
    'a deep tree selection never surfaces through selectedEntries (so a '
    'consumer that assumes state.path cannot act on it)',
    (tester) async {
      final client = _TreeClient();
      final container = await _pumpDeepTree(tester, client);
      final ctrl = container.read(browserAProvider.notifier);
      ctrl.toggleTreeSelect('A/B/C/deep.txt');
      final st = container.read(browserAProvider);
      expect(st.tree.selected, {'A/B/C/deep.txt'});
      expect(st.selectedEntries, isEmpty);
      expect(st.selected, isEmpty);
      await _unmount(tester, container);
    },
  );
}

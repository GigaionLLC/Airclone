import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/listing_error.dart';
import 'package:airclone/src/state/reconnect.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_details.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

/// Holds every folder listing until the test answers it.
class _HeldClient implements RcloneClient {
  final asked = <({String path, Completer<Map<String, dynamic>> reply})>[];

  /// The options of the last listing.
  Object? lastOpt;

  Completer<Map<String, dynamic>> _open(String path) =>
      asked.lastWhere((a) => a.path == path && !a.reply.isCompleted).reply;

  /// Answer the newest open listing of [path]. A name ending in `/` is a
  /// folder.
  void answer(String path, List<String> names) => _open(path).complete({
    'list': [
      for (final n in names)
        {
          'Name': n.replaceAll('/', ''),
          'Path': n.replaceAll('/', ''),
          'IsDir': n.endsWith('/'),
          'Size': 1,
        },
    ],
  });

  void fail(String path, String message) =>
      _open(path).completeError(RcloneException('operations/list', message));

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    if (method != 'operations/list') return Future.value(const {});
    lastOpt = params?['opt'];
    final reply = Completer<Map<String, dynamic>>();
    asked.add((path: params?['remote'] as String? ?? '', reply: reply));
    return reply.future;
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

/// Holds listings for the full shell used by the menu test.
class _HeldShell extends ShellClient {
  final asked = <({String path, Completer<Map<String, dynamic>> reply})>[];
  Object? lastOpt;

  Completer<Map<String, dynamic>> _open(String path) =>
      asked.lastWhere((a) => a.path == path && !a.reply.isCompleted).reply;

  void answer(String path, List<String> names) => _open(path).complete({
    'list': [
      for (final n in names)
        {
          'Name': n.replaceAll('/', ''),
          'Path': n.replaceAll('/', ''),
          'IsDir': n.endsWith('/'),
          'Size': 1,
        },
    ],
  });

  void fail(String path, String message) =>
      _open(path).completeError(RcloneException('operations/list', message));

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    if (method != 'operations/list') return super.rpc(method, params);
    lastOpt = params?['opt'];
    final reply = Completer<Map<String, dynamic>>();
    asked.add((path: params?['remote'] as String? ?? '', reply: reply));
    return reply.future;
  }
}

const _remote = Remote(name: 'gd', type: 'drive', fs: 'gd:');
const _offline = 'dial tcp: no such host';
const _gone = 'error in ListJSON: directory not found';
const _signedOut = 'couldn\'t fetch token: invalid_grant';

(ProviderContainer, BrowserController, _HeldClient) _setUp() {
  final client = _HeldClient();
  final container = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _FakeEngine(client)),
      remoteUsesSignInProvider.overrideWith((ref, type) => true),
    ],
  );
  addTearDown(container.dispose);
  return (container, container.read(browserAProvider.notifier), client);
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('state', () {
    test('a failed refresh keeps the rows and says why', () async {
      final (_, ctrl, client) = _setUp();
      unawaited(ctrl.open(_remote));
      client.answer('', ['a.txt', 'b.txt']);
      await _settle();
      ctrl.toggleSelect('a.txt');

      unawaited(ctrl.refresh());
      client.fail('', _offline);
      await _settle();
      expect(ctrl.state.entries.map((e) => e.name), ['a.txt', 'b.txt']);
      expect(ctrl.state.error, contains('no such host'));
      expect(ctrl.state.loading, isFalse);
      expect(ctrl.state.isStale, isTrue);
      // The rows still work: what was selected is still what an action gets.
      expect(ctrl.state.selectedEntries.single.name, 'a.txt');

      // Still marked while asking again, and clean once that answers.
      unawaited(ctrl.refresh());
      expect(ctrl.state.isStale, isTrue);
      client.answer('', ['a.txt']);
      await _settle();
      expect(ctrl.state.error, isNull);
      expect(ctrl.state.isStale, isFalse);
    });

    test('a folder that is gone loses its rows and its selection', () async {
      final (_, ctrl, client) = _setUp();
      unawaited(ctrl.open(_remote));
      client.answer('', ['a.txt']);
      await _settle();
      ctrl.toggleSelect('a.txt');
      unawaited(ctrl.refresh());
      client.fail('', _gone);
      await _settle();
      expect(ctrl.state.entries, isEmpty);
      expect(ctrl.state.selected, isEmpty);
      expect(ctrl.state.isStale, isFalse);
      expect(ctrl.state.error, contains('directory not found'));
    });

    test('going to another folder never carries old rows along', () async {
      final (_, ctrl, client) = _setUp();
      unawaited(ctrl.open(_remote));
      client.answer('', ['sub/', 'a.txt']);
      await _settle();
      unawaited(ctrl.navigateTo('sub'));
      client.fail('sub', _offline);
      await _settle();
      expect(ctrl.state.entries, isEmpty);
      expect(ctrl.state.isStale, isFalse);
    });

    test('a refresh drops selected names that are gone', () async {
      final (_, ctrl, client) = _setUp();
      unawaited(ctrl.open(_remote));
      client.answer('', ['a.txt', 'b.txt']);
      await _settle();
      ctrl.selectAll();
      unawaited(ctrl.refresh());
      client.answer('', ['b.txt']);
      await _settle();
      expect(ctrl.state.selected, {'b.txt'});

      // A new file that happens to have the old name is not selected.
      unawaited(ctrl.refresh());
      client.answer('', ['a.txt', 'b.txt']);
      await _settle();
      expect(ctrl.state.selected, {'b.txt'});
    });

    test('names are only trusted for collisions when they are fresh', () async {
      final (_, ctrl, client) = _setUp();
      unawaited(ctrl.open(_remote));
      expect(ctrl.state.knownNames, isNull);
      client.answer('', ['a.txt']);
      await _settle();
      expect(ctrl.state.knownNames, ['a.txt']);
      unawaited(ctrl.refresh());
      expect(ctrl.state.knownNames, ['a.txt']);
      client.fail('', _offline);
      await _settle();
      expect(ctrl.state.knownNames, isNull);
    });

    test('which failures mean the folder is gone', () {
      expect(looksLikeMissingFolder(_gone), isTrue);
      expect(looksLikeMissingFolder('Directory Not Found'), isTrue);
      expect(looksLikeMissingFolder(_offline), isFalse);
      expect(looksLikeMissingFolder(_signedOut), isFalse);
      expect(looksLikeMissingFolder('Engine not ready'), isFalse);
    });
  });

  group('tree', () {
    /// Root: A/ b.txt, A open: x.txt y.txt
    Future<(BrowserController, _HeldClient)> openTree() async {
      final (_, ctrl, client) = _setUp();
      unawaited(ctrl.open(_remote));
      client.answer('', ['A/', 'b.txt']);
      await _settle();
      ctrl.setViewMode(ViewMode.tree);
      unawaited(ctrl.expandNode('A'));
      client.answer('A', ['x.txt', 'y.txt']);
      await _settle();
      return (ctrl, client);
    }

    List<TreeRow> rows(BrowserController ctrl) => flattenTree(
      rootPath: ctrl.state.path,
      rootEntries: ctrl.state.entries,
      tree: ctrl.state.tree,
    );

    test('a refresh drops selected rows that are gone, at any depth', () async {
      final (ctrl, client) = await openTree();
      ctrl
        ..toggleTreeSelect('b.txt')
        ..toggleTreeSelect('A/x.txt')
        ..toggleTreeSelect('A/y.txt');
      unawaited(ctrl.refresh());
      client.answer('', ['A/', 'b.txt']);
      client.answer('A', ['x.txt']);
      await _settle();
      expect(ctrl.state.tree.selected, {'b.txt', 'A/x.txt'});
      expect(ctrl.state.tree.cursor, isNull);

      // A folder that is gone takes what was selected inside it along.
      unawaited(ctrl.refresh());
      client.answer('', ['b.txt']);
      await _settle();
      expect(ctrl.state.tree.selected, {'b.txt'});
    });

    test('a subfolder that fails to refresh keeps its rows, marked', () async {
      final (ctrl, client) = await openTree();
      unawaited(ctrl.refresh());
      client.answer('', ['A/', 'b.txt']);
      client.fail('A', _offline);
      await _settle();
      expect(rows(ctrl).map((r) => r.kind.name), [
        'entry',
        'error',
        'entry',
        'entry',
        'entry',
      ]);
      expect(rows(ctrl)[1].stale, isTrue);
      expect(ctrl.state.knownNamesIn('A'), isNull);
      expect(ctrl.state.knownNamesIn(''), ['A', 'b.txt']);

      unawaited(ctrl.refresh());
      expect(rows(ctrl)[1].stale, isTrue);
      client.answer('', ['A/', 'b.txt']);
      client.answer('A', ['x.txt']);
      await _settle();
      expect(rows(ctrl).map((r) => r.path), ['A', 'A/x.txt', 'b.txt']);
    });

    test('a cached subfolder is only trusted for collisions while it is open '
        'in the tree', () async {
      final (ctrl, _) = await openTree();
      expect(ctrl.state.knownNamesIn('A'), ['x.txt', 'y.txt']);
      ctrl.collapseNode('A');
      expect(ctrl.state.knownNamesIn('A'), isNull);
      unawaited(ctrl.expandNode('A'));
      ctrl.setViewMode(ViewMode.list);
      expect(ctrl.state.knownNamesIn('A'), isNull);
      expect(ctrl.state.knownNamesIn(''), ['A', 'b.txt']);
    });

    test('a subfolder that is gone does not keep its rows', () async {
      final (ctrl, client) = await openTree();
      ctrl.toggleTreeSelect('A/x.txt');
      unawaited(ctrl.refresh());
      client.fail('A', _gone);
      client.fail('', _offline);
      await _settle();
      expect(rows(ctrl).map((r) => r.kind.name), ['entry', 'error', 'entry']);
      expect(rows(ctrl)[1].stale, isFalse);
      expect(ctrl.state.tree.selected, isEmpty);
    });
  });

  group('pane (Windows Style)', () {
    Future<(BrowserController, _HeldClient)> show(WidgetTester tester) async {
      final (container, ctrl, client) = _setUp();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ExplorerFileArea(
                pane: 0,
                onItemMenu: (EntryLoc _, Offset _) {},
                onFolderMenu: (Offset _) {},
              ),
            ),
          ),
        ),
      );
      unawaited(ctrl.open(_remote));
      await tester.pump();
      return (ctrl, client);
    }

    // A shell client for the menu at the end: it holds and answers listings
    // just as the plain [RcloneClient] above does.
    final names = [for (var i = 100; i < 200; i++) 'f$i.txt'];

    testWidgets('the header and the rows stay put during a refresh', (
      tester,
    ) async {
      final (ctrl, client) = await show(tester);
      client.answer('', names);
      await tester.pump();
      final scroll = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(ExplorerFileArea),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      scroll.jumpTo(1000);
      await tester.pump();
      final row = find.textContaining('.txt').first;
      final before = tester.getTopLeft(row);

      unawaited(ctrl.refresh());
      await tester.pump();
      expect(find.byType(ExplorerDetailsHeader), findsOneWidget);
      expect(tester.getTopLeft(row), before);

      client.fail('', _offline);
      await tester.pump();
      expect(find.byType(ExplorerDetailsHeader), findsOneWidget);
      expect(scroll.pixels, 1000);
    });

    testWidgets('a failed refresh shows a bar over the rows; Try again '
        'clears it', (tester) async {
      final (ctrl, client) = await show(tester);
      client.answer('', ['a.txt']);
      await tester.pump();
      unawaited(ctrl.refresh());
      client.fail('', _offline);
      await tester.pump();
      expect(find.text('a.txt'), findsOneWidget);
      expect(find.textContaining('may be out of date'), findsOneWidget);
      expect(find.textContaining('did not answer'), findsOneWidget);
      expect(find.text('Sign in again'), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(find.textContaining('may be out of date'), findsOneWidget);
      expect(find.text('Trying again…'), findsOneWidget);
      client.answer('', ['a.txt', 'new.txt']);
      await tester.pump();
      expect(find.textContaining('may be out of date'), findsNothing);
      expect(find.text('new.txt'), findsOneWidget);
    });

    testWidgets('the bar offers Sign in again, and fits a phone', (
      tester,
    ) async {
      final (ctrl, client) = await show(tester);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pump();
      client.answer('', ['a.txt']);
      await tester.pump();
      unawaited(ctrl.refresh());
      client.fail('', _signedOut);
      await tester.pump();
      expect(find.text('a.txt'), findsOneWidget);
      expect(find.text('Sign in again'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed first load is the full error, with Try again', (
      tester,
    ) async {
      final (_, client) = await show(tester);
      client.fail('', _signedOut);
      await tester.pump();
      expect(find.textContaining('may be out of date'), findsNothing);
      expect(find.text('Sign in again'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      client.answer('', ['a.txt']);
      await tester.pump();
      expect(find.text('a.txt'), findsOneWidget);
    });

    testWidgets('a folder that is gone shows the error, not old rows', (
      tester,
    ) async {
      final (ctrl, client) = await show(tester);
      client.answer('', ['a.txt']);
      await tester.pump();
      unawaited(ctrl.refresh());
      client.fail('', _gone);
      await tester.pump();
      expect(find.text('a.txt'), findsNothing);
      expect(find.textContaining('It is not there any more'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('Try again keeps the focus, so a remote can press it again', (
      tester,
    ) async {
      final (ctrl, client) = await show(tester);
      client.answer('', ['a.txt']);
      await tester.pump();
      unawaited(ctrl.refresh());
      client.fail('', _offline);
      await tester.pump();
      final button = Focus.of(tester.element(find.text('Try again')));
      button.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.text('Trying again…'), findsOneWidget);
      client.fail('', _offline);
      await tester.pump();
      expect(find.text('Try again'), findsOneWidget);
      expect(button.hasPrimaryFocus, isTrue);
    });

    testWidgets('pasting from the menu over out-of-date rows lists the folder '
        'before it writes', (tester) async {
      final client = _HeldShell();
      final shell = await pumpShell(
        tester,
        open: null,
        client: client,
        prefs: const {
          'layout_desktop': 'explorer',
          'show_experimental_layouts': true,
        },
      );
      final ctrl = shell.pane(0);
      unawaited(ctrl.open(_remote));
      await tester.pump();
      client.answer('', ['a.txt']);
      await tester.pump();
      unawaited(ctrl.refresh());
      client.fail('', _offline);
      await tester.pump();
      shell.container.read(clipboardControllerProvider.notifier).copy(
        const Remote(name: 'x', type: 'drive', fs: 'x:'),
        '',
        const [RcloneFile(name: 'new.txt', path: 'new.txt', isDir: false)],
      );
      final before = client.asked.length;
      await tester.tapAt(
        tester.getBottomLeft(find.byType(ExplorerFileArea)) +
            const Offset(80, -20),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paste'));
      await tester.pumpAndSettle();
      expect(client.asked.length, before + 1);
      expect(client.lastOpt, containsPair('noModTime', true));
      client.answer('', ['a.txt', 'new.txt']);
      await tester.pumpAndSettle();
      expect(find.textContaining('already exist'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

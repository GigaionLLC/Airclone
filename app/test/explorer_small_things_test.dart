/// Small things of the Explorer layout in the real window: what Quick Look
/// leaves selected, and Escape while a folder is loading.
library;

import 'dart:async';

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/commands/file_actions.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_regions.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _explorer = <String, Object>{
  'layout_desktop': 'explorer',
  'show_experimental_layouts': true,
};

class _Client extends ShellClient {
  /// A listing of this folder waits for it.
  final hold = <String, Completer<void>>{};

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/deletefile') {
      for (final list in folders!.values) {
        list.removeWhere((e) => e['Path'] == params!['remote']);
      }
      return const {};
    }
    if (method == 'operations/list') await hold[params?['remote']]?.future;
    final answer = await super.rpc(method, params);
    return answer['list'] == null
        ? answer
        : {
            'list': [...answer['list'] as List],
          };
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/$remote', const {});
}

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  // Nothing to preview, so nothing is asked of the network.
  'Size': dir ? -1 : 10,
};

final _look = find.byWidgetPredicate((w) => '${w.runtimeType}' == '_QuickLook');

extension on Shell {
  Future<void> key(LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await tester.pumpAndSettle();
  }

  Set<String> get picked => state(0).selected;
}

Future<(Shell, _Client)> _pump(
  WidgetTester t, {
  Map<String, Object> prefs = _explorer,
}) async {
  final client = _Client()
    ..folders = {
      '': [
        _entry('Photos', dir: true),
        for (final n in ['a', 'b', 'c', 'd']) _entry('$n.bin'),
      ],
      'Photos': [_entry('Photos/one.bin'), _entry('Photos/two.bin')],
    };
  final shell = await pumpShell(
    t,
    skin: Skin.windows,
    client: client,
    prefs: prefs,
  );
  return (shell, client);
}

void _test(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, variant: shellPlatform, body);

void main() {
  group('Quick Look', () {
    _test('selects the file it closes on, and the keyboard is there', (
      t,
    ) async {
      final (shell, _) = await _pump(t);
      shell.pane(0).setSelection({'a.bin'});
      await t.pumpAndSettle();
      await shell.key(LogicalKeyboardKey.enter);
      expect(_look, findsOneWidget);
      await shell.key(LogicalKeyboardKey.arrowRight);
      await shell.key(LogicalKeyboardKey.arrowRight);
      expect(shell.picked, {'a.bin'});
      await shell.key(LogicalKeyboardKey.escape);
      expect(_look, findsNothing);
      expect(shell.picked, {'c.bin'});
      await shell.key(LogicalKeyboardKey.arrowDown);
      expect(shell.picked, {'d.bin'});
    });

    _test('in the tree too, in the folder it was in', (t) async {
      final (shell, _) = await _pump(t);
      shell.container
          .read(explorerViewProvider.notifier)
          .choose(0, ExplorerView.tree);
      await t.pumpAndSettle();
      await shell.pane(0).toggleExpand('Photos');
      shell.pane(0).selectTreeOnly('Photos/one.bin');
      await t.pumpAndSettle();
      await shell.key(LogicalKeyboardKey.enter);
      expect(_look, findsOneWidget);
      await shell.key(LogicalKeyboardKey.arrowRight);
      await shell.key(LogicalKeyboardKey.escape);
      expect(shell.state(0).tree.selected, {'Photos/two.bin'});
    });

    for (final tree in [false, true]) {
      _test('leaves nothing selected that was deleted in it'
          '${tree ? ', in the tree' : ''}', (t) async {
        final (shell, client) = await _pump(t);
        await shell.pane(0).navigateTo(tree ? '' : 'Photos');
        if (tree) {
          shell.container
              .read(explorerViewProvider.notifier)
              .choose(0, ExplorerView.tree);
          await t.pumpAndSettle();
          await shell.pane(0).toggleExpand('Photos');
          shell.pane(0).selectTreeOnly('Photos/one.bin');
        } else {
          shell.pane(0).setSelection({'one.bin'});
        }
        await t.pumpAndSettle();
        await shell.key(LogicalKeyboardKey.enter);
        for (final last in [false, true]) {
          await t.tap(find.byTooltip('Delete').last);
          await t.pumpAndSettle();
          // The folder does not answer after the last one.
          if (last) client.hold['Photos'] = Completer();
          await t.tap(find.text('Delete').last);
          for (var i = 0; i < 10; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
        }
        expect(_look, findsNothing);
        expect(shell.picked, isEmpty);
        expect(shell.state(0).tree.selected, isEmpty);
        client.hold.remove('Photos')!.complete();
        await t.pumpAndSettle();
      });
    }

    _test('changes nothing in the Airclone layout', (t) async {
      final (shell, _) = await _pump(t, prefs: const {});
      shell.pane(0).selectOnly('a.bin');
      await t.pumpAndSettle();
      final home = t.element(find.byType(HomeScreen));
      final s = shell.state(0);
      final file = s.entries.firstWhere((f) => f.name == 'a.bin');
      unawaited(
        previewEntry(
          home,
          s,
          EntryLoc(
            parentPath: '',
            file: file,
            siblings: s.entries,
            visibleSiblings: s.visibleEntries,
          ),
          ref: home as WidgetRef,
          index: 0,
        ),
      );
      await t.pumpAndSettle();
      expect(_look, findsOneWidget);
      await shell.key(LogicalKeyboardKey.arrowRight);
      await shell.key(LogicalKeyboardKey.escape);
      expect(shell.picked, {'a.bin'});
    });

    _test('leaves several selected files alone', (t) async {
      final (shell, _) = await _pump(t);
      shell.pane(0).setSelection({'a.bin'});
      await t.pumpAndSettle();
      await shell.key(LogicalKeyboardKey.enter);
      await shell.key(LogicalKeyboardKey.escape);
      expect(shell.picked, {'a.bin'});
      shell.pane(0).setSelection({'a.bin', 'c.bin'});
      await t.pumpAndSettle();
      await shell.key(LogicalKeyboardKey.enter);
      if (_look.evaluate().isNotEmpty) {
        await shell.key(LogicalKeyboardKey.arrowRight);
        await shell.key(LogicalKeyboardKey.escape);
      }
      expect(shell.picked, {'a.bin', 'c.bin'});
    });
  });

  group('the navigation pane', () {
    final pane = find.byType(ExplorerNavPane);

    _test('hidden stays hidden after a restart', (t) async {
      final (shell, _) = await _pump(t);
      expect(pane, findsOneWidget);
      shell.container
          .read(sidePanesProvider.notifier)
          .toggle(SidePane.navigation);
      await t.pumpAndSettle();
      expect(pane, findsNothing);
      final p = await SharedPreferences.getInstance();
      final stored = {for (final k in p.getKeys()) k: p.get(k)!};
      await t.pumpWidget(const SizedBox());
      await _pump(t, prefs: stored);
      expect(pane, findsNothing);
    });

    _test('hidden here, the sidebar of the Airclone layout is not', (t) async {
      final (shell, _) = await _pump(
        t,
        prefs: {..._explorer, 'explorer_nav': false},
      );
      expect(pane, findsNothing);
      await shell.container
          .read(savedLayoutsProvider.notifier)
          .set(DeviceForm.desktop, AppLayout.airclone);
      await t.pumpAndSettle();
      expect(shell.container.read(sidebarVisibleProvider), isTrue);
    });
  });

  group('Escape while a folder is loading', () {
    _test('stops it, and only then clears a selection', (t) async {
      final (shell, client) = await _pump(t);
      client.hold['Photos'] = Completer();
      unawaited(shell.pane(0).navigateTo('Photos'));
      await t.pump();
      expect(shell.state(0).isListing, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(shell.state(0).isListing, isFalse);
      expect(shell.state(0).error, kListingStopped);
      client.hold.remove('Photos')!.complete();
      await t.pumpAndSettle();
      expect(shell.state(0).entries, isEmpty);

      await shell.pane(0).navigateTo('');
      shell.pane(0).setSelection({'a.bin'});
      await t.pumpAndSettle();
      client.hold[''] = Completer();
      unawaited(shell.pane(0).refresh());
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(shell.state(0).isListing, isFalse);
      expect(shell.picked, {'a.bin'});
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(shell.picked, isEmpty);
      client.hold.remove('')!.complete();
      await t.pumpAndSettle();
    });

    _test('also with the keyboard outside the files', (t) async {
      final (shell, client) = await _pump(t);
      client.hold['Photos'] = Completer();
      unawaited(shell.pane(0).navigateTo('Photos'));
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.f6);
      await t.pump();
      final at = FocusManager.instance.primaryFocus!.context!;
      expect(at.findAncestorWidgetOfExactType<ExplorerRegion>(), isNotNull);
      expect(at.findAncestorWidgetOfExactType<ExplorerFileArea>(), isNull);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(shell.state(0).isListing, isFalse);
      client.hold.remove('Photos')!.complete();
      await t.pumpAndSettle();
    });
  });
}

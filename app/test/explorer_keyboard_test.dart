/// Where the keyboard and the selection are after something happened: a dialog,
/// another layout, a new tab, a paste, a delete, Back. Over the real
/// [HomeScreen].
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/explorer/explorer_command_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_status_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs_tab.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/look_intro.dart';
import 'package:airclone/src/ui/look_intro_choice.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_names.dart';
import 'support/shell_harness.dart';

Map<String, dynamic> _entry(String path, {bool dir = false, int? size}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': size ?? (dir ? -1 : 2048),
};

/// A remote on which copies, new folders and deletes really happen.
class _Client extends ShellClient {
  _Client() {
    folders = {
      '': [
        _entry('Photos', dir: true),
        _entry('Work', dir: true),
        _entry('alpha.txt'),
        _entry('beta.txt'),
        _entry('gamma.txt'),
      ],
      'Photos': [_entry('Photos/one.txt')],
      'Work': [],
    };
  }

  static String _parent(String path) =>
      path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';

  void _add(String path, {bool dir = false}) {
    final list = folders![_parent(path)]!;
    if (list.any((e) => e['Path'] == path)) return;
    list.add(_entry(path, dir: dir));
    if (dir) folders![path] = [];
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    switch (method) {
      case 'operations/mkdir':
        _add(p['remote'] as String, dir: true);
      case 'operations/copyfile':
        _add(p['dstRemote'] as String);
      case 'operations/deletefile' || 'operations/purge':
        folders![_parent(p['remote'] as String)]!.removeWhere(
          (e) => e['Path'] == p['remote'],
        );
    }
    final answer = await super.rpc(method, params);
    // A listing is a new one every time, as from a real engine.
    return method == 'operations/list'
        ? {
            'list': [...answer['list'] as List],
          }
        : answer;
  }
}

final _files = find.byType(ExplorerFileArea);
final _dialog = find.byType(AlertDialog);
final _settings = find.byType(SettingsDialog);

extension on Shell {
  Set<String> get picked => state(0).selected;
  WindowTabsState get win => container.read(windowTabsProvider);

  Future<void> settle() async {
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> key(
    LogicalKeyboardKey k, {
    List<LogicalKeyboardKey> hold = const [],
    String? character,
  }) async {
    for (final h in hold) {
      await tester.sendKeyDownEvent(h);
    }
    await tester.sendKeyEvent(k, character: character);
    for (final h in hold.reversed) {
      await tester.sendKeyUpEvent(h);
    }
    await settle();
  }

  Future<void> ctrl(LogicalKeyboardKey k) =>
      key(k, hold: const [LogicalKeyboardKey.controlLeft]);

  Future<void> click(Finder what) async {
    await tester.tap(what, kind: PointerDeviceKind.mouse);
    await settle();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> clickFile(String name) =>
      click(find.descendant(of: _files, matching: find.text(name)));

  Future<void> answer(String button) => click(
    find.descendant(of: _dialog, matching: find.textContaining(button)).last,
  );

  Future<void> openSettings() async {
    showSettingsDialog(tester.element(find.byType(HomeScreen)));
    await settle();
  }

  /// With the picker in Settings, as a user does.
  Future<void> layoutInSettings(AppLayout to) async {
    final picker = find.byType(DropdownButton<Look>);
    await tester.ensureVisible(picker);
    await click(picker);
    final row = kLookRows.firstWhere((row) => row.layout == to);
    await click(find.text(row.fullName).last);
  }

  Future<void> paste() async {
    await ctrl(LogicalKeyboardKey.keyV);
    // The jobs are asked how they are doing now and then.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle();
  }
}

Future<Shell> _pump(
  WidgetTester t, {
  AppLayout layout = AppLayout.explorer,
  Size size = const Size(1600, 900),
  EnginePhase phase = EnginePhase.ready,
}) => pumpShell(
  t,
  skin: Skin.windows,
  size: size,
  phase: phase,
  client: _Client(),
  prefs: {
    'show_experimental_layouts': true,
    'layout_desktop': layout.name,
    kLookSeenKey: 1,
  },
);

void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (t) async {
      await body(t);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    }, variant: shellPlatform);

void main() {
  const down = LogicalKeyboardKey.arrowDown;
  const enter = LogicalKeyboardKey.enter;
  const delete = LogicalKeyboardKey.delete;
  const escape = LogicalKeyboardKey.escape;

  group('no key reaches what is behind a dialog', () {
    /// Everything that did something to the files behind Settings.
    Future<void> nothingBehind(Shell shell) async {
      final before = (
        {...shell.picked},
        shell.state(0).path,
        shell.state(0).tabs.length,
      );
      await shell.ctrl(LogicalKeyboardKey.keyW);
      await shell.ctrl(LogicalKeyboardKey.keyT);
      await shell.key(LogicalKeyboardKey.keyG, character: 'g');
      await shell.key(delete);
      expect(_dialog, findsNothing);
      final after = shell.state(0);
      expect(after.selected, before.$1);
      expect((after.path, after.tabs.length), (before.$2, before.$3));
      expect(shell.client.writes, isEmpty);
    }

    // The Airclone design is not offered to who has left it.
    AppLayout otherThan(AppLayout first) => AppLayout.values.firstWhere(
      (l) => l != first && l != AppLayout.airclone,
    );
    for (final first in AppLayout.values) {
      final other = otherThan(first);
      for (final back in [false, if (first != AppLayout.airclone) true]) {
        for (final size in const [Size(1600, 900), Size(560, 900)]) {
          _test('${first.name} to ${other.name}${back ? ' and back' : ''} in '
              'Settings, ${size.width.round()} wide', (t) async {
            final shell = await _pump(t, layout: first, size: size);
            shell.pane(0).selectOnly('beta.txt');
            await shell.settle();
            await shell.openSettings();
            await shell.layoutInSettings(other);
            if (back) await shell.layoutInSettings(first);
            await nothingBehind(shell);
            expect(_settings, findsOneWidget);
            await shell.key(escape);
            expect(_settings, findsNothing);
            // The files have the keyboard again.
            if (size.width < 700 &&
                find.byType(ExplorerFileArea).evaluate().isEmpty) {
              return;
            }
            await shell.key(delete);
            expect(_dialog, findsOneWidget);
            expect(find.textContaining('beta.txt'), findsWidgets);
          });
        }
      }
    }

    for (final first in AppLayout.values) {
      _test('${first.name}: another layout tried on from Settings', (t) async {
        final shell = await _pump(t, layout: first);
        shell.pane(0).selectOnly('beta.txt');
        await shell.settle();
        await shell.openSettings();
        final open = find.text('Choose with pictures…');
        await t.ensureVisible(open);
        await shell.click(open);
        final other = otherThan(first);
        final card = find
            .byWidgetPredicate(
              (w) => w is LookLayoutCard && w.row.layout == other,
            )
            .last;
        await t.ensureVisible(card);
        await shell.click(card);
        await nothingBehind(shell);
        await shell.key(escape);
        expect(find.byType(LookIntroPage), findsNothing);
        await nothingBehind(shell);
        expect(_settings, findsOneWidget);
        await shell.key(escape);
        expect(_settings, findsNothing);
      });
    }

    _test('something behind that asks for the keyboard does not get it', (
      t,
    ) async {
      final shell = await _pump(t);
      await shell.clickFile('beta.txt');
      await shell.openSettings();
      shell.container
          .read(explorerFileAskProvider(0).notifier)
          .update((_) => (ExplorerFileAsk.focus, 1));
      // Not even in between.
      await t.pump();
      await t.sendKeyEvent(delete);
      await shell.settle();
      await nothingBehind(shell);
    });
  });

  _test('the password of the config can be typed at once, in either layout', (
    t,
  ) async {
    for (final layout in AppLayout.values) {
      await _pump(t, layout: layout, phase: EnginePhase.needsPassword);
      expect(
        t
            .widget<EditableText>(
              find.byWidgetPredicate((w) => w is EditableText && w.obscureText),
            )
            .focusNode
            .hasFocus,
        isTrue,
        reason: layout.name,
      );
      await t.pumpWidget(const SizedBox());
    }
  });

  group('a new tab', () {
    _test('has the keyboard, and nothing selected', (t) async {
      final shell = await _pump(t);
      final places = explorerPcSelectedProvider(0);
      shell.pane(0).goHome();
      await shell.settle();
      await shell.key(LogicalKeyboardKey.end);
      final last = shell.container.read(places);
      expect(last, isNotNull);
      await shell.key(enter);
      expect(shell.state(0).remote, isNotNull);

      await shell.ctrl(LogicalKeyboardKey.keyT);
      expect(shell.win.tabs, hasLength(2));
      expect(shell.container.read(places), isNull);
      expect(shell.container.read(explorerPcPickedProvider(0)), isNull);
      await shell.key(down);
      final first = shell.container.read(places);
      expect(first, isNotNull);
      expect(first, isNot(last));
      await shell.key(enter);
      expect(shell.state(0).remote, first!.remote);

      // Back in the first tab, Back leads to what was opened there.
      await shell.ctrl(LogicalKeyboardKey.tab);
      await shell.key(LogicalKeyboardKey.backspace);
      expect(shell.state(0).remote, isNull);
      expect(shell.container.read(places), last);
    });

    _test('also from the address, from its button and from This PC', (t) async {
      final shell = await _pump(t);
      Future<void> goes() async {
        await shell.key(down);
        await shell.key(enter);
        expect(shell.state(0).remote, isNotNull);
      }

      await shell.ctrl(LogicalKeyboardKey.keyL);
      await shell.ctrl(LogicalKeyboardKey.keyT);
      await goes();
      await shell.click(find.byTooltip('New tab (Ctrl+T)'));
      await goes();
      await shell.ctrl(LogicalKeyboardKey.keyT);
      await shell.ctrl(LogicalKeyboardKey.keyT);
      await goes();
    });
  });

  _test('F6 goes round the parts of the window', (t) async {
    final shell = await _pump(t);
    await shell.clickFile('beta.txt');
    const parts = [
      ExplorerTabStrip,
      ExplorerCommandBar,
      ExplorerNavPane,
      ExplorerFileArea,
      ExplorerStatusBar,
    ];
    Type? at() {
      final on = FocusManager.instance.primaryFocus!.context!;
      Type? found;
      on.visitAncestorElements((e) {
        if (parts.contains(e.widget.runtimeType)) found = e.widget.runtimeType;
        return found == null;
      });
      return found;
    }

    expect(at(), ExplorerFileArea);
    Future<List<Type?>> round([
      List<LogicalKeyboardKey> hold = const [],
    ]) async {
      final seen = <Type?>[];
      do {
        await shell.key(LogicalKeyboardKey.f6, hold: hold);
        seen.add(at());
      } while (seen.last != ExplorerFileArea && seen.length < 12);
      return seen;
    }

    // Null is the address row.
    final there = await round();
    expect(there.toSet(), {...parts, null});
    expect(shell.picked, {'beta.txt'});
    final back = await round(const [LogicalKeyboardKey.shiftLeft]);
    expect(back, [...there.reversed.skip(1), ExplorerFileArea]);
    await shell.key(delete);
    expect(find.textContaining('beta.txt'), findsWidgets);
    expect(_dialog, findsOneWidget);
  });

  for (final current in [0, 1, 2]) {
    _test('F6 goes to the tab in use and on, tab ${current + 1} of 3', (
      t,
    ) async {
      final shell = await _pump(t);
      await shell.ctrl(LogicalKeyboardKey.keyT);
      await shell.ctrl(LogicalKeyboardKey.keyT);
      final tabs = shell.container.read(windowTabsProvider).tabs;
      shell.container
          .read(windowTabsProvider.notifier)
          .select(tabs[current].id);
      await shell.settle();
      await shell.pane(0).goTo(kDrive, '');
      await shell.settle();
      await shell.ctrl(LogicalKeyboardKey.keyL);
      t.testTextInput.enterText('work:Photos');
      await t.pump();
      await t.testTextInput.receiveAction(TextInputAction.done);
      await shell.settle();
      final seen = <FocusNode>{};
      final chips = <String>[];
      for (var i = 0; i < 7; i++) {
        await shell.key(LogicalKeyboardKey.f6);
        final at = FocusManager.instance.primaryFocus!;
        if (!seen.add(at)) break;
        final chip = at.context!
            .findAncestorWidgetOfExactType<ExplorerTabChip>();
        if (chip != null) chips.add('${chip.tab.id} ${chip.current}');
      }
      expect(chips, ['${tabs[current].id} true']);
      expect(seen, hasLength(greaterThan(4)));
    });
  }

  _test('F6 goes into the details pane, not onto its edge', (t) async {
    final shell = await _pump(t);
    await shell.clickFile('beta.txt');
    shell.container
        .read(sidePanesProvider.notifier)
        .show(SidePane.details, true);
    await shell.settle();
    await shell.key(LogicalKeyboardKey.f6);
    final on = FocusManager.instance.primaryFocus!;
    expect(
      on.context!.findAncestorWidgetOfExactType<ExplorerDetailsPane>(),
      isNotNull,
    );
    final width = shell.container.read(explorerDetailsWidthProvider);
    await shell.key(LogicalKeyboardKey.arrowRight);
    expect(shell.container.read(explorerDetailsWidthProvider), width);
  });

  group('selected afterwards', () {
    for (final view in [
      ExplorerView.details,
      ExplorerView.large,
      ExplorerView.tree,
    ]) {
      _test('copies pasted beside the originals: ${view.name}', (t) async {
        final shell = await _pump(t);
        shell.container.read(explorerViewProvider.notifier).choose(0, view);
        await shell.settle();
        await shell.clickFile('alpha.txt');
        await shell.key(
          view == ExplorerView.large ? LogicalKeyboardKey.arrowRight : down,
          hold: const [LogicalKeyboardKey.shiftLeft],
        );
        await shell.ctrl(LogicalKeyboardKey.keyC);
        await shell.paste();
        final names = [for (final e in shell.state(0).entries) e.name];
        expect(names, hasLength(7));
        final copies = {
          for (final n in names)
            if (n.contains('(')) n,
        };
        expect(copies, hasLength(2));
        final s = shell.state(0);
        if (view == ExplorerView.tree) {
          expect(s.tree.selected, isEmpty, reason: 'at least no originals');
        } else {
          expect(s.selected, copies);
          await shell.key(delete);
          await shell.answer('Delete');
          expect({
            for (final p in shell.client.sent('operations/deletefile'))
              p['remote'],
          }, copies);
        }
      });
    }

    _test('not when something else was picked meanwhile', (t) async {
      final shell = await _pump(t);
      await shell.clickFile('alpha.txt');
      await shell.ctrl(LogicalKeyboardKey.keyC);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyV);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump();
      shell.pane(0).selectOnly('gamma.txt');
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      await shell.settle();
      expect(shell.state(0).entries, hasLength(6));
      expect(shell.picked, {'gamma.txt'});
    });

    _test('a new folder', (t) async {
      final shell = await _pump(t);
      await shell.clickFile('alpha.txt');
      await shell.key(
        LogicalKeyboardKey.keyN,
        hold: const [
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.shiftLeft,
        ],
      );
      await t.enterText(find.byType(EditableText).last, 'Fresh');
      await shell.key(enter);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await shell.settle();
      expect(shell.picked, {'Fresh'});
      await shell.key(enter);
      expect(shell.state(0).path, 'Fresh');
    });

    _test('the next one after a delete, or the last', (t) async {
      final shell = await _pump(t);
      await shell.clickFile('alpha.txt');
      await shell.key(down, hold: const [LogicalKeyboardKey.shiftLeft]);
      await shell.key(delete);
      await shell.answer('Delete');
      expect(shell.picked, {'gamma.txt'});
      await shell.key(delete);
      await shell.answer('Delete');
      expect(shell.picked, {'Work'});
      // Not after something only went away by itself.
      (shell.client as _Client).folders!['']!.removeLast();
      await shell.pane(0).refresh();
      await shell.settle();
      expect(shell.picked, isEmpty);
    });

    _test('the folder one came from, after Back and after Up', (t) async {
      final shell = await _pump(t);
      for (final (key, hold) in [
        (LogicalKeyboardKey.backspace, <LogicalKeyboardKey>[]),
        (LogicalKeyboardKey.arrowUp, [LogicalKeyboardKey.altLeft]),
      ]) {
        await shell.clickFile('Work');
        await shell.key(enter);
        expect(shell.state(0).path, 'Work');
        await shell.key(key, hold: hold);
        expect(shell.state(0).path, '');
        expect(shell.picked, {'Work'});
        await shell.key(delete);
        expect(_dialog, findsOneWidget);
        await shell.key(escape);
      }
    });
  });

  _test('a folder that cannot be pasted into itself says so', (t) async {
    final shell = await _pump(t);
    await shell.clickFile('Work');
    await shell.ctrl(LogicalKeyboardKey.keyX);
    await shell.key(enter);
    expect(shell.state(0).path, 'Work');
    await shell.ctrl(LogicalKeyboardKey.keyV);
    expect(find.text('A folder cannot be put inside itself.'), findsOneWidget);
    expect(shell.client.writes, isEmpty);
  });

  test('by size, folders are in the order of their names', () {
    final files = [
      for (final (name, size) in [('Tabs', 4096), ('Many', 167936), ('App', 9)])
        RcloneFile.fromJson(_entry(name, dir: true, size: size)),
      RcloneFile.fromJson(_entry('big.txt', size: 9000)),
      RcloneFile.fromJson(_entry('small.txt', size: 1)),
    ];
    List<String> order({required bool up}) => [
      for (final f in explorerOrder(files, key: SortKey.size, ascending: up))
        f.name,
    ];
    expect(order(up: true), ['App', 'Many', 'Tabs', 'small.txt', 'big.txt']);
    expect(order(up: false), ['App', 'Many', 'Tabs', 'big.txt', 'small.txt']);
  });

  group('nothing that is gone stays to be acted on', () {
    Future<void> deleteHere(Shell shell) async {
      await shell.key(delete);
      await shell.answer('Delete');
    }

    _test('on the other side of a split', (t) async {
      final shell = await _pump(t);
      shell.container.read(windowTabsProvider.notifier).setSplit(true);
      await shell.pane(1).open(shell.state(0).remote!);
      await shell.settle();
      expect(shell.state(1).entries, hasLength(5));
      shell.container.read(activePaneProvider.notifier).state = 1;
      await shell.settle();
      shell.pane(1).selectOnly('beta.txt');
      await deleteHere(shell);
      List<String> names(int i) => [
        for (final f in shell.state(i).entries) f.name,
      ];
      expect(names(1), isNot(contains('beta.txt')));
      expect(names(0), names(1));
    });

    _test('in a tab that was in the background', (t) async {
      final shell = await _pump(t);
      final win = shell.container.read(windowTabsProvider.notifier);
      final first = shell.win.tabs.single.id;
      win.duplicate(first);
      await shell.settle();
      expect(shell.win.current, 1);
      expect(shell.state(0).entries, hasLength(5));
      shell.pane(0).selectOnly('beta.txt');
      await deleteHere(shell);
      win.select(first);
      await shell.settle();
      expect(shell.state(0).entries, hasLength(4));
      // Seen now, so going to and fro asks nothing more.
      final asked = shell.client.sent('operations/list').length;
      win.next();
      await shell.settle();
      win.next();
      await shell.settle();
      expect(shell.client.sent('operations/list'), hasLength(asked));
    });
  });
}

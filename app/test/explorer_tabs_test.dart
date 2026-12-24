import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/skin.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs_tab.dart';
import 'package:airclone/src/ui/icons/app_glyph.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_shot.dart';

const _work = Remote(name: 'work', type: 'drive', fs: 'work:');
const _disk = Remote(
  name: 'Disk (C:)',
  type: 'local',
  fs: 'C:/',
  isLocal: true,
);

/// Lists every folder as empty, except those in [hold], which never answer.
class _Client implements RcloneClient {
  final hold = <String>{};

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) => hold.contains(params?['remote'])
      ? Completer<Map<String, dynamic>>().future
      : Future.value({'list': const []});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

class _Rig {
  _Rig(this.t, this.client, this.c);
  final WidgetTester t;
  final _Client client;
  final ProviderContainer c;
  final menus = <(int, Offset)>[];

  WindowTabs get win => c.read(windowTabsProvider.notifier);
  WindowTabsState get state => c.read(windowTabsProvider);
  List<String> get labels => [for (final x in state.tabs) x.label];
  String get current => state.tabs[state.current].label;

  Finder tab(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byType(ExplorerTabChip),
  );
}

Future<_Rig> _pump(
  WidgetTester t, {
  double width = 900,
  Brightness brightness = Brightness.light,
  List<String> folders = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  t.view
    ..physicalSize = Size(width, 100)
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final client = _Client();
  final c = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _Engine(client)),
      remotesProvider.overrideWith((ref) async => const [_work]),
    ],
  );
  addTearDown(c.dispose);
  final rig = _Rig(t, client, c)..win.enter();
  if (folders.isNotEmpty) {
    await c.read(browserAProvider.notifier).open(_work, path: folders.first);
    for (final f in folders.skip(1)) {
      rig.win.openNew(remote: _work, path: f);
    }
  }
  await t.pumpWidget(
    RepaintBoundary(
      child: UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(Skin.windows, brightness),
          home: Align(
            alignment: Alignment.topLeft,
            child: Material(
              child: ExplorerTabStrip(
                onMenu: (id, at) => rig.menus.add((id, at)),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return rig;
}

void main() {
  testWidgets(
    'selects on press, opens with +, closes with x and middle click',
    (t) async {
      final r = await _pump(t, folders: ['a', 'b', 'c']);
      expect(r.current, 'c');

      final press = await t.startGesture(t.getCenter(r.tab('a')));
      expect(r.current, 'a');
      await press.up();
      await t.pumpAndSettle();

      await t.tap(r.tab('b'), buttons: kMiddleMouseButton);
      await t.pumpAndSettle();
      expect(r.labels, ['a', 'c']);
      expect(r.current, 'a', reason: 'closing another tab does not switch');

      await t.tap(find.byTooltip('Close tab (Ctrl+W)'));
      await t.pumpAndSettle();
      expect(r.labels, ['c']);

      await t.tap(find.byTooltip('New tab (Ctrl+T)'));
      await t.pumpAndSettle();
      expect(r.labels, ['c', 'This PC']);
      expect(r.current, 'This PC');
    },
  );

  testWidgets('a screen reader hears each tab and can pick it', (t) async {
    final semantics = t.ensureSemantics();
    final r = await _pump(t, folders: ['a', 'b']);
    r.c.read(singlePaneProvider.notifier).state = false;
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('b, two sides'), findsOneWidget);
    final a = t.getSemantics(find.bySemanticsLabel('a'));
    t.binding.performSemanticsAction(
      SemanticsActionEvent(
        type: SemanticsAction.tap,
        viewId: t.view.viewId,
        nodeId: a.id,
      ),
    );
    await t.pumpAndSettle();
    expect(r.current, 'a');
    semantics.dispose();
  });

  testWidgets('the last tab closes to Home, and Home cannot be closed', (
    t,
  ) async {
    final r = await _pump(t, folders: ['a']);
    await t.tap(find.byTooltip('Close tab (Ctrl+W)'));
    await t.pumpAndSettle();
    expect(r.labels, ['This PC']);
    expect(find.byTooltip('Close tab (Ctrl+W)'), findsNothing);
  });

  testWidgets('right-click asks for the menu and leaves the tab in front', (
    t,
  ) async {
    final r = await _pump(t, folders: ['a', 'b']);
    final at = t.getCenter(r.tab('a'));
    await t.tapAt(at, buttons: kSecondaryMouseButton);
    expect(r.menus, [(r.state.tabs.first.id, at)]);
    expect(r.current, 'b');
  });

  testWidgets('tabs shrink from 215 to 100, then arrows scroll them', (
    t,
  ) async {
    final r = await _pump(t, width: 900, folders: ['f0', 'f1']);
    double width() => t.getSize(find.byType(ExplorerTabChip).first).width;
    expect(width(), 215);
    expect(find.byTooltip('Show later tabs'), findsNothing);

    for (var i = 2; i < 6; i++) {
      r.win.openNew(remote: _work, path: 'f$i');
    }
    await t.pumpAndSettle();
    expect(width(), inExclusiveRange(100, 215));
    expect(find.byTooltip('Show later tabs'), findsNothing);

    for (var i = 6; i < 14; i++) {
      r.win.openNew(remote: _work, path: 'f$i');
    }
    await t.pumpAndSettle();
    expect(width(), 100);
    final strip = t.getRect(find.byType(ExplorerTabStrip));
    bool visible(String label) {
      final tab = t.getRect(r.tab(label));
      return tab.left >= strip.left && tab.right <= strip.right;
    }

    expect(visible('f13'), isTrue, reason: 'the current tab is revealed');
    expect(visible('f0'), isFalse);
    for (var i = 0; i < 10; i++) {
      await t.tap(find.byTooltip('Show earlier tabs'));
      await t.pumpAndSettle();
    }
    expect(visible('f0'), isTrue);
    expect(r.current, 'f13', reason: 'scrolling does not switch');
  });

  testWidgets('dragging a tab moves it, and it keeps its id', (t) async {
    final r = await _pump(t, folders: ['a', 'b', 'c']);
    final id = r.state.tabs.first.id;
    final drag = await t.startGesture(t.getCenter(r.tab('a')));
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(30, 0));
      await t.pump();
    }
    expect(r.labels, ['b', 'a', 'c']);
    await drag.up();
    await t.pumpAndSettle();
    expect(r.labels, ['b', 'a', 'c']);
    expect(r.state.tabs[1].id, id);
    expect(r.current, 'a');
  });

  testWidgets('a tab closed while it is dragged ends the drag', (t) async {
    final r = await _pump(t, folders: ['a', 'b', 'c']);
    final drag = await t.startGesture(t.getCenter(r.tab('a')));
    await drag.moveBy(const Offset(40, 0));
    await t.pump();
    r.win.close(r.state.tabs.first.id);
    await t.pump();
    await drag.moveBy(const Offset(200, 0));
    await drag.up();
    await t.pumpAndSettle();
    expect(r.labels, ['b', 'c']);
    expect(t.takeException(), isNull);
  });

  testWidgets('shows busy, split and console tabs', (t) async {
    final r = await _pump(t, folders: ['a']);
    r.client.hold.add('slow');
    unawaited(r.c.read(browserAProvider.notifier).navigateTo('slow'));
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    unawaited(r.c.read(browserAProvider.notifier).navigateTo('a'));
    await t.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);

    r.win.setSplit(true);
    await t.pumpAndSettle();
    final sign = find.descendant(
      of: find.byType(ExplorerTabChip),
      matching: find.byWidgetPredicate(
        (w) => w is AppGlyph && w.glyph == Glyph.splitView,
      ),
    );
    // Its two sides are in sight below the tab in front.
    expect(sign, findsNothing);
    r.win.openNew();
    await t.pumpAndSettle();
    expect(sign, findsOne);

    r.c.read(browserAProvider.notifier).newConsoleTab();
    await t.pumpAndSettle();
    expect(r.current, 'Console');
    expect(find.byIcon(FluentIcons.window_console_20_regular), findsOne);
  });

  for (final b in Brightness.values) {
    testWidgets('pictures, ${b.name}', (t) async {
      await t.runAsync(loadExplorerFonts);
      final r = await _pump(
        t,
        width: 1100,
        brightness: b,
        folders: ['Photos', 'Work/A folder with quite a long name indeed'],
      );
      r.win
        ..openNew(remote: _disk)
        ..openNew(remote: _work)
        ..setSplit(true);
      r.c.read(browserAProvider.notifier).newConsoleTab();
      r.win
        ..openNew()
        ..select(r.state.tabs[2].id);
      await t.pumpAndSettle();
      await explorerShot(t, 'tabs_${b.name}');
      for (var i = 0; i < 9; i++) {
        r.win.openNew(remote: _work, path: 'Folder $i');
      }
      await t.pumpAndSettle();
      await explorerShot(t, 'tabs_overflow_${b.name}');
    });
  }
}

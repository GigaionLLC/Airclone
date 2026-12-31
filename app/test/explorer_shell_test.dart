/// The Explorer layout as a whole: the real [HomeScreen] with the layout chosen,
/// over an engine that answers from memory.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/remote_features.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/console_pane.dart';
import 'package:airclone/src/ui/engine_gate.dart';
import 'package:airclone/src/ui/explorer/explorer_command_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_medium_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_row.dart';
import 'package:airclone/src/ui/explorer/explorer_pane_caption.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_status_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_this_pc.dart';
import 'package:airclone/src/ui/explorer/explorer_wide_shell.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/inspector_panel.dart'
    show inspectorVisibleProvider;
import 'package:airclone/src/ui/jobs_dock.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/linux/linux_shell.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:airclone/src/state/engine_controller.dart' show EnginePhase;

import 'support/explorer_shot.dart';
import 'support/shell_harness.dart';
import 'support/side_open.dart';

const _on = <String, Object>{
  'layout_desktop': 'explorer',
  'show_experimental_layouts': true,
};

final _files = find.byType(ExplorerFileArea);
final _nav = find.byType(ExplorerNavPane);
final _bar = find.byType(ExplorerCommandBar);
final _strip = find.byType(ExplorerTabStrip);

Finder _in(Finder region, String text) =>
    find.descendant(of: region, matching: find.text(text));
Finder _button(String id) =>
    find.descendant(of: _bar, matching: find.byKey(ValueKey(id)));

extension on Shell {
  WindowTabsState get win => container.read(windowTabsProvider);
  List<String> get labels => [for (final t in win.tabs) t.label];
  int get active => container.read(activePaneProvider);
  (Remote?, String) at(int pane) => (state(pane).remote, state(pane).path);
  AppLayout get chosen => container.read(chosenLayoutProvider);

  Future<void> settle() async {
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> key(
    LogicalKeyboardKey k, {
    bool ctrl = false,
    bool shift = false,
    bool alt = false,
  }) async {
    final held = [
      if (ctrl) LogicalKeyboardKey.controlLeft,
      if (shift) LogicalKeyboardKey.shiftLeft,
      if (alt) LogicalKeyboardKey.altLeft,
    ];
    for (final m in held) {
      await tester.sendKeyDownEvent(m);
    }
    await tester.sendKeyEvent(k);
    for (final m in held.reversed) {
      await tester.sendKeyUpEvent(m);
    }
    await settle();
  }

  Future<void> click(
    Finder what, {
    int button = kPrimaryButton,
    bool ctrl = false,
  }) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(what, buttons: button, kind: PointerDeviceKind.mouse);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle();
    // Not the first half of the next double-click.
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> open(Finder what) async {
    await tester.tap(what, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(what, kind: PointerDeviceKind.mouse);
    await settle();
  }

  /// A row of the menu on top.
  Future<void> choose(String label) async {
    await tester.ensureVisible(find.text(label).last);
    await click(find.text(label).last);
  }

  /// What the file area of [pane] paints as selected.
  Set<String> get picked => state(0).selected;
}

Future<Shell> _pump(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  Remote? open = kDrive,
  bool dual = false,
  EnginePhase phase = EnginePhase.ready,
  Map<String, Object> prefs = _on,
  Brightness brightness = Brightness.light,
  ShellClient? client,
  List<Override> overrides = const [],
  double textScale = .5,
}) => pumpShell(
  tester,
  skin: Skin.windows,
  size: size,
  open: open,
  dual: dual,
  phase: phase,
  prefs: prefs,
  brightness: brightness,
  client: client,
  overrides: overrides,
  textScale: textScale,
);

void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (t) async {
      await body(t);
      expect(t.takeException(), isNull);
      // Gives the tooltips and the notices time to go.
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, variant: shellPlatform);

void main() {
  _test('every region is there, and a remote opens from the navigation pane', (
    t,
  ) async {
    final shell = await _pump(t, open: null);
    for (final region in [
      ExplorerTabStrip,
      ExplorerNavRow,
      ExplorerCommandBar,
      ExplorerNavPane,
      ExplorerThisPc,
      ExplorerStatusBar,
    ]) {
      expect(find.byType(region), findsOneWidget, reason: '$region');
    }
    expect(find.byType(JobsDock), findsNothing);
    expect(shell.labels, ['This PC']);
    // Projects, the disk and two remotes.
    expect(_in(find.byType(ExplorerStatusBar), '4 items'), findsOneWidget);

    await shell.click(_in(_nav, 'work'));
    expect(shell.at(0), (kDrive, ''));
    expect(shell.labels, ['work']);
    expect(_in(_files, 'alpha.txt'), findsOneWidget);
    expect(_in(find.byType(ExplorerStatusBar), '4 items'), findsOneWidget);

    await shell.open(_in(_files, 'Photos'));
    expect(shell.at(0), (kDrive, 'Photos'));
    expect(shell.labels, ['Photos']);
  });

  _test('back, up and forward, from the keys and the mouse', (t) async {
    final shell = await _pump(t, open: null);
    await shell.click(_in(_nav, 'work'));
    await shell.open(_in(_files, 'Photos'));
    await shell.key(LogicalKeyboardKey.backspace);
    expect(shell.at(0), (kDrive, ''), reason: 'Backspace goes back');
    await shell.key(LogicalKeyboardKey.arrowUp, alt: true);
    expect(shell.at(0), (null, ''), reason: 'above a remote is This PC');
    expect(find.byType(ExplorerThisPc), findsOneWidget);
    await shell.key(LogicalKeyboardKey.backspace);
    expect(shell.at(0), (kDrive, ''));

    await shell.click(_in(_files, 'alpha.txt'), button: kBackMouseButton);
    expect(shell.at(0), (null, ''));
    await shell.click(_nav, button: kForwardMouseButton);
    expect(shell.at(0), (kDrive, ''));
    await shell.key(LogicalKeyboardKey.arrowRight, alt: true);
    expect(shell.at(0).$1, isNull, reason: 'the step up is ahead again');

    // A favorite, the palette and a place are steps too.
    await shell.click(_in(_nav, 'box'));
    await shell.click(_in(_nav, 'work'));
    await shell.key(LogicalKeyboardKey.backspace);
    expect(shell.at(0), (kBox, ''));
  });

  _test('a folder comes back scrolled and focused as it was left', (t) async {
    final shell = await _pump(
      t,
      size: const Size(1280, 480),
      client: ShellClient()
        ..folders = {
          '': [
            for (var i = 100; i < 200; i++)
              {'Name': '$i.txt', 'Path': '$i.txt', 'IsDir': false, 'Size': 1},
          ],
        },
    );
    await shell.click(_in(_files, '101.txt'));
    for (var i = 0; i < 40; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await shell.settle();
    expect(shell.picked, {'141.txt'});
    await shell.key(LogicalKeyboardKey.arrowUp, alt: true);
    expect(find.byType(ExplorerThisPc), findsOneWidget);
    await shell.key(LogicalKeyboardKey.backspace);
    expect(_in(_files, '141.txt'), findsOneWidget);
    await shell.key(LogicalKeyboardKey.arrowDown);
    expect(shell.picked, {'142.txt'});
  });

  _test('tabs from the keyboard', (t) async {
    final shell = await _pump(t);
    await shell.key(LogicalKeyboardKey.keyT, ctrl: true);
    expect(shell.labels, ['work', 'This PC']);
    expect(shell.win.current, 1);
    await shell.click(_in(_nav, 'box'));
    expect(shell.labels, ['work', 'box']);
    await shell.key(LogicalKeyboardKey.digit1, ctrl: true);
    expect(shell.at(0), (kDrive, ''));
    await shell.key(LogicalKeyboardKey.tab, ctrl: true);
    expect(shell.at(0), (kBox, ''));
    await shell.key(LogicalKeyboardKey.tab, ctrl: true, shift: true);
    expect(shell.win.current, 0);
    await shell.key(LogicalKeyboardKey.digit9, ctrl: true);
    expect(shell.win.current, 1);
    // Not taken from a text box either.
    await shell.key(LogicalKeyboardKey.keyF, ctrl: true);
    await shell.key(LogicalKeyboardKey.keyW, ctrl: true);
    expect(shell.labels, ['work']);
    await shell.key(LogicalKeyboardKey.keyT, ctrl: true, shift: true);
    expect(shell.labels, ['work', 'box']);
    await shell.click(_in(_strip, 'work'));
    expect(shell.win.current, 0);
    await shell.click(_in(_strip, 'box'), button: kSecondaryButton);
    await shell.choose('Close other tabs');
    expect(shell.labels, ['box']);
  });

  _test('split view: two captions, and commands follow the pane clicked', (
    t,
  ) async {
    final shell = await _pump(t);
    expect(find.byType(ExplorerPaneCaption), findsNothing);
    await shell.click(_button('view'));
    await shell.choose('Split');
    expect(find.byType(ExplorerPaneCaption), findsNWidgets(2));
    expect(shell.win.tabs.single.split, isTrue);
    await shell.pane(1).open(kDrive);
    await shell.settle();
    final (left, right) = (_files.first, _files.last);
    await shell.click(_in(right, 'alpha.txt'));
    expect(shell.active, 1);
    expect(shell.state(1).selected, {'alpha.txt'});
    await shell.click(_in(left, 'beta.txt'));
    expect(shell.active, 0);
    expect(shell.state(0).selected, {'beta.txt'});
    await shell.click(_button('view'));
    await shell.choose('Split');
    expect(find.byType(ExplorerPaneCaption), findsNothing);
    expect(shell.picked, {'beta.txt'});
  });

  _test('Delete asks about exactly what is highlighted', (t) async {
    final shell = await _pump(t);
    await shell.click(_in(_files, 'alpha.txt'));
    await shell.click(_in(_files, 'gamma.txt'), ctrl: true);
    expect(shell.picked, {'alpha.txt', 'gamma.txt'});
    await shell.key(LogicalKeyboardKey.delete);
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    expect(shell.client.writes, isEmpty);
    await t.tap(
      find.descendant(of: dialog, matching: find.textContaining('Delete')).last,
    );
    await shell.settle();
    expect(shell.client.sent('operations/deletefile').map((p) => p['remote']), [
      'alpha.txt',
      'gamma.txt',
    ]);
  });

  _test('Copy to the other pane sends one copy of each, there', (t) async {
    final shell = await _pump(t, dual: true, size: const Size(1600, 800));
    await shell.pane(1).navigateTo('Photos');
    await shell.settle();
    await shell.click(_in(_files.first, 'beta.txt'));
    expect(shell.active, 0);
    await shell.click(_button('copyToOther'));
    final sent = shell.client.sent('operations/copyfile');
    expect(sent, hasLength(1));
    expect(
      (sent.single['srcFs'], sent.single['srcRemote'], sent.single['dstFs']),
      ('work:', 'beta.txt', 'box:'),
    );
  });

  _test('rename in place: from the key, the bar and the menu', (t) async {
    final shell = await _pump(t);
    Future<void> type(String name) async {
      expect(find.byType(AlertDialog), findsNothing);
      await t.enterText(
        find.descendant(of: _files, matching: find.byType(EditableText)),
        name,
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await shell.settle();
    }

    final renamed = <String>[];
    await shell.click(_in(_files, 'alpha.txt'));
    await shell.key(LogicalKeyboardKey.f2);
    await type('a1.txt');
    renamed.add('a1.txt');
    await shell.click(_in(_files, 'beta.txt'));
    await shell.click(_button('rename'));
    await type('b1.txt');
    renamed.add('b1.txt');
    await shell.click(_in(_files, 'gamma.txt'), button: kSecondaryButton);
    await shell.click(find.byTooltip('Rename (F2)').last);
    await type('c1.txt');
    renamed.add('c1.txt');
    expect(
      shell.client.sent('operations/movefile').map((p) => p['dstRemote']),
      renamed,
    );
  });

  _test('address and search from their keys', (t) async {
    final shell = await _pump(t);
    final row = find.byType(ExplorerNavRow);
    final text = find.descendant(of: row, matching: find.byType(EditableText));
    for (final (key, ctrl, alt) in [
      (LogicalKeyboardKey.keyL, true, false),
      (LogicalKeyboardKey.keyD, false, true),
      (LogicalKeyboardKey.f4, false, false),
    ]) {
      await shell.key(key, ctrl: ctrl, alt: alt);
      expect(find.text('work:'), findsWidgets, reason: '$key');
      await shell.key(LogicalKeyboardKey.escape);
    }
    for (final (key, ctrl) in [
      (LogicalKeyboardKey.keyF, true),
      (LogicalKeyboardKey.f3, false),
    ]) {
      await shell.key(key, ctrl: ctrl);
      await t.enterText(text.last, 'gam');
      await shell.settle();
      expect(shell.state(0).visibleEntries.map((e) => e.name), ['gamma.txt']);
      expect(_in(_files, 'alpha.txt'), findsNothing);
      // Backspace belongs to the text.
      await shell.key(LogicalKeyboardKey.backspace);
      expect(shell.at(0), (kDrive, ''));
      await shell.key(LogicalKeyboardKey.arrowDown);
      expect(shell.picked, {'gamma.txt'}, reason: 'Down goes to the files');
      await shell.key(LogicalKeyboardKey.escape);
      await shell.key(LogicalKeyboardKey.escape);
      expect(shell.state(0).filter, '');
    }
    final before = shell.client.sent('operations/list').length;
    await shell.key(LogicalKeyboardKey.f5);
    expect(shell.client.sent('operations/list'), hasLength(before + 1));
  });

  _test('a transfer opens its list, and Show all opens the dock', (t) async {
    final shell = await _pump(t, dual: true, size: const Size(1600, 800));
    await shell.pane(1).navigateTo('Photos');
    await shell.settle();
    await shell.click(_in(_files.first, 'beta.txt'));
    await shell.click(_button('copyToOther'));
    await t.pump(const Duration(seconds: 2));
    await shell.settle();
    await shell.click(find.textContaining('Show all'));
    expect(find.byType(JobsDock), findsOneWidget);
    await shell.click(find.byTooltip('Hide transfers').first);
    expect(find.byType(JobsDock), findsNothing);
  });

  _test('sort and view menus drive this layout', (t) async {
    final shell = await _pump(t);
    final views = shell.container.read(explorerViewProvider.notifier);
    ExplorerView view() => views.viewOf(shell.state(0));
    for (final v in [
      ExplorerView.list,
      ExplorerView.tiles,
      ExplorerView.small,
      ExplorerView.tree,
      ExplorerView.details,
    ]) {
      await shell.click(_button('view'));
      await shell.choose(v.label);
      expect(view(), v);
    }
    await shell.click(_button('sort'));
    await shell.choose('Type');
    expect(views.byTypeIn(shell.state(0)), isTrue);
    await shell.click(_button('sort'));
    await shell.choose('Descending');
    expect(views.byTypeIn(shell.state(0)), isFalse);
    await shell.click(_button('sort'));
    await shell.choose('Size');
    expect(views.byTypeIn(shell.state(0)), isNull);
    expect(shell.state(0).sortKey, SortKey.size);
    expect(shell.state(0).ascending, isFalse, reason: 'the largest first');
  });

  _test('switching to Linux Style and back keeps every place', (t) async {
    final shell = await _pump(t, dual: true, size: const Size(1600, 900));
    await shell.pane(0).navigateTo('Photos');
    shell.container.read(windowTabsProvider.notifier).openNew(remote: kBox);
    await shell.settle();
    shell.container
        .read(explorerViewProvider.notifier)
        .choose(0, ExplorerView.large);
    await shell.settle();
    final labels = shell.labels;
    expect(labels, hasLength(2));
    final listings = shell.client.sent('operations/list').length;

    final layouts = shell.container.read(savedLayoutsProvider.notifier);
    await layouts.set(DeviceForm.desktop, AppLayout.linux);
    await shell.settle();
    expect(find.byType(LinuxShell), findsOneWidget);
    expect(shell.state(0).tabs.map((x) => x.label), ['Photos', 'box']);
    expect(shell.state(1).tabs.map((x) => x.label), contains('box'));
    expect(shell.state(0).viewMode, ViewMode.list, reason: 'its own view');

    await layouts.set(DeviceForm.desktop, AppLayout.explorer);
    await shell.settle();
    expect(find.byType(ExplorerShell), findsOneWidget);
    expect(shell.labels, labels);
    expect(shell.win.tabs.first.split, isTrue);
    expect(shell.at(0), (kBox, ''));
    expect(
      shell.container
          .read(explorerViewProvider.notifier)
          .viewOf(shell.state(0)),
      ExplorerView.large,
    );
    expect(shell.client.sent('operations/list'), hasLength(listings));
  });

  _test('every size keeps the place, the selection and the tabs', (t) async {
    final shell = await _pump(t);
    await shell.open(_in(_files, 'Photos'));
    await shell.click(_in(_files, 'one.txt'));
    await shell.key(LogicalKeyboardKey.keyT, ctrl: true);
    await shell.key(LogicalKeyboardKey.digit1, ctrl: true);
    final area = t.state(_files);
    for (final (size, form) in const [
      (Size(700, 800), ExplorerMediumShell),
      (Size(320, 568), ExplorerCompactShell),
      (Size(700, 470), ExplorerMediumShell),
      (Size(1280, 800), ExplorerWideShell),
    ]) {
      await shell.resize(size);
      expect(find.byType(form), findsOneWidget, reason: '$size');
      expect(shell.win.enabled, isTrue);
      expect(shell.at(0), (kDrive, 'Photos'));
      expect(shell.labels, ['Photos', 'This PC']);
      expect(shell.picked, {'one.txt'});
      // The very same widget, so nothing in it starts over.
      expect(t.state(_files), same(area), reason: '$size');
    }
  });

  _test('until the engine is ready the frame stands and the gate shows', (
    t,
  ) async {
    await _pump(t, phase: EnginePhase.notInstalled);
    expect(find.byType(EngineGate), findsOneWidget);
    for (final region in [_strip, _bar, _nav]) {
      expect(region, findsOneWidget);
    }
    expect(find.text('Engine not installed'), findsOneWidget);
  });

  _test('a console is a tab of the window', (t) async {
    final shell = await _pump(t);
    await shell.settle();
    await shell.click(_button('more'));
    await shell.choose('Console in a new tab');
    expect(find.byType(ConsolePane), findsOneWidget);
    expect(shell.labels, ['work', 'Console']);
    await shell.key(LogicalKeyboardKey.digit1, ctrl: true);
    expect(_in(_files, 'alpha.txt'), findsOneWidget);
  });

  _test('the width and the details pane are remembered', (t) async {
    final shell = await _pump(
      t,
      prefs: {..._on, 'explorer_nav_width': 300.0, 'explorer_details': true},
    );
    await shell.settle();
    expect(t.getSize(_nav).width, 300);
    expect(find.byType(ExplorerDetailsPane), findsOneWidget);
    await shell.click(_button('details'));
    expect(find.byType(ExplorerDetailsPane), findsNothing);
    shell.set(explorerNavWidthProvider, 200.0);
    await shell.settle();
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('explorer_details'), isFalse);
    expect(p.getDouble('explorer_nav_width'), 200);
    // It stays beside the files in a smaller window. The narrowest has no room
    // for it, and brings it back when it has.
    await shell.click(_button('details'));
    await shell.resize(const Size(959, 800));
    expect(find.byType(ExplorerDetailsPane), findsOneWidget);
    await shell.resize(const Size(599, 800));
    expect(find.byType(ExplorerDetailsPane), findsNothing);
    await shell.resize(const Size(1000, 800));
    expect(find.byType(ExplorerDetailsPane), findsOneWidget);
  });

  group('settings', () {
    Future<Shell> pump(WidgetTester t, Map<String, Object> prefs) async {
      final shell = await _pump(t, prefs: prefs, size: const Size(1280, 1400));
      showSettingsDialog(t.element(find.byType(HomeScreen)));
      await shell.settle();
      return shell;
    }

    final picker = find.byType(DropdownButton<Look>);
    List<String> offered(WidgetTester t) => [
      for (final i in t.widget<DropdownButton<Look>>(picker).items!)
        (i.child as Text).data!,
    ];
    const windows = 'Windows Style (like Windows Explorer)';
    const styles = [
      windows,
      if (kMacLayoutInBuild)
        kInMacAppStore ? 'macOS Style' : 'macOS Style (like Finder)',
      'Linux Style (like Nautilus)',
    ];
    final forUnfinished = find.text('Show experimental layouts');

    _test('one choice: the looks in their order', (t) async {
      final shell = await pump(t, const {'skin': 'airclone'});
      // A retired skin key does not add an old-look row.
      expect(offered(t), styles);
      expect(find.text('Skin'), findsNothing);
      // Nothing is being tested here, so there is nothing to switch on.
      expect(forUnfinished, findsNothing);
      await shell.click(picker);
      await shell.choose(windows);
      expect(offered(t), styles);
      expect(shell.chosen, AppLayout.explorer);
      expect(find.byType(ExplorerShell), findsOneWidget);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('layout_desktop'), 'explorer');
      // The old stored skin key is left as it was.
      expect(p.getString('skin'), 'airclone');
    });

    _test('picking the look already in use stores it', (t) async {
      final shell = await pump(t, const {});
      await shell.click(picker);
      await shell.choose(windows);
      final p = await SharedPreferences.getInstance();
      expect(storedIn(p), const {'layout_desktop': 'explorer'});
    });

    _test('picking the fallback keeps a newer stored layout', (t) async {
      const prefs = {'layout_desktop': 'later'};
      final shell = await pump(t, prefs);
      await shell.click(picker);
      await shell.choose(windows);
      final p = await SharedPreferences.getInstance();
      expect(storedIn(p), prefs);
      expect(shell.chosen, AppLayout.explorer);
    });

    _test('layouts that are being tested come with the switch', (t) async {
      final shell = await _pump(
        t,
        prefs: const {'skin': 'airclone'},
        size: const Size(1280, 1400),
        overrides: [
          layoutStatusProvider.overrideWithValue(
            (layout, _) => layout == AppLayout.explorer
                ? LayoutStatus.experimental
                : layout.isInBuild
                ? LayoutStatus.confirmed
                : LayoutStatus.unsupported,
          ),
        ],
      );
      showSettingsDialog(t.element(find.byType(HomeScreen)));
      await shell.settle();
      const finished = styles;
      // Windows Style is the fallback while its layout is hidden, so it still
      // says what the window shows.
      expect(offered(t), [...finished.skip(1), windows]);
      final row = find.ancestor(of: forUnfinished, matching: find.byType(Row));
      await t.tap(find.descendant(of: row, matching: find.byType(Switch)));
      await shell.settle();
      expect(offered(t), ['$windows - experimental', ...finished.skip(1)]);
      await shell.click(picker);
      await shell.choose('$windows - experimental');
      expect(shell.chosen, AppLayout.explorer);
    });

    _test('a look brings its layout and its skin', (t) async {
      final shell = await pump(t, const {'layout_desktop': 'explorer'});
      await shell.click(picker);
      await shell.choose('Linux Style (like Nautilus)');
      expect(shell.container.read(currentLookProvider), (
        layout: AppLayout.linux,
        skin: Skin.gnome,
      ));
      final p = await SharedPreferences.getInstance();
      expect(p.getString('layout_desktop'), 'linux');
    });

    _test('a legacy skin key is not a look of its own', (t) async {
      const prefs = {'skin': 'windows'};
      final shell = await pump(t, prefs);
      expect(offered(t), styles);
      expect(find.text(windows), findsOneWidget);
      final p = await SharedPreferences.getInstance();
      expect(storedIn(p), prefs);
      await shell.click(picker);
      await shell.choose('Linux Style (like Nautilus)');
      expect(p.getString('layout_desktop'), 'linux');
      expect(p.getString('skin'), 'windows');
      expect(offered(t), styles);
    });

    for (final form in DeviceForm.values) {
      _test('${form.name}: offered', (t) async {
        SharedPreferences.setMockInitialValues({});
        await t.pumpWidget(
          ProviderScope(
            overrides: [deviceFormProvider.overrideWith(() => _Form(form))],
            child: MaterialApp(
              theme: AppTheme.build(Skin.windows, Brightness.light),
              home: const Scaffold(body: LayoutSettingsSection()),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(picker, findsOneWidget);
        // Only where one of them has been set back.
        final unfinished = AppLayout.values.any(
          (l) => l.statusOn(form) == LayoutStatus.experimental,
        );
        expect(forUnfinished, unfinished ? findsOneWidget : findsNothing);
      });
    }
  });

  _test('everything the other styles can do has a place on screen', (
    t,
  ) async {
    // Tall, so that a long menu is all in sight.
    final shell = await _pump(
      t,
      dual: true,
      size: const Size(1920, 1600),
      client: ShellClient()..features = {'PublicLink': true, 'CleanUp': true},
    );
    for (final r in [kDrive, kBox]) {
      await shell.container.read(remoteFeaturesProvider(r.fs).future);
    }
    await shell.settle();
    final left = _files.first;

    /// Opens a menu, checks what it says and closes it again.
    Future<void> menu(
      Future<void> Function() open,
      List<String> says, {
      String? sub,
    }) async {
      await open();
      if (sub != null) await shell.choose(sub);
      for (final what in says) {
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text && (w.data ?? '').startsWith(what) ||
                w is Tooltip && (w.message ?? '').startsWith(what),
          ),
          findsWidgets,
          reason: what,
        );
      }
      for (var i = 0; i < 3; i++) {
        await shell.key(LogicalKeyboardKey.escape);
      }
    }

    // Cloud remotes, and adding one.
    expect(_in(_nav, 'Cloud'), findsOneWidget);
    expect(_in(_nav, 'work'), findsOneWidget);
    expect(_in(_nav, 'Add a remote'), findsOneWidget);
    await menu(() => shell.click(_button('new')), [
      'Add a remote',
      'Encrypt a remote',
      'Upload from URL',
      'Add a folder to the navigation pane',
    ]);
    // A remote's own menu.
    await menu(() => shell.click(_in(_nav, 'work'), button: kSecondaryButton), [
      'Test connection',
      'Edit connection',
      'Duplicate remote',
      'Delete remote',
      'Mount as drive',
      'Serve on network',
      'Set as sync source',
      'Pin to Quick access',
      'Open on the other side',
    ]);
    // Local folders and disks.
    await menu(
      () => shell.click(_in(_nav, 'Projects'), button: kSecondaryButton),
      ['Remove from navigation pane'],
    );
    expect(_in(_nav, 'Disk (X:)'), findsOneWidget);
    // Transfers, sync and compare.
    await shell.click(_in(left, 'alpha.txt'));
    expect(_button('copyToOther'), findsOneWidget);
    expect(_button('moveToOther'), findsOneWidget);
    await menu(() => shell.click(_button('transfer')), [
      'Copy to',
      'Move to',
      'Copy / Move / Sync selection',
      'Compare with the other side',
    ]);
    await shell.click(_in(left, 'alpha.txt'));
    await shell.key(LogicalKeyboardKey.escape);
    await menu(() => shell.click(_button('transfer')), [
      'Copy / Move / Sync this folder',
      'Set as sync source',
    ]);
    // Split, the panes and the thumbnails.
    await menu(() => shell.click(_button('view')), ['Split']);
    await menu(() => shell.click(_button('view')), [
      'Navigation pane',
      'Details pane',
      'Transfers',
    ], sub: 'Show');
    // What the top bar and the folder tools had.
    await menu(() => shell.click(_button('more')), [
      'Folder size',
      'Storage breakdown',
      'Find duplicate files',
      'Empty trash',
      'Open network stream',
      'Console in a new tab',
      'Mount as drive',
      'Serve on network',
      'Saved tasks',
      'Back up a folder',
      'Bandwidth schedule',
      'Show transfers',
      'Command palette',
      'Keyboard shortcuts',
      'Settings',
    ]);
    // An entry's menu.
    await menu(
      () => shell.click(_in(left, 'alpha.txt'), button: kSecondaryButton),
      [
        'Open',
        'Download',
        // Not where the app may start no other program, as in Apple's store.
        if (subprocessAllowedHere) 'Compress',
        'Copy as path',
        'Get public link',
        'Checksums',
        'Properties',
      ],
    );
    await shell.click(_in(left, 'alpha.txt'));
    expect(_button('share'), findsOneWidget);
    // The transfers beside Details, and bandwidth in the status bar.
    expect(find.byTooltip('Transfers\nShow transfers'), findsOneWidget);
    expect(find.byTooltip(RegExp('[Bb]andwidth')), findsWidgets);
    // Keys that still work.
    await shell.key(LogicalKeyboardKey.f1);
    expect(find.text('Go to the last tab'), findsOneWidget);
    await shell.key(LogicalKeyboardKey.escape);
    await shell.key(LogicalKeyboardKey.keyK, ctrl: true);
    await t.enterText(find.byType(TextField).last, 'go to box');
    await shell.settle();
    expect(find.text('Go to box'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    _test('pictures, ${brightness.name}', (t) async {
      await loadExplorerFonts();
      for (final width in [1000.0, 1280.0, 1920.0]) {
        final shell = await _pump(
          t,
          size: Size(width, width > 1500 ? 1000 : 760),
          brightness: brightness,
          textScale: 1,
          client: ShellClient()..folders = _pictures,
          overrides: [jobsControllerProvider.overrideWith(_Busy.new)],
        );
        Future<void> shot(String what) async {
          await t.pump(const Duration(milliseconds: 400));
          await explorerShot(
            t,
            'shell_${width.round()}_${brightness.name}_$what',
          );
        }

        Future<void> pause() async {
          await t.pump();
          await t.pump(const Duration(milliseconds: 400));
        }

        await shot('folder');
        await t.tap(_in(_files, 'Invoices'), kind: PointerDeviceKind.mouse);
        shell.set(inspectorVisibleProvider, true);
        await pause();
        await shot('details');
        shell.set(inspectorVisibleProvider, false);
        shell.set(singlePaneProvider, false);
        await pause();
        await shell.pane(1).open(kBox, path: 'Photos');
        shell.set(activePaneProvider, 0);
        await pause();
        shell.pane(0).toggleSelect('README');
        await shot('split');
        shell.set(singlePaneProvider, true);
        shell.pane(0).goHome();
        await pause();
        await shot('this_pc');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      }
    });
  }
}

class _Form extends DeviceFormController {
  _Form(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

class _Busy extends JobsController {
  @override
  List<Job> build() => const [
    Job(
      id: 1,
      type: JobType.copy,
      source: 'work:Photos',
      dest: 'box:Photos',
      status: JobStatus.running,
      bytes: 45,
      total: 100,
    ),
  ];
}

Map<String, dynamic> _item(String path, int size, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : size,
  'ModTime': '2026-${size % 12 + 1}'.length == 6
      ? '2026-0${size % 12 + 1}-15T10:20:00Z'
      : '2026-${size % 12 + 1}-15T10:20:00Z',
};

final _pictures = {
  '': [
    for (final (i, n) in ['Archive', 'Invoices', 'Project plans'].indexed)
      _item(n, i, dir: true),
    for (final (n, size) in [
      ('A very long file name that goes on and on until it is cut.docx', 17099),
      ('backup.zip', 25940992),
      ('Budget 2026.xlsx', 29635584),
      ('main.dart', 40237),
      ('Meeting notes 2.md', 3761),
      ('Meeting notes 10.md', 11973),
      ('Presentation.pptx', 18866176),
      ('README', 10315),
      ('theme-song.mp3', 29351936),
    ])
      _item(n, size),
  ],
  'Photos': [
    for (var i = 1; i < 40; i++) _item('Photos/IMG_$i.jpg', 3000000 + i * 7919),
  ],
};

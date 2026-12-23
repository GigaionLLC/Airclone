/// What the Explorer layout must never get wrong, over the real [HomeScreen]:
/// which files an action takes, questions before anything is overwritten, slow
/// and failing remotes, and how often a remote is asked for a listing.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/remote_features.dart';
import 'package:airclone/src/state/transfers_list.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_command_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_drag.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_place_drop.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_this_pc.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone/src/ui/shell/classic_shell.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_names.dart';
import 'support/shell_harness.dart';

const _on = <String, Object>{
  'show_experimental_layouts': true,
  'layout_desktop': 'explorer',
};

final _files = find.byType(ExplorerFileArea);
final _nav = find.byType(ExplorerNavPane);
final _bar = find.byType(ExplorerCommandBar);
final _dialog = find.byType(AlertDialog);

Finder _in(Finder region, String text) =>
    find.descendant(of: region, matching: find.text(text));
Finder _button(String id) =>
    find.descendant(of: _bar, matching: find.byKey(ValueKey(id)));

/// A remote that can be slow or broken.
class _Client extends ShellClient {
  /// Calls that wait, by method and path, until their gate opens.
  final gates = <(String, String), Completer<void>>{};
  final failing = <(String, String)>{};

  /// Transfers never end.
  bool endless = false;

  static (String, String) _of(String method, Map<String, dynamic> p) =>
      (method, '${p['fs'] ?? p['srcFs']}${p['remote'] ?? p['srcRemote']}');

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final key = _of(method, params ?? const {});
    final answer = await super.rpc(method, params);
    if (endless && method == 'job/status') return {'finished': false};
    await gates[key]?.future;
    if (failing.contains(key)) throw Exception('connection reset');
    return answer;
  }

  Completer<void> hold(String method, String at) =>
      gates[(method, at)] = Completer<void>();

  int get listings => sent('operations/list').length;
  List<String> get copied => [
    for (final p in sent('operations/copyfile'))
      '${p['srcFs']}${p['srcRemote']} > ${p['dstFs']}${p['dstRemote']}',
  ];
  List<String> get moved => [
    for (final p in sent('operations/movefile'))
      '${p['srcFs']}${p['srcRemote']} > ${p['dstFs']}${p['dstRemote']}',
  ];
  List<String> get deleted => [
    for (final p in sent('operations/deletefile')) '${p['fs']}${p['remote']}',
    for (final p in sent('operations/purge')) '${p['fs']}${p['remote']}/',
  ];
}

extension on Shell {
  _Client get engine => client as _Client;
  WindowTabs get tabs => container.read(windowTabsProvider.notifier);
  WindowTabsState get win => container.read(windowTabsProvider);
  int get active => container.read(activePaneProvider);

  Future<void> settle() async {
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> key(
    LogicalKeyboardKey k, {
    bool ctrl = false,
    bool shift = false,
  }) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(k);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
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
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> answer(String button) => click(
    find.descendant(of: _dialog, matching: find.textContaining(button)).last,
  );

  /// Lets go of [files] over [on] in the file area [area].
  Future<void> drop(Finder area, PaneDragData files, Finder on) async {
    final monitor = find.descendant(
      of: area,
      matching: find.byType(ExplorerDropMonitor),
    );
    tester
        .state<ExplorerDropMonitorState>(monitor)
        .over(files, tester.getCenter(on) - tester.getTopLeft(monitor));
    await tester.pump();
    tester
        .widget<NativePaneDropRegion>(
          find
              .descendant(of: area, matching: find.byType(NativePaneDropRegion))
              .first,
        )
        .onDrop!(files);
    await settle();
  }

  Future<void> layout(AppLayout to) async {
    await container
        .read(savedLayoutsProvider.notifier)
        .set(DeviceForm.desktop, to);
    await settle();
  }
}

Future<Shell> _pump(
  WidgetTester t, {
  bool dual = false,
  Remote? open = kDrive,
  List<Override> overrides = const [],
}) => pumpShell(
  t,
  skin: Skin.windows,
  size: const Size(1600, 900),
  open: open,
  dual: dual,
  prefs: _on,
  client: _Client(),
  overrides: overrides,
);

void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (t) async {
      await body(t);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    }, variant: shellPlatform);

RcloneFile _file(String name) => RcloneFile.fromJson({
  'Name': name,
  'Path': name,
  'IsDir': false,
  'Size': 2048,
});

void main() {
  group('what an action takes', () {
    _test('Delete, Cut and Copy take the pane the user is in', (t) async {
      final shell = await _pump(t, dual: true);
      await shell.click(_in(_files.first, 'alpha.txt'));
      await shell.click(_in(_files.last, 'beta.txt'));
      await shell.key(LogicalKeyboardKey.keyX, ctrl: true);
      final clip = shell.container.read(clipboardControllerProvider);
      expect((clip.remote, clip.files.single.name), (kBox, 'beta.txt'));
      await shell.key(LogicalKeyboardKey.delete);
      await shell.answer('Delete');
      expect(shell.engine.deleted, ['box:beta.txt']);
      await shell.click(_in(_files.first, 'gamma.txt'));
      await shell.key(LogicalKeyboardKey.delete);
      await shell.answer('Delete');
      expect(shell.engine.deleted, ['box:beta.txt', 'work:gamma.txt']);
    });

    _test('the keyboard moving to the other pane makes that the one', (
      t,
    ) async {
      final shell = await _pump(t, dual: true);
      for (final (what, file, prepare) in [
        ('files', 'alpha.txt', () {}),
        (
          'tree',
          'beta.txt',
          () => shell.container
              .read(explorerViewProvider.notifier)
              .choose(1, ExplorerView.tree),
        ),
        ('This PC', 'gamma.txt', () => shell.pane(1).goHome()),
      ]) {
        prepare();
        await shell.settle();
        await shell.click(_in(_files.first, file));
        expect(shell.active, 0);
        final right = what == 'This PC'
            ? find.byType(ExplorerThisPc)
            : _files.last;
        bool inRight() {
          final at = FocusManager.instance.primaryFocus?.context;
          var found = false;
          at?.visitAncestorElements((e) {
            found = e == t.element(right);
            return !found;
          });
          return found;
        }

        for (var i = 0; i < 60 && !inRight(); i++) {
          await shell.key(LogicalKeyboardKey.tab);
        }
        expect(inRight(), isTrue, reason: what);
        expect(shell.active, 1, reason: what);
      }
    });

    _test('Delete on a row of the navigation pane asks nothing', (t) async {
      final shell = await _pump(t);
      await shell.click(_in(_files, 'alpha.txt'));
      // Leaves the keyboard on the place.
      await shell.click(_in(_nav, 'work'));
      shell.pane(0).selectOnly('alpha.txt');
      await shell.settle();
      await shell.key(LogicalKeyboardKey.delete);
      expect(_dialog, findsNothing);
      await shell.key(LogicalKeyboardKey.keyX, ctrl: true);
      expect(shell.container.read(clipboardControllerProvider).isEmpty, isTrue);
      // Back in the files it works.
      await shell.click(_in(_files, 'beta.txt'));
      await shell.key(LogicalKeyboardKey.delete);
      expect(_dialog, findsOneWidget);
    });

    _test('a filter takes what it hides out of the selection', (t) async {
      final shell = await _pump(t);
      await shell.key(LogicalKeyboardKey.keyA, ctrl: true);
      expect(shell.state(0).selected, hasLength(4));
      shell.pane(0).setFilter('beta');
      await shell.settle();
      await shell.click(_button('delete'));
      await shell.answer('Delete');
      expect(shell.engine.deleted, ['work:beta.txt']);
    });

    _test('a menu acts on what was clicked, not on the selection', (t) async {
      final shell = await _pump(t);
      await shell.click(_in(_files, 'alpha.txt'));
      await shell.click(_in(_files, 'gamma.txt'), button: kSecondaryButton);
      // A key meant for the menu does not reach the files.
      await shell.key(LogicalKeyboardKey.delete);
      expect(_dialog, findsNothing);
      await shell.click(find.byTooltip('Delete (Del)').last);
      await shell.answer('Delete');
      expect(shell.engine.deleted, ['work:gamma.txt']);
    });
  });

  group('overwriting', () {
    _test('Copy to the other pane, Paste and a drop all ask', (t) async {
      final shell = await _pump(t, dual: true);
      await shell.click(_in(_files.first, 'beta.txt'));
      await shell.click(_button('copyToOther'));
      expect(find.text('It already exists in the destination'), findsOneWidget);
      await shell.answer('Cancel');

      await shell.key(LogicalKeyboardKey.keyC, ctrl: true);
      await shell.click(_in(_files.last, 'alpha.txt'));
      await shell.key(LogicalKeyboardKey.keyV, ctrl: true);
      expect(find.text('It already exists in the destination'), findsOneWidget);
      await shell.answer('Cancel');

      await shell.drop(
        _files.last,
        PaneDragData(kDrive, '', [_file('beta.txt')]),
        _in(_files.last, 'gamma.txt'),
      );
      expect(find.text('It already exists in the destination'), findsOneWidget);
      await shell.answer('Cancel');
      expect(shell.engine.writes, isEmpty);
    });

    _test('a folder that cannot be read gets nothing', (t) async {
      final shell = await _pump(t, dual: true);
      shell.engine.failing.add(('operations/list', 'box:Photos'));
      await shell.drop(
        _files.last,
        PaneDragData(kDrive, '', [_file('beta.txt')]),
        _in(_files.last, 'Photos'),
      );
      expect(find.textContaining('nothing was copied'), findsOneWidget);
      expect(shell.engine.writes, isEmpty);
      // The pane lost its remote: what is on screen is not trusted either.
      shell.engine.failing.add(('operations/list', 'box:'));
      await shell.pane(1).refresh();
      await shell.settle();
      expect(shell.state(1).isStale, isTrue);
      await shell.click(_in(_files.first, 'beta.txt'));
      await shell.click(_button('copyToOther'));
      expect(shell.engine.writes, isEmpty);
    });
  });

  group('while something is slow', () {
    for (final (what, leave) in <(String, Future<void> Function(Shell))>[
      ('This PC', (s) async => s.pane(1).goHome()),
      ('another tab', (s) async => s.tabs.openNew(remote: kBox)),
      ('the Airclone layout', (s) => s.layout(AppLayout.airclone)),
      ('a phone-sized window', (s) => s.resize(const Size(600, 800))),
    ]) {
      _test('a drop goes on after $what is opened', (t) async {
        final shell = await _pump(t, dual: true);
        final gate = shell.engine.hold('operations/list', 'box:Photos');
        await shell.drop(
          _files.last,
          PaneDragData(kDrive, '', [_file('beta.txt')]),
          _in(_files.last, 'Photos'),
        );
        await leave(shell);
        await shell.settle();
        gate.complete();
        await shell.settle();
        expect(shell.engine.copied, ['work:beta.txt > box:Photos/beta.txt']);
      });
    }

    _test('so does a drop on a place, when the place is gone', (t) async {
      final shell = await _pump(t, open: null);
      const box = ExplorerPlace(
        kind: ExplorerPlaceKind.remote,
        remote: kBox,
        label: 'box',
      );
      final gate = shell.engine.hold('operations/list', 'box:');
      t.widget<ExplorerThisPc>(find.byType(ExplorerThisPc)).onDrop!(
        PaneDragData(kDrive, 'Photos', [_file('one.txt')]),
        box,
      );
      await shell.click(_in(_nav, 'work'));
      await shell.layout(AppLayout.airclone);
      gate.complete();
      await shell.settle();
      expect(shell.engine.copied, ['work:Photos/one.txt > box:one.txt']);
    });

    _test('a place says move or copy like the files do, and does it', (
      t,
    ) async {
      final shell = await _pump(t);
      shell.engine.features = {'Move': true};
      shell.container.invalidate(remoteFeaturesProvider);
      await shell.container.read(remoteFeaturesProvider(kDrive.fs).future);
      await shell.settle();
      Finder area(String label) => find.ancestor(
        of: _in(_nav, label),
        matching: find.byType(ExplorerPlaceDropArea),
      );
      Future<void> drop(PaneDragData files, String on, String says) async {
        t
            .state<ExplorerPlaceDropAreaState>(area(on))
            .over(files, t.getCenter(area(on)));
        await t.pump();
        expect(find.text(says), findsOneWidget);
        t
            .widget<NativePaneDropRegion>(
              find.descendant(
                of: area(on),
                matching: find.byType(NativePaneDropRegion),
              ),
            )
            .onDrop!(files);
        await shell.settle();
      }

      final one = PaneDragData(kDrive, 'Photos', [_file('one.txt')]);
      await drop(one, 'box', 'Copy to box');
      expect(shell.engine.copied, ['work:Photos/one.txt > box:one.txt']);
      await drop(one, 'work', 'Move to work');
      expect(shell.engine.moved, ['work:Photos/one.txt > work:one.txt']);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      t
          .state<ExplorerPlaceDropAreaState>(area('work'))
          .over(one, t.getCenter(area('work')));
      await t.pump();
      expect(find.text('Copy to work'), findsOneWidget);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });

    _test('files held over a tab bring it in front, and it takes them', (
      t,
    ) async {
      final shell = await _pump(t);
      shell.tabs.openNew(remote: kBox);
      await shell.settle();
      expect(shell.state(0).remote, kBox);
      final tab = find.descendant(
        of: find.byType(ExplorerTabStrip),
        matching: find.byType(ExplorerPlaceDropArea),
      );
      // The tab in front is drawn last.
      Finder of(String label) => find.ancestor(
        of: _in(find.byType(ExplorerTabStrip), label),
        matching: tab,
      );
      final files = PaneDragData(kBox, 'Photos', [_file('one.txt')]);
      void over() => t
          .state<ExplorerPlaceDropAreaState>(of('work'))
          .over(files, t.getCenter(of('work')));
      over();
      await t.pump(const Duration(milliseconds: 300));
      expect(shell.state(0).remote, kBox, reason: 'only passing over it');
      expect(find.byType(ExplorerDropLabel), findsNothing);
      await t.pump(const Duration(milliseconds: 400));
      await shell.settle();
      expect(shell.state(0).remote, kDrive);
      // Held still: nothing tells of the files again.
      expect(find.text('Copy to work'), findsOneWidget);
      t
          .widget<NativePaneDropRegion>(
            find.descendant(
              of: of('work'),
              matching: find.byType(NativePaneDropRegion),
            ),
          )
          .onDrop!(files);
      await shell.settle();
      expect(shell.engine.copied, ['box:Photos/one.txt > work:one.txt']);
    });

    for (final (how, start) in <(String, Future<void> Function(Shell))>[
      ('a button', (s) => s.click(_button('copyToOther'))),
      (
        'a key',
        (s) async {
          await s.key(LogicalKeyboardKey.keyC, ctrl: true);
          await s.click(_in(_files.last, 'gamma.txt'));
          await s.key(LogicalKeyboardKey.keyV, ctrl: true);
        },
      ),
    ]) {
      _test('$how: the question outlives the layout', (t) async {
        final shell = await _pump(t, dual: true);
        await shell.click(_in(_files.first, 'beta.txt'));
        await start(shell);
        expect(_dialog, findsOneWidget);
        await shell.layout(AppLayout.airclone);
        expect(find.byType(ClassicShell), findsOneWidget);
        await shell.answer('Keep both');
        expect(shell.engine.copied, hasLength(1));
        expect(shell.engine.copied.single, isNot(endsWith('> box:beta.txt')));
        // And the next one is not refused.
        await shell.layout(AppLayout.explorer);
        await shell.click(_in(_files.first, 'alpha.txt'));
        await shell.click(_button('copyToOther'));
        await shell.answer('Skip');
        await shell.click(_button('copyToOther'));
        expect(_dialog, findsOneWidget);
        await shell.answer('Cancel');
      });
    }

    _test('a question answered in another tab leaves that tab alone', (
      t,
    ) async {
      final shell = await _pump(t, dual: true);
      // The list of transfers would turn its ring for ever.
      await shell.container.read(openTransfersProvider.notifier).set(false);
      await shell.click(_in(_files.first, 'beta.txt'));
      await shell.click(_button('copyToOther'));
      expect(_dialog, findsOneWidget);
      shell.tabs.openNew(remote: kDrive, path: 'Photos');
      await shell.settle();
      shell.pane(0).selectOnly('one.txt');
      await shell.settle();
      shell.engine
        ..endless = true
        ..calls.clear();
      await shell.answer('Replace');
      expect(shell.state(0).selected, {'one.txt'});
      expect(shell.engine.copied, ['work:beta.txt > box:beta.txt']);
      expect(
        [for (final p in shell.engine.sent('operations/list')) p['remote']],
        everyElement(''),
        reason: 'only the two folders of the copy are looked at',
      );
    });

    _test('a cut pasted while another tab opens lists its own folder', (
      t,
    ) async {
      final shell = await _pump(t, dual: true);
      // The list of transfers would turn its ring for ever.
      await shell.container.read(openTransfersProvider.notifier).set(false);
      await shell.click(_in(_files.first, 'beta.txt'));
      await shell.key(LogicalKeyboardKey.keyX, ctrl: true);
      await shell.click(_in(_files.last, 'gamma.txt'));
      await shell.key(LogicalKeyboardKey.keyV, ctrl: true);
      expect(_dialog, findsOneWidget);
      shell.tabs.openNew(remote: kDrive, path: 'Photos');
      await shell.settle();
      shell.engine
        ..endless = true
        ..calls.clear();
      await shell.answer('Replace');
      expect(shell.engine.moved, ['work:beta.txt > box:beta.txt']);
      expect(shell.container.read(clipboardControllerProvider).isEmpty, isTrue);
      expect(
        [for (final p in shell.engine.sent('operations/list')) p['remote']],
        everyElement(''),
        reason: 'Photos, the tab in front, was not touched',
      );
    });

    _test('a delete goes on in its own tab', (t) async {
      final shell = await _pump(t);
      final gate = shell.engine.hold('operations/deletefile', 'work:alpha.txt');
      await shell.click(_in(_files, 'alpha.txt'));
      await shell.key(LogicalKeyboardKey.delete);
      await shell.answer('Delete');
      shell.tabs.openNew(remote: kBox, path: 'Photos');
      await shell.settle();
      shell.engine.calls.clear();
      gate.complete();
      await shell.settle();
      final again = shell.engine.sent('operations/list').single;
      expect((again['fs'], again['remote']), ('work:', ''));
      // The tab can also be closed; then nobody lists it.
      final second = shell.engine.hold(
        'operations/deletefile',
        'box:Photos/one.txt',
      );
      await shell.click(_in(_files, 'one.txt'));
      await shell.key(LogicalKeyboardKey.delete);
      await shell.answer('Delete');
      await shell.key(LogicalKeyboardKey.keyW, ctrl: true);
      shell.engine.calls.clear();
      second.complete();
      await shell.settle();
      expect(shell.engine.listings, 0);
    });

    _test('a late listing does not land in the folder opened since', (t) async {
      final shell = await _pump(t);
      final gate = shell.engine.hold('operations/list', 'work:Photos');
      await shell.click(_in(_files, 'alpha.txt'));
      unawaited(shell.pane(0).navigateTo('Photos'));
      await t.pump();
      // The spinner never settles.
      await t.pump(const Duration(seconds: 1));
      await t.sendKeyEvent(LogicalKeyboardKey.delete);
      await t.pump();
      expect(_dialog, findsNothing, reason: 'nothing is on screen to delete');
      await shell.key(LogicalKeyboardKey.backspace);
      gate.complete();
      await shell.settle();
      expect(shell.state(0).path, '');
      expect(_in(_files, 'alpha.txt'), findsOneWidget);
      expect(_in(_files, 'one.txt'), findsNothing);
    });
  });

  _test('a new engine: folders stay, and one that failed is listed again', (
    t,
  ) async {
    late _Engine engine;
    final client = _Client();
    final shell = await pumpShell(
      t,
      skin: Skin.windows,
      size: const Size(1600, 900),
      prefs: _on,
      client: client,
      overrides: [
        engineControllerProvider.overrideWith(() => engine = _Engine(client)),
      ],
    );
    await shell.click(_in(_files, 'beta.txt'));
    client.failing.add(('operations/list', 'box:'));
    shell.tabs.openNew(remote: kBox);
    await shell.settle();
    expect(shell.state(0).error, isNotNull);
    engine.go(null);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(shell.win.tabs, hasLength(2));
    client.failing.clear();
    client.calls.clear();
    engine.go(client);
    await shell.settle();
    expect(_in(_files, 'alpha.txt'), findsOneWidget);
    expect([for (final p in client.sent('operations/list')) p['fs']], ['box:']);
    await shell.key(LogicalKeyboardKey.digit1, ctrl: true);
    expect(shell.state(0).selected, {'beta.txt'});
  });

  group('how often a remote is asked', () {
    _test('This PC, tabs, folding and layouts list nothing twice', (t) async {
      final shell = await _pump(t, open: null);
      expect(shell.engine.listings, 0, reason: 'This PC lists no remote');
      final asked = shell.engine.sent('operations/about').length;
      expect(asked, lessThanOrEqualTo(4));

      await shell.click(_in(_nav, 'work'));
      expect(shell.engine.listings, 1);
      await shell.key(LogicalKeyboardKey.keyT, ctrl: true);
      await shell.click(_in(_nav, 'box'));
      expect(shell.engine.listings, 2);
      for (var i = 0; i < 6; i++) {
        await shell.key(LogicalKeyboardKey.tab, ctrl: true);
      }
      expect(shell.engine.listings, 2, reason: 'switching tabs');
      await shell.key(LogicalKeyboardKey.keyT, ctrl: true);
      await shell.key(LogicalKeyboardKey.keyT, ctrl: true);
      expect(
        shell.engine.sent('operations/about'),
        hasLength(asked),
        reason: 'the space on This PC is asked for once',
      );
      // Its folders are known from the pane that listed it.
      await shell.click(_in(_nav, 'work'));
      final before = shell.engine.listings;
      for (var i = 0; i < 4; i++) {
        await shell.key(
          i.isEven
              ? LogicalKeyboardKey.arrowRight
              : LogicalKeyboardKey.arrowLeft,
        );
      }
      await shell.layout(AppLayout.airclone);
      await shell.layout(AppLayout.explorer);
      expect(shell.engine.listings, before);
    });

    _test('50 transfers finishing cost a few listings, not 50', (t) async {
      final shell = await _pump(t, dual: true);
      shell.tabs.openNew(remote: kDrive, path: 'Photos', background: true);
      await shell.settle();
      final jobs = shell.container.read(jobsControllerProvider.notifier);
      final ids = [
        for (var i = 0; i < 50; i++)
          jobs.add(type: JobType.copy, source: 'work:$i', dest: 'box:$i').id,
      ];
      shell.engine.calls.clear();
      for (final id in ids) {
        jobs.markDone(id, JobStatus.success);
        await t.pump(const Duration(milliseconds: 20));
      }
      await t.pump(const Duration(seconds: 5));
      await shell.settle();
      final asked = shell.engine.sent('operations/list');
      expect(asked.map((p) => p['fs']).toSet(), {'work:', 'box:'});
      expect(asked.length, inInclusiveRange(4, 6));
      expect(asked.map((p) => p['remote']), everyElement(''));
    });
  });
}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;

  static EngineUi _with(RcloneClient? c) => EngineUi(
    phase: c == null ? EnginePhase.starting : EnginePhase.ready,
    version: c == null ? null : 'v1.2.3',
    client: c,
  );

  @override
  EngineUi build() => _with(_client);
  @override
  Future<void> bootstrap() async {}
  void go(RcloneClient? c) => state = _with(c);
}

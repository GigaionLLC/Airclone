/// Random use of the Linux Style layout with a finger, on a phone and a tablet,
/// over a remote that is slow, fails and changes: a tap, a hold and a button are
/// about what was on the screen when the finger came down, and nothing is deleted
/// that the question did not name.
library;

import 'dart:math';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:airclone/src/ui/linux/linux_grid_tile.dart';
import 'package:airclone/src/ui/linux/linux_list_row.dart';
import 'package:airclone/src/ui/linux/linux_preview.dart';
import 'package:airclone/src/ui/linux/linux_rows.dart';
import 'package:airclone/src/ui/linux/linux_sheets.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone/src/ui/linux/linux_touch.dart';
import 'package:airclone_rc/airclone_rc.dart' show ObjectRef;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_rig.dart';
import 'support/mac_columns_rig.dart' show ColumnClient;
import 'support/shell_harness.dart';

const _tree = {
  '': ['A/', 'B/', 'C/', 'a.bin', 'b.bin', 'p.jpg'],
  'A': ['A/', 'B/', 'a.bin', 'b.bin', 'p.jpg', 'q.jpg'],
  'A/A': ['a.bin', 'b.bin', 'c.bin'],
  'A/B': ['a.bin', 'b.bin'],
  'B': ['A/', 'a.bin', 'p.jpg'],
  'B/A': ['a.bin', 'b.bin'],
  'C': <String>[],
};

String _parent(String path) =>
    path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
String _leaf(String path) => path.split('/').last;

/// Does what it is told, and has every change checked first.
class _Client extends ColumnClient {
  String? Function(String method, Map<String, dynamic> p) check = _closed;
  static String? _closed(String m, Map<String, dynamic> _) =>
      'nobody asked for $m';
  final wrong = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    final p = params ?? const <String, dynamic>{};
    final changes =
        method.startsWith('sync/') ||
        const {
          'operations/deletefile',
          'operations/purge',
          'operations/copyfile',
          'operations/movefile',
          'operations/mkdir',
        }.contains(method);
    if (changes && !'${p['remote']}'.contains('airclone-check-')) {
      if (check(method, p) case final why?) wrong.add('$why: $method $p');
      final at = '${p['remote'] ?? ''}';
      final list = engine.folders[_parent(at)];
      if (method == 'operations/deletefile') list?.remove(_leaf(at));
      if (method == 'operations/purge') {
        list?.remove('${_leaf(at)}/');
        engine.folders.removeWhere((f, _) => f == at || f.startsWith('$at/'));
      }
    }
    return super.rpc(method, params);
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/$remote', const {});
}

typedef _Item = ({LinuxRow row, bool on, Rect at});

class _Walk {
  _Walk(this.t, this.shell, int seed) : random = Random(seed);
  final WidgetTester t;
  final Shell shell;
  final Random random;
  final log = <String>[];

  _Client get client => shell.client as _Client;
  BrowserState get s => shell.state(0);
  T any<T>(List<T> of) => of[random.nextInt(of.length)];
  String get story => log.skip(max(0, log.length - 30)).join('\n');
  bool one(int of) => random.nextInt(of) == 0;

  static Rect _rect(Element e) {
    final box = e.renderObject! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// The items on the screen, as they are drawn.
  List<_Item> get items {
    final area = find.byType(LinuxFileArea).evaluate().firstOrNull;
    if (area == null || s.remote == null) return const [];
    // Those of the folder before are still there, pale, and take no press.
    if (s.openLoading && s.openEntries.isEmpty) return const [];
    final files = _rect(area);
    return [
      for (final e
          in find
              .byWidgetPredicate((w) => w is LinuxGridTile || w is LinuxListRow)
              .evaluate())
        if (switch (e.widget) {
              final LinuxGridTile w => (
                row: w.row,
                on: w.look.selected,
                at: _rect(e),
              ),
              final LinuxListRow w => (
                row: w.row,
                on: w.look.selected,
                at: _rect(e),
              ),
              _ => null,
            }
            case final i? when files.deflate(4).contains(_on(i)))
          i,
    ];
  }

  static Offset _on(_Item i) => Offset(
    min(i.at.left + 60, i.at.center.dx),
    i.at.height > 90 ? i.at.top + 24 : i.at.center.dy,
  );

  Set<String> get picked => {
    for (final g in shell.scope().groups)
      for (final f in g.files)
        g.parentPath.isEmpty ? f.name : '${g.parentPath}/${f.name}',
  };

  bool get _covered =>
      find.byType(LinuxMenuSheet).evaluate().isNotEmpty ||
      find.byType(AlertDialog).evaluate().isNotEmpty ||
      find.byType(LinuxPreview).evaluate().isNotEmpty;

  void agree() {
    expect(client.wrong, isEmpty, reason: story);
    // Those that are drawn as selected are, and the strip is there for them.
    final all = items;
    final on = {
      for (final i in all)
        if (i.on) i.row.path,
    };
    if (!s.search.inSubfolders) {
      final seen = {for (final i in all) i.row.path};
      expect(on, picked.intersection(seen), reason: story);
      if (s.remote != null) {
        final strip = find.byType(LinuxPickedActions, skipOffstage: false);
        expect(
          strip.evaluate().isNotEmpty,
          s.hasSelection ||
              shell.container.read(linuxSelectModeProvider(0)) != null,
          reason: story,
        );
      }
    }
    expect(t.takeException(), isNull, reason: story);
  }

  void change({bool here = false}) {
    final engine = client.engine;
    final folder = here && engine.folders.containsKey(s.path)
        ? s.path
        : any(engine.folders.keys.toList());
    final list = engine.folders[folder]!;
    if (list.isNotEmpty && random.nextBool()) {
      final gone = list.removeAt(random.nextInt(list.length));
      log.add('remote: "$folder" loses $gone');
      if (!gone.endsWith('/')) return;
      final path = [
        if (folder.isNotEmpty) folder,
        gone.substring(0, gone.length - 1),
      ].join('/');
      engine.folders.removeWhere((f, _) => f == path || f.startsWith('$path/'));
      engine.errors[path] = 'directory not found';
      return;
    }
    final name = any(['0.bin', 'a.bin', 'b.bin', 'n.jpg', 'z.bin']);
    if (list.contains(name)) return;
    log.add('remote: "$folder" gets $name');
    list.insert(random.nextInt(list.length + 1), name);
  }

  /// Something else happens while a finger is down.
  Future<void> _meanwhile() async {
    switch (random.nextInt(6)) {
      case 0 || 1:
        change(here: true);
        shell.pane(0).refresh().ignore();
      case 2:
        log.add('  meanwhile up');
        shell.pane(0).upOrHome();
      case 3:
        final tabs = shell.container.read(windowTabsProvider);
        if (tabs.tabs.length < 2) return;
        log.add('  meanwhile the other tab');
        shell.container
            .read(windowTabsProvider.notifier)
            .select(tabs.tabs[1 - tabs.current].id);
      default:
        return;
    }
    await t.pump(Duration(milliseconds: any([0, 0, 20, 200])));
  }

  Future<void> tap() async {
    final all = items;
    if (all.isEmpty) return;
    final i = any(all);
    final before = (tab: shell.pane(0).currentTab, path: s.path, fs: s.remote);
    final picking =
        s.hasSelection ||
        shell.container.read(linuxSelectModeProvider(0)) != null;
    log.add('tap ${i.row.path}, picking: $picking');
    final finger = await t.startGesture(_on(i));
    if (one(3)) await _meanwhile();
    final was = picked;
    await finger.up();
    final now = (tab: shell.pane(0).currentTab, path: s.path, fs: s.remote);
    if (s.search.inSubfolders) return rest();
    if (now != before) {
      // Into the folder that was touched, or somewhere else meanwhile.
      if (now.path != before.path &&
          identical(now.tab, before.tab) &&
          now.fs == before.fs &&
          now.path.length > before.path.length) {
        expect(now.path, i.row.path, reason: story);
      }
    } else {
      // What the remote lost goes from the selection by itself.
      final there = {for (final i in items) i.row.path};
      final own = {i.row.path};
      expect(picked.difference(was).difference(own), isEmpty, reason: story);
      expect(
        was.difference(picked).difference(own).intersection(there),
        isEmpty,
        reason: story,
      );
    }
    await rest();
    if (find.byType(LinuxPreview).evaluate().isNotEmpty) {
      expect(find.text(_leaf(i.row.path)), findsWidgets, reason: story);
      await back();
    }
  }

  Future<void> hold() async {
    final all = items;
    if (all.isEmpty) return;
    final i = any(all);
    log.add('hold ${i.row.path}');
    final finger = await t.startGesture(_on(i));
    await t.pump(const Duration(milliseconds: 200));
    if (one(2)) await _meanwhile();
    // Another tab has a selection of its own.
    final was = picked;
    await t.pump(const Duration(milliseconds: 700));
    await finger.up();
    await t.pump();
    final more = picked.difference(was);
    expect(more.difference({i.row.path}), isEmpty, reason: story);
    await rest();
    if (_covered) await back();
  }

  Future<void> rowMenu() async {
    final all = items;
    if (all.isEmpty || s.viewMode == ViewMode.grid) return;
    final i = any(all);
    if (s.hasSelection ||
        shell.container.read(linuxSelectModeProvider(0)) != null) {
      return;
    }
    log.add('button of ${i.row.path}');
    final fs = s.remote!.fs;
    final finger = await t.startGesture(
      Offset(i.at.right - 20, i.at.center.dy),
    );
    if (one(3)) await _meanwhile();
    await finger.up();
    await rest();
    final delete = find.text('Delete\u2026', skipOffstage: false);
    if (delete.evaluate().isEmpty) {
      if (_covered) await back();
      return;
    }
    await t.ensureVisible(delete.first);
    await t.pump(const Duration(milliseconds: 300));
    if (one(3)) {
      change();
      shell.pane(0).refresh().ignore();
      await t.pump();
    }
    await t.tap(delete.first);
    await _answer({i.row.path}, fs);
  }

  Future<void> deletePicked() async {
    final button = find.byKey(const ValueKey('picked delete')).hitTestable();
    if (button.evaluate().isEmpty || picked.isEmpty) return;
    final what = picked;
    log.add('Delete, of $what');
    final fs = s.remote!.fs;
    await t.tap(button);
    await _answer(what, fs);
  }

  Future<void> _answer(Set<String> what, String fs) async {
    await rest();
    final ask = find.widgetWithText(FilledButton, 'Delete');
    if (ask.evaluate().isEmpty) {
      log.add('  no question');
      if (_covered) await back();
      return;
    }
    final said = [
      for (final e
          in find
              .descendant(
                of: find.byType(AlertDialog),
                matching: find.byType(Text),
              )
              .evaluate())
        (e.widget as Text).data ?? '',
    ].join(' | ');
    expect(
      said,
      contains(what.length == 1 ? _leaf(what.single) : '${what.length} '),
      reason: story,
    );
    // There is no bin behind a remote.
    expect(said, contains('permanently'), reason: story);
    if (one(3)) {
      log.add('  not');
      await t.tap(find.text('Cancel'));
      return rest();
    }
    final agreed = {for (final w in what) '$fs$w'};
    final gone = <String>{};
    client.check = (m, p) {
      final at = '${p['fs']}${p['remote']}';
      gone.add(at);
      if (m != 'operations/deletefile' && m != 'operations/purge') {
        return 'not a delete';
      }
      return agreed.contains(at) ? null : 'only $agreed was agreed to';
    };
    await t.tap(ask);
    await rest();
    client.check = _Client._closed;
    log.add('  gone: $gone');
    expect(client.wrong, isEmpty, reason: story);
    expect(gone, agreed, reason: story);
    if (find.byType(AlertDialog).evaluate().isNotEmpty) await back();
  }

  Future<void> back() async {
    log.add('Back');
    await t.binding.handlePopRoute();
    await rest();
  }

  Future<void> rest() async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> step() async {
    final n = random.nextInt(100);
    if (s.remote == null) {
      log.add('open a remote');
      shell.pane(0).goTo(any([kDrive, kBox]), '').ignore();
      return;
    }
    if (n < 26) return tap();
    if (n < 40) return hold();
    if (n < 49) return rowMenu();
    if (n < 58) return deletePicked();
    if (n < 66) return back();
    if (n < 74) {
      change();
      if (random.nextBool()) shell.pane(0).refresh().ignore();
    } else if (n < 77) {
      final ms = any([0, 0, 150, 700]);
      log.add('remote: takes $ms');
      client.engine.takes = (_) => Duration(milliseconds: ms);
    } else if (n < 80) {
      final folder = any(client.engine.folders.keys.toList());
      if (random.nextBool()) {
        log.add('remote: "$folder" fails');
        client.engine.errors[folder] = 'quota exceeded';
      } else {
        log.add('remote: all work');
        client.engine.errors.removeWhere((_, why) => why == 'quota exceeded');
      }
    } else if (n < 84) {
      final tabs = shell.container.read(windowTabsProvider);
      if (tabs.tabs.length < 2) return;
      log.add('the other tab');
      shell.container
          .read(windowTabsProvider.notifier)
          .select(tabs.tabs[1 - tabs.current].id);
    } else if (n < 88) {
      final now = t.view.physicalSize;
      log.add('turned to ${now.flipped}');
      t.view.physicalSize = now.flipped;
    } else if (n < 91) {
      log.add('the other view');
      (s.viewMode == ViewMode.grid
              ? AppCommands.viewFolders
              : AppCommands.viewIcons)
          .call(shell.scope());
    } else if (n < 94) {
      final text = any(['', '', 'a', 'bin']);
      log.add('filter "$text"');
      shell.pane(0).setFilter(text);
    } else if (n < 97) {
      log.add('Select items');
      shell.container.read(linuxSelectModeProvider(0).notifier).begin();
    } else {
      final button = find.bySemanticsLabel('Sidebar').hitTestable();
      if (button.evaluate().isEmpty) return;
      log.add('side bar, and a place');
      await t.tap(button.first);
      await rest();
      final place = find.descendant(
        of: find.byType(LinuxSidebar),
        matching: find.text(any(['box', 'work'])),
      );
      if (place.evaluate().isEmpty) return back();
      await t.tap(place.first);
    }
  }
}

void main() {
  const seeds = int.fromEnvironment('WALKS', defaultValue: 4);
  const first = int.fromEnvironment('FIRST', defaultValue: 1);
  for (var seed = first; seed < first + seeds; seed++) {
    testWidgets('walk $seed', (t) async {
      final client = _Client();
      client.engine.folders.addAll({
        for (final MapEntry(:key, :value) in _tree.entries) key: [...value],
      });
      final phone = seed.isOdd;
      final shell = await pumpLinux(
        t,
        client: client,
        size: phone ? const Size(360, 800) : const Size(768, 1024),
        device: phone ? DeviceForm.phone : DeviceForm.tablet,
      );
      shell.container
          .read(windowTabsProvider.notifier)
          .openNew(remote: kBox, path: 'A', background: true);
      await t.pumpAndSettle();
      final walk = _Walk(t, shell, seed);
      for (var i = 0; i < 90; i++) {
        await walk.step();
        await t.pump(Duration(milliseconds: walk.any([0, 0, 20, 100, 600])));
        await t.pump();
        await t.pump();
        walk.agree();
      }
      shell.pane(0).closeSearch();
      await walk.rest();
      walk.agree();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    }, variant: shellPlatform);
  }
}

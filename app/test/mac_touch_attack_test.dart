/// Random use of the macOS Style with fingers, over a remote that is slow, fails
/// and changes: whatever happens, a tap, a hold, a drop and every question are
/// about what was on the screen when they began. A walk runs on a phone, a phone
/// on its side, and a tablet both ways.
///
/// `--dart-define=WALKS=40` for more of them, `FIRST=7` for a certain one and
/// `SAY=true` to see its steps.
library;

import 'dart:async';
import 'dart:math';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/mac/mac_column.dart';
import 'package:airclone/src/ui/mac/mac_content.dart';
import 'package:airclone/src/ui/mac/mac_entries.dart';

import 'package:airclone/src/ui/mac/mac_place_drop.dart' as places;
import 'package:airclone/src/ui/mac/mac_touch_select.dart';
import 'package:airclone/src/ui/pane_drag.dart' show joinPath;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/attack_client.dart';
import 'support/mac_rig.dart';
import 'support/mac_touch_rig.dart';
import 'support/shell_harness.dart';

typedef _Row = ({String path, bool dir, bool on, Rect at});

const _forms = [kPhone, kTablet, kPhoneLow, kTabletLow];

class _Walk {
  _Walk(this.t, this.shell, int seed, this.size) : random = Random(seed);
  final WidgetTester t;
  final Shell shell;
  final Random random;
  final log = AttackLog();
  Size size;

  CheckedClient get client => shell.client as CheckedClient;
  T any<T>(List<T> of) => of[random.nextInt(of.length)];
  bool oneIn(int n) => random.nextInt(n) == 0;
  BrowserState get s => shell.state(0);
  BrowserController get pane => shell.pane(0);
  String get fs => s.remote?.fs ?? '';
  bool get tablet => size.shortestSide >= 600;
  String story() => log.skip(max(0, log.length - 25)).join('\n');

  static Rect _rect(Element e) {
    final box = e.renderObject! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Rect? get area {
    final all = find.byType(MacContent).evaluate();
    return all.isEmpty ? null : _rect(all.single).deflate(4);
  }

  /// The items on screen that a finger can get at.
  List<_Row> rows() => [
    for (final e in find.byType(MacItemSemantics).evaluate())
      (
        path: (e.widget as MacItemSemantics).item.row.path,
        dir: (e.widget as MacItemSemantics).item.file.isDir,
        on: (e.widget as MacItemSemantics).item.selected,
        at: _rect(e),
      ),
    for (final e in find.byType(MacColumnRow).evaluate())
      if (_folderOf(e) case final folder?)
        (
          path: joinPath(folder, (e.widget as MacColumnRow).file.name),
          dir: (e.widget as MacColumnRow).file.isDir,
          on: (e.widget as MacColumnRow).selected,
          at: _rect(e),
        ),
  ];

  static String? _folderOf(Element row) =>
      row.findAncestorWidgetOfExactType<MacColumn>()?.folder;

  /// What a command of the bar would act on.
  Set<String> get meant => {
    for (final g in shell.scope().groups)
      for (final f in g.files) joinPath(g.parentPath, f.name),
  };

  _Row? pick() {
    final files = area;
    if (files == null || !_free) return null;
    final on = [
      for (final r in rows())
        if (files.contains(_on(r)) && _reaches(_on(r), r)) r,
    ];
    return on.isEmpty ? null : any(on);
  }

  static Offset _on(_Row r) => r.at.height > 80
      ? Offset(r.at.center.dx, r.at.top + 24)
      : Offset(r.at.left + min(110, r.at.width / 2), r.at.center.dy);

  /// Not under a bar, the title or the edge of a list.
  bool _reaches(Offset at, _Row r) {
    final hits = t.hitTestOnBinding(at).path.map((e) => e.target).toSet();
    return find
        .byType(MacContent)
        .evaluate()
        .any((e) => hits.contains(e.renderObject));
  }

  /// No question, menu or preview is in front.
  bool get _free =>
      find.byType(ModalBarrier).evaluate().length < 2 &&
      find.byType(KitMenuPanel).evaluate().isEmpty;

  void agree() {
    expect(client.wrong, isEmpty, reason: story());
    final thrown = t.takeException();
    expect(
      thrown,
      isNull,
      reason: '${story()}\n${thrown is Error ? thrown.stackTrace : ''}',
    );
    if (!_free) return;
    final all = rows();
    expect(
      {
        for (final r in all)
          if (r.on) r.path,
      },
      meant.intersection({for (final r in all) r.path}),
      reason: story(),
    );
    // What is selected says so, or it could be deleted without being seen.
    if (s.selected.isNotEmpty && s.viewMode != ViewMode.gallery) {
      expect(
        macPicks(s, shell.container.read(macSelectingProvider(0))),
        isTrue,
        reason: story(),
      );
    }
  }

  Future<void> rest() async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
  }

  void change() {
    final engine = client.engine;
    final folder = any(engine.folders.keys.toList());
    final list = engine.folders[folder]!;
    if (list.isNotEmpty && random.nextBool()) {
      final gone = list.removeAt(random.nextInt(list.length));
      log.add('remote: $folder loses $gone');
      if (!gone.endsWith('/')) return;
      final path = joinPath(folder, gone.substring(0, gone.length - 1));
      engine.folders.removeWhere((f, _) => f == path || f.startsWith('$path/'));
      return;
    }
    for (final name in kAttackTree[folder] ?? const <String>[]) {
      if (list.contains(name)) continue;
      log.add('remote: $folder gets $name');
      list.insert(random.nextInt(list.length + 1), name);
      if (name.endsWith('/')) {
        engine.folders[joinPath(folder, name.substring(0, name.length - 1))] ??=
            [];
      }
      break;
    }
  }

  /// Something that happens while a finger is down. True when it is a step to
  /// another place.
  Future<bool> meanwhile() async {
    var went = false;
    switch (random.nextInt(7)) {
      case 0 || 1:
        change();
        pane.refresh().ignore();
      case 2:
        final tabs = shell.container.read(windowTabsProvider);
        if (tabs.tabs.length > 1) {
          log.add('  meanwhile: the other tab');
          shell.container
              .read(windowTabsProvider.notifier)
              .select(tabs.tabs[1 - tabs.current].id);
          went = true;
        }
      case 3:
        // In the columns the item can still be there afterwards.
        if (s.remote != null && s.viewMode != ViewMode.columns) {
          final to = any(client.engine.folders.keys.toList());
          log.add('  meanwhile: to "$to"');
          // To where it is already is no step.
          went = to != s.path;
          pane.goTo(s.remote!, to).ignore();
        }
      default:
        return false;
    }
    if (random.nextBool()) {
      await t.pump(Duration(milliseconds: any([0, 20, 120])));
    }
    return went;
  }

  Future<void> tap() async {
    final r = pick();
    if (r == null) return;
    final picks = shell.picks;
    final before = meant;
    final from = (s.remote, s.path, s.viewMode);
    log.add('tap ${r.path}, folder: ${r.dir}, picking: $picks');
    final finger = await t.startGesture(_on(r));
    final went = await meanwhile();
    final again = s.path;
    await finger.up();
    await t.pump();
    if (went) {
      // It was about what is not there any more.
      expect(s.path, again, reason: story());
      return;
    }
    if (picks) {
      expect(
        meant.difference(before).difference({r.path}),
        isEmpty,
        reason: story(),
      );
      expect(s.path, from.$2, reason: story());
    } else if (from.$3 == ViewMode.columns) {
      expect(meant.difference({...before, r.path}), isEmpty, reason: story());
    } else {
      expect({from.$2, r.path}, contains(s.path), reason: story());
    }
    await rest();
    await leave();
  }

  /// Out of whatever is in front of the files.
  Future<void> leave() async {
    for (var i = 0; i < 5 && !_free; i++) {
      await t.binding.handlePopRoute();
      await rest();
    }
    expect(_free, isTrue, reason: story());
  }

  Future<void> hold() async {
    final r = pick();
    if (r == null) return;
    final remote = fs;
    final picked = meant;
    log.add('hold ${r.path} on $remote');
    final finger = await t.startGesture(_on(r));
    final went = await meanwhile();
    // A part of what was picked may be gone by now.
    await t.pump(const Duration(milliseconds: 560));
    // Going to the same folder again lets go of what was picked.
    final what = picked.contains(r.path) && meant.contains(r.path)
        ? meant
        : {r.path};
    await finger.up();
    await rest();
    if (_free) return log.add('no menu');
    expect(went, isFalse, reason: story());
    log.add('menu for $what');
    if (oneIn(3)) {
      change();
      pane.refresh().ignore();
      await rest();
    }
    final del = find.text('Delete\u2026');
    final ren = find.text('Rename');
    if (oneIn(4) && ren.evaluate().isNotEmpty && what.length == 1) {
      return rename(what.single, remote);
    }
    if (oneIn(3) || del.evaluate().isEmpty) return leave();
    await t.tap(del, warnIfMissed: false);
    await rest();
    await answer(what, remote);
  }

  Future<void> rename(String what, String remote) async {
    log.add('rename $what');
    await t.tap(find.text('Rename'), warnIfMissed: false);
    await rest();
    final box = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(EditableText),
    );
    if (box.evaluate().isEmpty) return leave();
    await t.enterText(box, 'z${random.nextInt(1000)}.bin');
    client.check = (m, p) {
      final from = p['srcRemote'] == null
          ? '${p['srcFs']}'.replaceFirst(RegExp(r'/$'), '')
          : '${p['srcFs']}${p['srcRemote']}';
      return from == '$remote$what' ? null : 'it was for $what';
    };
    if (random.nextBool()) {
      change();
      pane.refresh().ignore();
      await t.pump();
    }
    await t.testTextInput.receiveAction(TextInputAction.done);
    await rest();
    closed();
    await leave();
  }

  void closed() => client.check = (m, _) => 'nobody asked for $m';

  /// Lets only [what] on [remote] be deleted, once agreed.
  Future<void> answer(Set<String> what, String remote) async {
    final ask = find.widgetWithText(FilledButton, 'Delete');
    if (ask.evaluate().isEmpty) {
      log.add('no question');
      return leave();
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
    expect(said, contains('permanently'), reason: story());
    if (what.length == 1) {
      expect(said, contains(what.single.split('/').last), reason: story());
    }
    if (oneIn(3)) await meanwhile();
    if (oneIn(3)) {
      log.add('not');
      await t.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancel'),
        ),
      );
      await rest();
      return;
    }
    final whole = {for (final w in what) '$remote$w'};
    final gone = <String>{};
    client.check = (m, p) {
      if (m != 'operations/deletefile' && m != 'operations/purge') {
        return 'not a delete';
      }
      final at = '${p['fs']}${p['remote']}';
      gone.add(at);
      return whole.contains(at) ? null : 'only $whole was agreed to';
    };
    await t.tap(ask);
    await rest();
    closed();
    log.add('gone: $gone');
    expect(client.wrong, isEmpty, reason: story());
    expect(gone, whole, reason: story());
    await leave();
  }

  Future<void> select() async {
    if (!_free || s.remote == null) return;
    if (shell.picks && oneIn(3)) {
      log.add('Done');
      macStopPicking(shell.scope().ref, 0);
      await t.pump();
      expect(meant, s.viewMode == ViewMode.columns ? anything : isEmpty);
      return;
    }
    log.add('Select');
    MacTouchCommands.select.call(shell.scope());
    await t.pump();
    for (var i = random.nextInt(4); i > 0 && shell.picks; i--) {
      await tap();
    }
    if (oneIn(2)) return delete();
    if (oneIn(2)) return copy();
  }

  Future<void> copy() async {
    if (!_free || meant.isEmpty) return;
    final what = meant;
    final remote = s.remote;
    log.add('Copy $what');
    MacTouchCommands.of(AppCommands.copy).call(shell.scope());
    final clip = shell.container.read(clipboardControllerProvider);
    expect(clip.remote, remote);
    expect(
      {
        for (final f in clip.files) joinPath(clip.parentPath, f.name),
      }.difference(what),
      isEmpty,
      reason: story(),
    );
    await t.pump();
  }

  /// The button of the bar in Select mode.
  Future<void> delete() async {
    if (!_free || !shell.picks) return;
    final button = find.bySemanticsLabel('Delete').hitTestable();
    if (button.evaluate().isEmpty) return;
    final what = meant;
    final remote = fs;
    log.add('Delete, of $what on $remote');
    await t.tap(button);
    await rest();
    if (what.isEmpty) {
      expect(find.byType(AlertDialog), findsNothing, reason: story());
      return;
    }
    await answer(what, remote);
  }

  /// Where the files of a call go.
  static String _to(Map<String, dynamic> p) {
    if (p['dstRemote'] case final String to) {
      return '${p['dstFs']}${parentOf(to)}';
    }
    final whole = '${p['dstFs']}'.replaceFirst(RegExp(r'/$'), '');
    final slash = whole.lastIndexOf('/');
    return slash < 0 ? '${whole.split(':').first}:' : whole.substring(0, slash);
  }

  /// Lets files go to [to] only, while [run] and what follows it goes on.
  Future<void> into(String to, FutureOr<void> Function() run) async {
    client.check = (m, p) {
      if (m == 'operations/deletefile' || m == 'operations/purge') {
        return 'nothing was to be deleted';
      }
      return _to(p) == to ? null : 'it was to go to $to';
    };
    await run();
    await rest();
    final both = find.text('Keep both');
    if (both.evaluate().isNotEmpty) {
      await t.tap(both.last);
      await rest();
    }
    await leave();
    closed();
    expect(client.wrong, isEmpty, reason: story());
  }

  String? get label => [
    for (final e in find.byType(KitDropLabel).evaluate())
      '${(e.widget as KitDropLabel).target.remote.fs}'
          '${(e.widget as KitDropLabel).target.path}',
  ].firstOrNull;

  Future<void> drag() async {
    final r = pick();
    if (r == null) return;
    log.add('drag ${r.path}');
    final finger = await t.startGesture(_on(r));
    await t.pump(const Duration(milliseconds: 560));
    for (var i = 1 + random.nextInt(3); i > 0; i--) {
      final files = area;
      if (files == null) break;
      final folders = [
        for (final f in rows())
          if (f.dir && f.path != r.path && files.contains(_on(f))) _on(f),
      ];
      final to = folders.isNotEmpty && random.nextInt(4) > 0
          ? any(folders)
          : Offset(
              files.left + random.nextDouble() * files.width,
              files.top + random.nextDouble() * files.height,
            );
      await finger.moveTo(to);
      await t.pump(Duration(milliseconds: any([0, 100, 900])));
      await finger.moveTo(to + const Offset(1, 1));
      await t.pump();
      if (oneIn(4)) {
        change();
        pane.refresh().ignore();
        await t.pump();
      }
    }
    final to = label;
    if (to == null) {
      // Nothing would happen, or it is over something else of the window, which
      // has a label of its own.
      final other = find.byType(places.MacDropLabel).evaluate().isNotEmpty;
      if (other) await finger.moveTo(const Offset(-50, -50));
      log.add('let go where nothing takes it');
      await finger.up();
      await rest();
      return leave();
    }
    log.add('let go where it says $to');
    await into(to, finger.up);
  }

  Future<void> paste() async {
    final clip = shell.container.read(clipboardControllerProvider);
    if (clip.isEmpty || s.remote == null || !_free) return;
    final to = '$fs${s.openFolder}';
    log.add('Paste into $to');
    final scope = shell.scope();
    await into(to, () {
      AppCommands.paste.call(scope);
      if (oneIn(3)) pane.upOrHome();
    });
  }

  Future<void> step() async {
    if (s.remote == null && oneIn(2)) {
      log.add('from the first page');
      pane.goTo(any([kDrive, kBox]), '').ignore();
      return;
    }
    final n = random.nextInt(100);
    if (n < 30) {
      await tap();
    } else if (n < 44) {
      await hold();
    } else if (n < 52) {
      await select();
    } else if (n < 60) {
      await delete();
    } else if (n < 68) {
      tablet ? await drag() : await paste();
    } else if (n < 73) {
      log.add('Back');
      await t.binding.handlePopRoute();
    } else if (n < 77) {
      change();
      if (random.nextBool()) pane.refresh().ignore();
    } else if (n < 80) {
      final ms = any([0, 0, 150, 700]);
      log.add('remote: takes $ms');
      client.engine.takes = (_) => Duration(milliseconds: ms);
    } else if (n < 84) {
      if (s.remote == null || !_free) return;
      final to = any([
        ViewMode.list,
        ViewMode.grid,
        if (tablet) ViewMode.columns,
      ]);
      log.add('view ${to.name}');
      pane.setViewMode(to);
    } else if (n < 87) {
      final tabs = shell.container.read(windowTabsProvider);
      if (tabs.tabs.length < 2 || !_free) return;
      log.add('other tab');
      shell.container
          .read(windowTabsProvider.notifier)
          .select(tabs.tabs[1 - tabs.current].id);
    } else if (n < 90) {
      if (!_free) return;
      final text = any(['', '', 'a', 'b']);
      log.add('filter "$text"');
      pane.setFilter(text);
    } else if (n < 92) {
      if (!_free) return;
      log.add('turned');
      size = size.flipped;
      t.view.physicalSize = size;
    } else if (n < 95) {
      final files = area;
      if (files == null || !_free) return;
      log.add('fling');
      await t.flingFrom(
        files.center,
        Offset(0, random.nextBool() ? -120 : 160),
        1500,
      );
    } else if (n < 97) {
      await copy();
    } else {
      await paste();
    }
  }

  Future<void> pump() async {
    final ms = any([0, 0, 20, 100, 250, 600]);
    await t.pump(Duration(milliseconds: ms));
    await t.pump();
    log.add('  ($ms ms) ${s.viewMode.name} $fs"${s.path}" $meant');
  }
}

void main() {
  const seeds = int.fromEnvironment('WALKS', defaultValue: 4);
  const first = int.fromEnvironment('FIRST', defaultValue: 1);
  for (var seed = first; seed < first + seeds; seed++) {
    testWidgets('walk $seed', (t) async {
      final said = FlutterError.onError!;
      FlutterError.onError = (d) {
        // A scroll bar that fades while one list takes over from another says
        // so for a frame, in tests only.
        if ('${d.exception}'.contains('Scrollbar')) return;
        // ignore: avoid_print
        print('$d'.split('\n').where((l) => l.contains('.dart:')).join('\n'));
        said(d);
      };
      addTearDown(() => FlutterError.onError = said);
      final client = CheckedClient();
      client.engine.folders.addAll({
        for (final MapEntry(:key, :value) in kAttackTree.entries)
          key: [...value],
      });
      final size = _forms[seed % _forms.length];
      final shell = await pumpMacTouch(t, size: size, client: client);
      shell.container.read(windowTabsProvider.notifier).openNew(remote: kBox);
      await t.pumpAndSettle();
      final walk = _Walk(t, shell, seed, size);
      for (var i = 0; i < 90; i++) {
        await walk.step();
        await walk.pump();
        walk.agree();
      }
      await walk.rest();
      await walk.leave();
      walk.agree();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 30));
    }, variant: shellPlatform);
  }
}

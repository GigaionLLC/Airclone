/// Random use of the macOS Style layout, over a remote that is slow, fails and
/// changes: whatever happens, Delete, Rename and Paste are about what is drawn.
library;

import 'dart:math';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/mac/mac_column.dart';
import 'package:airclone/src/ui/mac/mac_entries.dart';
import 'package:airclone/src/ui/mac/mac_file_area.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_columns_rig.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _tree = {
  '': ['A/', 'B/', 'C/', 'a.bin', 'b.bin'],
  'A': ['A/', 'B/', 'a.bin', 'b.bin'],
  'A/A': ['A/', 'a.bin', 'b.bin', 'c.bin'],
  'A/A/A': ['a.bin'],
  'A/B': ['a.bin', 'b.bin'],
  'B': ['A/', 'a.bin'],
  'B/A': ['a.bin', 'b.bin'],
  'C': <String>[],
};

class _Walk {
  _Walk(this.t, this.shell, int seed) : random = Random(seed);
  final WidgetTester t;
  final Shell shell;
  final Random random;
  final log = <String>[];
  Duration _clock = Duration.zero;

  T any<T>(List<T> of) => of[random.nextInt(of.length)];
  BrowserState get s => shell.state(0);
  String get fs => s.remote?.fs ?? '';

  /// The rows on screen: path, whether it is a folder, highlighted, where.
  List<({String path, bool dir, bool on, Rect at})> rows() => [
    for (final e in find.byType(MacColumnRow).evaluate())
      if (e.findAncestorWidgetOfExactType<MacColumn>() case final column?)
        if ((e.widget as MacColumnRow).note == null)
          (
            path: joinPath(column.folder, (e.widget as MacColumnRow).file.name),
            dir: (e.widget as MacColumnRow).file.isDir,
            on: (e.widget as MacColumnRow).selected,
            at: _rect(e),
          ),
    for (final e in find.byType(MacItemSemantics).evaluate())
      (
        path: (e.widget as MacItemSemantics).item.row.path,
        dir: (e.widget as MacItemSemantics).item.file.isDir,
        on: (e.widget as MacItemSemantics).item.selected,
        at: _rect(e),
      ),
  ];

  static Rect _rect(Element e) {
    final box = e.renderObject! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Set<String> get drawn => {
    for (final r in rows())
      if (r.on) r.path,
  };

  Set<String> get meant => {
    for (final g in shell.scope().groups)
      for (final f in g.files) joinPath(g.parentPath, f.name),
  };

  void agree() {
    expect(drawn, meant, reason: _story());
    final Object? thrown = t.takeException();
    final stack = thrown is Error ? '\n${thrown.stackTrace}' : '';
    expect(thrown, isNull, reason: '${_story()}$stack');
  }

  String _story() => log.skip(max(0, log.length - 25)).join('\n');

  Future<void> key(
    LogicalKeyboardKey k, {
    bool shift = false,
    bool ctrl = false,
    String? letter,
  }) async {
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(k, character: letter);
    if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }

  Future<void> press(Offset at, {bool ctrl = false, bool shift = false}) async {
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    _clock += const Duration(seconds: 2);
    await mouse.down(at, timeStamp: _clock);
    await mouse.up(timeStamp: _clock);
    if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }

  static const _files = Rect.fromLTRB(205, 90, 1275, 740);

  Future<void> step() async {
    final engine = shell.engine;
    if (s.remote == null && random.nextInt(3) == 0) {
      log.add('from the start page');
      shell.pane(0).goTo(any([kDrive, kBox]), '').ignore();
    }
    final n = random.nextInt(100);
    if (n < 22) {
      final on = [
        for (final r in rows())
          if (_files.contains(r.at.topLeft + const Offset(60, 11))) r,
      ];
      if (on.isEmpty) return;
      final r = any(on);
      final how = random.nextInt(6);
      log.add(
        'click ${r.path} ${how == 0
            ? 'ctrl'
            : how == 1
            ? 'shift'
            : ''}',
      );
      final icons = s.viewMode == ViewMode.grid;
      await press(
        icons
            ? Offset(r.at.center.dx, r.at.top + 20)
            : r.at.topLeft + const Offset(60, 11),
        ctrl: how == 0,
        shift: how == 1,
      );
    } else if (n < 26) {
      final x = 230.0 + random.nextInt(1000);
      log.add('click beside, $x');
      await press(Offset(x, 700));
    } else if (n < 50) {
      final k = any([
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.home,
        LogicalKeyboardKey.end,
      ]);
      final shift = random.nextInt(5) == 0;
      log.add('${k.keyLabel} ${shift ? 'shift' : ''}');
      await key(k, shift: shift);
    } else if (n < 53) {
      log.add('letter b');
      await key(LogicalKeyboardKey.keyB, letter: 'b');
    } else if (n < 56) {
      final view = any([
        ViewMode.columns,
        ViewMode.columns,
        ViewMode.tree,
        ViewMode.grid,
      ]);
      log.add('view ${view.name}');
      shell.pane(0).setViewMode(view);
    } else if (n < 60) {
      final tabs = shell.container.read(windowTabsProvider);
      log.add('other tab');
      shell.container
          .read(windowTabsProvider.notifier)
          .select(tabs.tabs[1 - tabs.current].id);
    } else if (n < 64) {
      final k = any([
        LogicalKeyboardKey.escape,
        LogicalKeyboardKey.backspace,
        LogicalKeyboardKey.f5,
      ]);
      log.add(k.keyLabel);
      await key(k);
    } else if (n < 68) {
      final back = random.nextBool();
      log.add(back ? 'back' : 'forward');
      if (back && shell.pane(0).canBack) shell.pane(0).back().ignore();
      if (!back && shell.pane(0).canForward) shell.pane(0).forward().ignore();
    } else if (n < 74) {
      final folder = any(engine.folders.keys.toList());
      final list = engine.folders[folder]!;
      if (list.isNotEmpty && random.nextBool()) {
        final gone = list.removeAt(random.nextInt(list.length));
        log.add('remote: $folder loses $gone');
        if (gone.endsWith('/')) {
          final path = joinPath(folder, gone.substring(0, gone.length - 1));
          engine.folders.removeWhere(
            (f, _) => f == path || f.startsWith('$path/'),
          );
          engine.errors[path] = 'directory not found';
        }
      } else {
        final all = _tree[folder] ?? const <String>[];
        for (final name in all) {
          if (list.contains(name)) continue;
          log.add('remote: $folder gets $name');
          list.add(name);
          if (name.endsWith('/')) {
            final path = joinPath(folder, name.substring(0, name.length - 1));
            engine.folders[path] ??= [
              for (final n in _tree[path] ?? const <String>[])
                if (!n.endsWith('/')) n,
            ];
            engine.errors.remove(path);
          }
          break;
        }
      }
    } else if (n < 79) {
      final folder = any(engine.folders.keys.toList());
      if (random.nextBool()) {
        log.add('remote: $folder fails');
        engine.errors[folder] = 'quota exceeded';
      } else {
        log.add('remote: all work');
        engine.errors.removeWhere((_, why) => why == 'quota exceeded');
      }
    } else if (n < 82) {
      final ms = any([0, 0, 150, 700]);
      log.add('remote: takes $ms');
      engine.takes = (_) => Duration(milliseconds: ms);
    } else if (n < 85) {
      final text = any(['', '', 'a', 'b', 'bin']);
      log.add('filter "$text"');
      shell.pane(0).setFilter(text);
    } else if (n < 87) {
      final by = any(SortKey.values);
      log.add('sort ${by.name}');
      shell.pane(0).setSort(by);
    } else if (n < 89) {
      log.add('copy, and go on');
      await key(LogicalKeyboardKey.keyC, ctrl: true);
      final clip = shell.container.read(clipboardControllerProvider);
      if (meant.isNotEmpty && find.byType(KitRenameField).evaluate().isEmpty) {
        expect(
          {
            for (final f in clip.files) joinPath(clip.parentPath, f.name),
          }.difference(meant),
          isEmpty,
          reason: _story(),
        );
        expect(clip.remote, s.remote, reason: _story());
      }
    } else if (n < 91) {
      await paste();
    } else if (n < 93) {
      await drop();
    } else if (n < 94) {
      log.add('subfolders');
      shell.pane(0)
        ..setFilter('b')
        ..setSearchScope(
          s.search.inSubfolders ? SearchScope.folder : SearchScope.subfolders,
        );
    } else if (n < 97) {
      await delete();
    } else {
      await rename();
    }
  }

  Future<void> delete() async {
    final what = meant;
    final remote = fs;
    log.add('Delete, of $what on $remote');
    // For a frame after a change of tab the keyboard may be nowhere. The key
    // then does nothing.
    final inFiles =
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<MacFileArea>() !=
        null;
    shell.client.calls.clear();
    await key(LogicalKeyboardKey.delete);
    if (random.nextBool()) await t.pump(const Duration(milliseconds: 900));
    await _rest();
    final ask = find.widgetWithText(FilledButton, 'Delete');
    if (find.byType(KitRenameField).evaluate().isNotEmpty) {
      log.add('it was for the name');
      expect(ask, findsNothing, reason: _story());
      await key(LogicalKeyboardKey.escape);
      return _rest();
    }
    final asks = what.isNotEmpty && inFiles;
    expect(ask, asks ? findsOneWidget : findsNothing, reason: _story());
    if (!asks) return;
    if (random.nextInt(3) == 0) {
      log.add('not');
      await t.tap(find.text('Cancel'));
    } else {
      await t.tap(ask);
    }
    await _rest();
    final gone = {
      for (final (m, p) in shell.client.calls)
        if (m == 'operations/deletefile' || m == 'operations/purge')
          '${p['fs']}${p['remote']}',
    };
    if (log.last == 'not') return expect(gone, isEmpty, reason: _story());
    // What is in a folder goes with it.
    expect(gone, {
      for (final w in what)
        if (!what.any((f) => w.startsWith('$f/'))) '$remote$w',
    }, reason: _story());
  }

  /// Where the files of the last calls went.
  Set<String> get _to => {
    for (final (m, p) in shell.client.calls)
      if (m == 'operations/copyfile')
        '${p['dstFs']}${parentOf(p['dstRemote'] as String)}'
      else if (m == 'sync/copy')
        _around('${p['dstFs']}'),
  };

  /// The folder that the folder [at], a remote of its own, is in.
  static String _around(String at) {
    final to = at.endsWith('/') ? at.substring(0, at.length - 1) : at;
    final slash = to.lastIndexOf('/');
    return slash < 0 ? '${to.split(':').first}:' : to.substring(0, slash);
  }

  Future<void> paste() async {
    final clip = shell.container.read(clipboardControllerProvider);
    if (clip.isEmpty || s.remote == null) return;
    final to = '$fs${s.openFolder}';
    log.add('Paste ${clip.parentPath} ${clip.files.length} to $to');
    shell.client.calls.clear();
    await key(LogicalKeyboardKey.keyV, ctrl: true);
    // Something else at once.
    if (random.nextBool()) await key(LogicalKeyboardKey.arrowUp);
    await _rest();
    final both = find.text('Keep both');
    if (both.evaluate().isNotEmpty) {
      await t.tap(both.last);
      await _rest();
    }
    log.add('went to $_to');
    expect(_to.difference({to}), isEmpty, reason: _story());
  }

  Future<void> drop() async {
    final area = find.byType(KitDropMonitor);
    final on = [
      for (final r in rows())
        if (_files.contains(r.at.topLeft + const Offset(60, 11))) r,
    ];
    if (area.evaluate().isEmpty || on.isEmpty) return;
    final monitor = t.state<KitDropMonitorState>(area.first);
    final origin = t.getTopLeft(area.first);
    const from = Remote(name: 'c', type: 's3', fs: 'c:');
    final data = PaneDragData(from, '', [
      RcloneFile.fromJson({'Name': 'n${log.length}.txt', 'Size': 1}),
    ]);
    for (var i = 1 + random.nextInt(2); i > 0; i--) {
      final r = any(on);
      if (!monitor.mounted) return;
      log.add('over ${r.path}');
      monitor.over(data, r.at.topLeft + const Offset(60, 11) - origin);
      await t.pump(Duration(milliseconds: any([0, 100, 900])));
      await t.pump();
    }
    if (!monitor.mounted) return;
    final label = [
      for (final e in find.byType(Text).evaluate())
        if ((e.widget as Text).data case final d? when d.startsWith('Copy to '))
          d.substring(8),
    ];
    final name = s.remote!.name;
    monitor.widget.onOver(null, null);
    if (random.nextInt(3) == 0) {
      log.add('let go elsewhere');
      return;
    }
    shell.client.calls.clear();
    final region = find.ancestor(
      of: area.first,
      matching: find.byType(NativePaneDropRegion),
    );
    t.widget<NativePaneDropRegion>(region.first).onDrop!(data);
    await _rest();
    log.add('dropped on $label, went to $_to');
    if (label.length != 1) return;
    for (final went in _to) {
      expect(went.split(':').first, name, reason: _story());
      final folder = went.split(':').last;
      expect(
        folder.isEmpty ? name : folder.split('/').last,
        label.single,
        reason: _story(),
      );
    }
  }

  Future<void> rename() async {
    final what = meant;
    final remote = fs;
    log.add('Enter, for $what on $remote');
    shell.client.calls.clear();
    await key(LogicalKeyboardKey.enter);
    await t.pump();
    await t.pump();
    final box = find.byType(KitRenameField);
    if (box.evaluate().isEmpty) {
      await _rest();
      final late = box.evaluate().isNotEmpty;
      final asks = find.byType(AlertDialog).evaluate().isNotEmpty;
      log.add('no name box; later: $late; a dialog: $asks; $what');
      if (asks || late) await key(LogicalKeyboardKey.escape);
      await _rest();
      return;
    }
    expect(what, hasLength(1), reason: _story());
    final before = t.widget<KitRenameField>(box).file.name;
    expect(before, what.single.split('/').last, reason: _story());
    final name = 'z${random.nextInt(1000)}.bin';
    await t.enterText(
      find.descendant(of: box, matching: find.byType(EditableText)),
      name,
    );
    if (random.nextBool()) await t.pump(const Duration(milliseconds: 800));
    if (box.evaluate().isEmpty) {
      // What it was for has gone.
      log.add('it closed');
    } else if (random.nextBool()) {
      await key(LogicalKeyboardKey.enter);
    } else {
      log.add('ended by a press');
      await press(const Offset(700, 700));
    }
    await _rest();
    for (final (m, p) in shell.client.calls) {
      if (m == 'operations/movefile') {
        expect(
          '${p['srcFs']}${p['srcRemote']}',
          '$remote${what.single}',
          reason: _story(),
        );
      }
    }
  }

  Future<void> _rest() async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> pump() async {
    final ms = any([0, 0, 0, 20, 100, 250, 600]);
    await t.pump(Duration(milliseconds: ms));
    // A row that came in is selected a moment later.
    await t.pump();
    log.add('  ($ms ms) ${s.viewMode.name} open "${s.openFolder}" $meant');
  }
}

void main() {
  const seeds = int.fromEnvironment('WALKS', defaultValue: 4);
  const first = int.fromEnvironment('FIRST', defaultValue: 1);
  for (var seed = first; seed < first + seeds; seed++) {
    testWidgets('walk $seed', (t) async {
      final shell = await pumpColumns(t, folders: _tree);
      shell.container.read(windowTabsProvider.notifier).openNew(remote: kBox);
      await t.pumpAndSettle();
      shell.pane(0).setViewMode(ViewMode.columns);
      await t.pumpAndSettle();
      final walk = _Walk(t, shell, seed);
      for (var i = 0; i < 150; i++) {
        // Two or three things can be done between two pictures.
        for (var fast = walk.random.nextInt(4) == 0 ? 3 : 1; fast > 0; fast--) {
          await walk.step();
        }
        await walk.pump();
        walk.agree();
      }
      await walk._rest();
      // A search below the folder goes on for as long as it takes.
      shell.pane(0).closeSearch();
      await walk._rest();
      await t.pumpAndSettle();
      walk.agree();
    }, variant: shellPlatform);
  }
}

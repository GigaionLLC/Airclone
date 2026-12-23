/// Random use of the Windows Style layout, over a remote that is slow, fails and
/// changes: whatever happens, Delete, Rename, Paste and a drop are about what is
/// drawn and what the question said.
library;

import 'dart:math';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/file_tap.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart' show ObjectRef, RcloneFile;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_files.dart';
import 'support/mac_columns_rig.dart' show ColumnClient;
import 'support/shell_harness.dart';

const _tree = {
  '': ['A/', 'B/', 'C/', '.h.bin', 'a.bin', 'b.bin', 'p.jpg'],
  'A': ['A/', 'B/', 'a.bin', 'b.bin', 'p.jpg', 'q.jpg'],
  'A/A': ['A/', 'a.bin', 'b.bin', 'c.bin'],
  'A/A/A': ['a.bin'],
  'A/B': ['a.bin', 'b.bin'],
  'B': ['A/', '.h.bin', 'a.bin', 'p.jpg'],
  'B/A': ['a.bin', 'b.bin'],
  'C': <String>[],
};

/// A remote that does what it is told, and has every change checked first.
class _Client extends ColumnClient {
  /// Why the call must not come now, or null.
  String? Function(String method, Map<String, dynamic> p) check = (m, _) =>
      'nobody asked for $m';
  final wrong = <String>[];

  static bool changes(String m) =>
      m.startsWith('sync/') ||
      const {
        'operations/deletefile',
        'operations/purge',
        'operations/copyfile',
        'operations/movefile',
        'operations/mkdir',
      }.contains(m);

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    final p = params ?? const <String, dynamic>{};
    // Finds out whether two places are one, and is taken away again.
    final probe = '${p['remote']}'.contains('airclone-check-');
    if (changes(method) && !probe) {
      if (check(method, p) case final why?) wrong.add('$why: $method $p');
      final at = '${p['remote'] ?? p['srcRemote'] ?? ''}';
      final list = engine.folders[parentOf(at)];
      switch (method) {
        case 'operations/deletefile':
          list?.remove(leafOf(at));
        case 'operations/purge':
          list?.remove('${leafOf(at)}/');
          engine.folders.removeWhere((f, _) => f == at || f.startsWith('$at/'));
        case 'operations/movefile' when p['srcFs'] == p['dstFs']:
          final i = list?.indexOf(leafOf(at)) ?? -1;
          if (i >= 0) list![i] = leafOf('${p['dstRemote']}');
      }
    }
    return super.rpc(method, params);
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/$remote', const {});
}

/// With `--dart-define=SAY=true` every step is printed as it is made.
class _Log {
  final _lines = <String>[];
  int get length => _lines.length;
  String get last => _lines.last;
  Iterable<String> skip(int n) => _lines.skip(n);
  void add(String line) {
    // ignore: avoid_print
    if (const bool.fromEnvironment('SAY')) print(line);
    _lines.add(line);
  }
}

typedef _Row = ({String path, bool dir, bool? on, Rect at, bool wide});

/// The window of a walk.
enum _Form {
  wide(Size(1280, 800)),
  split(Size(1600, 800)),
  narrow(Size(600, 800)),
  fingers(Size(768, 1024));

  const _Form(this.size);
  final Size size;
}

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

class _Walk {
  _Walk(this.t, this.shell, int seed, {required this.fingers})
    : random = Random(seed);

  /// Files are tapped, on a tablet that has a keyboard.
  final bool fingers;
  final WidgetTester t;
  final Shell shell;
  final Random random;
  final log = _Log();
  Duration _clock = Duration.zero;

  _Client get client => shell.client as _Client;
  T any<T>(List<T> of) => of[random.nextInt(of.length)];
  int get pane => shell.container.read(activePaneProvider);
  bool get split => !shell.container.read(singlePaneProvider);
  BrowserState get s => shell.state(pane);
  String get fs => s.remote?.fs ?? '';
  ExplorerView get view =>
      shell.container.read(explorerViewProvider.notifier).viewOf(s);

  Finder area(int pane) =>
      find.byWidgetPredicate((w) => w is ExplorerFileArea && w.pane == pane);

  static Rect _rect(Element e) {
    final box = e.renderObject! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// The items on screen in [pane]. Whether one is highlighted is not known of
  /// the gallery.
  List<_Row> rows(int pane) {
    final now = shell.state(pane);
    if (now.remote == null) return const [];
    return [
      for (final e
          in find
              .descendant(
                of: area(pane),
                matching: find.byType(ExplorerFileItem),
              )
              .evaluate())
        (
          path: _pathOf(e, now),
          dir: (e.widget as ExplorerFileItem).file.isDir,
          on: (e.widget as ExplorerFileItem).selected,
          at: _rect(e),
          wide: _rect(e).height > 80,
        ),
      for (final e
          in find
              .descendant(of: area(pane), matching: find.byType(FileTapTarget))
              .evaluate())
        if ((e.widget as FileTapTarget).id case (
          String _,
          final String folder,
          final String name,
        ))
          (
            path: joinPath(folder, name),
            dir: false,
            on: null,
            at: _rect(e),
            wide: true,
          ),
    ];
  }

  String _pathOf(Element e, BrowserState now) {
    var path = joinPath(now.path, (e.widget as ExplorerFileItem).file.name);
    if (!now.search.inSubfolders && now.viewMode != ViewMode.tree) return path;
    e.visitAncestorElements((a) {
      if (a.widget.key case ValueKey<String>(:final value)) {
        path = value.startsWith('entry:') ? value.substring(6) : value;
        return false;
      }
      return true;
    });
    return path;
  }

  Set<String> get meant => {
    for (final g in shell.scope.groups)
      for (final f in g.files) joinPath(g.parentPath, f.name),
  };

  void agree() {
    expect(client.wrong, isEmpty, reason: _story());
    // Of what is built. The gallery leaves files out, and none of those may be
    // selected.
    final all = rows(pane);
    final gallery = all.any((r) => r.on == null);
    expect(
      {
        for (final r in all)
          if (r.on ?? meant.contains(r.path)) r.path,
      },
      gallery ? meant : meant.intersection({for (final r in all) r.path}),
      reason: _story(),
    );
    Object? thrown = t.takeException();
    // Says so for one frame, while one kind of view takes over from another.
    if ('$thrown'.contains('Scrollbar')) thrown = null;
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

  Future<TestGesture> down(Offset at, {int buttons = kPrimaryButton}) async {
    final mouse = await t.createGesture(
      kind: fingers ? PointerDeviceKind.touch : PointerDeviceKind.mouse,
      buttons: buttons,
    );
    await mouse.down(at, timeStamp: _clock += const Duration(seconds: 2));
    return mouse;
  }

  Future<void> press(Offset at, {bool ctrl = false, bool shift = false}) async {
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await (await down(at)).up(timeStamp: _clock);
    if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }

  static Offset _on(_Row r) => r.wide
      ? Offset(r.at.center.dx, r.at.top + 24)
      : Offset(r.at.left + 60, r.at.center.dy);

  /// An item to press, of either side.
  (_Row, int)? pick() {
    final side = split && random.nextInt(4) == 0 ? 1 - pane : pane;
    if (area(side).evaluate().isEmpty) return null;
    final files = _rect(area(side).evaluate().single).deflate(8);
    final on = [
      for (final r in rows(side))
        if (files.contains(_on(r))) r,
    ];
    return on.isEmpty ? null : (any(on), side);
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
      engine.errors[path] = 'directory not found';
      return;
    }
    for (final name in _tree[folder] ?? const <String>[]) {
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

  Future<void> step() async {
    final engine = client.engine;
    if (s.remote == null && random.nextInt(3) == 0) {
      log.add('from This PC');
      shell.pane(pane).goTo(any([kDrive, kBox]), '').ignore();
    }
    final n = random.nextInt(116);
    if (n < 22) {
      if (pick() case (final r, final side)) {
        final how = random.nextInt(6);
        log.add(
          'click $side ${r.path} ${['ctrl', 'shift'].elementAtOrNull(how) ?? ''}',
        );
        await press(_on(r), ctrl: how == 0, shift: how == 1);
      }
    } else if (n < 24) {
      if (pick() case (final r, final side)) {
        log.add('double click $side ${r.path}, folder: ${r.dir}');
        if (!r.dir) return;
        final mouse = await down(_on(r));
        await mouse.up(timeStamp: _clock);
        await mouse.down(
          _on(r),
          timeStamp: _clock += const Duration(milliseconds: 90),
        );
        await mouse.up(timeStamp: _clock);
      }
    } else if (n < 27) {
      if (area(pane).evaluate().isEmpty) return;
      final files = _rect(area(pane).evaluate().single);
      log.add('click beside');
      await press(files.bottomRight - const Offset(40, 40));
    } else if (n < 46) {
      final k = any([
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.home,
        LogicalKeyboardKey.end,
        LogicalKeyboardKey.space,
      ]);
      final shift = random.nextInt(5) == 0;
      log.add('${k.keyLabel} ${shift ? 'shift' : ''}');
      await key(k, shift: shift);
    } else if (n < 49) {
      log.add('letter b');
      await key(LogicalKeyboardKey.keyB, letter: 'b');
    } else if (n < 55) {
      if (s.remote == null) return;
      final to = any(ExplorerView.values);
      log.add('view ${to.name}');
      shell.container.read(explorerViewProvider.notifier).choose(pane, to);
    } else if (n < 60) {
      final tabs = shell.container.read(windowTabsProvider);
      if (tabs.tabs.length < 2) return;
      log.add('other tab');
      shell.select(1 - tabs.current);
    } else if (n < 64) {
      final k = any([
        LogicalKeyboardKey.escape,
        LogicalKeyboardKey.backspace,
        LogicalKeyboardKey.f5,
      ]);
      log.add(k.keyLabel);
      await key(k);
    } else if (n < 67) {
      final back = random.nextBool();
      log.add(back ? 'back' : 'forward');
      final ctrl = shell.pane(pane);
      if (back && ctrl.canBack) ctrl.back().ignore();
      if (!back && ctrl.canForward) ctrl.forward().ignore();
    } else if (n < 73) {
      change();
    } else if (n < 77) {
      final folder = any(engine.folders.keys.toList());
      if (random.nextBool()) {
        log.add('remote: $folder fails');
        engine.errors[folder] = 'quota exceeded';
      } else {
        log.add('remote: all work');
        engine.errors.removeWhere((_, why) => why == 'quota exceeded');
      }
    } else if (n < 79) {
      final ms = any([0, 0, 150, 700]);
      log.add('remote: takes $ms');
      engine.takes = (_) => Duration(milliseconds: ms);
    } else if (n < 82) {
      final text = any(['', '', 'a', 'b', 'bin']);
      log.add('filter "$text"');
      shell.pane(pane).setFilter(text);
    } else if (n < 85) {
      if (s.remote == null) return;
      final by = any(ExplorerGroupBy.values);
      log.add('group ${by.name}');
      shell.container.read(explorerViewProvider.notifier).groupBy(pane, by);
    } else if (n < 87) {
      final heads = find.descendant(
        of: area(pane),
        matching: find.byType(ExplorerGroupHeading),
      );
      if (heads.evaluate().isEmpty) return;
      final r = _rect(any(heads.evaluate().toList()));
      final arrow = random.nextBool();
      log.add('heading ${arrow ? 'arrow' : ''}');
      await press(Offset(r.left + (arrow ? 8 : 60), r.center.dy));
    } else if (n < 89) {
      log.add('options');
      final hidden = random.nextBool();
      shell.container
          .read(layoutOptionsProvider.notifier)
          .change(
            (o) => hidden
                ? o.copyWith(hiddenItems: !o.hiddenItems)
                : o.copyWith(checkBoxes: !o.checkBoxes),
          );
    } else if (n < 91) {
      log.add('all');
      await key(LogicalKeyboardKey.keyA, ctrl: true);
    } else if (n < 93) {
      await stage();
    } else if (n < 95) {
      await paste();
    } else if (n < 97) {
      await drop();
    } else if (n < 98) {
      await dropOnPlace();
    } else if (n < 99) {
      if (s.remote == null) return;
      log.add('subfolders');
      shell.pane(pane)
        ..setFilter('b')
        ..setSearchScope(
          s.search.inSubfolders ? SearchScope.folder : SearchScope.subfolders,
        );
    } else if (n < 102) {
      await box();
    } else if (n < 106) {
      await menu();
    } else if (n < 112) {
      await delete();
    } else {
      await rename();
    }
  }

  static String _at(Map<String, dynamic> p) => '${p['fs']}${p['remote']}';

  /// Lets only [what] on [remote] be deleted, once agreed.
  Future<void> _answer(Set<String> what, String remote) async {
    final ask = find.widgetWithText(FilledButton, 'Delete');
    expect(ask, findsOneWidget, reason: _story());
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
    if (what.length == 1) {
      expect(said, contains(leafOf(what.single)), reason: _story());
    } else {
      expect(said, contains('${what.length} '), reason: _story());
    }
    // The folder can go on changing behind the question.
    if (random.nextInt(3) == 0) {
      change();
      shell.pane(pane).refresh().ignore();
      await t.pump();
    }
    if (random.nextInt(3) == 0) {
      log.add('not');
      await t.tap(find.text('Cancel'));
      return _rest();
    }
    // What is in a folder goes with it.
    final whole = {
      for (final w in what)
        if (!what.any((f) => w.startsWith('$f/'))) '$remote$w',
    };
    final gone = <String>{};
    client.check = (m, p) {
      if (m != 'operations/deletefile' && m != 'operations/purge') {
        return 'not a delete';
      }
      gone.add(_at(p));
      return whole.contains(_at(p)) ? null : 'only $whole was agreed to';
    };
    await t.tap(ask);
    await _rest();
    _closed();
    log.add('gone: $gone');
    expect(client.wrong, isEmpty, reason: _story());
    expect(gone, whole, reason: _story());
  }

  void _closed() => client.check = (m, _) => 'nobody asked for $m';

  Future<void> delete() async {
    final what = meant;
    final remote = fs;
    log.add('Delete, of $what on $remote');
    // For a frame after a change of tab the keyboard may be nowhere. The key
    // then does nothing.
    final inFiles =
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<ExplorerFileArea>() !=
        null;
    await key(LogicalKeyboardKey.delete);
    if (random.nextBool()) await t.pump(const Duration(milliseconds: 900));
    await _rest();
    if (what.isEmpty || !inFiles) {
      final asks = find.byType(AlertDialog).evaluate().isNotEmpty;
      if (!asks) return;
      expect(what, isNotEmpty, reason: _story());
    }
    await _answer(what, remote);
  }

  Future<void> menu() async {
    final (r, side) = pick() ?? (null, 0);
    if (r == null || fingers) return;
    final remote = shell.state(side).remote!.fs;
    log.add('right button on $side ${r.path}');
    final mouse = await down(_on(r), buttons: kSecondaryButton);
    if (random.nextInt(3) == 0) {
      change();
      shell.pane(side).refresh().ignore();
      await t.pump(Duration(milliseconds: any([0, 20, 200])));
    }
    await mouse.up(timeStamp: _clock);
    await t.pump();
    final what = meant;
    await _rest();
    final row = find.text('Delete');
    if (row.evaluate().isEmpty) {
      log.add('no menu, or for the folder');
      await key(LogicalKeyboardKey.escape);
      return _rest();
    }
    if (random.nextInt(3) == 0) {
      change();
      shell.pane(side).refresh().ignore();
      await _rest();
    }
    log.add('menu for $what');
    expect(what, contains(r.path), reason: _story());
    if (random.nextInt(3) == 0) {
      await key(LogicalKeyboardKey.escape);
      return _rest();
    }
    await t.tap(row.first);
    await _rest();
    await _answer(what, remote);
  }

  /// A box drawn over the files, while they may change.
  Future<void> box() async {
    if (area(pane).evaluate().isEmpty || !view.isFlat || fingers) return;
    final files = _rect(area(pane).evaluate().single);
    log.add('box');
    final ctrl = random.nextBool();
    if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final mouse = await down(files.bottomRight - const Offset(40, 40));
    for (var i = 0; i < 3; i++) {
      await mouse.moveTo(
        files.topLeft +
            Offset(
              20.0 + random.nextInt(200),
              70.0 + random.nextInt(files.height.toInt() - 120),
            ),
      );
      if (random.nextInt(3) == 0) {
        change();
        shell.pane(pane).refresh().ignore();
      }
      if (random.nextInt(4) == 0) await key(LogicalKeyboardKey.escape);
      if (random.nextInt(6) == 0) shell.pane(pane).setFilter(any(['', 'b']));
      await t.pump(Duration(milliseconds: any([0, 20, 100])));
      log.add('  $meant');
    }
    await mouse.up(timeStamp: _clock);
    if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  Future<void> stage() async {
    final what = meant;
    log.add('copy $what, and go on');
    await key(LogicalKeyboardKey.keyC, ctrl: true);
    if (what.isEmpty) return;
    final clip = shell.container.read(clipboardControllerProvider);
    if (clip.isEmpty) return;
    if (find.byType(KitRenameField).evaluate().isNotEmpty) return;
    if (clip.remote != s.remote) return;
    final has = {for (final f in clip.files) joinPath(clip.parentPath, f.name)};
    if (has.intersection(what).isEmpty) return;
    expect(has.difference(what), isEmpty, reason: _story());
  }

  /// Where the files of a call go.
  static String _to(String m, Map<String, dynamic> p) {
    if (p['dstRemote'] case final String to) {
      return '${p['dstFs']}${parentOf(to)}';
    }
    final whole = '${p['dstFs']}';
    final at = whole.endsWith('/')
        ? whole.substring(0, whole.length - 1)
        : whole;
    final slash = at.lastIndexOf('/');
    return slash < 0 ? '${at.split(':').first}:' : at.substring(0, slash);
  }

  String? Function(String, Map<String, dynamic>) _only(String to) => (m, p) {
    if (m == 'operations/deletefile' || m == 'operations/purge') {
      return 'nothing was to be deleted';
    }
    return _to(m, p) == to ? null : 'it was to go to $to';
  };

  /// Lets files go to [to] only, while [run] and what follows it goes on.
  Future<void> _into(String to, void Function() run) async {
    client.check = _only(to);
    run();
    await _rest();
    final both = find.text('Keep both');
    if (both.evaluate().isNotEmpty) {
      await t.tap(both.last);
      await _rest();
    }
    if (find.byType(AlertDialog).evaluate().isNotEmpty) {
      await key(LogicalKeyboardKey.escape);
      await _rest();
    }
    _closed();
    expect(client.wrong, isEmpty, reason: _story());
  }

  Future<void> paste() async {
    final clip = shell.container.read(clipboardControllerProvider);
    if (clip.isEmpty || s.remote == null) return;
    final to = '$fs${s.path}';
    log.add('Paste ${clip.parentPath} ${clip.files.length} to $to');
    client.check = _only(to);
    await key(LogicalKeyboardKey.keyV, ctrl: true);
    // Something else at once.
    if (random.nextBool()) await key(LogicalKeyboardKey.arrowUp);
    await _into(to, () {});
  }

  PaneDragData get _foreign =>
      PaneDragData(const Remote(name: 'c', type: 's3', fs: 'c:'), '', [
        RcloneFile.fromJson({'Name': 'n${log.length}.txt', 'Size': 1}),
      ]);

  /// The folder and remote the label at the pointer tells of.
  String? get _label => [
    for (final e in find.byType(KitDropLabel).evaluate())
      '${(e.widget as KitDropLabel).target.remote.fs}'
          '${(e.widget as KitDropLabel).target.path}',
  ].firstOrNull;

  Future<void> drop() async {
    final monitors = find.descendant(
      of: area(pane),
      matching: find.byType(KitDropMonitor),
    );
    if (monitors.evaluate().isEmpty) return;
    final monitor = t.state<KitDropMonitorState>(monitors.first);
    final data = _foreign;
    for (var i = 1 + random.nextInt(2); i > 0; i--) {
      final (r, side) = pick() ?? (null, 0);
      if (r == null || side != pane || !monitor.mounted) return;
      log.add('over ${r.path}');
      monitor.over(data, _on(r) - t.getTopLeft(monitors.first));
      await t.pump(Duration(milliseconds: any([0, 100, 900])));
      await t.pump();
    }
    if (!monitor.mounted) return;
    final to = _label;
    if (random.nextInt(4) == 0) {
      change();
      shell.pane(pane).refresh().ignore();
      if (random.nextBool()) await t.pump();
    }
    monitor.widget.onOver(null, null);
    if (random.nextInt(3) == 0 || to == null) {
      return log.add('let go elsewhere');
    }
    final region = find.descendant(
      of: area(pane),
      matching: find.byType(NativePaneDropRegion),
    );
    log.add('dropped where it said $to');
    await _into(
      to,
      () => t.widget<NativePaneDropRegion>(region.first).onDrop!(data),
    );
  }

  /// On a tab, a part of the address or the navigation pane, which can stand for
  /// another folder by the time the files are let go.
  Future<void> dropOnPlace() async {
    final places = find.byWidgetPredicate((w) => w is KitPlaceDropArea);
    final all = places.evaluate().toList();
    if (all.isEmpty) return;
    final e = any(all);
    final area = (e as StatefulElement).state as KitPlaceDropAreaState;
    final data = _foreign;
    area.over(data, _rect(e).center);
    await t.pump();
    final to = _label;
    Finder inside(Type what) => find.descendant(
      of: find.byElementPredicate((x) => x == e),
      matching: find.byType(what),
    );
    void leave() => t.widget<KitDragWatch>(inside(KitDragWatch).first).onLeft();
    if (!area.mounted) return;
    if (to == null) {
      leave();
      return log.add('no drop there');
    }
    if (random.nextBool()) {
      log.add('elsewhere meanwhile');
      any(<void Function()>[
        () => shell.select(0),
        () => shell.pane(pane).upOrHome(),
        () => shell.pane(pane).goTo(kBox, 'A').ignore(),
      ])();
      if (random.nextBool()) await t.pump();
    }
    if (!area.mounted) return;
    final drop = t
        .widget<NativePaneDropRegion>(inside(NativePaneDropRegion).first)
        .onDrop;
    leave();
    log.add('dropped on a place that said $to');
    if (drop != null) await _into(to, () => drop(data));
    if (area.mounted) await t.pump(const Duration(seconds: 1));
  }

  Future<void> rename() async {
    final what = meant;
    final remote = fs;
    log.add('F2, for $what on $remote');
    await key(LogicalKeyboardKey.f2);
    // At once, before the box is there.
    if (random.nextInt(3) == 0 && what.length == 1) {
      log.add('and Delete');
      await key(LogicalKeyboardKey.delete);
    }
    await t.pump();
    await t.pump();
    await t.pump();
    final field = find.byType(KitRenameField);
    final dialog = find.byType(AlertDialog);
    if (field.evaluate().isEmpty && dialog.evaluate().isEmpty) {
      await _rest();
      if (field.evaluate().isNotEmpty || dialog.evaluate().isNotEmpty) {
        log.add('late');
        await key(LogicalKeyboardKey.escape);
      }
      return _rest();
    }
    if (dialog.evaluate().isNotEmpty) {
      expect(
        find.widgetWithText(FilledButton, 'Delete').evaluate().length,
        0,
        reason: _story(),
      );
    }
    expect(what, hasLength(1), reason: _story());
    final text = find.descendant(
      of: field.evaluate().isNotEmpty ? field : dialog,
      matching: find.byType(EditableText),
    );
    final name = 'z${random.nextInt(1000)}.bin';
    await t.enterText(text.first, name);
    if (random.nextBool()) await t.pump(const Duration(milliseconds: 800));
    client.check = (m, p) {
      final from = p['srcRemote'] == null
          ? '${p['srcFs']}'.replaceFirst(RegExp(r'/$'), '')
          : '${p['srcFs']}${p['srcRemote']}';
      return from == '$remote${what.single}'
          ? null
          : 'it was for ${what.single}';
    };
    if (field.evaluate().isEmpty) {
      await key(LogicalKeyboardKey.enter);
    } else {
      switch (random.nextInt(4)) {
        case 0:
          await key(LogicalKeyboardKey.enter);
        case 1:
          log.add('ended by a click on another file');
          if (pick() case (final r, _)) await press(_on(r));
        case 2:
          log.add('ended by another tab');
          final tabs = shell.container.read(windowTabsProvider);
          FocusManager.instance.primaryFocus?.unfocus();
          if (tabs.tabs.length > 1) shell.select(1 - tabs.current);
        default:
          log.add('ended by going up');
          FocusManager.instance.primaryFocus?.unfocus();
          shell.pane(pane).upOrHome();
      }
    }
    await _rest();
    if (dialog.evaluate().isNotEmpty) {
      await key(LogicalKeyboardKey.escape);
      await _rest();
    }
    if (field.evaluate().isNotEmpty) await key(LogicalKeyboardKey.escape);
    await _rest();
    _closed();
  }

  Future<void> _rest() async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> pump() async {
    final ms = any([0, 0, 0, 20, 100, 250, 600]);
    await t.pump(Duration(milliseconds: ms));
    // A row that came in is selected a moment later.
    await t.pump();
    log.add(
      '  ($ms ms) $pane ${s.remote == null ? '-' : view.name} "${s.path}" $meant',
    );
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
      final form = _Form.values[seed % _Form.values.length];
      final fingers = form == _Form.fingers;
      final shell = await pumpExplorerFiles(
        t,
        client: client,
        dual: form == _Form.split,
        size: form.size,
        overrides: [
          if (fingers)
            deviceFormProvider.overrideWith(() => _Device(DeviceForm.tablet)),
        ],
      );
      if (form != _Form.split) {
        shell.container.read(windowTabsProvider.notifier).openNew(remote: kBox);
      }
      await t.pumpAndSettle();
      final walk = _Walk(t, shell, seed, fingers: fingers);
      for (var i = 0; i < 100; i++) {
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
      shell.pane(1).closeSearch();
      await walk._rest();
      await t.pumpAndSettle();
      walk.agree();
    }, variant: shellPlatform);
  }
}

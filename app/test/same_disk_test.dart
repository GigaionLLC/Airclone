import 'dart:async';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/same_disk.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/drag_keys.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Remote _local(String fs) =>
    Remote(name: fs, type: 'local', fs: fs, isLocal: true);
final _home = _local('/h/me/');
final _docs = _local('/h/me/Documents/');
final _stick = _local('/media/stick/');
const _box = Remote(name: 'box', type: 'dropbox', fs: 'box:');

const _file = RcloneFile(name: 'a.txt', path: 'x/a.txt', isDir: false);
const _folder = RcloneFile(name: 'sub', path: 'x/sub', isDir: true);

KitPlace _place(Remote remote, [String path = '']) => KitPlace(
  kind: KitPlaceKind.folder,
  remote: remote,
  path: path,
  label: path,
);

/// A computer whose disks are known by the start of a path.
class _Disks {
  _Disks(this.disks);
  final Map<String, String> disks;
  final links = <String>{};
  final asked = <(List<String>, bool)>[];
  Completer<void>? held;

  Future<List<OnDisk>?> ask(List<String> paths, {required bool follow}) async {
    asked.add((paths, follow));
    await held?.future;
    final found = <OnDisk>[];
    for (final p in paths) {
      final on = [
        for (final d in disks.keys)
          if (p.startsWith(d)) d,
      ]..sort((a, b) => b.length - a.length);
      if (on.isEmpty) return null;
      found.add(OnDisk(disks[on.first]!, isLink: !follow && links.contains(p)));
    }
    return found;
  }
}

void main() {
  _Disks computer() => _Disks({'/': 'root', '/media/stick': 'stick'});

  test('the disk in a Windows path', () {
    String? on(String p) => diskInPath(p, windows: true);
    expect(on('C:/a/b'), 'c:');
    expect(on(r'c:\'), 'c:');
    expect(on('D:'), 'd:');
    expect(on('//NAS/Share/a'), '//nas/share');
    expect(on(r'\\nas\share'), '//nas/share');
    expect(on('//nas/share2/a'), isNot(on('//nas/share/a')));
    expect(on('//nas'), isNull);
    expect(on('//?/C:/a'), isNull);
    expect(on('//./C:/a'), isNull);
    expect(on('/c/a'), isNull);
    expect(on('Cc:/a'), isNull);
    // Elsewhere two slashes are one.
    expect(diskInPath('//nas/share/a', windows: false), isNull);
  });

  group('the answer', () {
    late _Disks disks;
    late DateTime now;
    late SameDisk same;
    setUp(() {
      disks = computer();
      now = DateTime(2026);
      same = SameDisk(disks.ask, () => now);
    });
    tearDown(() => same.dispose());

    Future<bool> one(
      String to, {
      List<String> from = const ['/h/me/x'],
      List<String> dragged = const [],
    }) async {
      final drag = Object();
      bool ask() =>
          same.isOne(drag, () => (folders: from, dragged: dragged), to);
      // Nothing is known at first, and a copy is safe.
      expect(ask(), isFalse);
      await pumpEventQueue();
      return ask();
    }

    test('is yes only on one disk', () async {
      expect(await one('/h/me/Documents'), isTrue);
    });
    test('is no on another', () async {
      expect(await one('/media/stick'), isFalse);
    });
    test('is no with files from two disks', () async {
      expect(await one('/h', from: ['/h/me/x', '/media/stick/a']), isFalse);
      expect(await one('/media/stick', from: ['/h', '/media/stick']), isFalse);
    });
    test('is yes with an ordinary folder', () async {
      expect(await one('/h/y', from: ['/media'], dragged: ['/media/x']), true);
    });
    test('is no when a dragged folder is another disk', () async {
      expect(
        await one('/h/y', from: ['/media'], dragged: ['/media/stick']),
        isFalse,
      );
    });
    test('is no for a link', () async {
      disks.links.add('/h/link');
      expect(await one('/h/y', from: ['/h'], dragged: ['/h/link']), isFalse);
      expect(disks.asked.last.$1, ['/h/link']);
      expect(disks.asked.last.$2, isFalse);
    });
    test('is no when the system cannot say', () async {
      disks.disks.remove('/');
      expect(await one('/h/me/Documents'), isFalse);
    });
    test('is no where nothing is asked', () async {
      same.dispose();
      same = SameDisk(null);
      expect(await one('/h/me/Documents'), isFalse);
      expect(await one('D:/', from: ['C:/a']), isFalse);
      // The path says it, at once.
      expect(
        same.isOne(
          Object(),
          () => (folders: ['C:/a', 'c:/b'], dragged: ['C:/a/s']),
          'C:/Users',
        ),
        isTrue,
      );
    });

    test('is asked for once, and again when it is old', () async {
      expect(await one('/h/me/Documents'), isTrue);
      final before = disks.asked.length;
      expect(same.diskOf('/h/me/Documents'), 'root');
      expect(disks.asked, hasLength(before));
      // Something else was mounted there.
      disks.disks['/h/me/Documents'] = 'other';
      now = now.add(const Duration(seconds: 6));
      var told = 0;
      same.addListener(() => told++);
      expect(same.diskOf('/h/me/Documents'), 'root');
      await pumpEventQueue();
      expect(told, 1);
      expect(same.diskOf('/h/me/Documents'), 'other');
    });

    test('for thousands of folders is asked for in parts', () async {
      final many = [for (var i = 0; i < 5000; i++) '/h/$i'];
      expect(await one('/h/me', from: ['/h'], dragged: many), isTrue);
      expect(
        disks.asked.map((a) => a.$1.length),
        everyElement(lessThanOrEqualTo(200)),
      );
    });
  });

  test('a folder does not go into itself by way of another place', () {
    PaneDragData folder(Remote remote, String parent, String name) =>
        PaneDragData(remote, parent, [
          RcloneFile(name: name, path: name, isDir: true),
        ]);
    for (final (files, to) in [
      (folder(_home, '', 'Documents'), _place(_docs)),
      (folder(_home, '', 'Documents'), _place(_docs, 'a/b')),
      (folder(_local('C:/'), 'Users', 'me'), _place(_local('c:/USERS/ME/'))),
      (folder(_local('//NAS/S/'), '', 'a'), _place(_local('//nas/s/A/'), 'b')),
    ]) {
      expect(canDropOn(files, to), isFalse);
      expect(canDropOn(files, to, copies: true), isFalse);
    }
    // Beside it, with a name that begins alike.
    expect(canDropOn(folder(_home, '', 'Doc'), _place(_docs)), isTrue);
  });

  test('keys and remotes come before the disk', () {
    bool moves(
      Remote to, {
      bool ctrl = false,
      bool shift = false,
      bool one = true,
    }) => dropMoves(
      PaneDragData(_home, 'x', const [_file]),
      to,
      movesItself: false,
      sameDisk: one,
      keys: (ctrl: ctrl, shift: shift),
    );
    expect(moves(_docs), isTrue);
    expect(moves(_docs, one: false), isFalse);
    expect(moves(_docs, ctrl: true), isFalse);
    expect(moves(_docs, one: false, shift: true), isTrue);
    // Within one place it is what the engine can.
    expect(moves(_home), isFalse);
  });

  group('the label and the drop', () {
    late _Disks disks;
    late List<(PaneDragData, KitPlace, bool?)> dropped;
    setUp(() {
      disks = computer();
      dropped = [];
    });

    Future<KitPlaceDropAreaState> pump(WidgetTester t, KitPlace place) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [askDiskProvider.overrideWithValue(disks.ask)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: KitPlaceDropArea(
                place: place,
                label: (target) => Text(target.label),
                onDrop: (files, to, {move}) => dropped.add((files, to, move)),
                child: const SizedBox(width: 200, height: 40),
              ),
            ),
          ),
        ),
      );
      return t.state(find.byType(KitPlaceDropArea));
    }

    void letGo(WidgetTester t, PaneDragData files) => t
        .widget<NativePaneDropRegion>(find.byType(NativePaneDropRegion))
        .onDrop!(files);
    PaneDragData from(Remote remote, [RcloneFile file = _file]) =>
        PaneDragData(remote, 'x', [file]);
    const at = Offset(20, 20);

    testWidgets('on the same disk both move', (t) async {
      final area = await pump(t, _place(_docs));
      final files = from(_home);
      area.over(files, at);
      await t.pumpAndSettle();
      expect(find.textContaining('Move to'), findsOneWidget);
      letGo(t, files);
      expect(dropped.single.$3, isTrue);
    });

    testWidgets('on another disk, and to and from a remote, both copy', (
      t,
    ) async {
      for (final (source, to) in [
        (_home, _stick),
        (_stick, _docs),
        (_home, _box),
        (_box, _docs),
      ]) {
        final area = await pump(t, _place(to));
        final files = from(source);
        area.over(files, at);
        await t.pumpAndSettle();
        expect(find.textContaining('Copy to'), findsOneWidget);
        letGo(t, files);
        expect(dropped.removeLast().$3, isFalse);
      }
    });

    testWidgets('a late answer changes the label, and with it the drop', (
      t,
    ) async {
      disks.held = Completer();
      final area = await pump(t, _place(_docs));
      final files = from(_home, _folder);
      area.over(files, at);
      await t.pump();
      expect(find.textContaining('Copy to'), findsOneWidget);
      // The pointer does not move meanwhile.
      disks.held!.complete();
      await t.pumpAndSettle();
      expect(find.textContaining('Move to'), findsOneWidget);
      letGo(t, files);
      expect(dropped.single.$3, isTrue);
    });

    testWidgets('an answer after the drop changes nothing', (t) async {
      disks.held = Completer();
      final area = await pump(t, _place(_docs));
      final files = from(_home);
      area.over(files, at);
      await t.pump();
      expect(find.textContaining('Copy to'), findsOneWidget);
      letGo(t, files);
      expect(dropped.single.$3, isFalse);
      disks.held!.complete();
      await t.pumpAndSettle();
      expect(dropped, hasLength(1));
      expect(find.textContaining('Move to'), findsNothing);
    });

    testWidgets('a late answer is about the place that the label named', (
      t,
    ) async {
      disks.held = Completer();
      final area = await pump(t, _place(_docs, 'one'));
      final files = from(_home);
      area.over(files, at);
      await t.pump();
      await pump(t, _place(_docs, 'two'));
      disks.held!.complete();
      await t.pumpAndSettle();
      expect(find.text('Move to one'), findsOneWidget);
      letGo(t, files);
      expect(dropped.single.$2.path, 'one');
      expect(dropped.single.$3, isTrue);
    });

    testWidgets('Ctrl still copies, and Shift moves to another disk', (
      t,
    ) async {
      for (final (key, to, says) in [
        (LogicalKeyboardKey.controlLeft, _docs, false),
        (LogicalKeyboardKey.shiftLeft, _stick, true),
      ]) {
        final area = await pump(t, _place(to));
        final files = from(_home);
        await t.sendKeyDownEvent(key);
        area.over(files, at);
        await t.pumpAndSettle();
        expect(dragModifiers(), isNotNull);
        expect(
          find.textContaining(says ? 'Move to' : 'Copy to'),
          findsOneWidget,
        );
        await t.sendKeyUpEvent(key);
        letGo(t, files);
        expect(dropped.removeLast().$3, says);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Ctrl let go of together with the button still copies', (
      t,
    ) async {
      for (final (wait, copies) in [(0, true), (300, false)]) {
        final area = await pump(t, _place(_docs));
        final files = from(_home);
        area.over(files, at);
        await t.pumpAndSettle();
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        area.over(files, at);
        await t.pump();
        expect(find.textContaining('Copy to'), findsOneWidget);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        area.over(files, at);
        await t.pump(Duration(milliseconds: wait));
        letGo(t, files);
        expect(dropped.removeLast().$3, !copies, reason: 'after $wait ms');
        await t.pumpAndSettle();
      }
      // A key that is pressed counts at once, and so does the answer of a disk.
      disks.held = Completer();
      final area = await pump(t, _place(_docs, 'late'));
      final files = from(_home, _folder);
      area.over(files, at);
      await t.pump();
      disks.held!.complete();
      await t.pump();
      await t.pump();
      expect(find.textContaining('Move to'), findsOneWidget);
      letGo(t, files);
      expect(dropped.removeLast().$3, isTrue);
      area.over(files, at);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      area.over(files, at);
      letGo(t, files);
      expect(dropped.removeLast().$3, isFalse);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a pane follows a late answer too', (t) async {
      disks.held = Completer();
      final said = <KitDropTarget?>[];
      await t.pumpWidget(
        ProviderScope(
          overrides: [askDiskProvider.overrideWithValue(disks.ask)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: KitDropMonitor(
              remote: _docs,
              path: '',
              movesItself: true,
              folderAt: (_) => (id: 'sub', path: 'sub'),
              onOver: (target, _) => said.add(target),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      t
          .state<KitDropMonitorState>(find.byType(KitDropMonitor))
          .over(from(_home), at);
      expect(said.map((s) => s!.label), ['Copy to sub']);
      disks.held!.complete();
      await t.pumpAndSettle();
      expect(said.last!.label, 'Move to sub');
    });
  });

  test('the system says which disk', () async {
    final home = Directory.systemTemp.createTempSync('airclone-disk');
    addTearDown(() => home.deleteSync(recursive: true));
    Directory('${home.path}/a').createSync();
    Directory('${home.path}/b\nc').createSync();
    Link('${home.path}/link').createSync('${home.path}/a');
    final box = ProviderContainer();
    addTearDown(box.dispose);
    final ask = box.read(askDiskProvider)!;
    final said = (await ask([
      home.path,
      '${home.path}/a',
      '${home.path}/link',
    ], follow: false))!;
    expect(said.map((d) => d.disk).toSet(), hasLength(1));
    expect(said.map((d) => d.isLink), [false, false, true]);
    expect(
      (await ask(['${home.path}/link'], follow: true))!.single.isLink,
      false,
    );
    if (Platform.isLinux) {
      expect(await ask(['${home.path}/b\nc'], follow: true), hasLength(1));
      final proc = await ask(['/proc', '/'], follow: true);
      expect(proc![0].disk, isNot(proc[1].disk));
    }
    expect(await ask(['${home.path}/none', home.path], follow: true), isNull);
  }, skip: Platform.isWindows ? 'the path tells it there' : false);
}

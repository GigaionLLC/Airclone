import 'dart:ui' as ui;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/ui/drag_out.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

const _home = Remote(name: 'Home', type: 'local', fs: '/h/me/', isLocal: true);
const _disk = Remote(name: 'Disk', type: 'local', fs: 'C:/', isLocal: true);
const _nas = Remote(name: 'N', type: 'local', fs: '//NAS/Büro/', isLocal: true);
const _box = Remote(name: 'box', type: 'dropbox', fs: 'box:');

const _uris = 'text/uri-list';
const _macUri = 'public.file-url';
const _hdrop = 'NativeShell_CF_15';

List<RcloneFile> _files(List<String> names) => [
  for (final n in names) RcloneFile(name: n, path: n, isDir: !n.contains('.')),
];

/// Two folders of one place, with a folder, names that need care, and one name
/// that is in both.
PaneDragData _two(Remote remote) => PaneDragData(
  remote,
  'a b',
  _files(['same.txt', '50% #1.txt', 'sub']),
  more: [
    (parentPath: 'Ü/日本', files: _files(['same.txt'])),
  ],
);

class _Session extends Fake
    with Diagnosticable
    implements DropSession, DragSession {
  _Session([this.items = const []]);
  @override
  final List<DropItem> items;
}

class _Item extends Fake with Diagnosticable implements DropItem {
  _Item(this.localData);
  @override
  final Object? localData;
}

/// What another program is offered by [item]: the format, and what is in it.
Future<List<(String, Object?)>> _offered(DragItem item) async => [
  for (final data in item.data)
    for (final r in (await data).representations)
      (r.format, (r as dynamic).data as Object?),
];

/// All that one drag hands over, asked for as the drag library does.
Future<DragConfiguration?> _start(WidgetTester t) async {
  final source = t.widget<DragItemWidget>(find.byType(DragItemWidget));
  final session = _Session();
  final item = await source.dragItemProvider(
    DragItemRequest(location: Offset.zero, session: session),
  );
  if (item == null) return null;
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder);
  final all =
      await t
          .widget<DraggableWidget>(find.byType(DraggableWidget))
          .onDragConfiguration!(
        DragConfiguration(
          items: [
            DragConfigurationItem(
              item: item,
              image: TargetedWidgetSnapshot(
                WidgetSnapshot.image(
                  recorder.endRecording().toImageSync(60, 48),
                ),
                const Rect.fromLTWH(10, 20, 60, 48),
              ),
            ),
          ],
          allowedOperations: source.allowedOperations(),
        ),
        session,
      );
  return all;
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('where the files of a drag are', () {
    test('all of them, from every folder', () async {
      expect(await pathsToDrag(_two(_home), windows: false), [
        '/h/me/a b/same.txt',
        '/h/me/a b/50% #1.txt',
        '/h/me/a b/sub',
        '/h/me/Ü/日本/same.txt',
      ]);
      expect(await pathsToDrag(_two(_disk), windows: true), [
        r'C:\a b\same.txt',
        r'C:\a b\50% #1.txt',
        r'C:\a b\sub',
        r'C:\Ü\日本\same.txt',
      ]);
      expect(
        (await pathsToDrag(_two(_nas), windows: true)).last,
        r'\\NAS\Büro\Ü\日本\same.txt',
      );
    });

    test('nothing for a remote', () async {
      expect(await pathsToDrag(_two(_box)), isEmpty);
    });

    test('a name that the disk writes otherwise, read once', () async {
      final read = <String>[];
      final paths = await pathsToDrag(
        PaneDragData(
          _disk,
          'x',
          _files(['what?.txt', 'who?.txt', 'gone?.txt']),
        ),
        windows: true,
        namesIn: (folder) async {
          read.add(folder);
          return ['what？.txt', 'who？.txt'];
        },
      );
      expect(paths, [
        r'C:\x\what？.txt',
        r'C:\x\who？.txt',
        // Not there: it is named all the same, so that the other program says so.
        r'C:\x\gone?.txt',
      ]);
      expect(read, hasLength(1));
    });

    test('a folder that cannot be read leaves none out', () async {
      final paths = await pathsToDrag(
        PaneDragData(_disk, 'x', _files(['what?.txt', 'b.txt'])),
        windows: true,
        namesIn: (_) async => throw StateError('no'),
      );
      expect(paths, [r'C:\x\what?.txt', r'C:\x\b.txt']);
    });

    test('five thousand take no time', () async {
      final names = [for (var i = 0; i < 5000; i++) 'odd $i?.txt'];
      final watch = Stopwatch()..start();
      final paths = await pathsToDrag(
        PaneDragData(_disk, 'x', _files(names)),
        windows: true,
        namesIn: (_) async => [for (final n in names) n.replaceAll('?', '？')],
      );
      expect(paths.toSet(), hasLength(5000));
      expect(paths.last, r'C:\x\odd 4999？.txt');
      // Some 100 ms; five thousand times five thousand names took minutes.
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });

  group('another program is offered', () {
    const paths = ['/h/a b.txt', '/h/50% #1.txt', '/h/Ü 日.txt'];
    final data = PaneDragData(
      _home,
      '',
      _files(['a b.txt', '50% #1.txt', 'Ü 日.txt']),
    );
    const names = 'a b.txt\n50% #1.txt\nÜ 日.txt';

    test('on Linux one list of addresses', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      expect(await _offered(dragItemFor(data, paths)), [
        (
          _uris,
          'file:///h/a%20b.txt\r\n'
              'file:///h/50%25%20%231.txt\r\n'
              'file:///h/%C3%9C%20%E6%97%A5.txt',
        ),
        ('text/plain', names),
      ]);
    });

    test('on Windows one list of paths, as they are', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      const own = [r'C:\a b\50% #1.txt', r'\\NAS\Büro\日.txt'];
      expect((await _offered(dragItemFor(data, own))).first, (
        _hdrop,
        'C:\\a b\\50% #1.txt\x00\\\\NAS\\Büro\\日.txt',
      ));
    });

    test('from a remote only the names', () async {
      for (final on in [TargetPlatform.linux, TargetPlatform.windows]) {
        debugDefaultTargetPlatformOverride = on;
        final item = dragItemFor(PaneDragData(_box, '', data.files), const []);
        expect([for (final (_, data) in await _offered(item)) data], [names]);
      }
    });
  });

  group('one drag', () {
    Future<void> pump(WidgetTester t, Widget Function(Widget child) wrap) =>
        t.pumpWidget(MaterialApp(home: wrap(const Text('x'))));
    final platforms = TargetPlatformVariant(const {
      TargetPlatform.linux,
      TargetPlatform.windows,
      TargetPlatform.macOS,
    });

    for (final (name, wrap) in [
      (
        'of a pane',
        (Widget child) => NativePaneDraggable(data: _two(_home), child: child),
      ),
      (
        'of a file area',
        (Widget child) => KitFilesDraggable(
          canStart: () => true,
          start: () => _two(_home),
          picture: (_) => const SizedBox(),
          child: child,
        ),
      ),
    ]) {
      testWidgets('$name offers every file, and carries them once in the app', (
        t,
      ) async {
        await pump(t, wrap);
        final all = (await _start(t))!;
        expect(all.allowedOperations, [DropOperation.copy]);
        final offered = [for (final i in all.items) await _offered(i.item)];
        final mac = debugDefaultTargetPlatformOverride == TargetPlatform.macOS;
        final files = [
          for (final item in offered)
            for (final (format, data) in item)
              if (const [_uris, _macUri, _hdrop].contains(format))
                ...'$data'.split(RegExp('\r\n|\x00')),
        ];
        expect(files, hasLength(4));
        expect(files.toSet(), hasLength(4));
        // The first item has to have a file: only its formats are looked at.
        expect(offered.first.first.$1, isNot('text/plain'));
        expect(all.items, hasLength(mac ? 4 : 1));

        final own = ownDragIn(
          _Session([for (final i in all.items) _Item(i.item.localData)]),
        )!;
        expect(
          [
            for (final g in own.folders)
              for (final f in g.files) '${g.parentPath}/${f.name}',
          ],
          ['a b/same.txt', 'a b/50% #1.txt', 'a b/sub', 'Ü/日本/same.txt'],
        );
      }, variant: platforms);
    }

    testWidgets('has what was selected when it began', (t) async {
      var selected = ['a.txt', 'b.txt'];
      var asked = 0;
      await pump(
        t,
        (child) => KitFilesDraggable(
          canStart: () => true,
          start: () {
            asked++;
            return PaneDragData(_home, '', _files(selected));
          },
          picture: (files) => Text('${files.count} files'),
          child: child,
        ),
      );
      final starting = _start(t);
      selected = ['c.txt'];
      final all = (await starting)!;
      expect(asked, 1);
      expect(all.items.first.item.data, hasLength(2));
      expect((await _offered(all.items.first.item)).last.$2, 'a.txt\nb.txt');
    }, variant: platforms);

    testWidgets('does not begin with nothing selected', (t) async {
      await pump(
        t,
        (child) => KitFilesDraggable(
          canStart: () => true,
          start: () => null,
          picture: (_) => const SizedBox(),
          child: child,
        ),
      );
      expect(await _start(t), isNull);
    }, variant: platforms);
  });

  test('only a drag of the app is taken for one', () {
    final json = _two(_home).toJson();
    final own = _Session([_Item(null), _Item(json), _Item(null)]);
    expect(isOwnDrag(own), isTrue);
    expect(ownDragIn(own)!.count, 4);
    // Every drop area gets the same one.
    expect(ownDragIn(own), same(ownDragIn(own)));
    final other = _Session([_Item(null), _Item(null)]);
    expect(isOwnDrag(other), isFalse);
    expect(ownDragIn(other), isNull);
  });
}

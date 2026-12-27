import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/arranged_layout.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/side_bar_order.dart';
import 'package:airclone/src/ui/commands/file_actions.dart' show toggleFavorite;
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/layout_kit/side_order.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _side = KitSide(
  groups: {
    SideBarGroup.pins: 'Pins',
    SideBarGroup.computer: 'Computer',
    SideBarGroup.clouds: 'Clouds',
  },
  pinTo: 'Pin',
);

Bookmark _pin(String path) =>
    Bookmark(name: 'work', type: 'drive', fs: 'work:', path: path);

class _Folders extends UserLocations {
  @override
  List<LocalLocation> build() => const [kLocation];
}

/// The providers with two clouds, a disk, the folder Projects and [pins].
Future<WidgetRef> _start(
  WidgetTester t, {
  List<Bookmark> pins = const [],
}) async {
  late WidgetRef found;
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        engineIn(EnginePhase.ready),
        remotesProvider.overrideWith((_) => const [kBox, kDrive]),
        userLocationsProvider.overrideWith(_Folders.new),
        drivesProvider.overrideWithValue(const [kDisk]),
      ],
      child: Consumer(
        builder: (_, ref, _) {
          found = ref;
          ref
            ..watch(pinnedPlacesProvider)
            ..watch(remotePlacesProvider);
          return const SizedBox();
        },
      ),
    ),
  );
  for (final p in pins) {
    found.read(bookmarksProvider.notifier).add(p);
  }
  await t.pump();
  return found;
}

List<String> _names(WidgetRef ref, [KitSide side = _side]) => [
  for (final p in side.readPins(ref)) p.label,
];

List<String> _clouds(WidgetRef ref) => [
  for (final p in ref.read(remotePlacesProvider).requireValue) p.label,
];

KitPlace _place(WidgetRef ref, String label) =>
    _side.readPins(ref).firstWhere((p) => p.label == label);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('putBefore', () {
    test('moves, adds and skips itself', () {
      expect(putBefore(['a', 'b', 'c'], ['a'], 'c'), ['b', 'a', 'c']);
      expect(putBefore(['a', 'b', 'c'], ['a'], null), ['b', 'c', 'a']);
      expect(putBefore(['a', 'b'], ['x', 'y'], 'b'), ['a', 'x', 'y', 'b']);
      expect(putBefore(['a', 'b', 'c'], ['b'], 'b'), ['a', 'b', 'c']);
      expect(putBefore(['a', 'b', 'c'], ['b', 'c'], 'b'), ['a', 'b', 'c']);
      expect(putBefore(['a', 'b'], ['a'], 'gone'), ['b', 'a']);
    });
  });

  test('what cannot be read is no order', () {
    expect(SideBarOrder.fromJson('{'), const SideBarOrder());
    expect(SideBarOrder.fromJson('[1]'), const SideBarOrder());
    expect(
      SideBarOrder.fromJson('{"pins":["a",3,"a","b"],"more":1}'),
      const SideBarOrder().put(SideBarList.pins, ['a', 'b']),
    );
  });

  testWidgets('until something is moved, the order is the one there was', (
    t,
  ) async {
    final ref = await _start(t, pins: [_pin('b'), _pin('a')]);
    expect(_names(ref), ['b', 'a', 'Projects']);
    // The styles that keep the two apart begin with the local folders.
    expect(
      [for (final p in ref.read(locationsThenPinsProvider)) p.label],
      ['Projects', 'b', 'a'],
    );
    expect(_clouds(ref), ['box', 'work']);
    expect(ref.read(sideBarOrderProvider), const SideBarOrder());
  });

  testWidgets('a new pin goes to the end, also behind the local folders', (
    t,
  ) async {
    final ref = await _start(t, pins: [_pin('b')]);
    ref.read(arrangedLayoutProvider.notifier).state = AppLayout.explorer;
    toggleFavorite(ref, kBox, 'new');
    expect(_names(ref), ['b', 'Projects', 'new']);
    // Away and back: it is a new one again.
    toggleFavorite(ref, kDrive, 'b');
    toggleFavorite(ref, kDrive, 'b');
    expect(_names(ref), ['Projects', 'new', 'b']);
  });

  testWidgets('several folders go where they are dropped, in their order', (
    t,
  ) async {
    final ref = await _start(t, pins: [_pin('a'), _pin('b')]);
    final before = _place(ref, 'b').address;
    pinFolders(ref, [_pin('x'), _pin('y')], side: _side, before: before);
    expect(_names(ref), ['a', 'x', 'y', 'b', 'Projects']);
    // One that is there already only moves.
    pinFolders(ref, [_pin('b'), _pin('z')], side: _side, before: before);
    expect(_names(ref), ['a', 'x', 'y', 'b', 'z', 'Projects']);
    expect(ref.read(bookmarksProvider).length, 5);
  });

  testWidgets('a step up and down, and no step past the ends', (t) async {
    final ref = await _start(t, pins: [_pin('a'), _pin('b')]);
    KitSideSpot spot(String label) =>
        KitSideSpot.ofPlace(ref, _side, _place(ref, label))!;
    expect(spot('a').blocked(-1), 'It is the first one');
    expect(spot('Projects').blocked(1), 'It is the last one');
    spot('a').step(1);
    expect(_names(ref), ['b', 'a', 'Projects']);
    spot('Projects').step(-1);
    expect(_names(ref), ['b', 'Projects', 'a']);
    spot('b').step(-1);
    expect(_names(ref), ['b', 'Projects', 'a']);
  });

  testWidgets('the order is kept', (t) async {
    final ref = await _start(t, pins: [_pin('a'), _pin('b')]);
    KitSideSpot.ofPlace(ref, _side, _place(ref, 'b'))!.step(-1);
    KitSideSpot.ofGroup(ref, _side, SideBarGroup.pins).step(1);
    await t.runAsync(pumpEventQueue);
    await t.pumpWidget(const SizedBox());
    final again = await _start(t);
    await t.runAsync(pumpEventQueue);
    await t.pump();
    expect(_names(again), ['b', 'a', 'Projects']);
    expect(again.read(sideBarOrderProvider).groups([..._side.groups.keys]), [
      SideBarGroup.computer,
      SideBarGroup.pins,
      SideBarGroup.clouds,
    ]);
  });

  testWidgets('clouds have an order, and a new one comes last', (t) async {
    final ref = await _start(t);
    final box = ref.read(remotePlacesProvider).requireValue.first;
    KitSideSpot.ofPlace(ref, _side, box)!.step(1);
    expect(_clouds(ref), ['work', 'box']);
    expect(
      ref.read(sideBarOrderProvider).sort(SideBarList.clouds, [
        '@new:',
        '@box:',
        '@work:',
      ], (k) => k),
      ['@work:', '@box:', '@new:'],
    );
  });

  testWidgets('the menu moves a place and its group, and resets', (t) async {
    final ref = await _start(t, pins: [_pin('a'), _pin('b')]);
    List<KitMenuItem> rows() => kitPlaceMoveRows(
      ref,
      _side,
      _place(ref, 'a'),
    ).whereType<KitMenuItem>().toList();
    expect(rows().map((r) => r.label), [
      'Move up',
      'Move down',
      'Move the group “Pins”',
    ]);
    expect(rows()[0].enabled, isFalse);
    rows()[1].onSelected!();
    expect(_names(ref), ['b', 'a', 'Projects']);
    List<KitMenuItem> group() =>
        rows().last.children!().whereType<KitMenuItem>().toList();
    expect(group()[2].enabled, isFalse, reason: 'no group was moved');
    group()[1].onSelected!();
    expect(
      ref.read(sideBarOrderProvider).of(SideBarList.groups).first,
      'computer',
    );
    group()[2].onSelected!();
    expect(ref.read(sideBarOrderProvider).of(SideBarList.groups), isEmpty);
    // It is about the groups and the clouds.
    expect(_names(ref), ['b', 'a', 'Projects']);

    // A disk stands where the system has it, but its group can go.
    final disk = ref.read(drivePlacesProvider).single;
    expect(
      kitPlaceMoveRows(ref, _side, disk).whereType<KitMenuItem>().single.label,
      'Move the group “Computer”',
    );
    expect(kitPlaceMoveRows(ref, _side, disk, withGroup: false), isEmpty);
  });

  testWidgets('a group that is not on screen is no step', (t) async {
    final ref = await _start(t);
    ref.read(userLocationsProvider.notifier).remove(kLocation.remote.fs);
    const side = KitSide(
      groups: {
        SideBarGroup.pins: 'Pins',
        SideBarGroup.clouds: 'Clouds',
        SideBarGroup.computer: 'Computer',
      },
      pinTo: '',
      emptyPins: false,
    );
    expect(
      KitSideSpot.ofGroup(ref, side, SideBarGroup.clouds).blocked(-1),
      'It is the first one',
    );
  });

  testWidgets('a pin to a folder that is gone moves and goes', (t) async {
    final ref = await _start(
      t,
      pins: [
        const Bookmark(
          name: 'Disk (X:)',
          type: 'local',
          fs: 'X:/',
          path: 'not/there',
          isLocal: true,
        ),
        _pin('a'),
      ],
    );
    final gone = _place(ref, 'there');
    KitSideSpot.ofPlace(ref, _side, gone)!.step(1);
    expect(_names(ref), ['a', 'there', 'Projects']);
    unpinFolder(ref, gone.remote, gone.path);
    expect(_names(ref), ['a', 'Projects']);
  });

  testWidgets('folders from outside are pinned, files are not', (t) async {
    final ref = await _start(t, pins: [_pin('a')]);
    await t.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('airclone_side');
      addTearDown(() => dir.deleteSync(recursive: true));
      final one = Directory('${dir.path}/one')..createSync();
      final two = Directory('${dir.path}/two')..createSync();
      final file = File('${dir.path}/file.txt')..createSync();
      final before = _place(ref, 'Projects').address;
      expect(await pinPaths(ref, [file.path], side: _side), isFalse);
      expect(
        await pinPaths(
          ref,
          [two.path, file.path, one.path],
          side: _side,
          before: before,
        ),
        isTrue,
      );
    });
    expect(_names(ref), ['a', 'two', 'one', 'Projects']);
    expect(ref.read(bookmarksProvider).length, 1);
  });

  testWidgets('home on top is no pin, and does not count as a step', (t) async {
    const side = KitSide(
      groups: {SideBarGroup.pins: 'Bookmarks'},
      pinTo: '',
      homeApart: true,
    );
    late WidgetRef ref;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          userLocationsProvider.overrideWith(_WithHome.new),
          drivesProvider.overrideWithValue(const []),
        ],
        child: Consumer(
          builder: (_, r, _) {
            ref = r;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(_names(ref, side), ['Projects', 'Second']);
    final second = side.readPins(ref).last;
    KitSideSpot.ofPlace(ref, side, second)!.step(-1);
    expect(_names(ref, side), ['Second', 'Projects']);
    expect(
      KitSideSpot.ofPlace(ref, side, second)!.blocked(-1),
      'It is the first one',
    );
  });
}

class _WithHome extends UserLocations {
  @override
  List<LocalLocation> build() => const [
    LocalLocation(
      remote: Remote(name: 'Home', type: 'local', fs: '/h/', isLocal: true),
      kind: LocalKind.home,
    ),
    kLocation,
    LocalLocation(
      remote: Remote(name: 'Second', type: 'local', fs: '/s/', isLocal: true),
      kind: LocalKind.folder,
    ),
  ];
}

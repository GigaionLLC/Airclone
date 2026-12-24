/// Holds files over the rows of a side bar and lets them go, as the system would
/// tell it. The same for every layout.
library;

import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/layout_kit/side_list.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'shell_harness.dart';

RcloneFile sideFolder(String path) => RcloneFile.fromJson({
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': true,
  'Size': -1,
});

RcloneFile sideFile(String path) => RcloneFile.fromJson({
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': false,
  'Size': 5,
});

/// Folders and files of the remote "box".
PaneDragData boxDrag(List<String> folders, {List<String> files = const []}) =>
    PaneDragData(kBox, '', [
      ...folders.map(sideFolder),
      ...files.map(sideFile),
    ]);

/// Where on a row the pointer is.
enum At { top, middle, bottom }

class SideRig {
  SideRig(this.t, this.shell);
  final WidgetTester t;
  final Shell shell;

  Finder get list => find.byType(KitSideList);
  KitSideListState get state => t.state(list);

  /// Folders of the remote "work" as pins, in this order.
  Future<void> pin(List<String> paths) async {
    for (final p in paths) {
      shell.container
          .read(bookmarksProvider.notifier)
          .add(Bookmark(name: 'work', type: 'drive', fs: 'work:', path: p));
    }
    await t.pumpAndSettle();
  }

  /// The rows with an order, and the headings in brackets, from the top down.
  List<String> get rows {
    final all =
        find
            .descendant(of: list, matching: find.byType(KitSideRow))
            .evaluate()
            .where(
              (e) =>
                  (e.widget as KitSideRow).place != null ||
                  (e.widget as KitSideRow).heading,
            )
            .toList()
          ..sort((a, b) => _top(a).compareTo(_top(b)));
    return [
      for (final e in all)
        switch (e.widget as KitSideRow) {
          KitSideRow(heading: true, :final group) => '[${group!.name}]',
          final r => r.place!.label,
        },
    ];
  }

  static double _top(Element e) =>
      (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;

  /// The row of the place [label], or of the heading `[group]`.
  Finder row(String label) => find.descendant(
    of: list,
    matching: find.byWidgetPredicate(
      (w) =>
          w is KitSideRow &&
          (label.startsWith('[')
              ? w.heading && '[${w.group!.name}]' == label
              : w.place?.label == label),
    ),
  );

  /// What takes folders where nothing is pinned.
  Finder get room => find.descendant(
    of: list,
    matching: find.byWidgetPredicate(
      (w) => w is KitSideRow && w.whole != null && !w.heading,
    ),
  );

  Offset at(Finder row, At at) {
    final r = t.getRect(row);
    return Offset(r.left + r.width / 2, switch (at) {
      At.top => r.top + 2,
      At.middle => r.center.dy,
      At.bottom => r.bottom - 2,
    });
  }

  Finder _area(Finder row) => find
      .descendant(of: row, matching: find.bySubtype<KitPlaceDropArea>())
      .last;

  /// Holds [files] there; null are files of another program.
  Future<void> hold(
    PaneDragData? files,
    Finder row, [
    At where = At.middle,
  ]) async {
    t.state<KitPlaceDropAreaState>(_area(row)).over(files, at(row, where));
    await t.pump();
  }

  Finder watch(Finder row) => find
      .descendant(of: _area(row), matching: find.byType(KitDragWatch))
      .first;

  NativePaneDropRegion region(Finder row) => t.widget(
    find
        .descendant(of: _area(row), matching: find.byType(NativePaneDropRegion))
        .first,
  );

  /// Whether the system may let them go there.
  bool takes(Finder row) => region(row).accepts?.call() ?? true;

  Future<void> drop(
    PaneDragData files,
    Finder row, [
    At where = At.middle,
  ]) async {
    await hold(files, row, where);
    final (takes, region) = (this.takes(row), this.region(row));
    // The system says so first.
    t.widget<KitDragWatch>(watch(row)).onLeft();
    if (takes) region.onDrop!(files);
    await t.pumpAndSettle();
  }

  /// Everything a drop would do is said, once.
  List<String> get said => [
    ?state.says,
    for (final e in find.bySubtype<KitPlaceDropArea>().evaluate())
      if ((e as StatefulElement).state case final KitPlaceDropAreaState s)
        ?s.target,
  ];

  /// Takes hold of [row] with the mouse. Let go of it with `up`.
  Future<TestGesture> grab(
    Finder row, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final hand = await t.startGesture(t.getCenter(row), kind: kind);
    if (kind == PointerDeviceKind.touch) {
      await t.pump(const Duration(milliseconds: 600));
    }
    await hand.moveBy(const Offset(0, 12));
    await t.pump();
    await hand.moveBy(const Offset(0, 12));
    await t.pump();
    return hand;
  }

  /// Drags [row] with the mouse to that edge of [to].
  Future<void> drag(Finder row, Finder to, At where) async {
    final hand = await grab(row);
    await hand.moveTo(at(to, where));
    await t.pump();
    await hand.up();
    await t.pumpAndSettle();
  }

  /// Alt+Shift with an arrow.
  Future<void> step(LogicalKeyboardKey arrow) async {
    const held = [LogicalKeyboardKey.altLeft, LogicalKeyboardKey.shiftLeft];
    for (final k in held) {
      await t.sendKeyDownEvent(k);
    }
    await t.sendKeyEvent(arrow);
    for (final k in held.reversed) {
      await t.sendKeyUpEvent(k);
    }
    await t.pumpAndSettle();
  }

  List<String> get pinned => [
    for (final p in state.widget.side.readPins(state.ref)) p.label,
  ];

  List<KitPlace> get clouds =>
      state.ref.read(remotePlacesProvider).valueOrNull!;
}

/// Folders of the remote "work".
PaneDragData workDrag(List<String> folders) =>
    PaneDragData(kDrive, '', [...folders.map(sideFolder)]);

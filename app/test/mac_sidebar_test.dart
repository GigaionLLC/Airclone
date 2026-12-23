/// The side bar and the start page of the macOS Style layout.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/mount_controller.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/layout_kit/home_pick.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/mac/mac_place_drop.dart';
import 'package:airclone/src/ui/mac/mac_sidebar.dart';
import 'package:airclone/src/ui/mac/mac_sidebar_row.dart';
import 'package:airclone/src/ui/mac/mac_sidebar_sections.dart';
import 'package:airclone/src/ui/mac/mac_start_page.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

Bookmark _pin(String path) =>
    Bookmark(name: 'work', type: 'drive', fs: 'work:', path: path);

/// A remote that is mounted, with [waiting] files not uploaded yet.
class _Mounts extends MountController {
  final gone = <String>[];

  @override
  List<MountInfo> build() => const [MountInfo(mountPoint: 'Z:', fs: 'work:')];
  @override
  Future<void> unmount(String mountPoint) async {
    gone.add(mountPoint);
    state = const [];
  }
}

class _Uploading extends ShellClient {
  int waiting = 2;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => method == 'vfs/stats'
      ? {
          'diskCache': {'uploadsInProgress': 0, 'uploadsQueued': waiting},
        }
      : super.rpc(method, params);
}

void main() {
  Finder inSide(String text) =>
      find.descendant(of: find.byType(MacSidebar), matching: find.text(text));
  Finder row(String text) =>
      find.ancestor(of: inSide(text), matching: find.byType(MacSidebarRow));
  Finder drop(String text) =>
      find.ancestor(of: inSide(text), matching: find.byType(MacPlaceDropArea));
  BookmarksController pins(Shell s) =>
      s.container.read(bookmarksProvider.notifier);
  List<String> pinned(Shell s) => [
    for (final b in s.container.read(bookmarksProvider)) b.path,
  ];
  String? focused() {
    final at = FocusManager.instance.primaryFocus?.context;
    return at?.findAncestorWidgetOfExactType<MacSidebarRow>()?.label ??
        at?.findAncestorWidgetOfExactType<MacSidebarTitle>()?.text;
  }

  testWidgets('sections: an empty one is hidden, a remote can be added', (
    t,
  ) async {
    final shell = await pumpMac(t);
    // The location of this computer is among the favorites.
    for (final text in ['Favorites', 'Projects', 'Cloud', 'work', 'box']) {
      expect(inSide(text), findsOneWidget, reason: text);
    }
    expect(inSide('Locations'), findsOneWidget);
    expect(inSide('Add a remote\u2026'), findsOneWidget);
    expect(t.widget<MacSidebarRow>(row('work')).selected, isTrue);
    expect(t.widget<MacSidebarRow>(row('box')).selected, isFalse);
    // The measured distances, between the middles.
    final title = t.getCenter(inSide('Cloud')).dy;
    expect(
      t.getCenter(row('box')).dy - title,
      moreOrLessEquals(MacSizes.sectionBelow, epsilon: 1),
    );
    expect(
      title - t.getCenter(row('Projects')).dy,
      moreOrLessEquals(MacSizes.sectionAbove, epsilon: 1),
    );

    // The deepest place that holds the folder, and only that.
    pins(shell).add(_pin('Photos'));
    await shell.pane(0).goTo(kDrive, 'Photos');
    await t.pumpAndSettle();
    expect(t.widget<MacSidebarRow>(row('Photos')).selected, isTrue);
    expect(t.widget<MacSidebarRow>(row('work')).selected, isFalse);
  }, variant: shellPlatform);

  testWidgets('a place opens as the first column', (t) async {
    final shell = await pumpMac(t);
    pins(shell).add(_pin('Photos'));
    shell.pane(0).setViewMode(ViewMode.columns);
    await t.pumpAndSettle();
    shell.client.calls.clear();
    await t.tap(inSide('Photos'));
    await t.pumpAndSettle();
    expect(shell.state(0).columnPaths, ['Photos']);
    expect(
      [for (final c in shell.client.sent('operations/list')) c['remote']],
      ['Photos'],
      reason: 'nothing above it is listed',
    );
    expect(shell.state(0).hasSelection, isFalse);
    // In a tab of its own with the middle button.
    await t.tap(inSide('box'), buttons: kTertiaryButton);
    await t.pumpAndSettle();
    expect(shell.container.read(windowTabsProvider).tabs, hasLength(2));
    expect(shell.state(0).remote, kBox);
  }, variant: shellPlatform);

  testWidgets('arrows, folding, Enter and the menu key', (t) async {
    final shell = await pumpMac(t);
    Focus.of(t.element(inSide('box'))).requestFocus();
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.arrowDown);
    expect(focused(), 'work');
    await shell.press(LogicalKeyboardKey.arrowLeft);
    expect(focused(), 'Cloud');
    await shell.press(LogicalKeyboardKey.arrowLeft);
    expect(inSide('box'), findsNothing);
    expect(focused(), 'Cloud');
    final stored = await SharedPreferences.getInstance();
    expect(stored.getStringList('mac_folded_sections'), ['Cloud']);
    await shell.press(LogicalKeyboardKey.arrowDown);
    expect(focused(), 'Locations');
    await shell.press(LogicalKeyboardKey.arrowUp);
    await shell.press(LogicalKeyboardKey.arrowRight);
    expect(inSide('box'), findsOneWidget);
    await shell.press(LogicalKeyboardKey.end);
    expect(focused(), 'Disk (X:)');
    await shell.press(LogicalKeyboardKey.home);
    expect(focused(), 'Favorites');

    Focus.of(t.element(inSide('box'))).requestFocus();
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.contextMenu);
    expect(find.text('Test Connection'), findsOneWidget);
    await shell.press(LogicalKeyboardKey.escape);
    expect(focused(), 'box');
    // The keys for files are not for a place.
    await shell.press(LogicalKeyboardKey.delete);
    expect(find.byType(Dialog), findsNothing);
    await shell.press(LogicalKeyboardKey.enter);
    expect(shell.state(0).remote, kBox);
    expect(focused(), isNull, reason: 'the files have the keyboard now');
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('files dropped on a place go there', (t) async {
    final shell = await pumpMac(t);
    pins(shell).add(_pin('Photos'));
    await shell.pane(0).goTo(kBox, '');
    await t.pumpAndSettle();
    final alpha = shell.state(0).entries.firstWhere((f) => !f.isDir);
    t
        .widget<NativePaneDropRegion>(
          find.descendant(
            of: drop('Photos'),
            matching: find.byType(NativePaneDropRegion),
          ),
        )
        .onDrop!(PaneDragData(kBox, '', [alpha]));
    await t.pumpAndSettle();
    final sent = shell.client.sent('operations/copyfile').single;
    expect((sent['srcFs'], sent['srcRemote']), ('box:', 'alpha.txt'));
    expect((sent['dstFs'], sent['dstRemote']), ('work:', 'Photos/alpha.txt'));
    // Not into itself: nothing is offered, and nothing happens.
    final photos = RcloneFile.fromJson(const {
      'Name': 'Photos',
      'Path': 'Photos',
      'IsDir': true,
      'Size': -1,
    });
    final area = t.state<KitPlaceDropAreaState>(drop('Photos'))
      ..over(PaneDragData(kDrive, '', [photos]), Offset.zero);
    expect(area.mounted, isTrue);
    await t.pump();
    // The list of transfers has it too, for the file above.
    expect(
      find.descendant(
        of: drop('Photos'),
        matching: find.textContaining('to Photos'),
      ),
      findsNothing,
    );
    expect(shell.client.writes, ['operations/copyfile']);
    await t.pump(const Duration(seconds: 1));
  }, variant: shellPlatform);

  testWidgets('a folder dropped on Favorites is pinned, a file is not', (
    t,
  ) async {
    final shell = await pumpMac(t);
    final all = shell.state(0).entries;
    final area = find.ancestor(
      of: inSide('Favorites'),
      matching: find.byType(MacPinDropArea),
    );
    final state = t.state<MacPinDropAreaState>(area)
      ..over(PaneDragData(kDrive, '', all), const Offset(50, 80));
    await t.pump();
    expect(find.text('Add to Favorites'), findsOneWidget);
    state
      ..over(
        PaneDragData(kDrive, '', [all.firstWhere((f) => !f.isDir)]),
        const Offset(50, 80),
      )
      ..drop(PaneDragData(kDrive, '', all));
    await t.pumpAndSettle();
    expect(find.text('Add to Favorites'), findsNothing);
    expect(pinned(shell), ['Photos']);
    expect(inSide('Photos'), findsOneWidget);
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('favorites get another order, by hand and from the menu', (
    t,
  ) async {
    final shell = await pumpMac(t);
    for (final p in ['c', 'b', 'a']) {
      pins(shell).add(_pin(p));
    }
    await t.pumpAndSettle();
    final mouse = await t.startGesture(
      t.getCenter(inSide('a')),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 4; i++) {
      await mouse.moveBy(const Offset(0, 20));
      await t.pump();
    }
    await mouse.up();
    await t.pumpAndSettle();
    expect(pinned(shell), ['b', 'c', 'a']);
    expect(shell.state(0).path, '', reason: 'it was not opened');

    await t.tap(inSide('a'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Move up'));
    await t.pumpAndSettle();
    expect(pinned(shell), ['b', 'a', 'c']);
  }, variant: shellPlatform);

  testWidgets('a mount is not ejected while files are on their way up', (
    t,
  ) async {
    final client = _Uploading();
    final shell = await pumpMac(
      t,
      client: client,
      overrides: [mountControllerProvider.overrideWith(_Mounts.new)],
    );
    final eject = find.byTooltip('Eject Z:');
    expect(eject, findsNothing, reason: 'nobody has asked for mounts yet');
    final mounts =
        shell.container.read(mountControllerProvider.notifier) as _Mounts;
    // As after closing the dialog that mounts.
    AppCommands.addRemote.call(shell.scope());
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.escape);
    expect(eject, findsOneWidget);
    await t.tap(eject);
    await t.pumpAndSettle();
    expect(find.textContaining('2 files are still being'), findsOneWidget);
    expect(mounts.gone, isEmpty);
    expect(shell.state(0).remote, kDrive, reason: 'nor was it opened');
    client.waiting = 0;
    await t.tap(eject);
    await t.pumpAndSettle();
    expect(mounts.gone, ['Z:']);
    expect(eject, findsNothing);
  }, variant: shellPlatform);

  testWidgets('the edge: dragged, by keys, and back', (t) async {
    final shell = await pumpMac(t);
    double wide() => t.getSize(find.byType(MacSidebar)).width;
    final edge = Offset(wide() - 3, 500);
    await t.dragFrom(edge, const Offset(60, 0), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(wide(), 260);
    await t.dragFrom(
      Offset(wide() - 3, 500),
      const Offset(-300, 0),
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(wide(), MacSizes.sidebarMinWidth);
    expect(shell.container.read(sidebarWidthProvider), wide());
    final at = Offset(wide() - 3, 500);
    await t.tapAt(at);
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(at);
    await t.pumpAndSettle();
    expect(wide(), MacSizes.sidebarWidth);
  }, variant: shellPlatform);

  test('the ring counts what goes to and from a remote', () {
    Job job(String from, String to, {JobStatus status = JobStatus.running}) =>
        Job(
          id: 1,
          type: JobType.copy,
          source: from,
          dest: to,
          status: status,
          bytes: 25,
          total: 100,
        );
    final all = [job('box:a', 'work:b')];
    expect(macTransferOf(all, kDrive), .25);
    expect(macTransferOf(all, kBox), .25);
    expect(
      macTransferOf(all, const Remote(name: 'wor', type: 'drive', fs: 'wor:')),
      isNull,
    );
    expect(
      macTransferOf([
        job('box:a', 'work:b', status: JobStatus.success),
      ], kDrive),
      isNull,
    );
  });

  testWidgets('start page: what and how much, keys and a second click', (
    t,
  ) async {
    final shell = await pumpMac(t, open: null);
    Finder onPage(String text) => find.descendant(
      of: find.byType(MacStartPage),
      matching: find.text(text),
    );
    expect(onPage('Google Drive'), findsOneWidget);
    expect(onPage('3.0 KB available'), findsNWidgets(3));
    await shell.press(LogicalKeyboardKey.arrowRight);
    expect(shell.container.read(homePickedProvider(0))?.label, 'box');
    await shell.press(LogicalKeyboardKey.arrowRight);
    await shell.press(LogicalKeyboardKey.arrowDown);
    expect(shell.container.read(homePickedProvider(0))?.label, 'Disk (X:)');
    // Enter renames files; here it opens.
    await shell.press(LogicalKeyboardKey.arrowUp);
    await shell.press(LogicalKeyboardKey.enter);
    expect(shell.state(0).remote, kBox);
    await shell.press(LogicalKeyboardKey.bracketLeft, ctrl: true);
    expect(shell.state(0).remote, isNull);

    await t.tap(onPage('work'));
    await t.pump(const Duration(milliseconds: 100));
    expect(shell.state(0).remote, isNull);
    await t.tap(onPage('work'));
    await t.pumpAndSettle();
    expect(shell.state(0).remote, kDrive);
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);
}

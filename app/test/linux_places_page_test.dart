/// All locations in the Linux Style layout: what stands on it, that it never
/// waits for a remote, its keys, and what is dropped on a card.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/mount_controller.dart';
import 'package:airclone/src/state/remote_about.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/layout_kit/home_pick.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/linux/linux_message.dart';
import 'package:airclone/src/ui/linux/linux_places_page.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone/src/ui/linux/linux_sidebar_drop.dart';
import 'package:airclone/src/ui/linux/linux_sidebar_row.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// Says how full it is when it is told to, or fails, by remote.
class _Slow extends ShellClient {
  final asked = <String>[];
  final answers = <String, Completer<Map<String, dynamic>>>{};
  bool mounted = false;
  bool answersAll = false;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    if (method == 'operations/about') {
      final fs = params!['fs'] as String;
      asked.add(fs);
      if (answersAll) return Future.value({});
      return (answers[fs] ??= Completer()).future;
    }
    if (method == 'mount/listmounts') {
      return Future.value({
        'mountPoints': [
          if (mounted) {'MountPoint': 'X:', 'Fs': 'work:'},
        ],
      });
    }
    return super.rpc(method, params);
  }
}

void main() {
  Finder onPage(String text) => find.descendant(
    of: find.byType(LinuxPlacesPage),
    matching: find.text(text),
  );
  double y(WidgetTester t, String text) => t.getCenter(onPage(text)).dy;
  String? picked(Shell s) => s.container.read(homePickedProvider(0))?.label;

  testWidgets('is there at once; what is free comes when it is known', (
    t,
  ) async {
    final client = _Slow();
    await pumpLinux(t, open: null, client: client);
    expect(onPage('Remotes'), findsOneWidget);
    expect(onPage('Google Drive'), findsOneWidget);
    expect(onPage('Dropbox'), findsOneWidget);
    expect(onPage('This computer'), findsOneWidget);
    expect(onPage('X:/'), findsOneWidget);
    expect(onPage('Mounted'), findsNothing);
    expect(find.textContaining(' free'), findsNothing);
    final work = y(t, 'work');

    client.answers['work:']!.complete({'free': 3 * 1024});
    client.answers['box:']!.completeError(
      RcloneException('operations/about', 'not supported'),
    );
    await t.pumpAndSettle();
    expect(onPage('3.0 KB free'), findsOneWidget);
    expect(y(t, 'work'), work, reason: 'nothing moved');
    // The one that says nothing opens like any other.
    await t.tap(onPage('box'));
    await t.pumpAndSettle();
    expect(find.byType(LinuxPlacesPage), findsNothing);
    client.answers['X:/']?.complete({});
    await t.pump(const Duration(minutes: 1));
  }, variant: shellPlatform);

  testWidgets('of 60 remotes only those on the screen are asked', (t) async {
    final client = _Slow();
    final shell = await pumpLinux(
      t,
      open: null,
      client: client,
      overrides: [
        remotesProvider.overrideWith(
          (_) => [
            for (var i = 0; i < 60; i++)
              Remote(name: 'remote $i', type: 's3', fs: 'r$i:'),
          ],
        ),
      ],
    );
    // Two at a time.
    expect(client.asked.where((fs) => fs.startsWith('r')), hasLength(2));
    await shell.press(_K.end);
    expect(picked(shell), 'Disk (X:)');
    expect(onPage('Disk (X:)').hitTestable(), findsOneWidget);
    await shell.press(_K.home);
    expect(onPage('Remotes').hitTestable(), findsOneWidget);
    // Letters go to a name.
    await shell.press(_K.keyR);
    for (final k in [_K.keyE, _K.keyM, _K.keyO, _K.keyT, _K.keyE]) {
      await shell.press(k);
    }
    await shell.press(_K.space);
    await shell.press(_K.digit4);
    await shell.press(_K.digit2);
    expect(picked(shell), 'remote 42');
    expect(onPage('remote 42').hitTestable(), findsOneWidget);
    expect(shell.state(0).remote, isNull, reason: 'nothing was opened');
    client.answersAll = true;
    await t.pump(const Duration(minutes: 1));
  }, variant: shellPlatform);

  testWidgets('arrows, Enter, the menu key; Back finds the place again', (
    t,
  ) async {
    final shell = await pumpLinux(t, open: null);
    await shell.press(_K.arrowDown);
    expect(picked(shell), 'box');
    await shell.press(_K.arrowDown);
    await shell.press(_K.arrowDown);
    await shell.press(_K.arrowDown);
    expect(picked(shell), 'Disk (X:)');
    await shell.press(_K.arrowUp);
    expect(picked(shell), 'work');
    await shell.press(_K.contextMenu);
    expect(find.text('Test connection'), findsOneWidget);
    await shell.press(_K.escape);
    // Not for files.
    await shell.press(_K.delete);
    expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
    await shell.press(_K.enter);
    expect(shell.state(0).remote, kDrive);
    await shell.press(_K.arrowLeft, alt: true);
    expect(shell.state(0).remote, isNull);
    expect(picked(shell), 'work');
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('what is mounted stands on top, with its button', (t) async {
    final client = _Slow()..mounted = true;
    final shell = await pumpLinux(t, client: client);
    shell.container.read(mountControllerProvider);
    await t.pump(const Duration(seconds: 3));
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    expect(onPage('Google Drive, mounted at X:'), findsOneWidget);
    expect([
      y(t, 'Mounted'),
      y(t, 'work'),
      y(t, 'Remotes'),
      y(t, 'box'),
    ], [y(t, 'Mounted'), y(t, 'work'), y(t, 'Remotes'), y(t, 'box')]..sort());
    expect(
      find.descendant(
        of: find.byType(LinuxPlacesPage),
        matching: find.byType(LinuxRowButton),
      ),
      findsOneWidget,
    );
    await t.pump(const Duration(minutes: 1));
  }, variant: shellPlatform);

  testWidgets('no remotes: it says so, and one can be added', (t) async {
    await pumpLinux(
      t,
      open: null,
      overrides: [remotesProvider.overrideWith((_) => const [])],
    );
    expect(onPage('Remotes'), findsOneWidget);
    expect(find.textContaining('No remotes yet'), findsOneWidget);
    expect(onPage('Disk (X:)'), findsOneWidget);
    await t.tap(onPage('Add a remote\u2026'));
    await t.pumpAndSettle();
    expect(find.byType(Dialog), findsWidgets);
  }, variant: shellPlatform);

  testWidgets('nothing at all: a page of its own', (t) async {
    await pumpLinux(
      t,
      open: null,
      overrides: [
        remotesProvider.overrideWith((_) => const []),
        drivesProvider.overrideWithValue(const []),
      ],
    );
    expect(find.byType(LinuxMessage), findsOneWidget);
    expect(onPage('No remotes yet'), findsOneWidget);
    expect(onPage('Add a remote\u2026').hitTestable(), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('remotes that could not be read are not "no remotes"', (t) async {
    var fails = true;
    await pumpLinux(
      t,
      open: null,
      overrides: [
        remotesProvider.overrideWith(
          (_) => fails ? throw StateError('no') : const [kBox],
        ),
      ],
    );
    expect(onPage('The remotes could not be read.'), findsOneWidget);
    expect(find.textContaining('No remotes yet'), findsNothing);
    final side = find.descendant(
      of: find.byType(LinuxSidebar),
      matching: find.textContaining('Try again'),
    );
    expect(side, findsOneWidget);
    fails = false;
    await t.tap(onPage('Try again'));
    await t.pumpAndSettle();
    expect(onPage('box'), findsOneWidget);
    expect(side, findsNothing);
  }, variant: shellPlatform);

  testWidgets('files dropped on a card go into that place', (t) async {
    final shell = await pumpLinux(t);
    await shell.pane(0).navigateTo('Photos');
    final one = shell.state(0).entries.first;
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    final card = find.ancestor(
      of: onPage('box'),
      matching: find.byType(LinuxPlaceDrop),
    );
    expect(
      t
          .state<KitPlaceDropAreaState>(
            find.descendant(of: card, matching: find.byType(KitPlaceDropArea)),
          )
          .widget
          .place!
          .remote,
      kBox,
    );
    t
        .widget<NativePaneDropRegion>(
          find.descendant(
            of: card,
            matching: find.byType(NativePaneDropRegion),
          ),
        )
        .onDrop!(PaneDragData(kDrive, 'Photos', [one]));
    await t.pumpAndSettle();
    final sent = shell.client.sent('operations/copyfile').single;
    expect((sent['srcFs'], sent['srcRemote']), ('work:', 'Photos/one.txt'));
    expect((sent['dstFs'], sent['dstRemote']), ('box:', 'one.txt'));
    expect(shell.client.writes, ['operations/copyfile']);
    await t.pump(const Duration(seconds: 2));
  }, variant: shellPlatform);

  testWidgets('a click opens, the middle button in a tab, and it fits', (
    t,
  ) async {
    final shell = await pumpLinux(
      t,
      open: null,
      textScale: 1,
      size: const Size(700, 480),
    );
    expect(t.takeException(), isNull);
    await t.tap(onPage('work'), buttons: kTertiaryButton);
    await t.pumpAndSettle();
    expect(shell.state(0).remote, isNull);
    await t.tap(onPage('work'));
    await t.pumpAndSettle();
    expect(shell.state(0).remote, kDrive);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  test('typed letters: the start of a name before the middle of one', () {
    KitPlace place(String name) => KitPlace(
      kind: KitPlaceKind.remote,
      remote: Remote(name: name, type: 's3', fs: '$name:'),
      label: name,
    );
    final all = [place('Old photos'), place('Music'), place('Photos')];
    expect(linuxPlaceNamed(all, 'ph')?.label, 'Photos');
    expect(linuxPlaceNamed(all, 'old p')?.label, 'Old photos');
    expect(linuxPlaceNamed(all, 'us')?.label, 'Music');
    expect(linuxPlaceNamed(all, 'x'), isNull);
  });

  test('what is free, also where only the rest is told', () {
    expect(linuxFree(const RemoteAbout(free: 5)), 5);
    expect(linuxFree(const RemoteAbout(total: 9, used: 4)), 5);
    // Over its limit is not less than nothing.
    expect(linuxFree(const RemoteAbout(total: 4, used: 9)), 0);
    expect(linuxFree(const RemoteAbout(used: 4)), isNull);
    expect(linuxFree(null), isNull);
  });
}

/// The Windows and macOS styles: which files an action takes, and where they go.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/build_flavor.dart' show kMacLayoutInBuild;
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/recycle_bin.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/mac/mac_entries.dart';
import 'package:airclone/src/ui/mac/mac_sidebar.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/fake_bin.dart';
import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart' show pumpLinux;
import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// Takes uploads. Each waits until [go] is done.
class _Uploads extends FilesClient implements ObjectUploader {
  final put = <String>[];
  Completer<void>? go;

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    put.add('$fs$remote');
    await go?.future;
  }
}

Future<void> _click(WidgetTester t, String name, {bool right = false}) async {
  await t.tapAt(
    t.getRect(find.text(name)).centerLeft + const Offset(4, 0),
    kind: PointerDeviceKind.mouse,
    buttons: right ? kSecondaryButton : kPrimaryButton,
  );
  await t.pump(const Duration(seconds: 1));
  await t.pumpAndSettle();
}

void main() {
  group('Windows Style split view, a tree on the left', () {
    Future<Shell> pump(
      WidgetTester t,
      ViewMode right,
      FakeBin bin, {
      bool local = false,
    }) async {
      final shell = await pumpShell(
        t,
        dual: true,
        size: const Size(1800, 900),
        client: FilesClient(),
        overrides: [recycleBinProvider.overrideWithValue(bin)],
      );
      if (local) await shell.pane(0).open(kDisk.remote);
      shell.pane(0).setViewMode(ViewMode.tree);
      await shell.pane(1).open(local ? kLocation.remote : kBox, path: 'Photos');
      shell.pane(1).setViewMode(right);
      await t.pumpAndSettle();
      await _click(t, 'beta.txt');
      expect(shell.container.read(activePaneProvider), 0);
      await _click(t, 'one.jpg');
      // What the window shows: the right pane is the active one, with its file.
      expect(shell.container.read(activePaneProvider), 1);
      expect(shell.state(1).selected, {'one.jpg'});
      return shell;
    }

    for (final view in [ViewMode.list, ViewMode.grid]) {
      testWidgets('Delete is for the file clicked last, $view', (t) async {
        final bin = FakeBin();
        await pump(t, view, bin, local: true);
        await t.sendKeyEvent(_K.delete);
        await t.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(bin.held, ['/p/|Photos/one.jpg']);
      }, variant: shellPlatform);
    }

    testWidgets('cut is for the file clicked last', (t) async {
      final shell = await pump(t, ViewMode.list, FakeBin());
      await shell.press(_K.keyX, ctrl: true);
      final clip = shell.container.read(clipboardControllerProvider);
      expect((clip.remote?.fs, clip.parentPath), ('box:', 'Photos'));
    }, variant: shellPlatform);
  });

  const picked = {'Photo 10.txt', 'Photo 2.txt', 'beta.txt'};

  Future<Shell> selectedIn(
    WidgetTester t,
    FilesClient client,
    ViewMode view, {
    required String look,
  }) async {
    final shell = await switch (look) {
      'mac' => pumpMac(t, client: client),
      'linux' => pumpLinux(t, client: client),
      _ => pumpShell(
        t,
        client: client,
        prefs: const {'layout_desktop': 'explorer'},
      ),
    };
    shell.pane(0).setViewMode(view);
    for (final name in picked) {
      shell.pane(0).toggleSelect(name);
    }
    await t.pumpAndSettle();
    expect(shell.state(0).selectionCount, picked.length);
    if (look == 'mac') {
      await clickFile(t, 'beta.txt', right: true);
    } else if (look == 'linux') {
      await shell.click('beta.txt', buttons: kSecondaryButton);
    } else {
      await _click(t, 'beta.txt', right: true);
    }
    expect(
      shell.state(0).selectionCount,
      picked.length,
      reason: 'still shown so',
    );
    return shell;
  }

  group('Windows Style menu on one of three selected files', () {
    for (final view in [ViewMode.list, ViewMode.grid, ViewMode.tree]) {
      testWidgets('Delete takes all three, $view', (t) async {
        final client = FilesClient();
        await selectedIn(t, client, view, look: 'explorer');
        await t.tap(find.text('Delete').last);
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(FilledButton, 'Delete'));
        await t.pumpAndSettle();
        expect({
          for (final p in client.sent('operations/deletefile')) p['remote'],
        }, picked);
      }, variant: shellPlatform);
    }
  });

  group('Copy to… takes all three selected files', () {
    for (final look in ['explorer', if (kMacLayoutInBuild) 'mac', 'linux']) {
      for (final view in [ViewMode.list, ViewMode.grid, ViewMode.tree]) {
        testWidgets('$look $view', (t) async {
          final client = FilesClient();
          await selectedIn(t, client, view, look: look);
          Future<void> choose(String label) async {
            final row = find.text(label);
            expect(row, findsWidgets, reason: label);
            await t.tap(row.last);
            await t.pumpAndSettle();
          }

          if (look == 'explorer') {
            await choose('Transfer');
            await choose('Copy to…');
          } else if (look == 'mac') {
            await choose('More');
            await choose('Transfer');
            await choose('Copy to…');
          } else {
            await choose('Copy to…');
          }
          await choose('Choose a folder…');
          final dialog = find.byType(Dialog);
          await t.tap(find.descendant(of: dialog, matching: find.text('box')));
          await t.pumpAndSettle();
          await t.tap(
            find.descendant(of: dialog, matching: find.text('Archive')),
          );
          await t.pumpAndSettle();
          await t.tap(
            find.descendant(of: dialog, matching: find.byType(FilledButton)),
          );
          await t.pumpAndSettle();
          expect({
            for (final p in client.sent('operations/copyfile')) p['srcRemote'],
          }, picked);
        }, variant: shellPlatform);
      }
    }
  });

  testWidgets('macOS Style: a drop of two files goes to one folder', (t) async {
    final client = _Uploads();
    final shell = await pumpMac(t, client: client);
    // The folders are drawn as big items, far apart.
    shell.pane(0).setViewMode(ViewMode.grid);
    await t.pumpAndSettle();
    final monitor = find.byType(KitDropMonitor);
    void over(String name) => t
        .state<KitDropMonitorState>(monitor)
        .over(null, t.getCenter(rowOf(name)) - t.getTopLeft(monitor));
    DroppedBytes bytes(String name) =>
        DroppedBytes(name: name, bytes: const Stream.empty(), size: 0);
    client.go = Completer();
    over('Photos');
    await t.pump();
    // As the region does it: taken at the drop, for one file after the other.
    final sink = t
        .widget<NativePaneDropRegion>(
          find.ancestor(
            of: monitor,
            matching: find.byType(NativePaneDropRegion),
          ),
        )
        .onOsFileData!;
    final first = sink(bytes('1.txt'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(client.put, ['work:Photos/1.txt']);
    // While that is on its way something else is dragged over the window.
    over('Archive');
    await t.pump();
    client.go!.complete();
    await first;
    unawaited(sink(bytes('2.txt')));
    await t.pumpAndSettle();
    expect(client.put, ['work:Photos/1.txt', 'work:Photos/2.txt']);
  }, variant: shellPlatform);

  testWidgets('macOS Style: of a file and a folder of one path, the clicked '
      'one is taken', (t) async {
    final client = FilesClient();
    client.folders!['Archive'] = [
      file('Archive/twin', dir: true),
      file('Archive/twin'),
    ];
    client.folders!['Archive/twin'] = [file('Archive/twin/inside.txt')];
    final shell = await pumpMac(t, client: client);
    shell.pane(0)
      ..setFilter('twin')
      ..setSearchScope(SearchScope.subfolders);
    await t.pumpAndSettle();
    final theFile = find.byWidgetPredicate(
      (w) => w is MacItemSemantics && !w.item.file.isDir,
    );
    await t.tapAt(
      t.getRect(theFile.first).centerLeft + const Offset(60, 0),
      kind: PointerDeviceKind.mouse,
    );
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(shell.state(0).search.selectedPath, 'Archive/twin');
    final taken = shell.scope().files;
    // Nothing would do as well: then the user has to say which.
    expect(taken.where((f) => f.isDir), isEmpty);
  }, variant: shellPlatform);

  testWidgets('macOS Style: with the keyboard on a place, no key erases the '
      'selected files', (t) async {
    final shell = await pumpMac(t);
    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    final row = find.descendant(
      of: find.byType(MacSidebar),
      matching: find.text('box'),
    );
    Focus.of(t.element(row)).requestFocus();
    await t.pumpAndSettle();
    await shell.press(_K.delete);
    expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
    await shell.press(_K.delete, shift: true);
    expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
  }, variant: shellPlatform);
}

/// How big a folder is, when counting takes longer than one answer of the engine
/// may: it is waited for, it can be stopped, and leaving stops it.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/sync_source.dart';
import 'package:airclone/src/ui/folder_tools.dart';
import 'package:airclone/src/ui/linux/linux_properties.dart';
import 'package:airclone/src/ui/storage_breakdown.dart';
import 'package:airclone/src/ui/sync_here_action.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_rig.dart';
import 'support/mac_rig.dart' show pumpMac;
import 'support/shell_harness.dart';
import 'support/slow_size.dart';
import 'support/tv_remote.dart';

class _Client extends ShellClient with SlowSize {
  _Client() {
    Map<String, dynamic> folder(String name) => {
      'Name': name,
      'Path': name,
      'IsDir': true,
      'Size': -1,
    };
    folders = {
      '': [for (var i = 0; i < 20; i++) folder('f$i'), folder('Photos')],
    };
  }
}

/// Longer than one answer may take.
Future<void> _long(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(seconds: 5));
  }
}

const _photos = 'work:Photos';

void main() {
  /// The three looks that have a row for it: open it, then its button.
  final looks =
      <String, (Future<Shell> Function(WidgetTester, _Client), String)>{
        'Windows Style': (
          (t, client) async {
            final shell = await pumpShell(
              t,
              skin: Skin.windows,
              size: const Size(1280, 900),
              open: kDrive,
              prefs: const {
                'layout_desktop': 'explorer',
                'show_experimental_layouts': true,
                'explorer_details': true,
              },
              client: client,
            );
            await t.pumpAndSettle();
            shell.pane(0).selectOnly('Photos');
            return shell;
          },
          'Work out',
        ),
        'macOS Style': (
          (t, client) async {
            final shell = await pumpMac(t, client: client);
            shell.set(previewPaneVisibleProvider, true);
            shell.pane(0).selectOnly('Photos');
            return shell;
          },
          'Work Out',
        ),
        'Linux Style': (
          (t, client) async {
            final shell = await pumpLinux(t, client: client);
            shell.pane(0).selectOnly('Photos');
            await t.pumpAndSettle();
            showLinuxProperties(shell.scope());
            return shell;
          },
          'Work out',
        ),
      };
  for (final MapEntry(key: look, value: (open, button)) in looks.entries) {
    Future<(Shell, _Client)> ask(WidgetTester t) async {
      final client = _Client();
      final shell = await open(t, client);
      await t.pumpAndSettle(const Duration(milliseconds: 500));
      await t.tap(find.text(button));
      await t.pump();
      await _long(t);
      expect(client.counting.keys, [_photos]);
      expect(find.text('Stop'), findsOneWidget);
      return (shell, client);
    }

    testWidgets('$look waits for the answer', (t) async {
      final (_, client) = await ask(t);
      client.counted(_photos);
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.textContaining('4.0 KB'), findsOneWidget);
      expect(find.text('Stop'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
      expect(client.stopped, isEmpty);
    }, variant: shellPlatform);

    testWidgets('$look: it can be stopped, and asked for again', (t) async {
      final (_, client) = await ask(t);
      await t.tap(find.text('Stop'));
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      expect(client.stopped, {_photos});
      expect(find.text(button), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, variant: shellPlatform);

    testWidgets('$look: leaving stops it', (t) async {
      final (shell, client) = await ask(t);
      if (look == 'Linux Style') {
        await t.tapAt(const Offset(8, 400)); // Beside the window.
      } else {
        shell.pane(0).selectOnly('f1');
      }
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(seconds: 2));
      expect(client.stopped, {_photos});
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, variant: shellPlatform);
  }

  testWidgets('a television', (t) async {
    final client = _Client();
    final r = await TvRemote.start(t, layout: AppLayout.mac, client: client);
    await r.left();
    await r.goTo('work');
    await r.ok();
    await r.goTo('Films');
    await r.menu();
    await r.goTo('Get Info');
    await r.ok();
    await r.down();
    expect(r.at, 'Work out');
    await r.ok();
    await _long(t);
    expect(client.counting.keys, ['work:Films']);
    r.expectFocus('on what stops it');
    expect(r.at, contains('Stop'));
    await r.ok();
    await _long(t);
    expect(client.stopped, {'work:Films'});
    expect(r.at, 'Work out');
    // Again, to its end, and once more to leave it.
    client.forget();
    await r.ok();
    await _long(t);
    client.counted('work:Films');
    await _long(t);
    expect(find.text('4.0 KB, 3 files'), findsOneWidget);
    await r.back();
    client.forget();
    await r.menu();
    await r.goTo('Get Info');
    await r.ok();
    await r.down();
    await r.ok();
    await _long(t);
    await r.back();
    await _long(t);
    expect(client.stopped, {'work:Films'});
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  Future<(Shell, _Client)> classic(WidgetTester t) async {
    final client = _Client();
    final shell = await pumpShell(
      t,
      size: const Size(1280, 900),
      open: kDrive,
      client: client,
    );
    await t.pumpAndSettle();
    return (shell, client);
  }

  testWidgets('the window with the size', (t) async {
    final (shell, client) = await classic(t);
    final s = shell.scope();
    for (final waits in [true, false]) {
      showFolderSizeDialog(s.context, s.ref, 0);
      await t.pump();
      await _long(t);
      if (waits) {
        client.counted('work:');
        await t.pump(const Duration(seconds: 2));
        await t.pumpAndSettle();
        expect(find.text('4.0 KB'), findsOneWidget);
      }
      await t.tap(find.widgetWithText(FilledButton, 'Close'));
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      expect(client.stopped, waits ? isEmpty : {'work:'});
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }, variant: shellPlatform);

  testWidgets('the storage breakdown', (t) async {
    final (shell, client) = await classic(t);
    final s = shell.scope();
    showStorageBreakdown(s.context, s.ref, 0);
    await t.pump();
    await _long(t);
    // Not all at once: each goes through a whole tree.
    expect(client.counting, hasLength(lessThan(10)));
    while (client.counting.length < 21) {
      client.counting.keys.forEach(client.counted);
      await t.pump(const Duration(seconds: 1));
    }
    client.counting.keys.forEach(client.counted);
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(find.text('21 folders · 84 KB total'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Close'));
    await t.pumpAndSettle();
    expect(client.stopped, isEmpty);

    client.forget();
    showStorageBreakdown(s.context, s.ref, 0);
    await t.pump();
    await _long(t);
    final begun = client.counting.keys.toSet();
    expect(begun, isNotEmpty);
    await t.tap(find.widgetWithText(FilledButton, 'Close'));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(client.stopped, begun);
    expect(client.counting.keys, begun, reason: 'no other one is begun');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }, variant: shellPlatform);

  testWidgets('a sync from a big folder counts it first', (t) async {
    final (shell, client) = await classic(t);
    final s = shell.scope();
    shell.container.read(syncSourceProvider.notifier).mark(kDrive, 'Photos');
    client.folders!['Photos'] = [
      {'Name': 'a.txt', 'Path': 'Photos/a.txt', 'IsDir': false, 'Size': 1},
    ];
    for (final stops in ['Cancel', 'Back', null]) {
      runMarkedSyncInto(
        s.context,
        s.ref,
        destRemote: kBox,
        destPath: 'Backup',
        paneIndex: 0,
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Run'));
      await t.pumpAndSettle();
      await t.tap(find.text('Run sync'));
      await t.pump();
      await _long(t);
      expect(find.textContaining('Counting what is in'), findsOneWidget);
      if (stops != null) {
        if (stops == 'Back') {
          await t.binding.handlePopRoute(); // As on Android.
        } else {
          await t.tap(find.widgetWithText(TextButton, stops));
        }
        await t.pump();
        await t.pump(const Duration(seconds: 2));
        await t.pump(const Duration(seconds: 2));
        expect(client.stopped, {_photos});
        expect(find.byType(AlertDialog), findsNothing);
        // Not even when the count comes to its end after all.
        client.stopped.clear();
        client.counted(_photos);
        await _long(t);
        expect(client.sent('sync/sync'), isEmpty);
        client.forget();
      } else {
        client.counted(_photos);
        await t.pump(const Duration(seconds: 2));
        await t.pump(const Duration(seconds: 1));
        expect(client.sent('sync/sync'), hasLength(1));
      }
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }, variant: shellPlatform);
}

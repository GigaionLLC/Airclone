/// The preview pane of the Explorer layout, in the real window. The remote
/// behind it sends its files bit by bit and records what was asked of it.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/thumbnail_rule.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_preview_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/media_preview.dart';
import 'package:airclone/src/ui/preview_dialog.dart';
import 'package:airclone/src/ui/quick_look.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';
import 'support/slow_cloud.dart';

final _on = <String, Object>{
  for (final d in ['desktop', 'phone', 'tv']) 'layout_$d': 'explorer',
  'show_experimental_layouts': true,
  'explorer_preview': true,
};

const _mb = SlowCloud.mb;

class _Client extends ShellClient {
  final cloud = SlowCloud()
    ..serve = (_) =>
        Uint8List.fromList('the text of it'.codeUnits + List.filled(600, 32));

  @override
  ObjectRef objectRef(String fs, String remote) => cloud.objectRef(fs, remote);
}

class _OnMobile extends MobileData {
  @override
  Future<bool> ask() async => true;
}

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

final _pane = find.byType(ExplorerPreviewPane);
Finder _says(String text) =>
    find.descendant(of: _pane, matching: find.text(text));
Finder _shows(Type what) =>
    find.descendant(of: _pane, matching: find.byType(what));

/// Everything runs where `http.Client()` is the made-up remote.
void _test(
  String name,
  Future<void> Function(WidgetTester t, Shell shell, SlowCloud cloud) body, {
  Remote open = kDrive,
  Size size = const Size(1280, 900),
  List<Override> overrides = const [],
}) => testWidgets(name, variant: shellPlatform, (t) async {
  final client = _Client();
  final e = client.cloud.entry;
  client.folders = {
    '': [
      e('Folder', dir: true),
      e('a.txt', size: 616),
      e('b.txt', size: 616),
      e('big.txt', size: 84 * _mb),
      e('book.xlsx', size: 4000),
      e('film.mp4', size: 300 * _mb),
      e('song.mp3', size: 3 * _mb),
      e('sizeless.txt', size: -1),
      e('edge.txt', size: 10 * _mb),
    ],
    'Folder': [],
  };
  await http.runWithClient(() async {
    final shell = await pumpShell(
      t,
      skin: Skin.windows,
      size: size,
      client: client,
      prefs: _on,
      open: open,
      overrides: overrides,
    );
    await body(t, shell, client.cloud);
  }, () => client.cloud.web);
});

extension on Shell {
  void select(Set<String> names) => pane(0).setSelection(names);

  /// Selects, and waits until a load would have started.
  Future<void> pick(String name) async {
    select({name});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pump();
  }

  Future<void> finish() async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }
}

void main() {
  _test('it says what to do, and when there is nothing to show', (
    t,
    shell,
    cloud,
  ) async {
    expect(_says('Select a file to preview.'), findsOneWidget);
    await shell.pick('Folder');
    expect(_says('No preview available.'), findsOneWidget);
    shell.select({'a.txt', 'b.txt'});
    await t.pump(const Duration(seconds: 1));
    expect(_says('No preview available.'), findsOneWidget);
    await shell.pick('book.xlsx');
    expect(_says('No preview available.'), findsOneWidget);
    expect(cloud.fetched, isEmpty);
  });

  _test('a file loads 300 ms after it was selected, not on the way past', (
    t,
    shell,
    cloud,
  ) async {
    shell.select({'a.txt'});
    await t.pump();
    await t.pump(const Duration(milliseconds: 290));
    shell.select({'b.txt'});
    await t.pump();
    await t.pump(const Duration(milliseconds: 290));
    expect(cloud.fetched, isEmpty);
    await t.pump(const Duration(milliseconds: 20));
    await t.pump();
    expect(cloud.fetched, ['b.txt']);
    await shell.finish();
    expect(
      find.descendant(
        of: _pane,
        matching: find.textContaining('the text of it'),
      ),
      findsOneWidget,
    );
  });

  _test('another file stops the load of the one before', (
    t,
    shell,
    cloud,
  ) async {
    cloud.takes = (_) => const Duration(minutes: 1);
    await shell.pick('a.txt');
    expect(cloud.fetched, ['a.txt']);
    await shell.pick('b.txt');
    expect(cloud.stopped, ['a.txt']);
    expect(cloud.fetched, ['a.txt', 'b.txt']);
    // And so does closing the pane.
    shell.container
        .read(sidePanesProvider.notifier)
        .show(SidePane.preview, false);
    await t.pump();
    await t.pump();
    expect(cloud.stopped, ['a.txt', 'b.txt']);
  });

  _test('over 10 MB from a remote it asks first, for each file', (
    t,
    shell,
    cloud,
  ) async {
    await shell.pick('edge.txt');
    expect(cloud.fetched, ['edge.txt']);
    await shell.finish();
    cloud.reset();

    await shell.pick('big.txt');
    await t.pump(const Duration(seconds: 2));
    expect(_says('Preview downloads 84 MB.'), findsOneWidget);
    expect(cloud.fetched, isEmpty);
    await t.tap(_says('Show preview'));
    await t.pump();
    await t.pump();
    expect(cloud.fetched, ['big.txt']);
    await shell.finish();

    await shell.pick('sizeless.txt');
    expect(
      _says('Preview downloads this file. Its size is not known.'),
      findsOneWidget,
    );
    expect(cloud.fetched, ['big.txt']);
    // Yes to one file is not yes to it for ever.
    await shell.pick('big.txt');
    expect(_says('Preview downloads 84 MB.'), findsOneWidget);
  });

  _test('a file on this computer needs no question', open: kDisk.remote, (
    t,
    shell,
    cloud,
  ) async {
    await shell.pick('big.txt');
    expect(cloud.fetched, ['big.txt']);
    await shell.finish();
  });

  _test(
    'on mobile data it asks about small files too',
    overrides: [mobileDataProvider.overrideWith(_OnMobile.new)],
    (t, shell, cloud) async {
      await shell.pick('a.txt');
      expect(_says('Preview downloads 616 B.'), findsOneWidget);
      expect(cloud.fetched, isEmpty);
    },
  );

  _test('sound and video wait for Play', (t, shell, cloud) async {
    await shell.pick('song.mp3');
    await t.pump(const Duration(seconds: 2));
    expect(_shows(MediaPreviewBody), findsNothing);
    expect(_says('Play'), findsOneWidget);
    await shell.pick('film.mp4');
    await t.pump(const Duration(seconds: 2));
    expect(_shows(MediaPreviewBody), findsNothing);
    expect(_says('Preview downloads 300 MB.'), findsOneWidget);
    await t.tap(_says('Play'));
    await t.pump();
    expect(_shows(MediaPreviewBody), findsOneWidget);
    // Quick Look plays it itself, so this one stops and waits again.
    unawaited(
      showQuickLook(t.element(find.byType(ExplorerShell)), kDrive, '', [
        const RcloneFile(name: 'x.bin', path: 'x.bin', isDir: false),
      ], 0),
    );
    await t.pump();
    expect(_shows(MediaPreviewBody), findsNothing);
    await t.pump(const Duration(seconds: 1));
    Navigator.of(t.element(find.byType(ExplorerShell))).pop();
    await t.pump(const Duration(seconds: 1));
    expect(_shows(MediaPreviewBody), findsNothing);
    await t.tap(_says('Play'));
    await t.pump();
    expect(_shows(MediaPreviewBody), findsOneWidget);
    // Another file ends it.
    await shell.pick('song.mp3');
    expect(_shows(MediaPreviewBody), findsNothing);
    expect(cloud.fetched, isEmpty);
  });

  _test('it takes turns with the details pane, and both are remembered', (
    t,
    shell,
    cloud,
  ) async {
    Future<void> altP() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyP);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pumpAndSettle();
    }

    final saved = await SharedPreferences.getInstance();
    expect(_pane, findsOneWidget);
    shell.container
        .read(sidePanesProvider.notifier)
        .show(SidePane.details, true);
    await t.pumpAndSettle();
    expect(_pane, findsNothing);
    expect(find.byType(ExplorerDetailsPane), findsOneWidget);
    expect(saved.getBool('explorer_preview'), isFalse);
    expect(saved.getBool('explorer_details'), isTrue);
    shell.pane(0).setSelection({'a.txt'});
    await altP();
    expect(_pane, findsOneWidget);
    expect(find.byType(ExplorerDetailsPane), findsNothing);
    expect(saved.getBool('explorer_preview'), isTrue);
    expect(saved.getBool('explorer_details'), isFalse);
    await t.tap(find.byTooltip('Close preview'));
    await t.pumpAndSettle();
    expect(_pane, findsNothing);
    await shell.finish();
  });

  _test('a window under 960 has no preview, and no row for it', (
    t,
    shell,
    cloud,
  ) async {
    bool offered() => AppCommands.previewPane.applies(
      CommandScope(
        t.element(find.byType(ExplorerShell)),
        t.element(find.byType(ExplorerShell)) as WidgetRef,
      ),
    );
    expect(offered(), isTrue);
    await shell.resize(const Size(940, 900));
    expect(_pane, findsNothing);
    expect(offered(), isFalse);
    await shell.pick('a.txt');
    expect(cloud.fetched, isEmpty);
    // The choice was kept.
    await shell.resize(const Size(1280, 900));
    expect(_pane, findsOneWidget);
    expect(offered(), isTrue);
    await shell.finish();
  });

  for (final form in [DeviceForm.phone, DeviceForm.tv]) {
    _test(
      'a ${form.name} has none, whatever its size',
      size: const Size(1280, 720),
      overrides: [deviceFormProvider.overrideWith(() => _Device(form))],
      (t, shell, cloud) async {
        expect(_pane, findsNothing);
        expect(shell.container.read(sidePanesProvider).previews, isFalse);
      },
    );
  }

  test('what the preview can show', () {
    RcloneFile f(String name) =>
        RcloneFile(name: name, path: name, isDir: false);
    expect(canPreview(f('a.pdf')), isTrue);
    expect(canPreview(f('a.xlsx')), isFalse);
    expect(playsInPreview(f('a.mp4')), isTrue);
    expect(playsInPreview(f('a.png')), isFalse);
  });
}

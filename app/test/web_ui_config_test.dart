/// The config actions in the Web UI. A browser has no zlib in `dart:io`, no file
/// to write to and no folder for the backup an import makes first. Export works
/// there all the same, and what cannot work is not offered.
///
/// `inBrowserProvider` says yes here; the rest of the test still runs on a
/// computer, so this cannot show what only a real browser would refuse.
library;

import 'dart:convert';
import 'dart:io' show Directory, gzip;

import 'package:airclone/src/state/config_io.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/in_browser.dart';
import 'package:airclone/src/state/offline_qr.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/config_export_dialog.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneClient;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/real_work.dart';
import 'support/shell_harness.dart';

const _remotes = {
  'demo-local': {'type': 'local'},
  'demo-sftp': {'type': 'sftp', 'host': 'files.example.invalid'},
};

class _Client implements RcloneClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => method == 'config/dump' ? _remotes : {};
  @override
  noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Engine extends EngineController {
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _Client());
}

void main() {
  // A browser has no zlib in `dart:io`, and the VM these tests run on does. The
  // pure Dart encoder stamps the time in the header, zlib leaves it empty.
  test('the gzip is pure Dart, and a phone reads it', () {
    final text = utf8.encode('[demo]\ntype = local\n' * 20);
    final made = gzipBytes(text);
    expect(gzip.decode(made), text);
    expect(made.sublist(4, 8), isNot([0, 0, 0, 0]), reason: 'zlib made this');
  });

  // Each builder is given a compressor that packs a marked text: the payload must
  // carry the mark, or the builder compressed by itself.
  const cheap = Argon2Params(memory: 16, iterations: 1, parallelism: 1);
  List<int> marked(List<int> data) =>
      gzipBytes([...utf8.encode('marked '), ...data]);

  test('the single payload is compressed only through the seam', () async {
    final payload = await buildOfflineQrPayload(
      'the config',
      'CODE',
      kdf: cheap,
      compress: marked,
    );
    expect(await openOfflineQrPayload(payload, 'CODE'), 'marked the config');
  });

  test('the payloads of Export QR are compressed only through it', () async {
    final payloads = await buildOfflineQrPayloads(
      'the config',
      'CODE',
      kdf: cheap,
      compress: marked,
    );
    expect(
      await openOfflineQrPayload(payloads.single, 'CODE'),
      'marked the config',
    );
  });

  testWidgets('a plaintext export is a download, with no save dialog', (
    t,
  ) async {
    final downloads = <(String, String, Uint8List)>[];
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          inBrowserProvider.overrideWithValue(true),
          engineControllerProvider.overrideWith(_Engine.new),
          browserDownloadProvider.overrideWithValue(
            (bytes, name, mime) async => downloads.add((name, mime, bytes)),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showConfigExportDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Plaintext rclone.conf'));
    await t.pumpAndSettle();
    await t.tap(find.text('Export…'));
    await t.pumpAndSettle();
    await t.tap(find.text('Export plaintext'));
    await t.pump(const Duration(milliseconds: 100));
    await t.pumpAndSettle();

    expect(downloads, hasLength(1));
    final (name, mime, bytes) = downloads.single;
    expect((name, mime), ('rclone.conf', 'text/plain'));
    expect(parseIni(utf8.decode(bytes)), _remotes);
    expect(
      find.text('Downloaded by your browser. Look in its downloads.'),
      findsOneWidget,
    );
  });

  testWidgets('Settings offers export and no import', (t) async {
    // Settings measures the thumbnail store, which lives in the temp folder.
    final temp = Directory.systemTemp.createTempSync('airclone_web_ui_test');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      paths,
      (_) async => temp.path,
    );
    addTearDown(() {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, null);
      temp.deleteSync(recursive: true);
    });
    await pumpShell(t, overrides: [inBrowserProvider.overrideWithValue(true)]);
    showSettingsDialog(t.element(find.byType(HomeScreen))).ignore();
    await pass(t, 10, const Duration(milliseconds: 100));

    expect(find.text('Export File Config'), findsOneWidget);
    expect(find.text('Export QR Config'), findsOneWidget);
    for (final gone in [
      'Import File Config',
      'Remove all remotes',
      'Restore a backup…',
    ]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(
      find.textContaining('on the computer that runs this Web UI'),
      findsOneWidget,
    );

    final element = t.element(find.byType(HomeScreen));
    final scope = CommandScope(element, element as WidgetRef);
    expect(AppCommands.importRemotes.applies(scope), isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}

/// The config actions in the Web UI. A browser has no zlib in `dart:io`, no file
/// to write to and no folder for the backup an import makes first. Export works
/// there all the same, and what cannot work is not offered.
///
/// `inBrowserProvider` says yes here; the rest of the test still runs on a
/// computer, so this cannot show what only a real browser would refuse.
library;

import 'dart:convert';
import 'dart:io' show Directory, File, gzip;
import 'dart:math' show Random;

import 'package:airclone/src/state/config_io.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/in_browser.dart';
import 'package:airclone/src/state/offline_qr.dart';
import 'package:airclone/src/state/qr_gzip.dart';
import 'package:airclone/src/state/qr_gzip_web.dart' as web;
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/config_export_dialog.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneClient;
import 'package:archive/archive.dart' show GZipEncoderWeb;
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
  // These tests run where `dart:io` has zlib, a browser does not. So each builder
  // is given a compressor that packs a marked text: the payload must carry the
  // mark, or the builder compressed by itself.
  const cheap = Argon2Params(memory: 16, iterations: 1, parallelism: 1);
  List<int> marked(List<int> data) =>
      web.gzipBytes([...utf8.encode('marked '), ...data]);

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

  // 41 remotes with a 680 character token each: 39 codes in 1.4.2.
  final random = Random(41);
  final large = [
    for (var i = 0; i < 41; i++)
      '[demo-$i]\ntype = drive\ntoken = '
          '${List.generate(680, (_) => random.nextInt(16).toRadixString(16)).join()}\n',
  ].join('\n');

  Future<String> opened(List<String> codes) {
    final chunks = [for (final c in codes) parseOfflineQrChunk(c)!];
    return openOfflineQrPayload(
      assembleOfflineQrPayload({
        for (final c in chunks) c.index: c.body,
      }, chunks.first.total)!,
      'CODE',
    );
  }

  test('outside a browser a large config takes the codes it took', () async {
    final codes = await buildOfflineQrPayloads(large, 'CODE', kdf: cheap);
    expect(codes, hasLength(39));
    expect(await opened(codes), large);
    expect(gzipBytes(utf8.encode(large)), gzip.encode(utf8.encode(large)));
  });

  test('the gzip of a browser fits it too, and the app opens it', () async {
    final codes = await buildOfflineQrPayloads(
      large,
      'CODE',
      kdf: cheap,
      compress: web.gzipBytes,
    );
    expect(codes, hasLength(39));
    expect(await opened(codes), large);
  });

  // Far-off repeats are where the narrow window loses and the wide one wins.
  test('the gzip of a browser keeps the shorter of its two tries', () {
    final data = utf8.encode('$large$large');
    final made = web.gzipBytes(data);
    expect(gzip.decode(made), data);
    expect(
      made.length,
      lessThanOrEqualTo(const GZipEncoderWeb().encodeBytes(data).length),
    );
  });

  // The compiler picks the browser's file by the condition below. Run here,
  // `dart:io` would answer without complaint, so the file is read as well.
  test('a browser gets a gzip with nothing from dart:io', () {
    String read(String name) => File('lib/src/state/$name').readAsStringSync();
    expect(
      read('qr_gzip.dart'),
      contains("if (dart.library.js_interop) 'qr_gzip_web.dart';"),
    );
    expect(read('qr_gzip_web.dart'), isNot(contains("import 'dart:io")));
    // zlib leaves the time in the header empty, the pure Dart encoder does not.
    final made = web.gzipBytes(utf8.encode('[demo]\ntype = local\n'));
    expect(made.sublist(4, 8), isNot([0, 0, 0, 0]), reason: 'zlib made this');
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

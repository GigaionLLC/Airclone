import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/thumbnail_disk.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'real_work.dart';

/// A 2x2 red and blue PNG: real bytes, so the codec and the compositor really run.
final Uint8List kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEklEQVR4nGM4oaGh'
  'oXGCAUIBAB6uBGFOe2VCAAAAAElFTkSuQmCC',
);

/// Stands in for a cloud remote: every listing and every download takes
/// [latency], and all of them are recorded.
class FakeCloud implements RcloneClient, PretendRemote {
  Duration latency = const Duration(milliseconds: 100);

  /// Folder path -> image names in it. A folder not named here has [images].
  final folders = <String, List<String>>{};
  List<String> images = ['a.jpg', 'b.jpg', 'c.jpg', 'd.jpg', 'e.jpg'];

  /// ModTime reported for every file; change it to "replace" the images.
  String fileModTime = '2026-01-01T00:00:00Z';

  /// Bytes and status served for a file.
  http.Response Function(String path) serve = (_) =>
      http.Response.bytes(kTinyPng, 200);
  bool failListings = false;

  /// Holds a file back until this completes, besides its [latency].
  Future<void> Function()? beforeFile;

  final listed = <String>[];
  final fetched = <String>[];
  int listingNow = 0;
  int listingPeak = 0;
  int fetchingNow = 0;
  int fetchingPeak = 0;

  @override
  int get now => listingNow + fetchingNow;

  void resetCounts() {
    listed.clear();
    fetched.clear();
    listingPeak = 0;
    fetchingPeak = 0;
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/list') return const {};
    final path = params?['remote'] as String? ?? '';
    listed.add(path);
    final names = folders[path] ?? images; // as of the moment it was asked
    listingNow++;
    if (listingNow > listingPeak) listingPeak = listingNow;
    await Future<void>.delayed(latency);
    listingNow--;
    if (failListings) throw Exception('remote went away');
    return {
      'list': [
        for (final n in names)
          {
            'Name': n,
            'Path': '$path/$n',
            'IsDir': false,
            'Size': 1000,
            'ModTime': fileModTime,
          },
      ],
    };
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/$remote', const {});

  late final http.Client web = MockClient((req) async {
    final path = req.url.path.substring(1);
    fetched.add(path);
    fetchingNow++;
    if (fetchingNow > fetchingPeak) fetchingPeak = fetchingNow;
    await beforeFile?.call();
    await Future<void>.delayed(latency);
    fetchingNow--;
    return serve(path);
  });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeEngine extends EngineController {
  FakeEngine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

const kCloud = Remote(name: 'cloud', type: 'drive', fs: 'cloud:');

/// Points the app cache at a fresh temp folder, removed after the test.
Directory useTempCacheDir() {
  final dir = Directory.systemTemp.createTempSync('airclone_thumb_test');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => dir.path,
      );
  addTearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {
      // Windows can still hold a handle; the OS temp sweep gets it.
    }
  });
  return dir;
}

ProviderContainer cloudContainer(
  FakeCloud cloud, {
  List<Override> overrides = const [],
}) {
  final c = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => FakeEngine(cloud)),
      ...overrides,
    ],
  );
  watchThumbnails(c, cloud);
  addTearDown(() {
    unwatch(c);
    c.dispose();
  });
  return c;
}

Widget thumbApp(ProviderContainer container, Widget child) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: child),
      ),
    );

/// Lets [frames] of 50 ms pass in the app. Real work (files, the crypto isolate,
/// the image codec) is finished after each, and all is on disk at the end.
Future<void> settle(WidgetTester tester, {int frames = 40}) async {
  await pass(tester, frames, const Duration(milliseconds: 50));
  await finishRealWork(tester, writes: true);
}

/// Settles until the remote has been idle for a while.
Future<void> settleIdle(WidgetTester tester, FakeCloud cloud) async {
  var quiet = 0;
  var last = -1;
  for (var i = 0; i < 400 && quiet < 5; i++) {
    const step = Duration(milliseconds: 50);
    await pass(tester, 5, step, real: Duration.zero);
    final now = cloud.listed.length + cloud.fetched.length;
    quiet = (now == last) ? quiet + 1 : 0;
    last = now;
  }
}

/// A disk whose answers, once found, are held back until [release].
class HeldDisk extends ThumbDisk {
  HeldDisk(super.ref);
  Completer<void>? _held;

  void hold() => _held = Completer();
  void release() {
    _held?.complete();
    _held = null;
  }

  @override
  Future<Uint8List?> read(
    String folder,
    String name,
    String secret, {
    bool Function()? gone,
  }) async {
    final held = _held;
    final found = await super.read(folder, name, secret, gone: gone);
    await held?.future;
    return found;
  }
}

/// The folder [useTempCacheDir] made, asked for the way the app does.
Future<String?> tempCachePath() => const MethodChannel(
  'plugins.flutter.io/path_provider',
).invokeMethod<String>('getApplicationCacheDirectory');

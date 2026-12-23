/// A server for betas and programs that only say which rclone they are.
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/rclone_engine.dart';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const kBeta = 'v1.77.0-beta.10947.8c7410122';
const kNewerBeta = 'v1.77.0-beta.10960.0123456789';
const kStable = 'v1.76.1';

String get programName => Platform.isWindows ? 'rclone.exe' : 'rclone';

/// The zip of [version], with a program that says it is [says].
List<int> betaZip(String version, {String? says, String? triple}) {
  final text = utf8.encode('rclone ${says ?? version}');
  final folder = 'rclone-$version-${triple ?? RcloneEngine.targetTriple()}';
  return ZipEncoder().encodeBytes(
    Archive()
      ..addFile(ArchiveFile('$folder/README.txt', 2, [1, 2]))
      ..addFile(ArchiveFile('$folder/$programName', text.length, text)),
  );
}

/// Everything that is asked for, answered by [reply]. For this test only.
List<http.Request> serveBetas(http.Response Function(Uri url) reply) {
  final asked = <http.Request>[];
  BetaEngines.newClient = () => MockClient((request) async {
    asked.add(request);
    return reply(request.url);
  });
  addTearDown(() => BetaEngines.newClient = http.Client.new);
  return asked;
}

/// [versions] on the server, the last one being the newest.
List<http.Request> serveVersions(List<String> versions) => serveBetas((url) {
  if (url.path == '/version.txt') {
    return http.Response('rclone ${versions.last}\n', 200);
  }
  for (final v in versions) {
    if (url.path.startsWith('/$v/rclone-$v-')) {
      return http.Response.bytes(
        betaZip(v),
        200,
        headers: {'last-modified': 'Mon, 21 Dec 2026 18:14:16 GMT'},
      );
    }
  }
  return http.Response('Not found', 404);
});

/// A program is a file with what it says; one that says "broken" does not run.
void fakePrograms() {
  BetaEngines.askVersion = (path, {timeout = Duration.zero}) async {
    try {
      final text = await File(path).readAsString();
      return text.contains('broken') ? null : text;
    } catch (_) {
      return null;
    }
  };
  addTearDown(() => BetaEngines.askVersion = RcloneEngine.binaryVersion);
}

/// The folder where the app keeps its things, with a stable engine in it.
Directory useSupportFolder({bool stable = true}) {
  final dir = Directory.systemTemp.createTempSync('airclone_beta_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
  if (stable) {
    File('${dir.path}/engine/$programName')
      ..createSync(recursive: true)
      ..writeAsStringSync('rclone $kStable');
  }
  addTearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });
  return dir;
}

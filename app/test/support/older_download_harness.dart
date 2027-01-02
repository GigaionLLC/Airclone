/// A fake rclone.org server for the pinned older program download.
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/engine_versions.dart';
import 'package:airclone/src/rclone/program_hash.dart';
import 'package:airclone/src/rclone/rclone_engine.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String olderProgramText([String? version]) =>
    'rclone ${version ?? olderEngineVersion.version}';

List<int> olderProgramZip({String? version, String? triple, String? says}) {
  final v = version ?? olderEngineVersion.version;
  final name = Platform.isWindows ? 'rclone.exe' : 'rclone';
  final folder = 'rclone-$v-${triple ?? RcloneEngine.targetTriple()}';
  final text = utf8.encode('rclone ${says ?? v}');
  return ZipEncoder().encodeBytes(
    Archive()
      ..addFile(ArchiveFile('$folder/README.txt', 2, [1, 2]))
      ..addFile(ArchiveFile('$folder/$name', text.length, text)),
  );
}

class OlderProgramServer {
  OlderProgramServer({String? triple, String? version})
    : triple = triple ?? RcloneEngine.targetTriple(),
      version = version ?? olderEngineVersion.version {
    program = utf8.encode(olderProgramText(version));
    zip = olderProgramZip(version: version, triple: this.triple);
  }

  final String triple;
  final String version;
  late List<int> program;
  late List<int> zip;
  final asked = <http.BaseRequest>[];
  bool offline = false;
  bool acceptArchive = true;
  bool acceptProgram = true;

  /// Optional custom response (to stream chunks or redirect).
  Future<http.StreamedResponse> Function(http.BaseRequest request)? reply;

  void install() {
    final oldClient = BetaEngines.newClient;
    final oldArchive = BetaEngines.archiveMatches;
    final oldProgram = BetaEngines.programHashFor;
    final oldHash = BetaEngines.hashOf;
    addTearDown(() {
      BetaEngines.newClient = oldClient;
      BetaEngines.archiveMatches = oldArchive;
      BetaEngines.programHashFor = oldProgram;
      BetaEngines.hashOf = oldHash;
      ProgramHashes.forget();
    });
    BetaEngines.newClient = () => MockClient.streaming((request, _) async {
      asked.add(request);
      if (offline) throw const SocketException('no internet');
      if (reply case final custom?) return custom(request);
      return http.StreamedResponse(
        Stream.value(zip),
        200,
        contentLength: zip.length,
      );
    });
    BetaEngines.archiveMatches = (pin, t, bytes) =>
        pin.version == version &&
        t == triple &&
        acceptArchive &&
        sha256.convert(bytes).toString() == sha256.convert(zip).toString();
    BetaEngines.programHashFor = (pin, t) =>
        pin.version == version && t == triple
        ? (acceptProgram ? sha256.convert(program).toString() : '0' * 64)
        : pin.programSha256[t];
    BetaEngines.hashOf = (path) async {
      try {
        return sha256.convert(await File(path).readAsBytes()).toString();
      } catch (_) {
        return null;
      }
    };
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// Proof that an Apple build can hold several rclone versions and open one of
/// them at each start. NOT part of the app: it is built in its place with
/// `flutter build ... -t tool/engine_proof_main.dart`
/// (.github/workflows/engine-versions-proof.yml).
///
/// Each start opens the engine the start before it chose (none: the current
/// one), asks its version, lists and copies, writes down the next choice and
/// ends. The order is current, every older one, current again. One JSON line per
/// start goes to stdout and to `engine-proof/results.jsonl`.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  final home = Directory(
    '${(await getApplicationSupportDirectory()).path}/engine-proof',
  )..createSync(recursive: true);
  var code = 0;
  Map<String, Object?> line;
  try {
    line = await _oneStart(home);
  } catch (e, s) {
    line = {'error': '$e', 'stack': '$s'};
    code = 1;
  }
  final json = jsonEncode(line);
  File(
    '${home.path}/results.jsonl',
  ).writeAsStringSync('$json\n', mode: FileMode.append, flush: true);
  stdout.writeln('ENGINE-PROOF $json');
  await stdout.flush();
  exit(code);
}

/// Version ('current' or x.y.z) to the library the app holds for it.
Map<String, String> _engines() {
  final current = File(defaultLibrclonePath());
  // iOS: Frameworks/<name>.framework/<name>. macOS: Frameworks/<name>.dylib.
  final frameworks = Platform.isIOS ? current.parent.parent : current.parent;
  final pattern = Platform.isIOS
      ? RegExp(r'^RcloneEngine_(\d+)_(\d+)_(\d+)\.framework$')
      : RegExp(r'^librclone-(\d+)\.(\d+)\.(\d+)\.dylib$');
  final found = {'current': current.path};
  for (final entry in frameworks.listSync()) {
    final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    final m = pattern.firstMatch(name);
    if (m == null) continue;
    found['${m[1]}.${m[2]}.${m[3]}'] = Platform.isIOS
        ? '${entry.path}/${name.replaceAll('.framework', '')}'
        : entry.path;
  }
  return found;
}

int _mb() => ProcessInfo.currentRss ~/ (1024 * 1024);

Future<Map<String, Object?>> _oneStart(Directory home) async {
  final engines = _engines();
  final older = engines.keys.where((k) => k != 'current').toList()
    ..sort((a, b) => b.compareTo(a));
  final order = ['current', ...older, 'current'];
  final choiceFile = File('${home.path}/choice');
  final stepFile = File('${home.path}/step');
  final step = stepFile.existsSync()
      ? int.parse(stepFile.readAsStringSync())
      : 0;
  final chosen = choiceFile.existsSync()
      ? choiceFile.readAsStringSync()
      : 'current';

  final work = Directory.systemTemp.createTempSync('engine-proof');
  final src = Directory('${work.path}/src')..createSync();
  final dst = Directory('${work.path}/dst')..createSync();
  for (var i = 0; i < 20; i++) {
    File('${src.path}/file$i.bin').writeAsBytesSync(List.filled(256 * 1024, i));
  }

  final rssBefore = _mb();
  final watch = Stopwatch()..start();
  final client = FfiRcloneClient(
    libraryPath: engines[chosen]!,
    configPath: '${work.path}/rclone.conf',
  );
  await client.start();
  final startMs = watch.elapsedMilliseconds;
  final version = (await client.status()).version;
  final rssStarted = _mb();

  final listed = (await client.rpc('operations/list', {
    'fs': src.path,
    'remote': '',
  }))['list'];
  await client.rpc('sync/copy', {'srcFs': src.path, 'dstFs': dst.path});
  var equal = true;
  for (var i = 0; i < 20; i++) {
    final copy = File('${dst.path}/file$i.bin');
    equal =
        equal &&
        copy.existsSync() &&
        copy.lengthSync() == 256 * 1024 &&
        copy.readAsBytesSync().every((b) => b == i);
  }
  final methods = (await client.rpc('rc/list'))['commands'];
  final rssAfter = _mb();
  work.deleteSync(recursive: true);

  final next = step + 1 < order.length ? order[step + 1] : 'current';
  choiceFile.writeAsStringSync(next, flush: true);
  stepFile.writeAsStringSync('${step + 1}', flush: true);
  return {
    'step': step,
    'held': engines.length,
    'chosen': chosen,
    'version': version,
    'startMs': startMs,
    'rssBeforeMB': rssBefore,
    'rssStartedMB': rssStarted,
    'rssAfterMB': rssAfter,
    'listed': listed is List ? listed.length : -1,
    'copiedEqual': equal,
    'rcMethods': methods is List ? methods.length : -1,
    'next': next,
  };
}

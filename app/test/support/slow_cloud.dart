import 'dart:async';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'real_work.dart';
import 'thumb_harness.dart' show kTinyPng;

/// A remote whose files arrive bit by bit, and which notices when a download is
/// stopped. What it lists and what was asked of it are recorded.
class SlowCloud implements RcloneClient, PretendRemote {
  /// Folder path to what is in it; see [entry].
  final folders = <String, List<Map<String, dynamic>>>{};

  /// How long the bytes of a file take. Null: it says it will send them, and
  /// never does.
  Duration? Function(String path) takes = (_) => const Duration(seconds: 2);
  Uint8List Function(String path) serve = (_) => kTinyPng;

  final listed = <String>[];
  final fetched = <String>[];
  final stopped = <String>[];
  @override
  int now = 0;
  int peak = 0;

  void reset() {
    listed.clear();
    fetched.clear();
    stopped.clear();
    peak = now;
  }

  static const mb = 1024 * 1024;

  Map<String, dynamic> entry(
    String path, {
    bool dir = false,
    int size = 4 * mb,
  }) => {
    'Name': path.split('/').last,
    'Path': path,
    'IsDir': dir,
    'Size': dir ? -1 : size,
    'ModTime': '2026-03-04T05:06:00Z',
  };

  /// [n] photos `p0.jpg`, `p1.jpg`... in [folder].
  void photos(int n, {String folder = '', int size = 4 * mb}) =>
      folders[folder] = [
        for (var i = 0; i < n; i++)
          entry(folder.isEmpty ? 'p$i.jpg' : '$folder/p$i.jpg', size: size),
      ];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/list') return const {};
    final path = params!['remote'] as String;
    listed.add(path);
    return {'list': folders[path] ?? const []};
  }

  @override
  ObjectRef objectRef(String fs, String remote) => ObjectRef(
    Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: 1,
      pathSegments: remote.split('/'),
    ).toString(),
    const {},
  );

  static const _pieces = 10;

  late final http.Client web = MockClient.streaming((request, _) async {
    final path = request.url.pathSegments.join('/');
    fetched.add(path);
    peak = max(peak, ++now);
    final bytes = serve(path);
    final total = takes(path);
    final out = StreamController<List<int>>();
    Timer? timer;
    var sent = 0;
    void end() {
      timer?.cancel();
      if (out.isClosed) return;
      now--;
      unawaited(out.close());
    }

    if (request case http.Abortable(:final abortTrigger?)) {
      unawaited(
        abortTrigger.then((_) {
          if (out.isClosed) return;
          stopped.add(path);
          end();
        }),
      );
    }
    if (total != null) {
      timer = Timer.periodic(total ~/ _pieces, (_) {
        final to = min(bytes.length, sent + bytes.length ~/ _pieces + 1);
        out.add(bytes.sublist(sent, to));
        sent = to;
        if (sent == bytes.length) end();
      });
    }
    return http.StreamedResponse(out.stream, 200, contentLength: bytes.length);
  });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

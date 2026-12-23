import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'thumbnail_queue.dart';
import 'thumbnail_rule.dart';

/// How long a download may go without a single byte before it is given up. It
/// is not a limit on the whole: a photo on a slow line takes the time it takes.
const Duration kThumbPatience = Duration(seconds: 20);

/// The file at [url], or null when it did not arrive. `stalled` says that asking
/// again would most likely go the same way: the remote stopped sending, or sent
/// more than [limit].
///
/// Giving up really stops the download. It is also stopped when nobody waits for
/// [turn] any more, unless more than half has arrived: then finishing is cheaper
/// than starting over the next time.
Future<({Uint8List? bytes, bool stalled})> downloadThumbSource(
  String url,
  Map<String, String> headers, {
  ThumbTurn? turn,
  Duration patience = kThumbPatience,
  int limit = kMaxThumbSourceBytes,
}) async {
  var stalled = false;
  var received = 0;
  int? total;
  final stop = Completer<void>();
  void abort() {
    if (!stop.isCompleted) stop.complete();
  }

  Timer? silence;
  void heard() {
    silence?.cancel();
    silence = Timer(patience, () {
      stalled = true;
      abort();
    });
  }

  turn?.onUnwanted = () {
    if (total != null && received * 2 > total) return;
    if (!turn()) abort();
  };
  final client = http.Client();
  StreamSubscription<List<int>>? sub;
  try {
    heard();
    final stopped = stop.future.then<Never>((_) => throw const _Stopped());
    final response = await Future.any([
      client.send(
        http.AbortableRequest('GET', Uri.parse(url), abortTrigger: stop.future)
          ..headers.addAll(headers),
      ),
      stopped,
    ]);
    heard();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      abort();
      return (bytes: null, stalled: false);
    }
    total = response.contentLength;
    final bytes = BytesBuilder(copy: false);
    final all = Completer<void>();
    sub = response.stream.listen(
      (chunk) {
        heard();
        received += chunk.length;
        bytes.add(chunk);
        // A remote that gave no size, or a wrong one.
        if (received > limit) {
          stalled = true;
          abort();
        }
      },
      onError: (Object e) {
        if (!all.isCompleted) all.completeError(e);
      },
      onDone: () {
        if (!all.isCompleted) all.complete();
      },
      cancelOnError: true,
    );
    await Future.any([all.future, stopped]);
    return (bytes: bytes.takeBytes(), stalled: false);
  } catch (_) {
    return (bytes: null, stalled: stalled);
  } finally {
    silence?.cancel();
    turn?.onUnwanted = null;
    unawaited(sub?.cancel());
    client.close();
  }
}

class _Stopped implements Exception {
  const _Stopped();
}

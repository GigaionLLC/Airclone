import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/state/thumbnail_download.dart';
import 'package:airclone/src/state/thumbnail_queue.dart';
import 'package:flutter_test/flutter_test.dart';

/// Downloads for thumbnails, over a real connection to this machine: what the
/// other end sees is what counts.
void main() {
  late ServerSocket server;
  late String url;

  /// Pieces of a kilobyte to send, one each [piece], out of [total].
  late int pieces;
  const total = 20;
  var status = '200 OK';
  var requests = 0;
  late List<int> sent; // the size of each piece that went out

  /// The other side closed the connection.
  late Completer<void> hungUp;

  const piece = Duration(milliseconds: 60);
  const patience = Duration(milliseconds: 400);

  setUp(() async {
    pieces = total;
    status = '200 OK';
    requests = 0;
    final out = sent = <int>[];
    final hung = hungUp = Completer<void>();
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    url = 'http://127.0.0.1:${server.port}/photo.jpg';
    server.listen((socket) {
      void gone([Object? _]) {
        if (!hung.isCompleted) hung.complete();
      }

      unawaited(socket.done.then(gone, onError: gone));
      socket.listen(
        (data) async {
          if (!ascii.decode(data, allowInvalid: true).startsWith('GET')) return;
          requests++;
          socket.write(
            'HTTP/1.1 $status\r\nContent-Length: ${total * 1024}\r\n\r\n',
          );
          while (out.length < pieces && !hungUp.isCompleted) {
            socket.add(List.filled(1024, 7));
            out.add(1024);
            await Future<void>.delayed(piece);
          }
        },
        onDone: gone,
        onError: gone,
      );
    });
  });
  tearDown(() => server.close());

  test('a slow file arrives, however long it takes', () async {
    final watch = Stopwatch()..start();
    final got = await downloadThumbSource(url, const {}, patience: patience);
    expect(got.bytes, hasLength(total * 1024));
    expect(watch.elapsed, greaterThan(patience * 2));
    expect(requests, 1);
  });

  test('silence ends it, and the connection with it', () async {
    pieces = 3;
    final got = await downloadThumbSource(url, const {}, patience: patience);
    expect(got, (bytes: null, stalled: true));
    await hungUp.future.timeout(const Duration(seconds: 5));
  });

  test('more than fits in memory ends it for good', () async {
    final got = await downloadThumbSource(url, const {}, limit: 3000);
    expect(got, (bytes: null, stalled: true));
    await hungUp.future.timeout(const Duration(seconds: 5));
    expect(sent.length, lessThan(total));
  });

  test('an error of the server is not silence', () async {
    status = '503 Service Unavailable';
    final got = await downloadThumbSource(url, const {}, patience: patience);
    expect(got, (bytes: null, stalled: false));
  });

  group('when the tile goes', () {
    Future<List<int>?> leaveAt(int piecesSent) async {
      final queue = ThumbQueue();
      final want = queue.want();
      final result = queue.run<List<int>>(
        'x',
        gates: queue.gates('cloud:'),
        want: want,
        work: (turn) async =>
            (await downloadThumbSource(url, const {}, turn: turn)).bytes,
      );
      while (sent.length < piecesSent) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      want.release();
      return result;
    }

    test('early on, the download stops', () async {
      expect(await leaveAt(4), isNull);
      await hungUp.future.timeout(const Duration(seconds: 5));
      expect(sent.length, lessThan(total));
    });

    test('past the middle, it is finished', () async {
      expect(await leaveAt(14), hasLength(total * 1024));
    });
  });
}

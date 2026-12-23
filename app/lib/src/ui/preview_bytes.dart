import 'dart:async';
import 'dart:typed_data';

import 'package:airclone_rc/airclone_rc.dart' show ObjectRef;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// The bytes at [from], or only the first [limit] of them; `cut` says there was
/// more. When [stop] completes the request ends, and with it the engine's
/// reading from the remote.
Future<({Uint8List bytes, bool cut})> readObject(
  ObjectRef from, {
  int? limit,
  required Future<void> stop,
}) async {
  final client = http.Client();
  final enough = Completer<void>();
  try {
    final request = http.AbortableRequest(
      'GET',
      Uri.parse(from.url),
      abortTrigger: Future.any([stop, enough.future]),
    )..headers.addAll(from.headers);
    final answer = await client.send(request);
    if (answer.statusCode < 200 || answer.statusCode >= 300) {
      throw Exception('HTTP ${answer.statusCode}');
    }
    final all = BytesBuilder(copy: false);
    await for (final part in answer.stream) {
      all.add(part);
      if (limit != null && all.length > limit) {
        return (
          bytes: Uint8List.sublistView(all.takeBytes(), 0, limit),
          cut: true,
        );
      }
    }
    return (bytes: all.takeBytes(), cut: false);
  } finally {
    enough.complete();
    client.close();
  }
}

/// Reads a whole file and shows it with [builder]. A read that is not finished
/// when this goes away is dropped, which `Image.network` does not do: it would
/// go on downloading every photo somebody only passed on the way.
class PreviewBytes extends StatefulWidget {
  const PreviewBytes({
    super.key,
    required this.from,
    required this.builder,
    required this.failed,
  });

  final ObjectRef from;
  final Widget Function(BuildContext context, Uint8List bytes) builder;
  final Widget Function(BuildContext context, Object error) failed;

  @override
  State<PreviewBytes> createState() => _PreviewBytesState();
}

class _PreviewBytesState extends State<PreviewBytes> {
  final _gone = Completer<void>();
  late final Future<Uint8List> _bytes = readObject(
    widget.from,
    stop: _gone.future,
  ).then((r) => r.bytes);

  @override
  void dispose() {
    _gone.complete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, read) => switch (read) {
      AsyncSnapshot(:final data?) => widget.builder(context, data),
      AsyncSnapshot(:final error?) => widget.failed(context, error),
      _ => const Center(child: CircularProgressIndicator()),
    },
  );
}

import 'dart:async';
import 'dart:typed_data';

import 'package:airclone_rc/airclone_rc.dart' show ObjectRef;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// The bytes at [from], or only the first [limit] of them. The transfer ends
/// with [client]: closing it stops the engine reading from the remote.
///
/// `cut` says there was more than [limit].
Future<({Uint8List bytes, bool cut})> readObject(
  http.Client client,
  ObjectRef from, {
  int? limit,
}) async {
  final request = http.Request('GET', Uri.parse(from.url))
    ..headers.addAll(from.headers);
  final answer = await client.send(request);
  if (answer.statusCode < 200 || answer.statusCode >= 300) {
    throw Exception('HTTP ${answer.statusCode}');
  }
  final all = BytesBuilder(copy: false);
  await for (final part in answer.stream) {
    all.add(part);
    if (limit != null && all.length > limit) {
      // Leaving the loop ends the request, so a long log is not read whole.
      return (
        bytes: Uint8List.sublistView(all.takeBytes(), 0, limit),
        cut: true,
      );
    }
  }
  return (bytes: all.takeBytes(), cut: false);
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
  final _client = http.Client();
  late final Future<Uint8List> _bytes = readObject(
    _client,
    widget.from,
  ).then((r) => r.bytes);

  @override
  void dispose() {
    _client.close();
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

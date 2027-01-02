/// A small in-process S3 server for tests: ListObjects (v1 and v2), buckets,
/// HEAD/GET/PUT objects and their metadata, with counters and delays.
///
/// Keys, not buckets, are the interesting part here: a test can make HEAD slow
/// (the per-object metadata read that makes big folders slow), can give an
/// object a server date different from its real modification time, and can see
/// how many requests a listing made.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class FakeS3Object {
  FakeS3Object({
    required this.bytes,
    this.serverDate,
    Map<String, String>? metadata,
    this.contentType = 'application/octet-stream',
  }) : metadata = metadata ?? {};

  Uint8List bytes;

  /// The LastModified the server reports (the "upload date").
  DateTime? serverDate;

  /// User metadata (the x-amz-meta-* headers), e.g. mtime for rclone.
  final Map<String, String> metadata;
  String contentType;
}

class FakeS3 {
  final Map<String, Map<String, FakeS3Object>> buckets = {};

  /// How long every object HEAD waits before answering.
  Duration headDelay = Duration.zero;

  /// How long every listing page waits before answering.
  Duration listDelay = Duration.zero;

  /// Optional hook that may answer a request itself (return true to stop).
  Future<bool> Function(HttpRequest request, String bucket, String key)?
  intercept;

  int listRequests = 0;
  int headRequests = 0;
  int putRequests = 0;
  final List<Uri> queries = [];

  /// Every request's method and path, newest last.
  final List<(String, String)> requests = [];

  late HttpServer server;

  int get port => server.port;
  String get endpoint => 'http://127.0.0.1:$port';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      try {
        await _answer(r);
      } catch (_) {
        try {
          r.response.statusCode = HttpStatus.internalServerError;
        } catch (_) {}
      } finally {
        try {
          await r.response.close();
        } catch (_) {}
      }
    });
  }

  Future<void> close() => server.close(force: true);

  /// Put [body] at [key] in [bucket], creating the bucket.
  FakeS3Object put(
    String bucket,
    String key,
    List<int> body, {
    DateTime? serverDate,
    Map<String, String>? metadata,
    String contentType = 'application/octet-stream',
  }) {
    final b = buckets.putIfAbsent(bucket, () => {});
    return b[key] = FakeS3Object(
      bytes: Uint8List.fromList(body),
      serverDate: serverDate,
      metadata: {...?metadata},
      contentType: contentType,
    );
  }

  FakeS3Object? object(String bucket, String key) => buckets[bucket]?[key];

  static String _xml(String s) => const HtmlEscape().convert(s);

  static String _queryEscape(String s) =>
      Uri.encodeQueryComponent(s); // space -> '+', as S3/rclone expect

  static void _error(HttpResponse out, int status, String code) {
    out.statusCode = status;
    out.headers.contentType = ContentType('application', 'xml');
    out.write(
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<Error><Code>${_xml(code)}</Code><Message>${_xml(code)}</Message></Error>',
    );
  }

  Future<void> _answer(HttpRequest r) async {
    requests.add((r.method, r.uri.toString()));
    final way = r.uri.pathSegments;
    final bucket = way.isEmpty ? '' : way[0];
    final key = way.length > 1 ? way.skip(1).join('/') : '';
    if (r.method != 'GET' && r.method != 'HEAD') {
      // Consume the body before an intercept or a writer reads it.
      final body = await r.fold<List<int>>([], (all, p) => all..addAll(p));
      if (await _maybeIntercepted(r, bucket, key, body)) return;
      await _write(r, bucket, key, body);
      return;
    }
    if (await _maybeIntercepted(r, bucket, key, null)) return;
    await _read(r, bucket, key);
  }

  Future<bool> _maybeIntercepted(
    HttpRequest r,
    String bucket,
    String key,
    List<int>? body,
  ) async {
    final hook = intercept;
    if (hook == null) return false;
    return hook(r, bucket, key);
  }

  Future<void> _write(
    HttpRequest r,
    String bucket,
    String key,
    List<int> body,
  ) async {
    final out = r.response;
    if (r.method == 'PUT' && key.isEmpty) {
      buckets.putIfAbsent(bucket, () => {});
      return;
    }
    if (r.method == 'PUT') {
      putRequests++;
      final b = buckets.putIfAbsent(bucket, () => {});
      final copy = r.headers.value('x-amz-copy-source');
      if (copy != null) {
        final parts = Uri.decodeComponent(copy).split('/')
          ..removeWhere((p) => p.isEmpty);
        final src = buckets[parts.first]?[parts.skip(1).join('/')];
        if (src == null) return _error(out, 404, 'NoSuchKey');
        final meta = {...src.metadata};
        final metaMtime = r.headers.value('x-amz-meta-mtime');
        if (metaMtime != null) meta['mtime'] = metaMtime;
        put(bucket, key, src.bytes, metadata: meta);
        out.headers.contentType = ContentType('application', 'xml');
        out.write(
          '<CopyObjectResult><ETag>"copy"</ETag>'
          '<LastModified>2020-01-01T00:00:00.000Z</LastModified>'
          '</CopyObjectResult>',
        );
        return;
      }
      final meta = <String, String>{};
      r.headers.forEach((name, values) {
        if (name.toLowerCase().startsWith('x-amz-meta-') && values.isNotEmpty) {
          meta[name.toLowerCase().substring('x-amz-meta-'.length)] = values
              .join(',');
        }
      });
      final bytes =
          '${r.headers.value('content-encoding')}'.contains('aws-chunked')
          ? _unchunked(body)
          : body;
      b[key] = FakeS3Object(
        bytes: Uint8List.fromList(bytes),
        serverDate: DateTime.utc(2020, 1, 1),
        metadata: meta,
        contentType:
            r.headers.contentType?.mimeType ?? 'application/octet-stream',
      );
      out.headers.set('ETag', '"put"');
      return;
    }
    if (r.method == 'DELETE') {
      if (key.isEmpty) {
        buckets.remove(bucket);
      } else {
        buckets[bucket]?.remove(key);
      }
      out.statusCode = 204;
      return;
    }
    if (r.method == 'POST' && key.isEmpty) {
      // Multi-object delete: <Key>...</Key>
      final text = utf8.decode(body, allowMalformed: true);
      for (final m in RegExp(r'<Key>(.*?)</Key>').allMatches(text)) {
        buckets[bucket]?.remove(m[1]!);
      }
      out.headers.contentType = ContentType('application', 'xml');
      out.write('<DeleteResult></DeleteResult>');
      return;
    }
    out.statusCode = 405;
  }

  Future<void> _read(HttpRequest r, String bucket, String key) async {
    final out = r.response;
    if (bucket.isEmpty) {
      // ListBuckets
      out.headers.contentType = ContentType('application', 'xml');
      out.write(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<ListAllMyBucketsResult><Owner><ID>x</ID><DisplayName>x</DisplayName></Owner>'
        '<Buckets>${[for (final b in buckets.keys) '<Bucket><Name>${_xml(b)}</Name>'
              '<CreationDate>2020-01-01T00:00:00.000Z</CreationDate></Bucket>'].join()}</Buckets></ListAllMyBucketsResult>',
      );
      return;
    }
    final files = buckets[bucket];
    if (files == null) return _error(out, 404, 'NoSuchBucket');
    if (key.isEmpty) {
      if (r.method == 'HEAD') {
        out.statusCode = 200;
        return;
      }
      return _list(r, bucket, files);
    }
    final obj = files[key];
    if (obj == null) return _error(out, 404, 'NoSuchKey');
    if (r.method == 'HEAD') {
      headRequests++;
      if (headDelay > Duration.zero) await Future<void>.delayed(headDelay);
    }
    out.headers
      ..set('ETag', '"obj"')
      ..set(
        'Last-Modified',
        HttpDate.format((obj.serverDate ?? DateTime.utc(2020, 1, 1)).toUtc()),
      )
      ..set('Content-Type', obj.contentType)
      ..contentLength = obj.bytes.length;
    for (final e in obj.metadata.entries) {
      out.headers.set('x-amz-meta-${e.key.toLowerCase()}', e.value);
    }
    if (r.method != 'HEAD') out.add(obj.bytes);
  }

  Future<void> _list(
    HttpRequest r,
    String bucket,
    Map<String, FakeS3Object> files,
  ) async {
    listRequests++;
    queries.add(r.uri);
    final q = r.uri.queryParameters;
    final v2 = q['list-type'] == '2';
    if (listDelay > Duration.zero) await Future<void>.delayed(listDelay);
    final prefix = q['prefix'] ?? '';
    final delimiter = q['delimiter'] ?? '';
    final enc = q['encoding-type'] == 'url';
    final maxKeys = minInt(int.tryParse(q['max-keys'] ?? '') ?? 1000, 1000);
    final startAfter = q['start-after'] ?? '';
    final token = q['continuation-token'];
    final marker = q['marker'];
    final entries = <({String? key, String? prefix, FakeS3Object? obj})>[];
    final keys = files.keys.toList()..sort();
    final seenPrefix = <String>{};
    for (final k in keys) {
      if (!k.startsWith(prefix)) continue;
      final cut = delimiter.isEmpty ? -1 : k.indexOf(delimiter, prefix.length);
      if (cut >= 0) {
        final cp = k.substring(0, cut + delimiter.length);
        if (seenPrefix.add(cp)) {
          entries.add((key: null, prefix: cp, obj: null));
        }
      } else {
        entries.add((key: k, prefix: null, obj: files[k]));
      }
    }
    int start = 0;
    if (token != null && int.tryParse(token) != null) {
      start = int.parse(token);
    } else if (startAfter.isNotEmpty) {
      start = entries.indexWhere(
        (e) => (e.key ?? e.prefix ?? '').compareTo(startAfter) > 0,
      );
      if (start < 0) start = entries.length;
    } else if (marker != null && marker.isNotEmpty) {
      start = entries.indexWhere(
        (e) => (e.key ?? e.prefix ?? '').compareTo(marker) > 0,
      );
      if (start < 0) start = entries.length;
    }
    final page = entries.skip(start).take(maxKeys).toList();
    final next = start + page.length;
    final more = next < entries.length;
    String encText(String s) => enc ? _queryEscape(s) : _xml(s);
    final xml = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8"?><ListBucketResult>'
      '<Name>${_xml(bucket)}</Name>'
      '<Prefix>${encText(prefix)}</Prefix>'
      '<KeyCount>${page.length}</KeyCount><MaxKeys>$maxKeys</MaxKeys>'
      '${enc ? '<EncodingType>url</EncodingType>' : ''}'
      '<IsTruncated>${more ? 'true' : 'false'}</IsTruncated>',
    );
    if (more) {
      if (v2) {
        xml.write('<NextContinuationToken>$next</NextContinuationToken>');
      } else {
        xml.write(
          '<NextMarker>${encText(page.isEmpty ? '' : (page.last.key ?? page.last.prefix ?? ''))}</NextMarker>',
        );
      }
    }
    for (final e in page) {
      if (e.prefix != null) {
        xml.write(
          '<CommonPrefixes><Prefix>${encText(e.prefix!)}</Prefix></CommonPrefixes>',
        );
      } else {
        final obj = e.obj!;
        final date = (obj.serverDate ?? DateTime.utc(2020, 1, 1)).toUtc();
        xml.write(
          '<Contents><Key>${encText(e.key!)}</Key>'
          '<LastModified>${date.toIso8601String()}</LastModified>'
          '<ETag>&quot;obj&quot;</ETag>'
          '<Size>${obj.bytes.length}</Size>'
          '<StorageClass>STANDARD</StorageClass></Contents>',
        );
      }
    }
    xml.write('</ListBucketResult>');
    r.response.headers.contentType = ContentType('application', 'xml');
    r.response.write(xml.toString());
  }

  static int minInt(int a, int b) => a < b ? a : b;

  /// Removes aws-chunked framing from an upload body.
  static List<int> _unchunked(List<int> body) {
    var i = 0;
    final out = BytesBuilder(copy: false);
    while (i < body.length) {
      var j = i;
      while (j < body.length &&
          body[j] != 0x0d &&
          body[j] != 0x0a &&
          body[j] != 0x3b) {
        j++;
      }
      if (j >= body.length) break;
      final sizeText = ascii.decode(body.sublist(i, j), allowInvalid: true);
      final size = int.tryParse(sizeText.trim(), radix: 16);
      if (size == null) break;
      i = j;
      while (i < body.length && body[i] != 0x0a) {
        i++;
      }
      i++;
      if (size == 0) break;
      if (i + size > body.length) break;
      out.add(body.sublist(i, i + size));
      i += size;
      while (i < body.length && (body[i] == 0x0d || body[i] == 0x0a)) {
        i++;
      }
    }
    return out.takeBytes();
  }
}

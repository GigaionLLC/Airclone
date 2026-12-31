/// Direct S3 ListObjects paging for giant folders (way c, fall-through only).
///
/// Kept in this one small file on purpose: it holds the static credentials for
/// exactly one cloud while paging, signs every request with AWS Signature V4,
/// and never puts a key in an error, a log line, `toString`, or app state.
library;

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/remote.dart';
import 'engine_flags.dart' show parseEngineFlags;

/// Problems paging a folder. Messages never contain credentials or headers.
class S3PagingException implements Exception {
  const S3PagingException(this.message);
  final String message;
  @override
  String toString() => 'S3PagingException: $message';
}

/// One entry from a ListObjects page (raw S3 key or common prefix).
class S3PageEntry {
  const S3PageEntry.object({
    required this.key,
    required this.size,
    this.lastModified,
  }) : isPrefix = false,
       prefix = null;

  const S3PageEntry.prefix(this.prefix)
    : key = null,
      isPrefix = true,
      size = 0,
      lastModified = null;

  final String? key;
  final String? prefix;
  final bool isPrefix;
  final int size;
  final DateTime? lastModified;
}

class S3Page {
  const S3Page({
    required this.entries,
    required this.nextToken,
    required this.truncated,
  });
  final List<S3PageEntry> entries;
  final String? nextToken;
  final bool truncated;
}

/// A name rclone would encode differently, or an empty/dot part that could
/// escape the folder. Always falls back to step 1 when paging, or is refused
/// with a plain message when a single name is checked.
class S3UnsupportedNameException extends S3PagingException {
  const S3UnsupportedNameException([super.message = 'unsupported name']);
}

/// One name part rclone would show unchanged. Rclone's S3/standard encoders
/// turn control characters, DEL, U+2400-U+2421, fullwidth dot/slash and U+201B
/// into quoted or encoded forms; a raw S3 key containing any of them would not
/// be the name rclone shows. Empty, "." and ".." would also escape the folder.
bool isSafeS3NamePart(String part) {
  if (part.isEmpty || part == '.' || part == '..') return false;
  for (final r in part.runes) {
    if (r <= 0x1F || (r >= 0x7F && r <= 0x9F)) return false;
    if (r >= 0x2400 && r <= 0x2421) return false;
    if (r == 0x201B || r == 0xFF0E || r == 0xFF0F) return false;
  }
  return true;
}

void checkS3NameParts(String path) {
  for (final part in path.split('/')) {
    if (!isSafeS3NamePart(part)) {
      throw const S3UnsupportedNameException();
    }
  }
}

/// Splits an Airclone folder path on an S3 remote into bucket and key prefix.
/// Returns null for the bucket list itself (no bucket segment). Throws when any
/// part is not exactly a name rclone would show.
({String bucket, String prefix})? s3FolderTarget(String folder) {
  if (folder.isEmpty) return null;
  final parts = folder.split('/');
  for (final part in parts) {
    if (!isSafeS3NamePart(part)) {
      throw const S3UnsupportedNameException('unsupported folder name');
    }
  }
  final bucket = parts.first;
  final rest = parts.skip(1).join('/');
  return (bucket: bucket, prefix: rest.isEmpty ? '' : '$rest/');
}

/// What a single name is in a folder on S3. A file and a folder can share one
/// name there, hence [both].
enum S3NameTaken { none, file, folder, both }

const Set<String> _knownProviders = {
  'AWS',
  'Alibaba',
  'ArvanCloud',
  'Autonomys',
  'BizflyCloud',
  'Cellar',
  'Ceph',
  'ChinaMobile',
  'Cloudflare',
  'Cubbit',
  'DigitalOcean',
  'Dreamhost',
  'Exaba',
  'Fastly',
  'FileLu',
  'FlashBlade',
  'GCS',
  'HCP',
  'Hetzner',
  'HuaweiOBS',
  'IBMCOS',
  'IDrive',
  'IONOS',
  'ImpossibleCloud',
  'Infomaniak',
  'Intercolo',
  'Leviia',
  'Liara',
  'Linode',
  'LyveCloud',
  'Magalu',
  'Mega',
  'Minio',
  'Neon',
  'Netease',
  'OVHcloud',
  'Other',
  'Outscale',
  'Petabox',
  'Qiniu',
  'Rabata',
  'RackCorp',
  'Rclone',
  'RelAix',
  'Scaleway',
  'Scality',
  'SeaweedFS',
  'Selectel',
  'Servercore',
  'SpectraLogic',
  'Storj',
  'Synology',
  'TencentCOS',
  'US3',
  'Wasabi',
  'Zadara',
  'Zata',
  'ZeroServices',
};

/// Providers whose rclone quirk is force_path_style: true.
const Set<String> _pathStyleProviders = {
  'ArvanCloud',
  'Autonomys',
  'BizflyCloud',
  'Ceph',
  'ChinaMobile',
  'Cloudflare',
  'Exaba',
  'Fastly',
  'FileLu',
  'FlashBlade',
  'HCP',
  'IBMCOS',
  'IDrive',
  'IONOS',
  'Infomaniak',
  'Liara',
  'Magalu',
  'Mega',
  'Minio',
  'Neon',
  'Other',
  'Outscale',
  'Qiniu',
  'Rclone',
  'Scality',
  'SeaweedFS',
  'SpectraLogic',
  'Zadara',
  'ZeroServices',
};

/// Providers whose rclone list_version quirk is 1.
const Set<String> _listV1Providers = {
  'ArvanCloud',
  'Ceph',
  'ChinaMobile',
  'HuaweiOBS',
  'IBMCOS',
  'Magalu',
  'Netease',
  'Other',
  'SeaweedFS',
  'TencentCOS',
  'US3',
};

String _configString(Map<dynamic, dynamic> m, String key) {
  final v = m[key];
  if (v == null) return '';
  return v.toString().trim();
}

bool _truthy(String v) {
  final s = v.toLowerCase();
  return s == 'true' || s == '1' || s == 'yes';
}

// Engine flags that cannot change what a listing sees or how a connection is
// made. Anything not here (filters, --s3-*, headers, bind, proxy/CA, ...) sends
// the folder back to step 1. Exact names only: a substring never passes.
const Set<String> _safeValueFlags = {
  '--log-level',
  '--transfers',
  '--checkers',
  '--buffer-size',
  '--bwlimit',
  '--tpslimit',
  '--tpslimit-burst',
  '--multi-thread-streams',
  '--retries',
  '--low-level-retries',
  '--stats',
  '--stats-unit',
  '--max-backlog',
};

const Set<String> _safeBareFlags = {
  '--stats-one-line',
  '--stats-one-line-date',
  '--progress',
  '--quiet',
  '--verbose',
  '--no-check-dest',
};

bool _safeEngineFlags(String raw) {
  final tokens = parseEngineFlags(raw);
  var i = 0;
  while (i < tokens.length) {
    final token = tokens[i++];
    if (!token.startsWith('-')) return false;
    final eq = token.indexOf('=');
    final name = eq < 0 ? token : token.substring(0, eq);
    final value = eq < 0 ? null : token.substring(eq + 1);
    if (_safeBareFlags.contains(name)) {
      if (value != null && value.isNotEmpty) return false;
      continue;
    }
    if (!_safeValueFlags.contains(name)) return false;
    if (value != null) {
      if (value.isEmpty) return false;
      continue;
    }
    if (i >= tokens.length) return false;
    final next = tokens[i++];
    if (next.startsWith('--')) return false;
  }
  return true;
}

bool _isAttachedEngine(RcloneClient client) {
  if (client is RemoteRcloneClient) return true;
  // QuickClient, when the app wraps its own engine around an attached one.
  try {
    final dynamic behind = (client as dynamic).engine;
    return behind is RemoteRcloneClient;
  } catch (_) {
    return false;
  }
}

int _compareUtf8Names(String a, String b) {
  var i = 0;
  var j = 0;
  while (i < a.length && j < b.length) {
    final ca = a.codeUnitAt(i);
    final cb = b.codeUnitAt(j);
    if (ca == cb) {
      i++;
      j++;
      continue;
    }
    final sa = ca >= 0xD800 && ca <= 0xDBFF;
    final sb = cb >= 0xD800 && cb <= 0xDBFF;
    if (sa != sb) return sa ? 1 : -1;
    if (sa) {
      final pa =
          0x10000 + ((ca - 0xD800) << 10) + (a.codeUnitAt(i + 1) - 0xDC00);
      final pb =
          0x10000 + ((cb - 0xD800) << 10) + (b.codeUnitAt(j + 1) - 0xDC00);
      if (pa != pb) return pa < pb ? -1 : 1;
      i += 2;
      j += 2;
      continue;
    }
    return ca < cb ? -1 : 1;
  }
  final la = a.length - i;
  final lb = b.length - j;
  return la == lb ? 0 : (la < lb ? -1 : 1);
}

/// %-encoding for AWS SigV4 (RFC 3986; space is %20, not +).
String _awsEncode(String input, {bool encodeSlash = true}) {
  final bytes = utf8.encode(input);
  final out = StringBuffer();
  const hex = '0123456789ABCDEF';
  for (final b in bytes) {
    final unreserved =
        (b >= 0x41 && b <= 0x5a) ||
        (b >= 0x61 && b <= 0x7a) ||
        (b >= 0x30 && b <= 0x39) ||
        b == 0x2d ||
        b == 0x2e ||
        b == 0x5f ||
        b == 0x7e ||
        (!encodeSlash && b == 0x2f);
    if (unreserved) {
      out.writeCharCode(b);
    } else {
      out.write('%${hex[(b >> 4) & 0xf]}${hex[b & 0xf]}');
    }
  }
  return out.toString();
}

String _canonicalQuery(Map<String, String> query) {
  final pairs =
      [for (final e in query.entries) (_awsEncode(e.key), _awsEncode(e.value))]
        ..sort((a, b) {
          final k = a.$1.compareTo(b.$1);
          return k != 0 ? k : a.$2.compareTo(b.$2);
        });
  return pairs.map((p) => '${p.$1}=${p.$2}').join('&');
}

String _sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

List<int> _hmac(List<int> key, String data) =>
    Hmac(sha256, key).convert(utf8.encode(data)).bytes;

String _amzDate(DateTime when) {
  final u = when.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${u.year.toString().padLeft(4, '0')}${two(u.month)}${two(u.day)}'
      'T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
}

String _scope(DateTime when, String region) {
  final u = when.toUtc();
  final date =
      '${u.year.toString().padLeft(4, '0')}${u.month.toString().padLeft(2, '0')}${u.day.toString().padLeft(2, '0')}';
  return '$date/$region/s3/aws4_request';
}

const String _emptyPayloadHash =
    'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

/// AWS Signature Version 4 for an S3 GET with an empty body.
///
/// Exposed for the published AWS test vectors; production callers are only
/// inside [S3Pager], which keeps the secret in itself.
String s3AuthorizationV4({
  required String method,
  required String canonicalUri,
  required Map<String, String> query,
  required Map<String, String> headers,
  required String accessKey,
  required String secretKey,
  required String region,
  required DateTime when,
  String sessionToken = '',
  String payloadHash = _emptyPayloadHash,
}) {
  final amzDate = _amzDate(when);
  final signed = <String, String>{
    for (final e in headers.entries) e.key.toLowerCase(): e.value,
    'x-amz-content-sha256': payloadHash,
    'x-amz-date': amzDate,
    if (sessionToken.isNotEmpty) 'x-amz-security-token': sessionToken,
  };
  final keys = signed.keys.toList()..sort();
  final canonicalHeaders = keys.map((k) => '$k:${signed[k]!.trim()}\n').join();
  final signedHeaders = keys.join(';');
  final canonicalRequest =
      '$method\n$canonicalUri\n${_canonicalQuery(query)}\n'
      '$canonicalHeaders\n$signedHeaders\n$payloadHash';
  final stringToSign =
      'AWS4-HMAC-SHA256\n$amzDate\n${_scope(when, region)}\n'
      '${_sha256Hex(utf8.encode(canonicalRequest))}';
  final u = when.toUtc();
  final date =
      '${u.year.toString().padLeft(4, '0')}${u.month.toString().padLeft(2, '0')}${u.day.toString().padLeft(2, '0')}';
  var key = _hmac(utf8.encode('AWS4$secretKey'), date);
  key = _hmac(key, region);
  key = _hmac(key, 's3');
  key = _hmac(key, 'aws4_request');
  final signature = Hmac(
    sha256,
    key,
  ).convert(utf8.encode(stringToSign)).toString();
  return 'AWS4-HMAC-SHA256 Credential=$accessKey/${_scope(when, region)}, '
      'SignedHeaders=$signedHeaders, Signature=$signature';
}

/// One cloud's S3 pager. Holds the only copy of the key while paging.
class S3Pager {
  S3Pager._({
    required this.bucketPathStyle,
    required this.listVersion,
    required this.endpoint,
    required this.region,
    required this.retryBase,
    DateTime Function()? clock,
    http.Client? httpClient,
  }) : _clock = clock ?? DateTime.now,
       _http = httpClient ?? http.Client();

  String? _accessKey;
  String? _secretKey;
  String? _sessionToken;
  final bool bucketPathStyle;
  final int listVersion;
  final Uri endpoint;
  final String region;
  final DateTime Function() _clock;
  final http.Client _http;
  final Duration retryBase;
  bool _cancelled = false;
  bool _closed = false;
  String _basePath = '';

  @override
  String toString() => 'S3Pager';

  /// Cancel any in-flight request and forget the key.
  void dispose() {
    if (_closed) return;
    _closed = true;
    _cancelled = true;
    _secretKey = null;
    _accessKey = null;
    _sessionToken = null;
    try {
      _http.close();
    } catch (_) {}
  }

  void cancel() {
    _cancelled = true;
    try {
      _http.close();
    } catch (_) {}
  }

  /// Build a pager for [remote] only when it is a plain S3 remote with static
  /// keys and an endpoint this client can honour. Null means stay on step 1.
  static Future<S3Pager?> forRemote(
    RcloneClient client,
    Remote remote, {
    String engineFlags = '',
    http.Client? httpClient,
    DateTime Function()? clock,
    Duration retryBase = const Duration(milliseconds: 200),
  }) async {
    if (kIsWeb) return null;
    if (_isAttachedEngine(client)) return null;
    if (remote.type != 's3' || remote.temporary) return null;
    if (remote.isLocal) return null;
    if (remote.fs.startsWith(':') || remote.fs.contains(',')) return null;
    if (remote.fs != '${remote.name}:') return null;
    if (!_safeEngineFlags(engineFlags)) return null;
    final Map<String, dynamic> cfg;
    try {
      final raw = await client.rpc('config/get', {'name': remote.name});
      cfg = raw.cast<String, dynamic>();
    } catch (_) {
      return null;
    }
    if (_configString(cfg, 'type') != 's3') return null;
    if (_truthy(_configString(cfg, 'env_auth'))) return null;
    if (_configString(cfg, 'role_arn').isNotEmpty) return null;
    if (_truthy(_configString(cfg, 'v2_auth'))) return null;
    if (_truthy(_configString(cfg, 'versions'))) return null;
    if (_configString(cfg, 'version_at').isNotEmpty) return null;
    if (_truthy(_configString(cfg, 'version_deleted'))) return null;
    final encoding = _configString(cfg, 'encoding');
    if (encoding.isNotEmpty && encoding != 'Slash,InvalidUtf8,Dot') return null;
    if (_truthy(_configString(cfg, 'directory_bucket'))) return null;
    if (_truthy(_configString(cfg, 'requester_pays'))) return null;
    final access = _configString(cfg, 'access_key_id');
    final secret = _configString(cfg, 'secret_access_key');
    if (access.isEmpty || secret.isEmpty) return null;
    final session = _configString(cfg, 'session_token');
    var provider = _configString(cfg, 'provider');
    if (provider.isEmpty) provider = 'Other';
    if (!_knownProviders.contains(provider)) return null;

    var pathStyle = _pathStyleProviders.contains(provider);
    final fps = _configString(cfg, 'force_path_style');
    if (fps.isNotEmpty) pathStyle = _truthy(fps);

    var listVersion = _listV1Providers.contains(provider) ? 1 : 2;
    final lv = _configString(cfg, 'list_version');
    if (lv == '1' || lv == '2') listVersion = int.parse(lv);

    var region = _configString(cfg, 'region');
    if (region.isEmpty) region = 'us-east-1';
    if (region == 'other-v2-signature') return null;

    var endpointText = _configString(cfg, 'endpoint');
    if (endpointText.isEmpty) {
      if (provider != 'AWS') return null;
      endpointText = 'https://s3.$region.amazonaws.com';
    }
    if (!endpointText.startsWith('http://') &&
        !endpointText.startsWith('https://')) {
      endpointText = 'https://$endpointText';
    }
    final endpoint = Uri.tryParse(endpointText);
    if (endpoint == null ||
        endpoint.host.isEmpty ||
        endpoint.host.contains(':') ||
        endpointText.contains('://[') ||
        (endpoint.scheme != 'http' && endpoint.scheme != 'https') ||
        endpoint.hasQuery ||
        endpoint.hasFragment) {
      return null;
    }
    final pager = S3Pager._(
      bucketPathStyle: pathStyle,
      listVersion: listVersion,
      endpoint: endpoint,
      region: region,
      retryBase: retryBase,
      clock: clock,
      httpClient: httpClient,
    );
    pager._basePath = endpoint.path == '/'
        ? ''
        : endpoint.path.replaceAll(RegExp(r'/+$'), '');
    pager._accessKey = access;
    pager._secretKey = secret;
    pager._sessionToken = session;
    return pager;
  }

  /// Whether [name] is a file, a folder, both or neither in [folderPrefix]
  /// of [bucket], using two `max-keys=1` ListObjects requests:
  /// `prefix="<folder><name>"` finds the exact key (it sorts first), and
  /// `prefix="<folder><name>/"` finds anything inside that folder.
  ///
  /// Same name rules, retries and key handling as paging. Throws
  /// [S3UnsupportedNameException] for an unsafe name without any request.
  Future<S3NameTaken> nameTaken(
    String bucket,
    String folderPrefix,
    String name,
  ) async {
    if (bucket.isEmpty || !isSafeS3NamePart(bucket)) {
      throw const S3UnsupportedNameException('unsupported bucket name');
    }
    if (folderPrefix.isNotEmpty) {
      if (!folderPrefix.endsWith('/')) {
        throw const S3UnsupportedNameException('unsupported folder prefix');
      }
      for (final part
          in folderPrefix.substring(0, folderPrefix.length - 1).split('/')) {
        if (!isSafeS3NamePart(part)) {
          throw const S3UnsupportedNameException('unsupported folder name');
        }
      }
    }
    if (!isSafeS3NamePart(name) || name.contains('/')) {
      throw S3UnsupportedNameException('"$name" cannot be used as a name.');
    }
    final base = '$folderPrefix$name';
    final filePage = await fetchPage(bucket: bucket, prefix: base, maxKeys: 1);
    final hasFile = filePage.entries.any((e) => !e.isPrefix && e.key == base);
    final folderPage = await fetchPage(
      bucket: bucket,
      prefix: '$base/',
      maxKeys: 1,
    );
    final hasFolder = folderPage.entries.isNotEmpty;
    return switch ((hasFile, hasFolder)) {
      (true, true) => S3NameTaken.both,
      (true, false) => S3NameTaken.file,
      (false, true) => S3NameTaken.folder,
      (false, false) => S3NameTaken.none,
    };
  }

  Uri _uriFor(String bucket, Map<String, String> query) {
    final host = bucketPathStyle ? endpoint.host : '$bucket.${endpoint.host}';
    final port = endpoint.hasPort ? endpoint.port : null;
    final defaultPort = endpoint.scheme == 'https' ? 443 : 80;
    final authority = port != null && port != defaultPort
        ? '$host:$port'
        : host;
    final pathStylePart = bucketPathStyle
        ? '/${_awsEncode(bucket, encodeSlash: false)}'
        : '/';
    final rawPath = '${_basePath.isEmpty ? '' : _basePath}$pathStylePart';
    final canonicalPath = rawPath.isEmpty ? '/' : rawPath;
    return Uri.parse(
      '${endpoint.scheme}://$authority$canonicalPath'
      '?${_canonicalQuery(query)}',
    );
  }

  Future<S3Page> fetchPage({
    required String bucket,
    required String prefix,
    String? continuation,
    int maxKeys = 1000,
  }) async {
    final access = _accessKey;
    final secret = _secretKey;
    if (access == null || secret == null || _closed) {
      throw const S3PagingException('pager closed');
    }
    final query = <String, String>{
      if (listVersion == 2) 'list-type': '2',
      if (prefix.isNotEmpty) 'prefix': prefix,
      'delimiter': '/',
      'max-keys': '$maxKeys',
      'encoding-type': 'url',
      if (continuation != null && continuation.isNotEmpty) ...{
        if (listVersion == 2) 'continuation-token': continuation,
        if (listVersion == 1) 'marker': continuation,
      },
    };
    final Uri uri;
    try {
      uri = _uriFor(bucket, query);
    } catch (_) {
      throw const S3PagingException('bad request URL');
    }
    final host = uri.hasPort && uri.port != (uri.scheme == 'https' ? 443 : 80)
        ? '${uri.host}:${uri.port}'
        : uri.host;
    const maxAttempts = 4;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (_cancelled) throw const S3PagingException('stopped');
      final when = _clock().toUtc();
      final authorization = s3AuthorizationV4(
        method: 'GET',
        canonicalUri: uri.path.isEmpty ? '/' : uri.path,
        query: query,
        headers: {'host': host},
        accessKey: access,
        secretKey: secret,
        region: region,
        when: when,
        sessionToken: _sessionToken ?? '',
      );
      http.StreamedResponse response;
      try {
        final req = http.Request('GET', uri)
          ..followRedirects = false
          ..headers['x-amz-content-sha256'] = _emptyPayloadHash
          ..headers['x-amz-date'] = _amzDate(when)
          ..headers['authorization'] = authorization;
        if ((_sessionToken ?? '').isNotEmpty) {
          req.headers['x-amz-security-token'] = _sessionToken!;
        }
        response = await _http.send(req);
      } catch (_) {
        if (_cancelled) throw const S3PagingException('stopped');
        if (attempt + 1 >= maxAttempts) {
          throw const S3PagingException('network error');
        }
        await _pause(retryBase * (1 << attempt));
        continue;
      }
      if (_cancelled) {
        try {
          await response.stream.drain<void>();
        } catch (_) {}
        throw const S3PagingException('stopped');
      }
      final status = response.statusCode;
      if (status == 200) {
        final List<int> bytes;
        try {
          bytes = await _readBounded(response);
        } catch (e) {
          if (e is S3PagingException) rethrow;
          if (_cancelled) throw const S3PagingException('stopped');
          throw const S3PagingException('network error');
        }
        if (_cancelled) throw const S3PagingException('stopped');
        return _parsePage(bytes, listVersion);
      }
      // Read a bounded error body only to get the S3 error code.
      String code = '';
      try {
        final bytes = await _readBounded(response, limit: 64 * 1024);
        final text = utf8.decode(bytes, allowMalformed: true);
        final m = RegExp(r'<Code>([^<]{1,80})</Code>').firstMatch(text);
        if (m != null) code = m.group(1)!;
      } catch (_) {}
      if (status == 429 ||
          status == 500 ||
          status == 502 ||
          status == 503 ||
          status == 504) {
        if (attempt + 1 >= maxAttempts) {
          throw S3PagingException(
            'HTTP $status${code.isEmpty ? '' : ' $code'}',
          );
        }
        final retryAfter = response.headers['retry-after'];
        final secs = int.tryParse(retryAfter ?? '');
        final wait = secs != null && secs >= 0 && secs <= 5
            ? Duration(seconds: secs)
            : retryBase * (1 << attempt);
        await _pause(wait);
        continue;
      }
      // 3xx (redirects are never followed), 401/403, 400 expired token, etc.
      if (status >= 300 && status < 400) {
        throw const S3PagingException('HTTP redirect not followed');
      }
      throw S3PagingException('HTTP $status${code.isEmpty ? '' : ' $code'}');
    }
    throw const S3PagingException('retries exhausted');
  }

  Future<void> _pause(Duration d) async {
    if (_cancelled) throw const S3PagingException('stopped');
    final chunks = d.inMilliseconds <= 50 ? 1 : (d.inMilliseconds / 25).ceil();
    final step = Duration(milliseconds: (d.inMilliseconds / chunks).ceil());
    for (var i = 0; i < chunks; i++) {
      if (_cancelled) throw const S3PagingException('stopped');
      await Future<void>.delayed(step);
    }
    if (_cancelled) throw const S3PagingException('stopped');
  }

  Future<List<int>> _readBounded(
    http.StreamedResponse response, {
    int limit = 8 * 1024 * 1024,
  }) async {
    final out = <int>[];
    await for (final chunk in response.stream) {
      if (_cancelled) throw const S3PagingException('stopped');
      if (out.length + chunk.length > limit) {
        throw const S3PagingException('response too large');
      }
      out.addAll(chunk);
    }
    return out;
  }

  static String _decodeText(String text, bool encoded) {
    if (!encoded) return text;
    try {
      return Uri.decodeQueryComponent(text);
    } catch (_) {
      throw const S3PagingException('bad response encoding');
    }
  }

  static S3Page _parsePage(List<int> bytes, int listVersion) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(utf8.decode(bytes));
    } catch (_) {
      throw const S3PagingException('bad response XML');
    }
    final root = doc.rootElement;
    if (root.name.local != 'ListBucketResult') {
      throw const S3PagingException('unexpected response XML');
    }
    String? textOf(XmlElement e, String name) {
      for (final c in e.childElements) {
        if (c.name.local == name) return c.innerText;
      }
      return null;
    }

    final encoding = textOf(root, 'EncodingType') ?? '';
    final encoded = encoding.toLowerCase() == 'url';
    final entries = <S3PageEntry>[];
    for (final c in root.childElements) {
      if (c.name.local == 'Contents') {
        final keyRaw = textOf(c, 'Key');
        if (keyRaw == null) continue;
        final size = int.tryParse(textOf(c, 'Size') ?? '') ?? 0;
        final mod = DateTime.tryParse(textOf(c, 'LastModified') ?? '');
        entries.add(
          S3PageEntry.object(
            key: _decodeText(keyRaw, encoded),
            size: size,
            lastModified: mod,
          ),
        );
      } else if (c.name.local == 'CommonPrefixes') {
        final pRaw = textOf(c, 'Prefix');
        if (pRaw == null) continue;
        entries.add(S3PageEntry.prefix(_decodeText(pRaw, encoded)));
      }
    }
    final truncated =
        (textOf(root, 'IsTruncated') ?? '').toLowerCase() == 'true';
    var next = textOf(root, 'NextContinuationToken');
    if (next == null && listVersion == 1) {
      final marker = textOf(root, 'NextMarker');
      if (marker != null && marker.isNotEmpty) {
        next = _decodeText(marker, encoded);
      }
    }
    if (truncated && (next == null || next.isEmpty)) {
      if (listVersion != 1) {
        throw const S3PagingException('truncated page without a next token');
      }
      if (entries.isEmpty) {
        throw const S3PagingException('truncated page without a next token');
      }
      String? greatest;
      for (final e in entries) {
        final s = e.isPrefix ? e.prefix! : e.key!;
        if (greatest == null || _compareUtf8Names(s, greatest) > 0) {
          greatest = s;
        }
      }
      next = greatest!;
    }
    return S3Page(entries: entries, nextToken: next, truncated: truncated);
  }
}

/// Runs [work] with a pager for [remote] when it is a plain S3 static-key
/// remote; throws [S3PagingException] when the pager cannot be had. The pager
/// (and its key) is disposed whether [work] finishes or fails.
Future<T> withS3Pager<T>(
  RcloneClient client,
  Remote remote, {
  required String engineFlags,
  required Future<T> Function(S3Pager pager) work,
}) async {
  final pager = await S3Pager.forRemote(
    client,
    remote,
    engineFlags: engineFlags,
  );
  if (pager == null) throw const S3PagingException('pager unavailable');
  try {
    return await work(pager);
  } finally {
    pager.dispose();
  }
}

/// Checks one exact name in [folder] (remote-relative path such as `b/sub`)
/// with a short-lived direct S3 pager. Unsafe names throw
/// [S3UnsupportedNameException]; missing pager or request failure throws
/// [S3PagingException], so callers can fail closed.
Future<S3NameTaken> s3NameTaken({
  required RcloneClient client,
  required Remote remote,
  required String folder,
  required String name,
  required String engineFlags,
}) async {
  final target = s3FolderTarget(folder);
  if (target == null) throw const S3PagingException('no folder to check');
  if (!isSafeS3NamePart(name) || name.contains('/')) {
    throw S3UnsupportedNameException('"$name" cannot be used as a name.');
  }
  return withS3Pager(
    client,
    remote,
    engineFlags: engineFlags,
    work: (pager) => pager.nameTaken(target.bucket, target.prefix, name),
  );
}

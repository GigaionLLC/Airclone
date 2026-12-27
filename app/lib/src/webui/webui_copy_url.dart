import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'webui_param_guards.dart';

/// Makes the HTTP client that fetches a URL for the Web UI.
///
/// [addresses] are the addresses that were checked to be public for [uri].
typedef CopyUrlClientFactory =
    HttpClient Function(Uri uri, List<InternetAddress> addresses);

/// Opens a connection to one of the checked [addresses], never resolving the
/// host again. Exposed so a test can observe the address that is used.
typedef CopyUrlConnect =
    Future<ConnectionTask<Socket>> Function(InternetAddress address, int port);

/// Why a Web UI `operations/copyurl` request must be refused.
class CopyUrlRefusal implements Exception {
  const CopyUrlRefusal(this.message);
  final String message;

  @override
  String toString() => 'CopyUrlRefusal: $message';
}

/// Why a Web UI `operations/copyurl` request could not fetch its link.
class CopyUrlFailure implements Exception {
  const CopyUrlFailure(this.message);
  final String message;

  @override
  String toString() => 'CopyUrlFailure: $message';
}

/// Builds a client that connects only to a checked address and verifies TLS
/// against the URL's host name.
///
/// Proxy settings are ignored on purpose: a proxy would resolve the name and
/// connect on our behalf, outside the address check.
HttpClient copyUrlHttpClient(
  Uri uri,
  List<InternetAddress> addresses, {
  CopyUrlConnect? connect,
}) {
  final client = HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..autoUncompress = false;
  client.connectionFactory = (url, proxyHost, proxyPort) =>
      copyUrlPinnedConnection(url, addresses, connect: connect);
  return client;
}

/// A connection task to a checked address for [url].
Future<ConnectionTask<Socket>> copyUrlPinnedConnection(
  Uri url,
  List<InternetAddress> addresses, {
  CopyUrlConnect? connect,
}) {
  final start = connect ?? Socket.startConnect;
  final port = url.hasPort
      ? url.port
      : url.scheme.toLowerCase() == 'https'
      ? 443
      : 80;
  var cancelled = false;
  Future<Socket> attempt() async {
    Object? lastError;
    for (final address in addresses) {
      if (cancelled) break;
      try {
        final task = await start(address, port);
        if (cancelled) {
          task.cancel();
          break;
        }
        final socket = await task.socket;
        if (url.scheme.toLowerCase() == 'https') {
          return await SecureSocket.secure(socket, host: url.host);
        }
        return socket;
      } catch (e) {
        lastError = e;
      }
    }
    if (lastError is SocketException) throw lastError;
    throw SocketException('Could not connect to ${url.host}.');
  }

  return Future.value(
    ConnectionTask.fromSocket(attempt(), () {
      cancelled = true;
    }),
  );
}

/// One fetched link, served once to the engine from a loopback URL.
///
/// It closes itself, listener, client and its entry among the Web UI's open
/// links, when the body is served completely, when serving fails, when [timeout]
/// passes before a read, or when the Web UI stops it.
class CopyUrlSession {
  CopyUrlSession._(
    this.url,
    this.token,
    this._server,
    this._path,
    this._client,
    this._response,
    this.timeout,
    this._onClosed,
  ) {
    _server.listen(_handleRequest, onError: (_) {});
  }

  /// The one-time loopback URL, with a random path token.
  final String url;

  /// The random path token of [url].
  final String token;

  /// Removes [token] from text that may be shown to a person or a log.
  String redact(String text) => text.replaceAll(token, '<redacted>');
  final Duration timeout;
  final void Function(CopyUrlSession) _onClosed;
  final HttpServer _server;
  final String _path;
  final HttpClient _client;
  final HttpClientResponse _response;
  Timer? _timer;
  bool _served = false;
  bool _closed = false;
  bool _listenerStopped = false;
  Future<void>? _bodyDone;
  Future<void>? _closing;

  void startTimeout() {
    _timer?.cancel();
    _timer = Timer(timeout, () {
      if (!_served) {
        unawaited(close());
      }
    });
  }

  void _notFound(HttpRequest request) {
    request.response.statusCode = HttpStatus.notFound;
    request.response.headers.contentLength = 0;
    unawaited(request.response.close().catchError((_) {}));
  }

  static bool _samePath(String a, String b) {
    final x = utf8.encode(a);
    final y = utf8.encode(b);
    if (x.length != y.length) return false;
    var difference = 0;
    for (var i = 0; i < x.length; i++) {
      difference |= x[i] ^ y[i];
    }
    return difference == 0;
  }

  bool _matchesPath(String rawPath) {
    try {
      return _samePath(Uri.decodeComponent(rawPath), _path);
    } on FormatException {
      return false;
    }
  }

  void _handleRequest(HttpRequest request) {
    if (_closed ||
        _served ||
        request.method != 'GET' ||
        request.uri.query.isNotEmpty ||
        !_matchesPath(request.uri.path)) {
      _notFound(request);
      return;
    }
    _served = true;
    _timer?.cancel();
    final response = request.response;
    response.statusCode = _response.statusCode;
    for (final name in const [
      HttpHeaders.contentTypeHeader,
      HttpHeaders.contentLengthHeader,
      'content-disposition',
      HttpHeaders.lastModifiedHeader,
      HttpHeaders.etagHeader,
      HttpHeaders.contentEncodingHeader,
    ]) {
      final value = _response.headers.value(name);
      if (value != null) response.headers.set(name, value);
    }
    response.headers.set(HttpHeaders.connectionHeader, 'close');
    response.bufferOutput = false;
    _bodyDone = _serveBody(response).whenComplete(() {
      _bodyDone = null;
      unawaited(close());
    });
  }

  Future<void> _serveBody(HttpResponse response) async {
    var complete = false;
    try {
      await response.addStream(_response);
      await response.close();
      complete = true;
    } catch (_) {
      try {
        await response.close();
      } catch (_) {
        // The engine went away.
      }
    } finally {
      unawaited(_stopListening(force: !complete));
    }
  }

  Future<void> _stopListening({required bool force}) async {
    if (_listenerStopped) return;
    _listenerStopped = true;
    try {
      await _server.close(force: force);
    } catch (_) {
      // Already closed.
    }
  }

  /// Stops serving the one-time URL and drops the upstream connection.
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    _timer?.cancel();
    await _stopListening(force: true);
    _client.close(force: true);
    await _bodyDone?.catchError((_) {});
    _onClosed(this);
  }
}

/// Checks every redirect hop, fetches [params]'s URL and returns a one-time
/// loopback URL for the engine to read.
Future<CopyUrlSession> openCopyUrl({
  required Map<String, dynamic> params,
  HostLookup? lookup,
  CopyUrlClientFactory? clientFactory,
  Random? random,
  Duration timeout = const Duration(seconds: 60),
  void Function(CopyUrlSession)? onClosed,
}) async {
  final raw = params['url'];
  if (raw is! String || raw.trim().isEmpty) {
    throw const CopyUrlRefusal('copyurl needs a URL.');
  }
  Uri uri;
  try {
    uri = Uri.parse(raw.trim());
  } on FormatException {
    throw const CopyUrlRefusal('That is not a valid URL.');
  }
  final makeClient = clientFactory ?? copyUrlHttpClient;
  final rand = random ?? Random.secure();
  var redirects = 0;

  while (true) {
    final ({String? problem, List<InternetAddress> addresses}) checked;
    try {
      checked = await resolveCopyUrlTarget(
        uri,
        lookup: lookup,
        timeout: timeout,
      ).timeout(timeout + const Duration(seconds: 1));
    } on TimeoutException {
      throw const CopyUrlFailure('The link timed out.');
    }
    if (checked.problem != null) throw CopyUrlRefusal(checked.problem!);

    final client = makeClient(uri, checked.addresses);
    HttpClientResponse response;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'gzip');
      response = await request.close().timeout(timeout);
    } on TimeoutException {
      client.close(force: true);
      throw const CopyUrlFailure('The link timed out.');
    } catch (_) {
      client.close(force: true);
      throw CopyUrlFailure('Could not reach ${uri.host}.');
    }

    if (const {
      HttpStatus.movedPermanently,
      HttpStatus.found,
      HttpStatus.seeOther,
      HttpStatus.temporaryRedirect,
      HttpStatus.permanentRedirect,
    }.contains(response.statusCode)) {
      final location = response.headers
          .value(HttpHeaders.locationHeader)
          ?.trim();
      client.close(force: true);
      if (location == null || location.isEmpty) {
        throw const CopyUrlFailure('The link redirected to nowhere.');
      }
      if (redirects >= 10) {
        throw const CopyUrlFailure('The link redirected too many times.');
      }
      Uri next;
      try {
        next = uri.resolve(location);
      } on FormatException {
        throw const CopyUrlFailure(
          'The link redirected to an invalid address.',
        );
      }
      final nextScheme = next.scheme.toLowerCase();
      if (nextScheme != 'http' && nextScheme != 'https') {
        throw const CopyUrlRefusal('Only http and https URLs can be fetched.');
      }
      if (uri.scheme.toLowerCase() == 'https' && nextScheme == 'http') {
        throw const CopyUrlRefusal(
          'The Web UI will not fetch a link that redirects from https to http.',
        );
      }
      redirects++;
      uri = next;
      continue;
    }

    final name = _fileNameOf(uri);
    final headerName =
        (params['headerFilename'] == true ||
            params['autoFilenameHeader'] == true) &&
        _contentDispositionName(response) != null;
    if (params['autoFilename'] == true && name == null && !headerName) {
      client.close(force: true);
      throw const CopyUrlFailure(
        "CopyURL failed: file name wasn't found in url",
      );
    }
    final tokenBytes = List<int>.generate(32, (_) => rand.nextInt(256));
    final token = base64Url.encode(tokenBytes).replaceAll('=', '');
    final pathName = name ?? 'download';
    final path = '/$token/${Uri.encodeComponent(pathName)}';
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    } catch (_) {
      client.close(force: true);
      throw const CopyUrlFailure('Could not open the local link reader.');
    }
    server.autoCompress = false;
    final session = CopyUrlSession._(
      'http://127.0.0.1:${server.port}$path',
      token,
      server,
      '/$token/$pathName',
      client,
      response,
      timeout,
      onClosed ?? (_) {},
    );
    session.startTimeout();
    return session;
  }
}

/// The name rclone derives from [uri] with autoFilename, or null when the URL
/// has no usable last path segment.
String? _fileNameOf(Uri uri) {
  String path;
  try {
    path = Uri.decodeComponent(uri.path);
  } on FormatException {
    path = uri.path;
  }
  while (path.isNotEmpty && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  if (path.isEmpty) return null;
  final slash = path.lastIndexOf('/');
  final name = path.substring(slash + 1);
  if (name.isEmpty || name == '.' || name == '..' || name == '/') return null;
  return name;
}

String? _contentDispositionName(HttpClientResponse response) {
  final value = response.headers.value('content-disposition');
  if (value == null) return null;
  final lower = value.toLowerCase();
  return lower.contains('filename=') || lower.contains('filename*=')
      ? value
      : null;
}

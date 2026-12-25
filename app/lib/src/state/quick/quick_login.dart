/// What Quick Connect needs to know to reach a server, and how it is read from an
/// address that was typed or pasted.
library;

import 'package:flutter/foundation.dart';

enum QuickKind {
  sftp('SFTP', 'SSH server', 22),
  ftp('FTP', 'Older servers', 21),
  webdav('WebDAV', 'Nextcloud, web', 443),
  smb('Windows share', 'SMB, NAS', 445),
  s3('S3', 'Keys, buckets', 443);

  const QuickKind(this.title, this.hint, this.port);

  /// Also the name of its kind in rclone.
  String get type => name;
  final String title;
  final String hint;

  /// The usual one.
  final int port;

  bool get hasPort => this != webdav && this != s3;
}

/// How an FTP server is spoken to.
enum FtpPrivacy {
  /// Encrypted when the server can, after a question when it cannot.
  ask,

  /// Encrypted from the first byte (`ftps://`, port 990).
  implicit,
}

@immutable
class QuickLogin {
  const QuickLogin({
    this.kind = QuickKind.sftp,
    this.server = '',
    this.port,
    this.user = '',
    this.password = '',
    this.keyFile = '',
    this.keyText = '',
    this.region = '',
    this.folder = '',
    this.privacy = FtpPrivacy.ask,
  });

  final QuickKind kind;

  /// A name or number; for WebDAV the whole address, for S3 that of the service
  /// (empty for Amazon).
  final String server;

  /// Null for the usual one.
  final int? port;

  /// For S3 the ID of the access key. For a Windows share also `DOMAIN\name`.
  final String user;

  /// For S3 the secret key; with a key file the password of that.
  final String password;

  /// SFTP: the private key, as a file of this computer or as what is in it.
  final String keyFile;
  final String keyText;

  /// S3 only.
  final String region;

  /// What to open. A leading `/` means from the top of the server.
  final String folder;
  final FtpPrivacy privacy;

  bool get usesKey => keyFile.isNotEmpty || keyText.isNotEmpty;

  QuickLogin copyWith({
    QuickKind? kind,
    String? server,
    int? Function()? port,
    String? user,
    String? password,
    String? keyFile,
    String? keyText,
    String? region,
    String? folder,
    FtpPrivacy? privacy,
  }) => QuickLogin(
    kind: kind ?? this.kind,
    server: server ?? this.server,
    port: port == null ? this.port : port(),
    user: user ?? this.user,
    password: password ?? this.password,
    keyFile: keyFile ?? this.keyFile,
    keyText: keyText ?? this.keyText,
    region: region ?? this.region,
    folder: folder ?? this.folder,
    privacy: privacy ?? this.privacy,
  );

  /// Without anything secret, to be offered again.
  QuickLogin get address => copyWith(password: '', keyText: '');

  /// The server alone, for names and messages.
  String get host {
    if (server.isEmpty) return kind == QuickKind.s3 ? 'Amazon S3' : '';
    final uri = Uri.tryParse(webAddress);
    return kind.hasPort || uri == null || uri.host.isEmpty
        ? bareHost(server)
        : uri.host;
  }

  /// [server] with `https://` where nothing else was said.
  String get webAddress =>
      server.contains('://') || server.isEmpty ? server : 'https://$server';

  /// Everything on the way can be read by others.
  bool get isOpenWeb =>
      !kind.hasPort && webAddress.toLowerCase().startsWith('http://');

  /// What it is called in lists: `anna@files.example.com`. rclone allows few signs
  /// in a name, so others become a dot.
  String get label {
    final name = kind == QuickKind.s3 || user.isEmpty
        ? host
        : '${user.split(RegExp(r'[\\/]')).last}@$host';
    final clean = name
        .replaceAll(RegExp(r'[^\p{L}\p{N}_.+@ -]', unicode: true), '.')
        .replaceAll(RegExp(r'\.{2,}'), '.')
        .replaceAll(RegExp(r'^[ .-]+|[ .-]+$'), '');
    return clean.isEmpty ? kind.title : clean;
  }

  /// What is still missing; null when it can be tried.
  String? get missing {
    if (server.trim().isEmpty && kind != QuickKind.s3) {
      return 'Type the server.';
    }
    if ([
      server,
      user,
      password,
      region,
      keyFile,
      folder,
    ].any((v) => v.contains(RegExp(r'[\x00-\x1f]')))) {
      return 'There is a character in it that cannot be used.';
    }
    if (kind.hasPort && server.contains(RegExp(r'[\s/\\@]')) ||
        !kind.hasPort &&
            server.isNotEmpty &&
            (Uri.tryParse(webAddress)?.host ?? '').isEmpty) {
      return 'This is not the name of a server.';
    }
    if (port != null && (port! < 1 || port! > 65535)) {
      return 'A port is a number from 1 to 65535.';
    }
    if (kind == QuickKind.sftp && user.isEmpty) return 'Type your user name.';
    if (kind == QuickKind.s3 && (user.isEmpty || password.isEmpty)) {
      return 'Type both parts of the key.';
    }
    return null;
  }

  /// The settings of rclone for it, without passwords that rclone wants obscured:
  /// those are in [secrets]. The names are fixed here, so nothing typed can become
  /// another setting.
  Map<String, String> get settings {
    final web = webAddress;
    final parts = user.split('\\');
    return switch (kind) {
      QuickKind.sftp => {
        'host': _bracketed(server),
        'port': '${port ?? kind.port}',
        'user': user,
        if (keyFile.isNotEmpty) 'key_file': keyFile,
        // One line, as rclone wants it.
        if (keyFile.isEmpty && keyText.isNotEmpty)
          'key_pem': keyText.trim().replaceAll(RegExp(r'\r?\n'), r'\n'),
      },
      QuickKind.ftp => {
        'host': _bracketed(server),
        'port': '${port ?? (privacy == FtpPrivacy.implicit ? 990 : 21)}',
        'user': user.isEmpty ? 'anonymous' : user,
      },
      QuickKind.webdav => {
        'url': web,
        'vendor': web.contains('/remote.php/') ? 'nextcloud' : 'other',
        if (user.isNotEmpty) 'user': user,
      },
      QuickKind.smb => {
        'host': _bracketed(server),
        'port': '${port ?? kind.port}',
        'user': user.isEmpty ? 'guest' : parts.last,
        if (parts.length > 1) 'domain': parts.first,
      },
      QuickKind.s3 => {
        'provider': _s3Service(web),
        'access_key_id': user,
        'secret_access_key': password,
        if (server.isNotEmpty) 'endpoint': web,
        if (region.isNotEmpty) 'region': region,
      },
    };
  }

  /// To be obscured first.
  Map<String, String> get secrets => switch (kind) {
    QuickKind.sftp when usesKey => {
      if (password.isNotEmpty) 'key_file_pass': password,
    },
    // An anonymous one is asked for something as well.
    QuickKind.ftp => {'pass': password.isEmpty ? 'anonymous' : password},
    QuickKind.s3 => const {},
    _ => {if (password.isNotEmpty) 'pass': password},
  };
}

/// rclone wants a number such as `::1` in brackets.
String _bracketed(String host) =>
    host.contains(':') && !host.startsWith('[') ? '[$host]' : host;

/// Without the brackets of a number such as `[::1]`.
String bareHost(String host) => host.startsWith('[') && host.endsWith(']')
    ? host.substring(1, host.length - 1)
    : host;

String _s3Service(String endpoint) {
  final host = Uri.tryParse(endpoint)?.host ?? '';
  for (final (end, name) in const [
    ('amazonaws.com', 'AWS'),
    ('r2.cloudflarestorage.com', 'Cloudflare'),
    ('wasabisys.com', 'Wasabi'),
    ('digitaloceanspaces.com', 'DigitalOcean'),
  ]) {
    if (host == end || host.endsWith('.$end')) return name;
  }
  return endpoint.isEmpty ? 'AWS' : 'Other';
}

const _schemes = {
  'sftp': QuickKind.sftp,
  'ssh': QuickKind.sftp,
  'ftp': QuickKind.ftp,
  'ftps': QuickKind.ftp,
  'ftpes': QuickKind.ftp,
  'ftpe': QuickKind.ftp,
  'http': QuickKind.webdav,
  'https': QuickKind.webdav,
  'dav': QuickKind.webdav,
  'davs': QuickKind.webdav,
  'webdav': QuickKind.webdav,
  'webdavs': QuickKind.webdav,
  'smb': QuickKind.smb,
  'cifs': QuickKind.smb,
  's3': QuickKind.s3,
};

/// Splits a whole address into its parts, or null when [typed] is only the name of
/// a server, or something else. Only these parts are taken over: a query such as
/// `?command=…` is not.
QuickLogin? readQuickAddress(String typed) {
  final text = typed.trim();
  // \\server\share, as Windows writes it.
  if (text.startsWith(r'\\')) {
    final parts = text.substring(2).split(RegExp(r'[\\/]+'));
    if (parts.first.isEmpty || parts.first == '?' || parts.first == '.') {
      return null;
    }
    return QuickLogin(
      kind: QuickKind.smb,
      server: parts.first,
      folder: parts.skip(1).where((p) => p.isNotEmpty).join('/'),
    );
  }
  final m = RegExp(
    r'^([a-zA-Z][a-zA-Z0-9+.-]*)://([^/?#]*)([^?#]*)',
  ).firstMatch(text);
  final kind = _schemes[m?[1]?.toLowerCase()];
  if (m == null || kind == null) return _loginAndHost(text);
  final scheme = m[1]!.toLowerCase();
  final (user, password, server, port) = _authority(m[2]!);
  if (kind != QuickKind.s3 && server.isEmpty) return null;
  final path = _decoded(m[3]!);
  final folder = path.replaceAll(RegExp(r'/+$'), '');
  final base = QuickLogin(kind: kind, user: user, password: password);
  switch (kind) {
    case QuickKind.webdav:
      final open = scheme == 'http' || scheme == 'dav' || scheme == 'webdav';
      return base.copyWith(
        server:
            '${open ? 'http' : 'https'}://$server${port == null ? '' : ':$port'}${m[3]}',
      );
    case QuickKind.s3:
      return base.copyWith(folder: '$server$folder');
    case QuickKind.sftp:
    case QuickKind.ftp:
    case QuickKind.smb:
      return base.copyWith(
        server: server,
        port: () => port == kind.port ? null : port,
        folder: kind == QuickKind.smb && folder.startsWith('/')
            ? folder.substring(1)
            : folder,
        privacy: scheme == 'ftps' || kind == QuickKind.ftp && port == 990
            ? FtpPrivacy.implicit
            : FtpPrivacy.ask,
      );
  }
}

/// `anna@files.example.com:2222`, as in a terminal. Null without one of the two
/// parts around the name: then there is nothing to split.
QuickLogin? _loginAndHost(String text) {
  if (text.contains(RegExp(r'[\s/\\]'))) return null;
  final (user, password, server, port) = _authority(text);
  if (server.isEmpty || user.isEmpty && port == null) return null;
  final kind = switch (port) {
    21 || 990 => QuickKind.ftp,
    445 => QuickKind.smb,
    _ => QuickKind.sftp,
  };
  return QuickLogin(
    kind: kind,
    user: user,
    password: password,
    server: server,
    port: port == kind.port ? null : port,
    privacy: port == 990 ? FtpPrivacy.implicit : FtpPrivacy.ask,
  );
}

(String, String, String, int?) _authority(String text) {
  final at = text.lastIndexOf('@');
  var login = at < 0 ? '' : text.substring(0, at);
  // WinSCP writes a fingerprint after a semicolon.
  login = login.split(';').first;
  final colon = login.indexOf(':');
  final host = text.substring(at + 1);
  final m = RegExp(r'^(\[[^\]]*\]|[^:]*)(?::(\d{1,5}))?$').firstMatch(host);
  return (
    _decoded(colon < 0 ? login : login.substring(0, colon)),
    colon < 0 ? '' : _decoded(login.substring(colon + 1)),
    // More than one colon and no brackets: a number of the new kind (IPv6).
    m?[1] ?? (host.contains('::') ? host : ''),
    int.tryParse(m?[2] ?? ''),
  );
}

/// As it stands when it is not encoded properly.
String _decoded(String text) {
  try {
    return Uri.decodeComponent(text);
  } catch (_) {
    return text;
  }
}

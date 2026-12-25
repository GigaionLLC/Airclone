part of 'server_list.dart';

const _winScpSessions = r'Sessions\';

/// The sections of an INI file, with everything as it is written.
Map<String, Map<String, String>> _sections(String text) {
  final out = <String, Map<String, String>>{};
  Map<String, String>? now;
  for (final line in const LineSplitter().convert(text)) {
    if (line.startsWith('[') && line.trimRight().endsWith(']')) {
      final l = line.trimRight();
      now = out[l.substring(1, l.length - 1)] = {};
    } else if (line.indexOf('=') case final at when at > 0) {
      now?[line.substring(0, at).trim()] = line.substring(at + 1).trim();
    }
  }
  return out;
}

/// The values of a session that are read, for whoever gets them from the registry.
const winScpTexts = [
  'HostName',
  'UserName',
  'Password',
  'PasswordPlain',
  'PublicKeyFile',
  'RemoteDirectory',
  'S3DefaultRegion',
];
const winScpNumbers = ['PortNumber', 'FSProtocol', 'Ftps', 'IsWorkspace'];

/// The [sessions] of WinSCP by their written names, as they are in its file or in
/// the registry.
ServerList readWinScp(Map<String, Map<String, String>> sessions) =>
    _named(_winScp(sessions));

ServerList _winScp(Map<String, Map<String, String>> sessions) {
  final out = _Collected();
  for (final e in sessions.entries) {
    final path = _unescaped(e.key);
    // The template for new ones, and the tabs that were open at the end.
    if (path == 'Default Settings' || e.value['IsWorkspace'] == '1') continue;
    final names = path.split('/').where((n) => n.isNotEmpty).toList();
    if (names.isEmpty) continue;
    final name = names.removeLast();
    out.add(name, _winScpServer(name, _folderOf(names), e.value));
  }
  return out.as('WinSCP');
}

_Read _winScpServer(String name, String folder, Map<String, String> v) {
  String text(String key) => _unescaped(v[key] ?? '');
  int number(String key, int otherwise) =>
      int.tryParse(v[key] ?? '') ?? otherwise;

  final fullHost = text('HostName');
  final savedUser = text('UserName');
  var host = fullHost, user = savedUser;
  if (user.isEmpty && host.contains('@')) {
    final at = host.lastIndexOf('@');
    user = host.substring(0, at);
    host = host.substring(at + 1);
  }
  final ftps = number('Ftps', 0);
  final kind = switch (number('FSProtocol', 1)) {
    0 || 1 || 2 => QuickKind.sftp,
    5 => QuickKind.ftp,
    6 => QuickKind.webdav,
    7 => QuickKind.s3,
    _ => null,
  };
  if (kind == null) return _skip('Airclone cannot take over this kind.');
  final keyFile = kind == QuickKind.sftp ? text('PublicKeyFile') : '';
  final saved = v['Password'] ?? '';
  final password = v.containsKey('PasswordPlain')
      ? text('PasswordPlain')
      : saved.isEmpty
      ? ''
      : _winScpPassword(saved, '$savedUser$fullHost');
  final port = number('PortNumber', 22);
  return _take(
    name,
    QuickLogin(
      kind: kind,
      server: switch (kind) {
        QuickKind.webdav => _webAddress(
          host,
          port == 22 ? null : port,
          ftps == 0,
          text('RemoteDirectory'),
        ),
        QuickKind.s3 => _s3Address(host),
        _ => host,
      },
      port: kind.hasPort ? port : null,
      user: user,
      password: password ?? '',
      keyFile: keyFile,
      region: text('S3DefaultRegion'),
      privacy: ftps == 1 ? FtpPrivacy.implicit : FtpPrivacy.ask,
    ),
    folder: folder,
    encrypted: ftps > 1 ? true : null,
    note: password == null
        ? _locked
        : password.isEmpty && keyFile.isEmpty && user != 'anonymous'
        ? _noPassword
        : '',
  );
}

/// WinSCP hides a password only from a glance. Null when a master password
/// protects it, and empty when it does not belong to [key], the user and server.
String? _winScpPassword(String hex, String key) {
  if (hex.length.isOdd || !RegExp(r'^[0-9A-Fa-f]+$').hasMatch(hex)) return '';
  final bytes = [
    for (var i = 0; i < hex.length; i += 2)
      ~(int.parse(hex.substring(i, i + 2), radix: 16) ^ 0xA3) & 0xFF,
  ];
  var at = 0;
  int? next() => at < bytes.length ? bytes[at++] : null;

  var length = next();
  final bound = length == 0xFF;
  if (bound) {
    final version = next();
    if (version == 1) return null;
    length = next();
    if (version == 2) {
      final low = next();
      if (length == null || low == null) return '';
      length = length * 256 + low;
    } else if (version != 0) {
      return '';
    }
  }
  final shift = next();
  if (length == null || shift == null) return '';
  at += shift;
  if (at + length > bytes.length) return '';
  final plain = bytes.sublist(at, at + length);
  final String text;
  try {
    text = utf8.decode(plain);
  } on FormatException {
    return '';
  }
  if (!bound) return text;
  return text.startsWith(key) ? text.substring(key.length) : '';
}

/// `My%20server`, and with a mark in front for letters beyond English ones.
String _unescaped(String written) {
  final bytes = <int>[];
  for (var i = 0; i < written.length; i++) {
    final code = written.codeUnitAt(i);
    if (code == 0x25 && i + 2 < written.length) {
      final value = int.tryParse(written.substring(i + 1, i + 3), radix: 16);
      if (value != null) {
        bytes.add(value);
        i += 2;
        continue;
      }
    }
    if (code > 0xFF) return written;
    bytes.add(code);
  }
  return _decoded(bytes);
}

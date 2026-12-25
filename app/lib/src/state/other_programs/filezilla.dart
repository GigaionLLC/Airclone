part of 'server_list.dart';

/// `sitemanager.xml`, and what `File > Export` writes, also of FileZilla Pro.
ServerList _readFileZilla(XmlElement root) {
  final out = _Collected();
  void walk(XmlElement from, List<String> folders) {
    for (final e in from.childElements) {
      switch (e.name.local) {
        case 'Server':
          final name = _child(e, 'Name') ?? _child(e, 'Host') ?? 'Server';
          out.add(name, _fileZillaServer(name, e, _folderOf(folders)));
        // Deeper than anybody sorts.
        case 'Folder' when folders.length < 40:
          walk(e, [...folders, _ownText(e)]);
      }
    }
  }

  for (final e in root.childElements) {
    if (e.name.local == 'Servers') walk(e, const []);
  }
  return out.as('FileZilla');
}

_Read _fileZillaServer(String name, XmlElement e, String folder) {
  final protocol = int.tryParse(_child(e, 'Protocol') ?? '0') ?? -1;
  final (kind, open) = switch (protocol) {
    0 || 3 || 4 || 6 => (QuickKind.ftp, false),
    1 => (QuickKind.sftp, false),
    7 || 24 => (QuickKind.s3, false),
    9 => (QuickKind.webdav, false),
    19 => (QuickKind.webdav, true),
    17 => (null, false),
    14 || 15 || 16 || 18 => (null, true),
    _ => (null, null),
  };
  if (open == null) return _skip('Airclone cannot take over this kind.');
  if (kind == null && open) {
    return _skip('It needs a new sign-in. Use Add a remote.');
  }
  final pass = e.getElement('Pass');
  final password = switch (pass?.getAttribute('encoding')) {
    _ when pass == null => '',
    'base64' => _base64(pass.innerText),
    'crypt' => null,
    _ => pass.innerText,
  };
  final logon = int.tryParse(_child(e, 'Logontype') ?? '') ?? 0;
  final keyFile = logon == 5 ? _child(e, 'Keyfile') ?? '' : '';
  final user = logon == 0 ? '' : _child(e, 'User') ?? '';
  final note = password == null
      ? _locked
      : password.isEmpty && logon != 0 && logon != 5
      ? _noPassword
      : '';
  if (kind == null) {
    return _checked(
      FoundServer(
        name: name,
        folder: folder,
        type: 'b2',
        settings: {
          if (user.isNotEmpty) 'account': user,
          if ((password ?? '').isNotEmpty) 'key': password!,
        },
        note: note,
      ),
    );
  }
  final host = _child(e, 'Host') ?? '';
  final port = int.tryParse(_child(e, 'Port') ?? '');
  return _take(
    name,
    QuickLogin(
      kind: kind,
      server: switch (kind) {
        QuickKind.webdav => _webAddress(
          host,
          port,
          open,
          _fileZillaPath(_child(e, 'RemoteDir') ?? ''),
        ),
        QuickKind.s3 => _s3Address(host),
        _ => host,
      },
      port: port == 0 || !kind.hasPort ? null : port,
      user: user,
      password: password ?? '',
      keyFile: keyFile,
      privacy: protocol == 3 ? FtpPrivacy.implicit : FtpPrivacy.ask,
    ),
    folder: folder,
    encrypted: switch (protocol) {
      4 => true,
      6 => false,
      _ => null,
    },
    note: note,
  );
}

/// `1 0 5 Music 4 Jazz` is `/Music/Jazz`: a kind, the length of what stands in front
/// (with that, when there is one), and then each folder after its length.
String _fileZillaPath(String saved) {
  final parts = <String>[];
  var rest = saved;
  int? number() {
    final m = RegExp(r'^ ?(\d{1,6})(?= |$)').firstMatch(rest);
    if (m == null) return null;
    rest = rest.substring(m.end);
    return int.parse(m[1]!);
  }

  String? piece(int length) {
    if (rest.length < length + 1) return null;
    final p = rest.substring(1, length + 1);
    rest = rest.substring(length + 1);
    return p;
  }

  if (number() == null) return '';
  final prefix = number();
  if (prefix == null || prefix > 0 && piece(prefix) == null) return '';
  while (rest.isNotEmpty) {
    final length = number();
    final part = length == null ? null : piece(length);
    if (part == null) return '';
    parts.add(part);
  }
  return parts.isEmpty ? '' : '/${parts.join('/')}';
}

String? _child(XmlElement e, String name) {
  final text = e.getElement(name)?.innerText.trim();
  return text == null || text.isEmpty ? null : text;
}

/// The name of a folder stands beside what is in it.
String _ownText(XmlElement e) => [
  for (final n in e.children)
    if (n is XmlText || n is XmlCDATA) n.value ?? '',
].join().trim();

String? _base64(String text) {
  try {
    return utf8.decode(base64.decode(text.trim()));
  } on FormatException {
    return '';
  }
}

String _webAddress(String host, int? port, bool open, String path) {
  if (host.isEmpty) return '';
  final m = RegExp(r'^(https?)://', caseSensitive: false).firstMatch(host);
  final rest = m == null ? host : host.substring(m.end);
  final slash = rest.indexOf('/');
  final name = slash < 0 ? rest : rest.substring(0, slash);
  final own = slash < 0 ? '' : rest.substring(slash);
  final usual = port == null || port == 0 || port == (open ? 80 : 443);
  final at = own.length > 1 ? own : Uri(path: path).path;
  return '${open ? 'http' : 'https'}://$name'
      '${usual || name.contains(RegExp(r':\d+$')) ? '' : ':$port'}$at';
}

/// Empty for Amazon itself, which rclone finds without an address.
String _s3Address(String host) => host == 's3.amazonaws.com' ? '' : host;

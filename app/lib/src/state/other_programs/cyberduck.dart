part of 'server_list.dart';

/// A bookmark (`.duck`). Cyberduck keeps the passwords in the vault of the system,
/// so there is never one in it.
ServerList? _readCyberduck(XmlElement root) {
  final dict = root.getElement('dict');
  if (dict == null) return null;
  final v = <String, String>{};
  final labels = <String>[];
  String? key;
  for (final e in dict.childElements) {
    if (e.name.local == 'key') {
      key = e.innerText;
      continue;
    }
    if (key == null) continue;
    if (e.name.local == 'string') v[key] = e.innerText.trim();
    if (key == 'Labels' && e.name.local == 'array') {
      labels.addAll([for (final s in e.childElements) s.innerText.trim()]);
    }
    key = null;
  }
  final protocol = v['Protocol'];
  if (protocol == null) return null;
  final host = v['Hostname'] ?? '';
  final name = switch (v['Nickname'] ?? '') {
    '' => host.isEmpty ? protocol : host,
    final n => n,
  };
  return (_Collected()..add(
        name,
        _cyberduckServer(name, protocol, host, _folderOf(labels.take(1)), v),
      ))
      .as('Cyberduck');
}

_Read _cyberduckServer(
  String name,
  String protocol,
  String host,
  String folder,
  Map<String, String> v,
) {
  final kind = switch (protocol) {
    'sftp' => QuickKind.sftp,
    'ftp' || 'ftps' => QuickKind.ftp,
    'dav' || 'davs' || 'nextcloud' || 'owncloud' => QuickKind.webdav,
    'smb' => QuickKind.smb,
    's3' => QuickKind.s3,
    _ => null,
  };
  if (kind == null) {
    return _skip('It needs a new sign-in. Use Add a remote.');
  }
  final user = v['Username'] ?? '';
  final port = int.tryParse(v['Port'] ?? '');
  var path = v['Path'] ?? '';
  if (path.isNotEmpty && !path.startsWith('/')) path = '/$path';
  if (protocol == 'nextcloud' && !path.contains('/remote.php/')) {
    path = '/remote.php/dav/files/$user$path';
  }
  final keyFile = kind == QuickKind.sftp ? v['Private Key File'] ?? '' : '';
  return _take(
    name,
    QuickLogin(
      kind: kind,
      server: switch (kind) {
        QuickKind.webdav => _webAddress(host, port, protocol == 'dav', path),
        QuickKind.s3 => _s3Address(host),
        _ => host,
      },
      port: kind.hasPort ? port : null,
      user: user,
      keyFile: keyFile,
    ),
    folder: folder,
    encrypted: protocol == 'ftps' ? true : null,
    note: keyFile.isNotEmpty || user == 'anonymous' ? '' : _noPassword,
  );
}

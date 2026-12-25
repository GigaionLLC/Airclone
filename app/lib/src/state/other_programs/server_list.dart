/// The servers that somebody saved in FileZilla, WinSCP or Cyberduck, read from
/// the files of those programs.
///
/// A file can come from anybody. So only the parts named here are taken over, and
/// each becomes a setting with a fixed name: nothing in a file can become another
/// setting of rclone. Nothing is written to those files.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import '../cloud_folders.dart';
import '../quick/quick_login.dart';

part 'cyberduck.dart';
part 'filezilla.dart';
part 'winscp.dart';

/// One server, ready to become a cloud.
@immutable
class FoundServer {
  const FoundServer({
    required this.name,
    required this.type,
    required this.settings,
    this.folder = '',
    this.secrets = const {},
    this.askEncryption,
    this.note = '',
  });

  final String name;

  /// As in `cloud_folders.dart`; empty for none.
  final String folder;

  /// The kind in rclone, and its settings.
  final String type;
  final Map<String, String> settings;

  /// Settings that rclone wants obscured first.
  final Map<String, String> secrets;

  /// An FTP server that is to be asked whether it can encrypt.
  final ({String host, int port})? askEncryption;

  /// What the user has to know or do. Empty when all is there.
  final String note;
}

typedef SkippedServer = ({String name, String why});

@immutable
class ServerList {
  const ServerList(this.program, this.servers, this.skipped);

  final String program;
  final List<FoundServer> servers;
  final List<SkippedServer> skipped;
}

/// Larger than any real list, small enough not to stop the app.
const _largestFile = 8 * 1024 * 1024;
const _mostServers = 2000;

/// The servers in the files, or null when they are not all of these programs.
/// Several files are the bookmarks of Cyberduck, which has one for each.
ServerList? readServerLists(Iterable<List<int>> files) {
  final all = <ServerList>[];
  for (final bytes in files) {
    final list = _readOne(bytes);
    if (list == null) return null;
    all.add(list);
  }
  if (all.isEmpty) return null;
  return _named(
    ServerList(
      all.first.program,
      [for (final l in all) ...l.servers],
      [for (final l in all) ...l.skipped],
    ),
  );
}

ServerList? _readOne(List<int> bytes) {
  if (bytes.isEmpty || bytes.length > _largestFile) return null;
  final text = _decoded(bytes).trimLeft();
  if (text.startsWith('<')) {
    final XmlElement root;
    try {
      root = XmlDocument.parse(text).rootElement;
    } on XmlException {
      return null;
    }
    return switch (root.name.local) {
      'FileZilla3' => _readFileZilla(root),
      'plist' => _readCyberduck(root),
      _ => null,
    };
  }
  final sections = _sections(text);
  return sections.keys.any((s) => s.startsWith(_winScpSessions))
      ? _winScp({
          for (final e in sections.entries)
            if (e.key.startsWith(_winScpSessions))
              e.key.substring(_winScpSessions.length): e.value,
        })
      : null;
}

String _decoded(List<int> bytes) {
  final body =
      bytes.length > 2 &&
          bytes[0] == 0xEF &&
          bytes[1] == 0xBB &&
          bytes[2] == 0xBF
      ? bytes.sublist(3)
      : bytes;
  try {
    return utf8.decode(body);
  } on FormatException {
    return latin1.decode(body);
  }
}

// ---- What the programs have in common ----

const _noPassword =
    'The password is not in there. Type it in the settings of this cloud.';
const _locked =
    'The password is protected by a master password. Type it in the settings of '
    'this cloud.';
const _puttyKey =
    'Its key is a PuTTY file (.ppk), which rclone cannot use. Save the key as '
    'OpenSSH and choose it in the settings of this cloud.';

/// Either a server, or why there is none.
typedef _Read = ({FoundServer? server, String why});

_Read _skip(String why) => (server: null, why: why);

/// [login] as a cloud called [name].
_Read _take(
  String name,
  QuickLogin login, {
  String folder = '',
  bool? encrypted,
  String note = '',
}) {
  final putty = login.keyFile.toLowerCase().endsWith('.ppk');
  final l = putty ? login.copyWith(keyFile: '') : login;
  final server = l.server.trim();
  final web = Uri.tryParse(l.webAddress);
  final s3 = l.kind == QuickKind.s3;
  if (server.isEmpty && !s3) return _skip('There is no server in it.');
  if (l.kind.hasPort
      ? server.contains(RegExp(r'[\s/\\@]'))
      : !s3 && (web == null || web.host.isEmpty)) {
    return _skip('Its address cannot be read.');
  }
  if (l.port case final port? when port < 1 || port > 65535) {
    return _skip('Its port cannot be right.');
  }
  final ftp = l.kind == QuickKind.ftp;
  final settings = {
    for (final e in l.settings.entries)
      if (e.value.isNotEmpty) e.key: e.value,
    if (ftp && l.privacy == FtpPrivacy.implicit) 'tls': 'true',
    if (ftp && l.privacy != FtpPrivacy.implicit && (encrypted ?? false))
      'explicit_tls': 'true',
  };
  return _checked(
    FoundServer(
      name: name,
      folder: folder,
      type: l.kind.type,
      settings: settings,
      secrets: l.kind == QuickKind.ftp && l.password.isEmpty && l.user != ''
          ? const {}
          : l.secrets,
      askEncryption:
          ftp && l.privacy != FtpPrivacy.implicit && encrypted == null
          ? (host: server, port: l.port ?? 21)
          : null,
      note: putty ? _puttyKey : note,
    ),
  );
}

/// A line break in a value would begin a new line in the file of rclone.
_Read _checked(FoundServer s) =>
    [
      ...s.settings.values,
      ...s.secrets.values,
    ].any((v) => v.contains(RegExp(r'[\x00-\x1f\x7f]')))
    ? _skip('There is a character in it that cannot be used.')
    : (server: s, why: '');

class _Collected {
  final servers = <FoundServer>[];
  final skipped = <SkippedServer>[];

  void add(String name, _Read read) {
    if (servers.length + skipped.length >= _mostServers) return;
    if (read.server case final s?) {
      servers.add(s);
    } else {
      skipped.add((name: name, why: read.why));
    }
  }

  ServerList as(String program) => ServerList(program, servers, skipped);
}

/// A folder out of the names above a server. A `/` in one is no other folder.
String _folderOf(Iterable<String> names) =>
    cloudFolderFrom([for (final n in names) n.replaceAll('/', '-')].join('/'));

/// Names that rclone takes, each only once: two servers can have the same one in
/// different folders.
ServerList _named(ServerList list) {
  final taken = <String>{};
  return ServerList(list.program, [
    for (final s in list.servers)
      () {
        final clean = s.name
            .replaceAll(RegExp(r'[^\p{L}\p{N}_.+@ -]', unicode: true), '.')
            .replaceAll(RegExp(r'\.{2,}'), '.')
            .replaceAll(RegExp(r'^[ .-]+|[ .-]+$'), '');
        final base = clean.isEmpty ? 'Server' : clean;
        var name = base;
        for (var i = 2; !taken.add(name.toLowerCase()); i++) {
          name = '$base $i';
        }
        return FoundServer(
          name: name,
          folder: s.folder,
          type: s.type,
          settings: s.settings,
          secrets: s.secrets,
          askEncryption: s.askEncryption,
          note: s.note,
        );
      }(),
  ], list.skipped);
}

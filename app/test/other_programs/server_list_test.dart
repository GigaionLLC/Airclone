import 'dart:convert';

import 'package:airclone/src/state/other_programs/server_list.dart';
import 'package:flutter_test/flutter_test.dart';

ServerList read(String text) => readServerLists([utf8.encode(text)])!;

String fileZilla(String servers) =>
    '<?xml version="1.0" encoding="UTF-8"?>\n<FileZilla3 version="3.69" '
    'platform="windows"><Servers>$servers</Servers></FileZilla3>';

String server(String inside) => '<Server>$inside</Server>';

String duck(Map<String, String> v, {List<String> labels = const []}) =>
    '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC '
    '"-//Apple//DTD PLIST 1.0//EN" '
    '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">'
    '<dict>${v.entries.map((e) => '<key>${e.key}</key><string>${e.value}</string>').join()}'
    '${labels.isEmpty ? '' : '<key>Labels</key><array>${labels.map((l) => '<string>$l</string>').join()}</array>'}'
    '</dict></plist>';

/// As WinSCP writes one, with [shift] bytes of filling in front.
String hidden(String text, {int version = 0, int shift = 3}) {
  final body = utf8.encode(text);
  final bytes = [
    0xFF,
    version,
    if (version == 2) body.length >> 8,
    body.length & 0xFF,
    shift,
    for (var i = 0; i < shift; i++) 0x41 + i,
    ...body,
    0x55,
  ];
  return [
    for (final b in bytes)
      ((~b & 0xFF) ^ 0xA3).toRadixString(16).padLeft(2, '0').toUpperCase(),
  ].join();
}

void main() {
  group('FileZilla', () {
    test('a server in folders, with its password', () {
      final list = read(
        fileZilla(
          '<Folder expanded="1">Work<Folder expanded="0">Clients/2026'
          '${server('<Host>files.example.com</Host><Port>2222</Port>'
          '<Protocol>1</Protocol><User>anna</User>'
          '<Pass encoding="base64">${base64.encode(utf8.encode('pä ss'))}</Pass>'
          '<Logontype>1</Logontype><Name>Files &amp; more</Name>'
          '<RemoteDir>1 0 4 home 4 anna</RemoteDir>')}</Folder></Folder>',
        ),
      );
      final s = list.servers.single;
      expect(list.program, 'FileZilla');
      expect(s.name, 'Files . more');
      expect(s.folder, 'Work/Clients-2026');
      expect(s.type, 'sftp');
      expect(s.settings, {
        'host': 'files.example.com',
        'port': '2222',
        'user': 'anna',
      });
      expect(s.secrets, {'pass': 'pä ss'});
      expect(s.note, '');
      expect(s.askEncryption, isNull);
    });

    test('how each FTP kind is protected', () {
      FoundServer ftp(int protocol) => read(
        fileZilla(
          server(
            '<Host>ftp.example.com</Host><Port>0</Port>'
            '<Protocol>$protocol</Protocol><User>bo</User><Pass>x</Pass>'
            '<Logontype>1</Logontype>',
          ),
        ),
      ).servers.single;
      expect(ftp(0).askEncryption, (host: 'ftp.example.com', port: 21));
      expect(ftp(0).settings, isNot(contains('explicit_tls')));
      expect(ftp(4).settings['explicit_tls'], 'true');
      expect(ftp(4).askEncryption, isNull);
      expect(ftp(3).settings, containsPair('tls', 'true'));
      expect(ftp(3).settings['port'], '990');
      expect(ftp(6).settings.keys, isNot(contains(contains('tls'))));
      expect(ftp(6).askEncryption, isNull);
    });

    test('a password that cannot be read is said, and the rest is there', () {
      final list = read(
        fileZilla(
          server(
                '<Host>a.example.com</Host><Protocol>1</Protocol>'
                '<User>anna</User><Pass encoding="crypt" pubkey="k">zzz</Pass>'
                '<Logontype>1</Logontype>',
              ) +
              server(
                '<Host>b.example.com</Host><Protocol>1</Protocol>'
                '<User>anna</User><Logontype>2</Logontype>',
              ),
        ),
      );
      expect(list.servers[0].note, contains('master password'));
      expect(list.servers[0].secrets, isEmpty);
      expect(list.servers[1].note, contains('not in there'));
    });

    test('a key file, but not one of PuTTY', () {
      FoundServer key(String file) => read(
        fileZilla(
          server(
            '<Host>a.example.com</Host><Protocol>1</Protocol>'
            '<User>anna</User><Keyfile>$file</Keyfile><Logontype>5</Logontype>',
          ),
        ),
      ).servers.single;
      expect(key('/keys/id').settings['key_file'], '/keys/id');
      expect(key('/keys/id').note, '');
      expect(key(r'C:\keys\id.PPK').settings, isNot(contains('key_file')));
      expect(key(r'C:\keys\id.PPK').note, contains('PuTTY'));
    });

    test('the kinds of the Pro version', () {
      final list = read(
        fileZilla(
          [
            for (final p in [7, 9, 17, 14, 10])
              server(
                '<Host>${p == 7 ? 's3.amazonaws.com' : 'h.example.com'}</Host>'
                '<Port>443</Port><Protocol>$p</Protocol><User>id</User>'
                '<Pass encoding="base64">${base64.encode(utf8.encode('key'))}'
                '</Pass><Logontype>1</Logontype><Name>k$p</Name>'
                '<RemoteDir>1 0 3 dav 5 a b c</RemoteDir>',
              ),
          ].join(),
        ),
      );
      expect(
        {for (final s in list.servers) s.name: s.type},
        {'k7': 's3', 'k9': 'webdav', 'k17': 'b2'},
      );
      expect(list.servers[0].settings, {
        'provider': 'AWS',
        'access_key_id': 'id',
        'secret_access_key': 'key',
      });
      expect(
        list.servers[1].settings['url'],
        'https://h.example.com/dav/a%20b%20c',
      );
      expect(list.servers[2].settings, {'account': 'id', 'key': 'key'});
      expect(list.skipped.map((s) => s.name), ['k14', 'k10']);
    });
  });

  group('WinSCP', () {
    test('a session in a folder, with its password', () {
      final list = read(
        '\uFEFF[Configuration]\nVersion=6\n'
        '[Sessions\\Default%20Settings]\nHostName=no\n'
        '[Sessions\\My%20work/%EF%BB%BFB%C3%BCro]\n'
        'HostName=files.example.com\nPortNumber=2222\nUserName=anna\n'
        'FSProtocol=2\nPassword=${hidden('annafiles.example.comse cret')}\n'
        '[Sessions\\tabs]\nIsWorkspace=1\nHostName=x\n',
      );
      final s = list.servers.single;
      expect(list.program, 'WinSCP');
      expect(s.folder, 'My work');
      expect(s.name, contains('ro'));
      expect(s.settings['port'], '2222');
      expect(s.secrets, {'pass': 'se cret'});
      expect(s.note, '');
    });

    test('a name with other letters', () {
      final list = readWinScp({
        '%EF%BB%BFB%C3%BCro': {'HostName': 'a.example.com', 'UserName': 'bo'},
      });
      expect(list.servers.single.name, 'Büro');
      expect(list.servers.single.note, contains('not in there'));
    });

    test('long, foreign and protected passwords', () {
      FoundServer s(String password) => readWinScp({
        'a': {
          'HostName': 'h.example.com',
          'UserName': 'bo',
          'Password': password,
        },
      }).servers.single;
      final long = 'x' * 400;
      expect(s(hidden('boh.example.com$long', version: 2)).secrets, {
        'pass': long,
      });
      expect(s(hidden('someone elsepw')).secrets, isEmpty);
      expect(
        s(hidden('boh.example.compw', version: 1)).note,
        contains('master'),
      );
      for (final broken in ['F', 'zz', 'A3', 'A35C', '00']) {
        expect(s(broken).secrets, isEmpty, reason: broken);
      }
    });

    test('a password that WinSCP itself wrote', () {
      // From the public tests of another reader of these files.
      final list = readWinScp({
        'username@server.feralhosting.com': {
          'HostName': 'server.feralhosting.com',
          'UserName': 'username',
          'Password':
              'A35C7659654B2AB83C292F392E323D31392F392E2A392E723A392E3D3034332F'
              '2835323B723F33312F383A2F383A3B2F3B3B3B',
        },
      });
      expect(list.servers.single.secrets, {'pass': 'sdfsdfgsggg'});
    });

    test('user in the address, web servers, storage', () {
      final list = readWinScp({
        'a': {'HostName': 'anna@h.example.com', 'PublicKeyFile': '%2Fk%2Fid'},
        'b': {
          'HostName': 'h.example.com',
          'FSProtocol': '6',
          'Ftps': '1',
          'PortNumber': '8443',
          'RemoteDirectory': '/dav',
        },
        'c': {
          'HostName': 's3.amazonaws.com',
          'FSProtocol': '7',
          'UserName': 'id',
          'PasswordPlain': 'sec',
          'S3DefaultRegion': 'eu-west-1',
        },
        'd': {'HostName': 'h.example.com', 'FSProtocol': '5', 'Ftps': '3'},
      });
      final [a, b, c, d] = list.servers;
      expect(a.settings, containsPair('user', 'anna'));
      expect(a.settings, containsPair('key_file', '/k/id'));
      expect(b.settings['url'], 'https://h.example.com:8443/dav');
      expect(c.settings, containsPair('region', 'eu-west-1'));
      expect(d.settings, containsPair('explicit_tls', 'true'));
    });
  });

  group('Cyberduck', () {
    test('several bookmarks at once', () {
      final list = readServerLists([
        for (final m in [
          duck(
            {
              'Protocol': 'sftp',
              'Hostname': 'h.example.com',
              'Port': '22',
              'Username': 'anna',
              'Nickname': 'Home',
            },
            labels: ['Family', 'Old'],
          ),
          duck({
            'Protocol': 'davs',
            'Hostname': 'w.example.com',
            'Port': '443',
            'Username': 'anna',
            'Path': 'files/anna',
            'Nickname': 'Home',
          }),
          duck({'Protocol': 'googledrive', 'Hostname': 'g'}),
        ])
          utf8.encode(m),
      ])!;
      expect(list.servers.map((s) => s.name), ['Home', 'Home 2']);
      expect(list.servers[0].folder, 'Family');
      expect(
        list.servers[1].settings['url'],
        'https://w.example.com/files/anna',
      );
      expect(list.skipped.single.why, contains('sign-in'));
    });
  });

  group('a file from somebody else', () {
    test('cannot bring other settings or lines', () {
      final list = read(
        fileZilla(
          server(
                '<Host>h.example.com</Host><Protocol>1</Protocol>'
                '<User>a&#10;ssh = calc</User><Logontype>1</Logontype>',
              ) +
              server('<Host>h.example.com -o x</Host><Protocol>1</Protocol>') +
              server(
                '<Host>h.example.com</Host><Protocol>1</Protocol>'
                '<Port>99999</Port>',
              ) +
              server('<Protocol>1</Protocol>') +
              server(
                '<Host>h.example.com</Host><Protocol>1</Protocol><ssh>calc</ssh>'
                '<Parameter Name="ssh">calc</Parameter><User>bo</User>',
              ),
        ),
      );
      expect(list.skipped, hasLength(4));
      expect(list.servers.single.settings.keys.toSet(), {'host', 'port'});
    });

    test('is refused when it is something else, or broken', () {
      for (final text in [
        '',
        '<html/>',
        '<FileZilla3><Servers>',
        '[remote]\ntype = sftp\n',
        '{"a": 1}',
        '<plist><dict><key>A</key><string>b</string></dict></plist>',
        '<!DOCTYPE x [<!ENTITY a SYSTEM "file:///etc/passwd">]><x>&a;</x>',
      ]) {
        expect(readServerLists([utf8.encode(text)]), isNull, reason: text);
      }
      expect(
        readServerLists([
          utf8.encode(fileZilla('')),
          utf8.encode('[remote]\ntype = sftp\n'),
        ]),
        isNull,
      );
    });

    test('does not stop the app with very deep folders', () {
      final list = read(
        fileZilla('${'<Folder>a' * 3000}${'</Folder>' * 3000}'),
      );
      expect(list.servers, isEmpty);
    });
  });
}

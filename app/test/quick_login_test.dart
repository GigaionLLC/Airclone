import 'package:airclone/src/state/quick/quick_login.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('an address', () {
    test('of an SFTP server fills in every part', () {
      final l = readQuickAddress('sftp://anna@files.example.com:2222/photos')!;
      expect(l.kind, QuickKind.sftp);
      expect(
        (l.user, l.server, l.port, l.folder),
        ('anna', 'files.example.com', 2222, '/photos'),
      );
      expect(l.password, isEmpty);
    });

    test('with a password in it keeps signs that are encoded', () {
      final l = readQuickAddress('ftp://anna%40home:p%3Aa%2Fs@example.com/')!;
      expect(
        (l.kind, l.user, l.password),
        (QuickKind.ftp, 'anna@home', 'p:a/s'),
      );
      expect((l.port, l.folder), (null, ''));
    });

    test('with an @ in the password splits at the last one', () {
      final l = readQuickAddress('sftp://anna:p@ss@example.com')!;
      expect((l.user, l.password, l.server), ('anna', 'p@ss', 'example.com'));
    });

    test('says how FTP is encrypted', () {
      expect(
        readQuickAddress('ftps://a.example')!.privacy,
        FtpPrivacy.implicit,
      );
      expect(readQuickAddress('ftpes://a.example')!.privacy, FtpPrivacy.ask);
      expect(
        readQuickAddress('ftp://a.example:990')!.privacy,
        FtpPrivacy.implicit,
      );
    });

    test('of a web server is WebDAV, and stays whole without its login', () {
      final l = readQuickAddress(
        'https://anna:pw@cloud.example.com:8443/remote.php/dav/files/anna/',
      )!;
      expect(l.kind, QuickKind.webdav);
      expect(
        l.server,
        'https://cloud.example.com:8443/remote.php/dav/files/anna/',
      );
      expect((l.user, l.password), ('anna', 'pw'));
      expect(l.settings['vendor'], 'nextcloud');
      expect(
        readQuickAddress('dav://a.example/x')!.server,
        'http://a.example/x',
      );
    });

    test('of a share, as Windows and as others write it', () {
      final w = readQuickAddress(r'\\nas\photos\2026')!;
      expect(
        (w.kind, w.server, w.folder),
        (QuickKind.smb, 'nas', 'photos/2026'),
      );
      final u = readQuickAddress('smb://anna@nas.local/photos/')!;
      expect((u.user, u.server, u.folder), ('anna', 'nas.local', 'photos'));
      expect(readQuickAddress(r'\\?\C:\x'), isNull);
    });

    test('of a bucket', () {
      final l = readQuickAddress('s3://holiday-pictures/2026/')!;
      expect(
        (l.kind, l.server, l.folder),
        (QuickKind.s3, '', 'holiday-pictures/2026'),
      );
    });

    test('of the new kind of numbers', () {
      final l = readQuickAddress('sftp://anna@[2001:db8::1]:2222/')!;
      expect((l.server, l.port), ('[2001:db8::1]', 2222));
      final bare = const QuickLogin(server: '2001:db8::1', user: 'a');
      expect(bare.missing, isNull);
      expect(bare.settings['host'], '[2001:db8::1]');
    });

    test('as in a terminal', () {
      final l = readQuickAddress('anna@files.example.com')!;
      expect(
        (l.kind, l.user, l.server),
        (QuickKind.sftp, 'anna', 'files.example.com'),
      );
      expect(readQuickAddress('ftp.example.com:21')!.kind, QuickKind.ftp);
      expect(readQuickAddress('files.example.com'), isNull);
      expect(readQuickAddress('C:/Users/anna'), isNull);
      expect(readQuickAddress(''), isNull);
    });

    test('cannot bring settings along', () {
      final l = readQuickAddress(
        "sftp://anna@example.com/x?ssh=calc.exe&key_command=calc",
      )!;
      expect(l.folder, '/x');
      expect(l.settings.keys, {'host', 'port', 'user'});
      final odd = readQuickAddress("sftp://a,ssh=calc@example.com")!;
      expect(odd.settings['user'], 'a,ssh=calc');
    });
  });

  group('what is missing', () {
    test('is said before anything is tried', () {
      expect(const QuickLogin().missing, contains('server'));
      expect(const QuickLogin(server: 'a.example').missing, contains('user'));
      expect(
        const QuickLogin(server: 'a.example', user: 'a', port: 0).missing,
        contains('port'),
      );
      expect(
        const QuickLogin(server: 'a b', user: 'a').missing,
        contains('not the name'),
      );
      expect(
        const QuickLogin(server: 'a.example', user: 'a\nssh = x').missing,
        contains('character'),
      );
      expect(
        const QuickLogin(kind: QuickKind.s3, user: 'ID').missing,
        contains('key'),
      );
      // Anonymous.
      expect(
        const QuickLogin(kind: QuickKind.ftp, server: 'a.example').missing,
        isNull,
      );
    });
  });

  test('a name for the lists', () {
    expect(
      const QuickLogin(server: 'files.example.com', user: 'anna').label,
      'anna@files.example.com',
    );
    expect(
      const QuickLogin(
        kind: QuickKind.smb,
        server: 'nas',
        user: r'HOME\anna',
      ).label,
      'anna@nas',
    );
    expect(
      const QuickLogin(server: '[2001:db8::1]', user: 'a:b').label,
      'a.b@2001.db8.1',
    );
    expect(const QuickLogin(kind: QuickKind.s3, user: 'ID').label, 'Amazon S3');
  });

  test('a share with a domain, a guest, and the services with keys', () {
    final s = const QuickLogin(
      kind: QuickKind.smb,
      server: 'nas',
      user: r'HOME\anna',
    ).settings;
    expect((s['domain'], s['user']), ('HOME', 'anna'));
    expect(
      const QuickLogin(kind: QuickKind.smb, server: 'nas').settings['user'],
      'guest',
    );
    String at(String server) => QuickLogin(
      kind: QuickKind.s3,
      server: server,
      user: 'i',
      password: 'k',
    ).settings['provider']!;
    expect(at(''), 'AWS');
    expect(at('s3.wasabisys.com'), 'Wasabi');
    expect(at('abc.r2.cloudflarestorage.com'), 'Cloudflare');
    expect(at('minio.example.com:9000'), 'Other');
    expect(at('evilwasabisys.com'), 'Other');
  });

  test('to be offered again it has nothing secret', () {
    const l = QuickLogin(
      server: 'a',
      user: 'u',
      password: 'pw',
      keyText: 'KEY',
      keyFile: '/k',
    );
    expect(l.address.password, isEmpty);
    expect(l.address.keyText, isEmpty);
    expect(l.address.keyFile, '/k');
  });
}

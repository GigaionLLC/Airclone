import 'dart:io';

import 'package:airclone/src/state/os_integration.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('revealCommand argv (pure, no process launched)', () {
    test('macOS uses open -R with the path as a separate element', () {
      final c = revealCommand(TargetPlatform.macOS, '/Users/me/a b.txt');
      expect(c.exe, 'open');
      expect(c.args, ['-R', '/Users/me/a b.txt']);
    });

    test(
      'Linux uses dbus-send FileManager1.ShowItems with a file:// array',
      () {
        final c = revealCommand(TargetPlatform.linux, '/home/me/a b.txt');
        expect(c.exe, 'dbus-send');
        expect(c.args, contains('org.freedesktop.FileManager1.ShowItems'));
        // URI is percent-encoded and wrapped in a dbus array literal.
        expect(c.args, contains('array:string:file:///home/me/a%20b.txt'));
        expect(c.args.last, 'string:'); // empty startup-id
      },
    );

    test('Linux sends a path with commas as one address', () {
      // dbus-send splits "array:string:a,b" at the comma, and Uri.file leaves
      // one as it is.
      const path = '/home/me/Doe, Jane/a,b.pdf';
      final c = revealCommand(TargetPlatform.linux, path);
      final array = c.args.singleWhere((a) => a.startsWith('array:string:'));
      final sent = array.substring('array:string:'.length).split(',');
      expect(sent, ['file:///home/me/Doe%2C%20Jane/a%2Cb.pdf']);
      expect(Uri.parse(sent.single).toFilePath(windows: false), path);
    });
  });

  test('revealFallbackCommand opens the parent DIRECTORY, not the file', () {
    final c = revealFallbackCommand('/home/me/sub/a.txt');
    expect(c.exe, 'xdg-open');
    expect(c.args, ['/home/me/sub']);
  });

  group('OsIntegration.revealInFileManager (injected runner)', () {
    test('invokes the exact per-OS command and reports success', () async {
      final calls = <(String, List<String>)>[];
      final os = OsIntegration(
        platform: TargetPlatform.macOS,
        runner: (e, a) async {
          calls.add((e, a));
          return ProcessResult(0, 0, '', '');
        },
      );
      final ok = await os.revealInFileManager('/Users/me/a.txt');
      expect(ok, isTrue);
      expect(calls.single.$1, 'open');
      expect(calls.single.$2, ['-R', File('/Users/me/a.txt').absolute.path]);
    });

    test('Windows asks the shell, with backslashes and no command', () async {
      final asked = <String>[];
      for (final answer in [true, false]) {
        final os = OsIntegration(
          platform: TargetPlatform.windows,
          runner: (e, a) async => fail('started $e'),
          explorer: (path) async {
            asked.add(path);
            return answer;
          },
        );
        // rclone's local fs gives forward slashes.
        expect(await os.revealInFileManager('C:/My Docs/a, b=1.txt'), answer);
      }
      expect(asked, everyElement(endsWith(r'My Docs\a, b=1.txt')));
      expect(asked, everyElement(isNot(contains('/'))));
    }, testOn: 'windows');

    test('Windows says no when there is no such file', () async {
      expect(
        await OsIntegration(
          platform: TargetPlatform.windows,
        ).revealInFileManager(r'C:\no such folder 7c1\a, b.txt'),
        isFalse,
      );
    }, testOn: 'windows');

    test('Linux falls back to xdg-open when dbus-send fails', () async {
      final calls = <String>[];
      final os = OsIntegration(
        platform: TargetPlatform.linux,
        runner: (e, a) async {
          calls.add(e);
          // dbus-send "fails" (no FileManager1 service) → non-zero.
          return ProcessResult(0, e == 'dbus-send' ? 1 : 0, '', '');
        },
      );
      final ok = await os.revealInFileManager('/home/me/a.txt');
      expect(ok, isTrue);
      expect(calls, ['dbus-send', 'xdg-open']);
    });

    test('failure when the runner throws and there is no fallback', () async {
      final os = OsIntegration(
        platform: TargetPlatform.macOS,
        runner: (e, a) async => throw ProcessException(e, a),
      );
      expect(await os.revealInFileManager('/a/b.txt'), isFalse);
      final shell = OsIntegration(
        platform: TargetPlatform.windows,
        explorer: (_) async => throw ArgumentError('no shell'),
      );
      expect(await shell.revealInFileManager('/a/b.txt'), isFalse);
    });
  });

  group('OsIntegration.openWithDefaultApp', () {
    test('returns false for a missing file without launching', () async {
      var launched = false;
      final os = OsIntegration(
        launch: (u) async {
          launched = true;
          return true;
        },
      );
      final ok = await os.openWithDefaultApp(
        '/definitely/missing/${DateTime(2020).microsecondsSinceEpoch}.txt',
      );
      expect(ok, isFalse);
      expect(launched, isFalse);
    });

    test('on Linux it knows when there is no application', () async {
      final tmp = File('${Directory.systemTemp.path}/airclone_open_none.txt')
        ..writeAsStringSync('x');
      addTearDown(tmp.deleteSync);
      for (final (runner, opened, launches)
          in [
                (
                  (_, _) async => ProcessResult(0, 2, '', 'no application'),
                  false,
                  0,
                ),
                ((_, _) async => ProcessResult(0, 0, '', ''), true, 0),
                // No such command.
                ((e, a) async => throw ProcessException(e, a), true, 1),
              ]
              as List<(ProcessRunner, bool, int)>) {
        var launched = 0;
        final os = OsIntegration(
          platform: TargetPlatform.linux,
          runner: runner,
          launch: (_) async {
            launched++;
            return true;
          },
        );
        expect(await os.openWithDefaultApp(tmp.path), opened);
        expect(launched, launches);
      }
    });

    test('launches a file:// URI for an existing file', () async {
      final tmp = File('${Directory.systemTemp.path}/airclone_open_test.txt')
        ..writeAsStringSync('x');
      addTearDown(() => tmp.existsSync() ? tmp.deleteSync() : null);
      Uri? launchedWith;
      final os = OsIntegration(
        launch: (u) async {
          launchedWith = u;
          return true;
        },
      );
      final ok = await os.openWithDefaultApp(tmp.path);
      expect(ok, isTrue);
      expect(launchedWith?.scheme, 'file');
      // Same path → identical Uri.file (avoids separator-normalization skew).
      expect(launchedWith, Uri.file(tmp.absolute.path));
    });
  });

  test('copyToClipboard sends the path over the platform channel', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (m) async {
          calls.add(m);
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await OsIntegration().copyToClipboard(r'C:\a\b.txt');
    final call = calls.firstWhere((c) => c.method == 'Clipboard.setData');
    expect((call.arguments as Map)['text'], r'C:\a\b.txt');
  });
}

/// Which terminal is opened, how, and that nothing in the name of a folder can
/// become a command.
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone/src/native/terminal_system_io.dart';
import 'package:airclone/src/state/open_external.dart';
import 'package:airclone/src/state/open_terminal.dart';
import 'package:airclone_rc/airclone_rc.dart' show MountInfo;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_terminal.dart';

/// Names that mean something to a shell, to Windows Terminal, or to a program
/// that reads its arguments.
const _hostile = [
  'two words',
  ' space first',
  "it's",
  'a & calc',
  'a;b',
  '; new-tab calc',
  r'$HOME',
  r'$(calc)',
  '`calc`',
  '%TEMP%',
  '^x',
  '(a)[b]{c}',
  '-d',
  '--help',
  '-e calc',
  '~',
  '#1 100%25',
  '@file',
  '日本語 ﷽',
  'e\u0301\u202Etxt.exe',
];

/// What only a disk of macOS or Linux takes.
const _hostilePosix = [
  ..._hostile,
  'say "hi"',
  'a|b>c<d',
  'line\nbreak',
  r'back\slash',
  'a:b*?',
  'ends with a dot.',
  'ends with a space ',
];

const _wt = r'C:\Users\me\AppData\Local\Microsoft\WindowsApps\wt.exe';
const _powerShell =
    r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe';
const _cmd = r'C:\Windows\System32\cmd.exe';
const _windowsEnv = {'LocalAppData': r'C:\Users\me\AppData\Local'};

FakeTerminalSystem _windows({
  Set<String> programs = const {_powerShell, _cmd},
  Set<String> aliases = const {_wt},
  Set<String> broken = const {},
  Set<String> missing = const {},
  Map<String, String> environment = _windowsEnv,
}) => FakeTerminalSystem(
  programs: programs,
  aliases: aliases,
  broken: broken,
  missing: missing,
  environment: environment,
);

FakeTerminalSystem _linux(
  Set<String> programs, {
  String desktop = '',
  Map<String, String> answers = const {},
  Map<String, String> texts = const {},
  Map<String, String> links = const {},
  Set<String> broken = const {},
  bool flatpak = false,
}) => FakeTerminalSystem(
  os: TargetPlatform.linux,
  programs: programs,
  answers: answers,
  texts: texts,
  links: links,
  broken: broken,
  inFlatpak: flatpak,
  environment: {'XDG_CURRENT_DESKTOP': desktop, 'HOME': '/home/me'},
);

Future<TerminalLaunch> _open(
  FakeTerminalSystem system,
  String fs, [
  String path = '',
]) async {
  await openTerminalIn(system, fs, path);
  return system.started.single;
}

Matcher _fails(Pattern message) => throwsA(
  isA<TerminalFailed>().having((e) => e.message, 'message', contains(message)),
);

void main() {
  group('Windows', () {
    test(
      'Windows Terminal, then PowerShell, then the Command Prompt',
      () async {
        final all = _windows();
        final first = await _open(all, 'C:/', 'Films');
        expect(first.exe, _wt);
        expect(first.args, ['-d', '.']);
        expect(first.folder, r'C:\Films');

        final noStore = _windows(aliases: {});
        expect((await _open(noStore, 'C:/', 'Films')).exe, _powerShell);

        final broken = _windows(broken: {_wt, _powerShell});
        expect((await _open(broken, 'C:/', 'Films')).exe, _cmd);
        expect(broken.tried, [_wt, _powerShell, _cmd]);
      },
    );

    test('a name is the working folder and nothing else', () async {
      for (final name in _hostile) {
        for (final aliases in [
          {_wt},
          <String>{},
        ]) {
          final got = await _open(_windows(aliases: aliases), 'C:/', name);
          expect(got.folder, 'C:\\$name');
          expect(got.args, aliases.isEmpty ? isEmpty : ['-d', '.']);
          expect('${got.exe} ${got.environment}', isNot(contains(name)));
          // What the starter makes of it.
          expect(
            windowsCommandLine(got.exe, got.args),
            aliases.isNotEmpty
                ? '"$_wt" -d .'
                : name.contains(RegExp(r'[\[\]]'))
                ? '"$_cmd"'
                : '"$_powerShell"',
          );
        }
      }
    });

    test('nothing is looked for in the folder or without a path', () async {
      final s = _windows(programs: {}, aliases: {});
      await expectLater(
        openTerminalIn(s, 'D:/', 'trap'),
        _fails('No terminal was found'),
      );
      expect(s.looked, [_wt, _powerShell, _cmd]);
      // A variable that is no full path is not used.
      final odd = _windows(environment: {'LOCALAPPDATA': '.'});
      expect((await _open(odd, 'C:/', 'a')).exe, _powerShell);
      expect(odd.looked, isNot(contains(contains('wt.exe'))));
    });

    test('a drive, and a folder of the network', () async {
      expect((await _open(_windows(), 'C:/')).folder, r'C:\');
      final share = _windows(broken: {_wt, _powerShell});
      await expectLater(
        openTerminalIn(share, '//server/share', 'a b'),
        _fails('could not be started'),
      );
      // The Command Prompt would open the Windows folder instead.
      expect(share.tried, [_wt, _powerShell]);
      expect(
        (await _open(_windows(), r'\\server\share', 'a')).folder,
        r'\\server\share\a',
      );
    });

    // Seen on Windows Server 2025: Windows PowerShell 5.1 takes its first folder
    // for a pattern and begins in its own folder instead.
    test('no PowerShell in a folder with brackets in its path', () async {
      for (final name in ['(a)[b]', 'a]b', '[x]/in it']) {
        expect((await _open(_windows(), 'C:/', name)).exe, _wt);
        final noStore = _windows(aliases: {});
        expect((await _open(noStore, 'C:/', name)).exe, _cmd);
        final share = _windows(aliases: {});
        await expectLater(
          openTerminalIn(share, '//server/share', name),
          _fails('PowerShell cannot begin'),
        );
        expect(share.tried, isEmpty);
      }
    });

    test('says no to what would be another folder', () async {
      for (final name in ['dot.', 'space ', 'in/dot./it']) {
        await expectLater(
          openTerminalIn(_windows(), 'C:/', name),
          _fails('a dot or a space at the end'),
        );
      }
      await expectLater(
        openTerminalIn(_windows(), 'C:/', List.filled(30, 'a' * 9).join('/')),
        _fails('too long'),
      );
      for (final name in ['..', 'a/../b', 'a//b', 'a\x00b']) {
        await expectLater(
          openTerminalIn(_windows(), 'C:/', name),
          _fails('no usable name'),
        );
      }
      await expectLater(
        openTerminalIn(_windows(missing: {r'C:\gone'}), 'C:/', 'gone'),
        _fails('not there any more'),
      );
    });

    test('the command line takes fixed arguments only', () {
      expect(windowsCommandLine(_wt, ['-d', '.']), '"$_wt" -d .');
      for (final bad in ['a b', 'a"b', 'a;b', r'C:\x', '%x%', '']) {
        expect(() => windowsCommandLine(_wt, [bad]), throwsArgumentError);
      }
      expect(() => windowsCommandLine('a"b', []), throwsArgumentError);
    });

    test('the environment is sorted and closed', () {
      expect(
        windowsEnvironmentBlock({'b': '2', 'A': '1', 'C': 'é=;"'}),
        'A=1\x00b=2\x00C=é=;"\x00\x00',
      );
      expect(windowsEnvironmentBlock({}), '\x00');
    });
  });

  group('macOS', () {
    FakeTerminalSystem mac({String? chosen, Set<String> broken = const {}}) =>
        FakeTerminalSystem(
          os: TargetPlatform.macOS,
          macDefault: chosen,
          broken: broken,
        );

    test('Terminal, or what the user has made the default', () async {
      final plain = await _open(mac(), '/Users/me/', 'Films');
      expect(plain.exe, '/usr/bin/open');
      expect(plain.args, ['-b', 'com.apple.Terminal', '.']);
      expect(plain.folder, '/Users/me/Films');
      // `open` ends at once, and its exit code says whether it worked.
      expect(plain.waits, isTrue);

      final own = await _open(mac(chosen: 'com.example.term'), '/', 'a');
      expect(own.args, ['-b', 'com.example.term', '.']);
      final gone = await _open(
        mac(chosen: 'com.example.term', broken: {'com.example.term'}),
        '/',
        'a',
      );
      expect(gone.args, contains('com.apple.Terminal'));
      // Not something that `open` could take for an option.
      final odd = await _open(mac(chosen: '-a'), '/', 'a');
      expect(odd.args, contains('com.apple.Terminal'));
    });

    test('a name is the working folder and nothing else', () async {
      for (final name in _hostilePosix) {
        final got = await _open(mac(), '/Users/me', name);
        expect(got.folder, '/Users/me/$name');
        expect(got.args, ['-b', 'com.apple.Terminal', '.']);
      }
    });
  });

  group('Linux', () {
    test('a name is the working folder and nothing else', () async {
      for (final terminal in linuxTerminalArgs.keys) {
        for (final name in _hostilePosix) {
          final got = await _open(
            _linux({'/usr/bin/$terminal'}),
            '/home/me',
            name,
          );
          expect(got.exe, '/usr/bin/$terminal');
          expect(got.args, linuxTerminalArgs[terminal]);
          expect(got.folder, '/home/me/$name');
          expect(got.waits, isFalse);
        }
      }
    });

    test('xdg-terminal-exec names the terminal, or is it', () async {
      const xte = '/usr/bin/xdg-terminal-exec';
      final named = _linux(
        {xte, '/usr/bin/ptyxis', '/usr/bin/kgx'},
        texts: {xte: '#!/bin/sh\n --print-id)'},
        answers: {'$xte --print-id': 'org.gnome.Ptyxis.desktop:new-window\n'},
      );
      final got = await _open(named, '/home/me');
      expect(got.exe, '/usr/bin/ptyxis');
      expect(got.args, ['--new-window', '--working-directory=.']);

      // Not one we know, or not where programs of the system are.
      for (final id in ['some.other.Term.desktop', 'org.kde.konsole.desktop']) {
        final other = _linux(
          {xte},
          texts: {xte: '--print-id'},
          answers: {'$xte --print-id': id},
        );
        final own = await _open(other, '/home/me');
        expect(own.exe, xte);
        expect(own.args, isEmpty);
      }

      // An early one would run "--print-id" as a command.
      final early = _linux({xte}, texts: {xte: '#!/bin/sh'});
      expect((await _open(early, '/home/me')).exe, xte);
      expect(early.asked, isEmpty);
    });

    test('the one of Pantheon is told to open a window of its own', () async {
      const exe = '/usr/bin/io.elementary.terminal';
      const xte = '/usr/bin/xdg-terminal-exec';
      for (final s in [
        _linux({exe, '/usr/bin/xterm'}, desktop: 'Pantheon'),
        _linux(
          {exe, xte},
          desktop: 'Pantheon',
          texts: {xte: '--print-id'},
          answers: {'$xte --print-id': 'io.elementary.terminal.desktop'},
        ),
      ]) {
        final got = await _open(s, '/home/me', 'a b');
        expect(got.exe, exe);
        expect(got.args, ['--new-window', '--new-tab']);
        expect(got.folder, '/home/me/a b');
      }
    });

    test('then the setting of the desktop', () async {
      const all = {
        '/usr/bin/gsettings',
        '/usr/bin/gnome-terminal',
        '/usr/bin/konsole',
        '/usr/bin/tilix',
        '/usr/bin/xterm',
      };
      const ask =
          '/usr/bin/gsettings get '
          'org.gnome.desktop.default-applications.terminal exec';
      Future<String> gnome(String said) async => (await _open(
        _linux(all, desktop: 'ubuntu:GNOME', answers: {ask: said}),
        '/home/me',
      )).exe;
      expect(await gnome("'tilix'\n"), '/usr/bin/tilix');
      expect(await gnome("'/usr/bin/tilix'\n"), '/usr/bin/tilix');
      // More than a name is not taken apart, and not run.
      for (final odd in [
        "'tilix -e calc'",
        "'/tmp/tilix'",
        "'./tilix'",
        "'sh'",
        "''",
      ]) {
        expect(await gnome(odd), '/usr/bin/gnome-terminal', reason: odd);
      }

      Future<String> kde(String file) async => (await _open(
        _linux(
          all,
          desktop: 'KDE',
          texts: {'/home/me/.config/kdeglobals': file},
        ),
        '/home/me',
      )).exe;
      expect(
        await kde('[General]\nTerminalApplication=tilix\n'),
        '/usr/bin/tilix',
      );
      expect(
        await kde('[Other]\nTerminalApplication=tilix\n'),
        '/usr/bin/konsole',
      );

      final xfce = await _open(
        _linux({'/usr/bin/exo-open', '/usr/bin/xterm'}, desktop: 'XFCE'),
        '/home/me',
      );
      expect(xfce.exe, '/usr/bin/exo-open');
      expect(xfce.args, ['--launch', 'TerminalEmulator']);
    });

    test('then the one of Debian, of the desktop, and any other', () async {
      const all = {
        '/usr/bin/x-terminal-emulator',
        '/usr/bin/konsole',
        '/usr/bin/qterminal',
        '/usr/bin/xterm',
      };
      Future<String> exe(String desktop, String? link) async => (await _open(
        _linux(
          all,
          desktop: desktop,
          links: {'/usr/bin/x-terminal-emulator': ?link},
        ),
        '/home/me',
      )).exe;
      expect(await exe('LXQt', '/usr/bin/konsole.wrapper'), '/usr/bin/konsole');
      expect(await exe('LXQt', '/opt/odd'), '/usr/bin/qterminal');
      expect(await exe('', null), '/usr/bin/konsole');

      final next = _linux(all, broken: {'/usr/bin/konsole'});
      expect((await _open(next, '/home/me')).exe, '/usr/bin/qterminal');
      await expectLater(
        openTerminalIn(_linux({}), '/home/me', ''),
        _fails('No terminal was found'),
      );
    });

    test('programs come from folders of the system only', () async {
      final s = _linux({});
      await expectLater(openTerminalIn(s, '/home/me', ''), _fails('found'));
      final folders = {
        for (final p in s.looked) p.substring(0, p.lastIndexOf('/')),
      };
      expect(folders, {
        '/usr/local/bin',
        '/usr/bin',
        '/bin',
        '/run/current-system/sw/bin',
        '/snap/bin',
      });
    });

    test('a Flatpak starts the terminal of the computer', () async {
      final got = await _open(
        _linux({'/run/host/usr/bin/kgx'}, flatpak: true),
        '/home/me',
        r'-e $(calc)',
      );
      expect(got.exe, '/usr/bin/flatpak-spawn');
      expect(got.args, ['--host', '/usr/bin/kgx']);
      expect(got.folder, r'/home/me/-e $(calc)');

      for (final own in ['/', '/tmp', '/app/x', '/etc', '/usr/share', '/run']) {
        await expectLater(
          openTerminalIn(
            _linux({'/run/host/usr/bin/kgx'}, flatpak: true),
            own,
            '',
          ),
          _fails('belongs to the Flatpak'),
          reason: own,
        );
      }
      for (final shared in ['/run/media/me/stick', '/var/home/me', '/mnt']) {
        final s = _linux({'/run/host/usr/bin/kgx'}, flatpak: true);
        expect((await _open(s, shared)).folder, shared);
      }
    });

    test('a sandbox that may not start it says so', () {
      String? why({
        bool flatpak = false,
        bool host = false,
        bool snap = false,
      }) => terminalBlockedReason(
        flatpak: flatpak,
        hostCommands: host,
        snap: snap,
      );
      expect(why(), isNull);
      expect(why(flatpak: true, host: true), isNull);
      expect(why(flatpak: true), contains('flatpak override --user'));
      expect(why(snap: true), contains('Snap'));
    });
  });

  group('the environment', () {
    test('no secret of the engine is handed on', () {
      for (final os in [
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      ]) {
        final env = terminalEnvironment({
          'RCLONE_CONFIG_PASS': 'x',
          'rclone_rc_pass': 'x',
          'RCLONE_RC_USER': 'x',
          'RCLONE_CONFIG_WORK_TOKEN': 'x',
          'RCLONE_PASSWORD_COMMAND': 'x',
          'AIRCLONE_WEBUI_PASSWORD': 'x',
          'AIRCLONE_WEBUI_USER': 'x',
          'RCLONE_CONFIG': 'the path',
          'HOME': 'home',
          'PWD': 'x',
          'GIO_LAUNCHED_DESKTOP_FILE_PID': 'x',
        }, os: os);
        expect(env, {'RCLONE_CONFIG': 'the path', 'HOME': 'home'});
      }
    });

    test('PATH has no entry that means the open folder', () {
      expect(
        terminalEnvironment({
          'Path': r'C:\Windows;.;;bin;"C:\a b";\\srv\x;%TEMP%;C:here',
        }, os: TargetPlatform.windows),
        {'Path': r'C:\Windows;"C:\a b";\\srv\x'},
      );
      expect(
        terminalEnvironment({
          'PATH': '/usr/bin:.::bin:/bin',
        }, os: TargetPlatform.linux),
        {'PATH': '/usr/bin:/bin'},
      );
    });

    test('nothing of the AppImage goes along', () {
      expect(
        terminalEnvironment({
          'APPIMAGE': '/home/me/Airclone.AppImage',
          'APPDIR': '/tmp/.mount_a',
          'LD_LIBRARY_PATH': '/tmp/.mount_a/lib',
          'XDG_DATA_DIRS': '/tmp/.mount_a/share:/usr/share',
          'PATH': '/tmp/.mount_a/bin:/usr/bin',
          'OTHER': '/tmp/.mount_ab',
        }, os: TargetPlatform.linux),
        {
          'XDG_DATA_DIRS': '/usr/share',
          'PATH': '/usr/bin',
          'OTHER': '/tmp/.mount_ab',
        },
      );
    });
  });

  group('a folder on a mounted remote', () {
    MountInfo on(String fs, String point) =>
        MountInfo(fs: fs, mountPoint: point);
    String? path(
      String fs,
      String path,
      List<MountInfo> mounts,
      bool windows,
    ) =>
        mountedFolderPath(mounts: mounts, fs: fs, path: path, windows: windows);

    test('is found, also when it is the one that is mounted', () {
      final drive = [on('work:', 'M:')];
      expect(path('work:', '', drive, true), 'M:\\');
      expect(path('work:', 'a/b c', drive, true), r'M:\a\b c');
      final deep = [on('work:Films', '/home/me/films')];
      expect(path('work:', 'Films', deep, false), '/home/me/films');
      expect(path('work:', 'Films/New', deep, false), '/home/me/films/New');
    });

    test('and nothing else is', () {
      final deep = [on('work:Films', '/home/me/films')];
      expect(path('work:', '', deep, false), isNull);
      expect(path('work:', 'Filmsy', deep, false), isNull);
      expect(path('other:', 'Films', deep, false), isNull);
      expect(path('work:', 'Films/../x', deep, false), isNull);
      expect(path('work:', r'a\..\b', [on('work:', 'M:')], true), isNull);
      expect(path('work:', 'Films', [], false), isNull);
      // Another cloud, as rclone sees it.
      expect(path('Work:', 'Films', [on('work:', 'M:')], true), isNull);
      expect(
        path('Work:', '', [on('work:', 'M:'), on('Work:', 'N:')], true),
        'N:\\',
      );
    });
  });

  group('on the disk of this computer', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('airclone_term'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('hostile names lead to their own folder', () async {
      const host = HostTerminalSystem();
      final fs = temp.resolveSymbolicLinksSync();
      for (final name in Platform.isWindows ? _hostile : _hostilePosix) {
        final made = Directory('$fs${Platform.pathSeparator}$name')
          ..createSync();
        final got = await host.exactFolder(fs, name);
        final folder = Platform.isWindows ? windowsWorkingFolder(got) : got;
        expect(await host.isFolder(folder), isTrue, reason: name);
        expect(FileSystemEntity.identicalSync(folder, made.path), isTrue);
      }
      expect(await host.isFolder('$fs/none'), isFalse);
    });

    testWidgets('a folder that does not answer is not called missing', (
      t,
    ) async {
      final slow = Completer<FileSystemEntityType>();
      Future<Object> ask({required bool mounted}) => IOOverrides.runZoned(
        () => const HostTerminalSystem()
            .isFolder('/mnt/work/a', mounted: mounted)
            .then<Object>((v) => v, onError: (Object e) => e),
        fseGetType: (_, _) => slow.future,
      );
      Object? disk, mount;
      unawaited(ask(mounted: false).then((v) => disk = v));
      unawaited(ask(mounted: true).then((v) => mount = v));
      await t.pump(const Duration(seconds: 4));
      expect('$disk', contains('does not answer'));
      expect(mount, isNull, reason: 'a cloud has more time');
      await t.pump(const Duration(seconds: 12));
      expect('$mount', contains('does not answer'));

      // One that is slow and there.
      unawaited(ask(mounted: true).then((v) => mount = v));
      await t.pump(const Duration(seconds: 8));
      slow.complete(FileSystemEntityType.directory);
      await t.pump();
      expect(mount, isTrue);
    });

    test('the folder as an argument is refused, on every system', () async {
      TerminalLaunch launch(String exe, List<String> args) =>
          TerminalLaunch(exe, args, folder: temp.path, environment: const {});
      const spawn = '/usr/bin/flatpak-spawn';
      for (final name in ['Films', 'a;b', '-e', r'$(calc)', temp.path]) {
        for (final bad in [
          launch(_wt, ['-d', name]),
          launch(_wt, ['-d', '.', name]),
          launch(_powerShell, [name]),
          launch(_powerShell, ['-NoExit', '-Command', 'cd $name']),
          launch('/usr/bin/open', ['-b', 'com.apple.Terminal', name]),
          launch('/usr/bin/open', ['-a', name, '.']),
          launch('/usr/bin/kgx', ['--working-directory=$name']),
          launch('/usr/bin/konsole', ['--separate', '--workdir', name]),
          launch(spawn, ['--host', '/usr/bin/kgx', name]),
          launch(spawn, ['--host', name]),
          launch(spawn, ['--host', '$name/kgx']),
          launch(spawn, ['--directory=$name', '/usr/bin/kgx']),
        ]) {
          await expectLater(
            const HostTerminalSystem().start(bad),
            throwsArgumentError,
            reason: '$bad',
          );
        }
      }
    });

    test('the system says when it starts nothing', () async {
      final none = '${temp.path}${Platform.pathSeparator}none.exe';
      for (final waits in [false, true]) {
        await expectLater(
          const HostTerminalSystem().start(
            TerminalLaunch(
              none,
              const ['-d', '.'],
              folder: temp.path,
              environment: const {'A': 'b'},
              waits: waits,
            ),
          ),
          throwsA(isA<ProcessException>()),
        );
      }
    });

    test('a program is a file that may be started', () async {
      const host = HostTerminalSystem();
      final file = File('${temp.path}/tool')..writeAsStringSync('x');
      expect(await host.isProgram(file.path), Platform.isWindows);
      expect(await host.isProgram(temp.path), isFalse);
      expect(await host.isProgram('${temp.path}/none'), isFalse);
      // An ordinary file in that place is not the link of the Store.
      expect(await host.isStoreAlias(file.path), isFalse);
      expect(await host.isStoreAlias('${temp.path}/none'), isFalse);
      if (Platform.isWindows) {
        expect(await host.isProgram('${host.systemFolder}\\cmd.exe'), isTrue);
      }
    });
  });

  // This reads the code for the plain cases. What is really started is checked by
  // [checkFixedArguments], which has its own test above.
  test('no shell is used, and no text is made of the folder', () {
    final code = [
      for (final f in const [
        'lib/src/state/open_terminal.dart',
        'lib/src/native/terminal_system_io.dart',
        'lib/src/ui/commands/open_terminal_action.dart',
      ])
        for (final line in File(f).readAsLinesSync())
          if (!line.trimLeft().startsWith('//')) line,
    ].join('\n');
    expect(code, isNot(contains('runInShell')));
    expect(code, isNot(contains('ShellExecute')));
    for (final shell in [
      r'''['"](/usr)?(/bin/)?(sh|bash|zsh|osascript)['"]''',
      r'''['"](-c|/c|/k|-Command|-EncodedCommand|--command)['"]''',
    ]) {
      expect(RegExp(shell).hasMatch(code), isFalse, reason: shell);
    }
    // But for the text of a launch, and the limits of a Flatpak.
    expect(
      RegExp(
        r'.*\$\{?folder\b(?!\.remote).*',
      ).allMatches(code).map((m) => m[0]!.trim()),
      [r"String toString() => '$exe $args in $folder';"],
    );
  });
}

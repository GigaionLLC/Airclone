import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/console/console_autocomplete.dart';
import 'package:airclone/src/state/console/console_command.dart';
import 'package:airclone/src/state/console/console_folder.dart';
import 'package:airclone/src/state/console/console_rc_translate.dart';
import 'package:airclone/src/state/console/console_redaction.dart';
import 'package:airclone/src/state/console/rclone_commands.dart';
import 'package:flutter_test/flutter_test.dart';

/// How the open folder becomes part of a command. The rule that matters most: a
/// command that changes anything never gets it by itself.
const _cloud = Remote(name: 'photos-cloud', type: 'drive', fs: 'photos-cloud:');
const _disk = Remote(name: 'C:', type: 'local', fs: 'C:/', isLocal: true);
const _root = Remote(name: 'Computer', type: 'local', fs: '/', isLocal: true);

final _trips = ConsoleFolder(_cloud, 'Trips/2026');

ConsoleResolution _on(
  String line, {
  ConsoleFolder? folder,
  bool start = false,
  bool windows = false,
}) => resolveConsole(
  ConsoleCommand.parse(line),
  folder: start ? null : folder ?? _trips,
  remotes: const ['photos-cloud', 'work', 'backup disk'],
  windows: windows,
);

/// The command that runs, or null when it is refused.
String? _runs(String line, {ConsoleFolder? folder, bool windows = false}) {
  final r = _on(line, folder: folder, windows: windows);
  return r.refusal == null ? r.command.preview() : null;
}

String? _offers(String line, {ConsoleFolder? folder, bool windows = false}) {
  final r = _on(line, folder: folder, windows: windows);
  expect(r.refusal, isNotNull, reason: '$line has to be refused');
  expect(r.usesFolder, isFalse);
  return r.offer?.line;
}

/// Everything that is not blocked and may write, create, move or delete.
const _changing = [
  'mkdir', 'touch', 'copy', 'copyto', 'copyurl', 'rcat', 'link', 'settier', //
  'backend', 'delete', 'deletefile', 'purge', 'rmdir', 'rmdirs', 'cleanup',
  'dedupe', 'sync', 'move', 'moveto', 'bisync', 'convmv',
];

void main() {
  group('a command that only reads', () {
    test('gets the open folder when no path is typed', () {
      const at = 'photos-cloud:Trips/2026';
      for (final verb in [
        'ls', 'lsd', 'lsl', 'lsf', 'lsjson', 'size', 'tree', 'about', //
        'md5sum', 'sha1sum',
      ]) {
        expect(_runs(verb), 'rclone $verb $at');
        expect(_on(verb).usesFolder, isTrue);
      }
      expect(_runs('hashsum MD5'), 'rclone hashsum MD5 $at');
      expect(_runs('ls .'), 'rclone ls $at');
      expect(
        _runs('lsf --files-only --max-depth 2 --include "*.jpg"'),
        'rclone lsf --files-only --max-depth 2 --include *.jpg $at',
      );
      expect(_runs('lsf -R --max-depth=2'), 'rclone lsf -R --max-depth=2 $at');
    });

    test('takes a name in the open folder', () {
      const at = 'photos-cloud:Trips/2026';
      expect(_runs('ls Paris'), 'rclone ls $at/Paris');
      expect(_runs('ls Paris/day-1/'), 'rclone ls $at/Paris/day-1/');
      expect(_runs('ls "New York"'), 'rclone ls "$at/New York"');
      expect(
        _runs('ls --max-depth 1 Paris'),
        'rclone ls --max-depth 1 $at/Paris',
      );
      expect(_runs('cat notes.txt'), 'rclone cat $at/notes.txt');
      expect(_runs('size "Größe ü"'), 'rclone size "$at/Größe ü"');
    });

    test('is left as it is when it has a whole path', () {
      for (final line in [
        'ls work:',
        'ls work:Photos',
        'size "backup disk:a b"',
        'ls :s3,env_auth=true:bucket',
        'ls /home/me',
        'hashsum MD5 work:a',
      ]) {
        expect(_runs(line), ConsoleCommand.parse(line).preview());
        expect(_on(line).usesFolder, isFalse);
      }
    });

    test('is not guessed at', () {
      for (final line in [
        // May write a file, or take the folder as its value.
        'lsf --output list.txt',
        'tree -o list.txt',
        'md5sum --output-file sums.txt',
        'ls --max-depth',
        'ls --not-a-flag-we-know',
        'ls -Z',
        // A hash that is not one, or none.
        'hashsum',
        'hashsum Trips',
        // Names that could be something else.
        'ls a:b',
        r'ls a\b',
        'ls ../other',
        'ls a/../b',
        'ls ~/Photos',
        'ls ./Paris',
        'ls Paris Rome',
        // Has no folder.
        'version',
        'listremotes',
      ]) {
        final r = _on(line);
        expect(r.usesFolder, isFalse, reason: line);
        expect(r.command.preview(), ConsoleCommand.parse(line).preview());
      }
    });

    test('does not take the folder for the value of a flag', () {
      const at = 'photos-cloud:Trips/2026';
      // The name of a hash for one command, and a flag of its own for another.
      expect(_runs('lsf --hash MD5'), 'rclone lsf --hash MD5 $at');
      expect(
        _runs('lsf --format p --hash MD5'),
        'rclone lsf --format p --hash MD5 $at',
      );
      expect(_on('lsf --hash').usesFolder, isFalse);
      expect(_runs('lsjson --hash'), 'rclone lsjson --hash $at');
      expect(_runs('lsjson --hash Paris'), 'rclone lsjson --hash $at/Paris');
      expect(_on('ls --hash').usesFolder, isFalse);
    });

    test('a name that is also a remote is asked about', () {
      final r = _on('ls work');
      expect(r.refusal, contains('"work:"'));
      expect(r.offer!.line, 'ls photos-cloud:Trips/2026/work');
      expect(_on('ls work/').refusal, isNotNull);
      expect(_on('ls work', start: true).refusal, isNull);
    });

    test('a flag that deletes takes the folder away again', () {
      expect(_on('ls --delete-excluded').usesFolder, isFalse);
    });
  });

  group('a command that changes things', () {
    test('never gets the open folder by itself, whatever is typed', () {
      for (final verb in _changing) {
        for (final rest in [
          '',
          ' .',
          ' Paris',
          ' "New York"',
          ' ./Paris',
          ' ../2025',
          ' --dry-run',
          ' --dry-run Paris',
          ' --max-depth 1',
          ' --max-depth 1 Paris',
          ' --not-a-flag-we-know',
          ' --not-a-flag-we-know Paris',
          ' work',
          ' Paris Rome',
        ]) {
          final r = _on('$verb$rest');
          expect(r.usesFolder, isFalse, reason: '$verb$rest');
          expect(r.refusal, isNotNull, reason: '$verb$rest');
          expect(
            r.command.tokens,
            ConsoleCommand.parse('$verb$rest').tokens,
            reason: '$verb$rest',
          );
        }
      }
    });

    test('is refused without any folder too, as in a tab of its own', () {
      for (final verb in _changing) {
        expect(_on(verb, start: true).refusal, isNotNull, reason: verb);
        expect(_on('$verb Paris', start: true).refusal, isNotNull);
        expect(_on(verb, start: true).offer, isNull);
      }
    });

    test('every command there is has been thought about', () {
      final known = {
        ..._changing,
        'ls', 'lsd', 'lsl', 'lsf', 'lsjson', 'size', 'cat', 'tree', 'about', //
        'md5sum', 'sha1sum', 'hashsum', 'check', 'checksum', 'cryptcheck',
        'cryptdecode', 'listremotes', 'version',
      };
      expect({
        for (final c in kRcloneCommands.values)
          if (c.tier != CommandTier.blocked) c.name,
      }, known);
    });

    test('runs as typed with whole paths', () {
      for (final line in [
        'mkdir work:Paris',
        'delete work:Paris --include *.tmp',
        'copy work:a photos-cloud:b --transfers 4 --bwlimit 8M',
        'sync /home/me/Photos work:b --not-a-flag-we-know value',
        'sync --backup-dir work:old /home/me/Photos work:b',
        'settier STANDARD work:a',
        'dedupe newest work:a',
        'dedupe work:a',
        'copyurl https://example.com/a.jpg work:a.jpg',
        'copyurl https://example.com/a.txt --stdout',
        'backend features work:',
        'backend help drive',
        'backend shortcut work: item destination',
      ]) {
        final r = _on(line);
        expect(r.refusal, isNull, reason: line);
        expect(r.command.tokens, ConsoleCommand.parse(line).tokens);
      }
    });

    test('needs both paths of a copy to be whole', () {
      for (final line in [
        'copy work:a Paris',
        'copy Paris work:a',
        'sync --backup-dir work:old Paris work:a',
        'move work:a',
        'copy --not-a-flag-we-know work:a',
      ]) {
        expect(_on(line).refusal, isNotNull, reason: line);
      }
    });

    test('is offered the folder, written out to be checked', () {
      const at = 'photos-cloud:Trips/2026';
      expect(_offers('mkdir Paris'), 'mkdir $at/Paris');
      expect(_offers('mkdir "New York"'), 'mkdir "$at/New York"');
      expect(_offers('delete'), 'delete $at');
      expect(_offers('delete .'), 'delete $at');
      expect(_offers('delete --dry-run'), 'delete --dry-run $at');
      expect(_offers('copy work:a'), 'copy work:a $at');
      expect(_offers('copy Paris work:a'), 'copy $at/Paris work:a');
      // A mode, and not a folder of that name.
      expect(_offers('dedupe newest'), 'dedupe newest $at');
      expect(_offers('dedupe skip --dry-run'), 'dedupe skip --dry-run $at');
      expect(_offers('dedupe Paris'), 'dedupe $at/Paris');
      expect(
        _offers('copyurl https://example.com/a.jpg'),
        'copyurl https://example.com/a.jpg $at',
      );
      // What it offers would run, or lacks the second path only.
      expect(_on('mkdir $at/Paris').refusal, isNull);
      expect(_on('copy $at').refusal, isNotNull);
    });

    test('is offered nothing where that would be a guess', () {
      expect(_offers('copy Paris Rome'), isNull);
      expect(_offers('mkdir ../Paris'), isNull);
      expect(_offers('delete --max-depth'), isNull);
      expect(_offers('delete --not-a-flag-we-know'), isNull);
      expect(_offers('delete --not-a-flag-we-know Paris'), isNull);
      expect(_offers('settier'), isNull);
      expect(_offers('cat'), isNull);
    });
  });

  test('an offer keeps the words as they were typed', () {
    final offer = _on('copy "work:a\tb"').offer!;
    expect(ConsoleCommand.parse(offer.line).tokens, offer.tokens);
  });

  // `String.trim` takes each of these away, and nobody sees them: a folder with
  // one at the end stands beside the folder without it.
  test('a name that ends in an unusual space keeps it', () {
    for (final space in [
      '\u00a0', '\u1680', '\u2003', '\u2009', '\u202f', '\u205f', //
      '\u3000', '\ufeff', ' ',
    ]) {
      final reason = 'U+${space.codeUnitAt(0).toRadixString(16)}';
      final folder = ConsoleFolder(_cloud, 'Zoo$space');
      final offer = _on('purge', folder: folder).offer!;
      expect(offer.tokens, ['purge', 'photos-cloud:Zoo$space']);
      expect(offer.line, 'purge "photos-cloud:Zoo$space"', reason: reason);
      expect(ConsoleCommand.parse(offer.line).tokens, offer.tokens);
      // In quotes, so that somebody sees that there is something.
      expect(redactedPreview(offer), 'rclone ${offer.line}', reason: reason);
      expect(
        applySuggestion('purge ', folder.address),
        'purge "photos-cloud:Zoo$space" ',
        reason: reason,
      );
      for (final line in [offer.line, ' ${offer.line} ', '"a$space']) {
        expect(
          ConsoleCommand.parse(tidyLine(line)).tokens,
          ConsoleCommand.parse(line).tokens,
          reason: reason,
        );
      }
    }
    expect(tidyLine(' ls work: \t'), 'ls work:');
  });

  test('blocked commands and dumps keep their own refusal', () {
    for (final line in ['config show', 'mount', 'nonsense', 'ls -vv']) {
      final r = _on(line);
      expect(r.refusal, isNull);
      expect(r.usesFolder, isFalse);
    }
    expect(_on('').command.isEmpty, isTrue);
  });

  group('folders of every kind', () {
    test('the top of a remote, and disks', () {
      expect(
        _runs('ls', folder: ConsoleFolder(_cloud, '')),
        'rclone ls photos-cloud:',
      );
      expect(
        _runs('ls Paris', folder: ConsoleFolder(_cloud, '')),
        'rclone ls photos-cloud:Paris',
      );
      expect(
        _runs('ls', folder: ConsoleFolder(_disk, 'My Photos'), windows: true),
        'rclone ls "C:/My Photos"',
      );
      expect(
        _runs('ls', folder: ConsoleFolder(_disk, ''), windows: true),
        'rclone ls C:/',
      );
      expect(
        _runs('ls a', folder: ConsoleFolder(_root, 'home/me')),
        'rclone ls /home/me/a',
      );
      // Starts with "/", so its colon is no remote.
      expect(
        _runs('ls', folder: ConsoleFolder(_root, 'home/a:b')),
        'rclone ls /home/a:b',
      );
    });

    test('names that look like something else', () {
      ConsoleFolder of(String name, [String path = 'a']) =>
          ConsoleFolder(Remote(name: name, type: 'crypt', fs: '$name:'), path);
      expect(
        _runs('ls', folder: of('My secret cloud')),
        'rclone ls "My secret cloud:a"',
      );
      expect(_runs('ls', folder: of('größe.1+2@x')), 'rclone ls größe.1+2@x:a');
      expect(_runs('ls', folder: of('a', '-dash')), 'rclone ls a:-dash');
      expect(_runs('ls', folder: of('ab', 'x: y')), 'rclone ls "ab:x: y"');
    });

    test('one that cannot be written is said to be so, and not used', () {
      final drive = ConsoleFolder(
        const Remote(name: 'x', type: 'drive', fs: 'x:'),
        'a',
      );
      expect(_on('ls', folder: drive, windows: true).refusal, contains('disk'));
      expect(_on('ls b', folder: drive, windows: true).refusal, isNotNull);
      expect(_on('mkdir b', folder: drive, windows: true).offer, isNull);
      expect(_on('ls work:', folder: drive, windows: true).refusal, isNull);
      expect(_runs('ls', folder: drive), 'rclone ls x:a');

      final quote = ConsoleFolder(_cloud, 'the "best" ones');
      expect(_on('ls', folder: quote).refusal, contains('cannot be typed'));
      expect(_on('mkdir b', folder: quote).offer, isNull);
      expect(ConsoleFolder(_cloud, 'a\tb').problem(windows: false), isNotNull);
      // Turns the text after it around: the preview would read as something else.
      final turned = ConsoleFolder(_cloud, 'a\u202eexe.jpg');
      expect(turned.problem(windows: false), isNotNull);
      expect(_on('ls "b\u2066c"').usesFolder, isFalse);
      // A name that is written from right to left is an ordinary name.
      final hebrew = ConsoleFolder(_cloud, '\u05d0\u05d1');
      expect(
        _runs('ls', folder: hebrew),
        'rclone ls photos-cloud:\u05d0\u05d1',
      );
      expect(
        ConsoleFolder(
          const Remote(name: 'a,b=c', type: 'drive', fs: 'a,b=c:'),
          '',
        ).problem(windows: false),
        isNotNull,
      );
    });

    test('what is written out is read back as the same words', () {
      for (final path in ['a b', ' a', 'a  b ', 'ü', "it's", r'$HOME', '%A%']) {
        final r = _on('ls', folder: ConsoleFolder(_cloud, path));
        expect(ConsoleCommand.parse(r.command.line).tokens, [
          'ls',
          'photos-cloud:$path',
        ]);
      }
    });
  });

  test('whole paths', () {
    bool on(String t, bool windows) => isWholePath(t, windows: windows);
    for (final t in ['work:', 'work:a/b', ':s3,x=y:b', 'backup disk:a']) {
      expect(on(t, true), isTrue, reason: t);
      expect(on(t, false), isTrue, reason: t);
    }
    for (final t in ['', 'a', 'a/b', 'a/b:c', '.', '..', '~/a', ':s3']) {
      expect(on(t, true), isFalse, reason: t);
      expect(on(t, false), isFalse, reason: t);
    }
    expect(on('/a', false), isTrue);
    expect(on('/a', true), isFalse);
    expect(on('C:/a', true), isTrue);
    expect(on(r'C:\a', true), isTrue);
    expect(on(r'\\nas\a', true), isTrue);
    expect(on('C:', true), isFalse);
    expect(on('C:a', true), isFalse);
    expect(on('x:a', false), isTrue);
  });

  group('suggestions', () {
    List<String> words(String draft, {List<String> entries = const []}) => [
      for (final s in suggestFor(
        draft,
        remotes: const ['photos-cloud', 'work'],
        folder: _trips,
        entries: entries,
        windows: false,
      ))
        s.value,
    ];

    test('have the open folder first, then remotes, then what is in it', () {
      expect(words('ls ', entries: ['Paris', 'New York']), [
        'photos-cloud:Trips/2026',
        'photos-cloud:',
        'work:',
        'photos-cloud:Trips/2026/Paris',
        'photos-cloud:Trips/2026/New York',
      ]);
      expect(words('ls pa', entries: ['Paris', 'New York']), [
        'photos-cloud:Trips/2026/Paris',
      ]);
      expect(words('ls photos-cloud:Trips/2026/N', entries: ['New York']), [
        'photos-cloud:Trips/2026/New York',
      ]);
    });

    test('are never the folder in place of the command, or a bad name', () {
      expect(
        words('', entries: ['Paris']),
        isNot(contains('photos-cloud:Trips/2026')),
      );
      expect(words('ls ', entries: ['a"b']), isNot(contains(contains('"'))));
      expect(
        words('ls ', entries: [for (var i = 0; i < 9000; i++) '$i']),
        containsAll(['photos-cloud:', 'work:']),
      );
    });

    test('do not have the open folder a second time', () {
      expect(words('copy photos-cloud:Trips/2026 '), [
        'photos-cloud:',
        'work:',
      ]);
      expect(words('copy work: '), contains('photos-cloud:Trips/2026'));
    });

    test('keep a name with spaces together', () {
      expect(
        applySuggestion('ls "New ', 'photos-cloud:Trips/2026/New York'),
        'ls "photos-cloud:Trips/2026/New York" ',
      );
    });
  });

  test('the built-in engine lists folders of this computer', () {
    RcTranslation rc(String line) => translateToRc(ConsoleCommand.parse(line));
    for (final path in ['/home/me/a:b', 'C:/Photos']) {
      final d = rc('lsd $path') as RcDispatch;
      expect(d.params['fs'], path);
      expect(d.params['remote'], '');
      expect(rc('ls $path'), isA<RcDispatch>());
      // Changing something there stays refused.
      expect(rc('mkdir $path'), isA<RcRefusal>());
      expect(rc('purge $path'), isA<RcRefusal>());
    }
    expect(rc('ls Photos'), isA<RcRefusal>());
  });
}

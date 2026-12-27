import 'package:airclone/src/state/name_conflict.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('canonical equivalents collide without changing the real names', () {
    const short = 'caf\u00E9.txt';
    const long = 'cafe\u0301.txt';
    expect(collidingNames([long], [short]), [long]);
    expect(collidingNames([long, short], []), [short]);
    expect(collidingNames(['CAFE\u0301.txt'], [short]), isEmpty);
    expect(collidingNames(['CAFE\u0301.txt'], [short], ignoreCase: true), [
      'CAFE\u0301.txt',
    ]);
    expect(planPaste([long], {short}, ConflictChoice.overwrite), [
      (src: long, dst: 'cafe\u0301 (2).txt'),
    ]);
    expect(
      planPaste([long], {short, 'caf\u00E9 (2).txt'}, ConflictChoice.keepBoth),
      [(src: long, dst: 'cafe\u0301 (3).txt')],
    );
    expect(
      uniqueName(long, {short, 'caf\u00E9 (2).txt'}),
      'cafe\u0301 (3).txt',
    );
    expect(canonicalName('①.txt'), isNot(canonicalName('1.txt')));
  });

  test('what is a file here and a folder there gets another name', () {
    expect(
      planPaste(
        ['one', 'a.txt'],
        {'one', 'a.txt'},
        ConflictChoice.overwrite,
        unlike: {'one'},
      ),
      [(src: 'one', dst: 'one (2)'), (src: 'a.txt', dst: 'a.txt')],
    );
  });

  test('canonical path collisions include implied parent folders', () {
    expect(canonicalPathCollision(['caf\u00E9/a', 'cafe\u0301/b']), isTrue);
    expect(canonicalPathCollision(['caf\u00E9/', 'caf\u00E9/a']), isFalse);
    expect(
      canonicalPathCollision(['caf\u00E9/a', 'elsewhere/cafe\u0301/a']),
      isFalse,
    );
  });

  group('uniqueName', () {
    test('returns the name unchanged when free', () {
      expect(uniqueName('a.txt', {'b.txt'}), 'a.txt');
    });

    test('inserts the suffix before the extension', () {
      expect(uniqueName('report.pdf', {'report.pdf'}), 'report (2).pdf');
    });

    test('walks up until a free slot', () {
      expect(
        uniqueName('report.pdf', {'report.pdf', 'report (2).pdf'}),
        'report (3).pdf',
      );
    });

    test('extension-less names get the suffix at the end', () {
      expect(uniqueName('archive', {'archive'}), 'archive (2)');
    });

    test('dotfiles are treated as having no extension', () {
      expect(uniqueName('.gitignore', {'.gitignore'}), '.gitignore (2)');
    });

    test('a double ending stays whole, other dots belong to the name', () {
      for (final (name, free) in const [
        ('a.tar.gz', 'a (2).tar.gz'),
        ('My.Photos.TAR.zst', 'My.Photos (2).TAR.zst'),
        ('report.v1.pdf', 'report.v1 (2).pdf'),
        ('a.tar', 'a (2).tar'),
        ('.tar.gz', '.tar.gz (2)'),
      ]) {
        expect(uniqueName(name, {name}), free);
      }
    });

    test('a folder has no ending', () {
      for (final name in const [
        'Project v1.2',
        '2026.12.23 Trip',
        'a.tar.gz',
      ]) {
        expect(uniqueName(name, {name}, isFolder: true), '$name (2)');
        expect(
          uniqueName(name, {name, '$name (2)'}, isFolder: true),
          '$name (3)',
        );
      }
    });
  });

  group('planPaste', () {
    final dest = {'a.txt', 'b.txt'};

    test('cancel yields an empty plan', () {
      expect(planPaste(['a.txt'], dest, ConflictChoice.cancel), isEmpty);
    });

    test('skip drops only the colliding names', () {
      final plan = planPaste(['a.txt', 'c.txt'], dest, ConflictChoice.skip);
      expect(plan.map((p) => p.dst), ['c.txt']); // a.txt skipped
    });

    test('overwrite keeps every name as-is', () {
      final plan = planPaste(
        ['a.txt', 'c.txt'],
        dest,
        ConflictChoice.overwrite,
      );
      expect(plan.map((p) => '${p.src}->${p.dst}'), [
        'a.txt->a.txt',
        'c.txt->c.txt',
      ]);
    });

    test('keep both renames colliding names, leaves free ones', () {
      final plan = planPaste(['a.txt', 'c.txt'], dest, ConflictChoice.keepBoth);
      expect(plan.map((p) => '${p.src}->${p.dst}'), [
        'a.txt->a (2).txt',
        'c.txt->c.txt',
      ]);
    });

    test('keep both never reuses a name within the same paste', () {
      // Pasting a.txt twice (e.g. odd clipboard) must produce two distinct dsts.
      final plan = planPaste(
        ['a.txt', 'a (2).txt'],
        {'a.txt'},
        ConflictChoice.keepBoth,
      );
      final dsts = plan.map((p) => p.dst).toSet();
      expect(dsts.length, 2); // no collision among assigned names
      expect(dsts.contains('a (2).txt'), isTrue);
    });
  });

  test('the plan numbers folders as folders', () {
    final names = ['v1.2', 'a.txt'];
    for (final (choice, ours, unlike) in [
      (ConflictChoice.keepBoth, <String>{}, <String>{}),
      (ConflictChoice.overwrite, names.toSet(), <String>{}),
      (ConflictChoice.overwrite, <String>{}, names.toSet()),
    ]) {
      final plan = planPaste(
        names,
        names.toSet(),
        choice,
        folders: {'v1.2'},
        ours: ours,
        unlike: unlike,
      );
      expect(plan.map((p) => p.dst), ['v1.2 (2)', 'a (2).txt']);
    }
  });

  test('a free name differs by more than its case', () {
    expect(uniqueName('a.txt', {'a.txt', 'A (2).txt'}), 'a (3).txt');
  });

  group('names that differ in case', () {
    test('collide only where they are one name', () {
      expect(collidingNames(['a', 'B', 'b', 'c'], {'A'}), isEmpty);
      expect(collidingNames(['a', 'B', 'b', 'c'], {'A'}, ignoreCase: true), [
        'a',
        'b',
      ]);
    });

    test('two that arrive together never land on each other', () {
      for (final (choice, expected) in [
        (ConflictChoice.skip, ['a']),
        (ConflictChoice.overwrite, ['a', 'A (3)', 'A (2)']),
        (ConflictChoice.keepBoth, ['a', 'A (3)', 'A (2)']),
      ]) {
        final names = ['a', 'A', if (choice != ConflictChoice.skip) 'A (2)'];
        final plan = planPaste(names, {}, choice, ignoreCase: true);
        expect(plan.map((p) => p.dst), expected, reason: '$choice');
      }
    });
  });

  group('placeOf', () {
    test('one place, however it is written', () {
      final same = placeOf('C:/', 'Users/me/Docs');
      expect(same, ['C:', 'Users', 'me', 'Docs']);
      expect(placeOf('C:/Users/me/', 'Docs'), same);
      expect(placeOf('c:\\Users\\me', 'Docs'), same);
      expect(placeOf('C:/Users/me/Docs/'), same);
      expect(placeOf('gd:', 'a/b'), placeOf('gd:a/b/'));
      expect(placeOf('/', 'a/b'), placeOf('/a/', 'b'));
    });

    test('different places', () {
      expect(placeOf('a:', 'x'), isNot(placeOf('b:', 'x')));
      expect(placeOf('sftp:/x'), isNot(placeOf('sftp:x')));
      expect(placeOf(":alias,remote='gd:in':", 'x').last, 'x');
      expect(placeOf(":alias,remote='gd:in':", 'x'), hasLength(2));
    });

    test('isWithin asks about case only when it matters', () async {
      var asked = 0;
      Future<bool> no() async {
        asked++;
        return false;
      }

      expect(await isWithin(['a:', 'F', 'x'], ['a:', 'F'], no), isTrue);
      expect(await isWithin(['a:', 'Fx'], ['a:', 'F'], no), isFalse);
      expect(await isWithin(['a:'], ['a:', 'F'], no), isFalse);
      expect(await isWithin(['A:', 'F'], ['a:', 'F'], no), isFalse);
      expect(asked, 0);
      expect(await isWithin(['a:', 'f'], ['a:', 'F'], no), isFalse);
      expect(asked, 1);
    });
  });
}

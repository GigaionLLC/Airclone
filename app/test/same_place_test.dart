import 'dart:async';

import 'package:airclone/src/state/same_place.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

/// Two or three remotes over one in-memory object store. [roots] decides which
/// physical prefix each remote sees; one and two see the same place unless set
/// otherwise.
class _Store implements RcloneClient, ObjectUploader {
  final Map<String, String> roots = {
    'one:': '',
    'two:': '',
    'other:': 'other/',
  };
  final Map<String, String> files = {};
  final Map<String, String> modTimes = {};
  final List<String> listCalls = [];
  final List<(String, Map<String, dynamic>?)> statCalls = [];
  final Set<(String, String)> failStat = {};
  bool failPut = false;
  int puts = 0;
  int deletes = 0;

  String _at(String fs, String remote) => '${roots[fs] ?? '$fs/'}$remote';

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    switch (method) {
      case 'config/get':
        return {'type': 's3'};
      case 'config/listremotes':
        return {
          'remotes': [
            for (final fs in roots.keys) fs.substring(0, fs.length - 1),
          ],
        };
      case 'mount/listmounts':
        return {'mountPoints': const []};
      case 'operations/fsinfo':
        return {
          'Name': p['fs'],
          'Features': {'CanHaveEmptyDirectories': false},
        };
      case 'operations/list':
        listCalls.add('${p['fs']}:${p['remote']}');
        return {'list': const []};
      case 'operations/stat':
        statCalls.add((
          '${p['fs']}:${p['remote']}',
          (p['opt'] as Map?)?.cast<String, dynamic>(),
        ));
        final fs = '${p['fs']}';
        final remote = '${p['remote']}';
        if (failStat.contains((fs, remote))) {
          throw RcloneException('operations/stat', 'failed');
        }
        final at = _at(fs, remote);
        final value = files[at];
        final opt = p['opt'];
        final filesOnly = opt is Map && opt['filesOnly'] == true;
        if (value != null) {
          return {
            'item': {
              'Name': remote.split('/').last,
              'Path': remote,
              'IsDir': false,
              'Size': value.length,
              'ModTime': ?modTimes[at],
            },
          };
        }
        final isDir = !filesOnly && files.keys.any((k) => k.startsWith('$at/'));
        return {
          'item': isDir
              ? {
                  'Name': remote.split('/').last,
                  'Path': remote,
                  'IsDir': true,
                  'Size': -1,
                }
              : null,
        };
      case 'operations/deletefile':
        deletes++;
        files.remove(_at('${p['fs']}', '${p['remote']}'));
        return const {};
    }
    return const {};
  }

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    puts++;
    if (failPut) throw RcloneException('operations/uploadfile', 'no');
    final all = <int>[];
    await for (final chunk in bytes) {
      all.addAll(chunk);
    }
    files[_at(fs, remote)] = String.fromCharCodes(all);
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      const ObjectRef('http://127.0.0.1:1/x', {});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

bool _hugeBoth(String fs, String folder) =>
    folder == 'b/big' && (fs == 'one:' || fs == 'two:');

void main() {
  (_Store, SamePlace) setup() {
    final store = _Store()..files['b/big/x'] = 'mine';
    return (store, SamePlace(store, isHuge: _hugeBoth));
  }

  void expectCleanMark(_Store store, SamePlace places) {
    expect(
      store.files.keys.where((k) => k.contains('airclone-check-')),
      isEmpty,
    );
    expect(store.puts, greaterThan(0));
    expect(store.deletes, greaterThan(0));
    expect(store.listCalls.where((c) => c.contains('b/big')), isEmpty);
    // The huge folder itself is known to exist and is never statted.
    expect(
      store.statCalls.where((c) => c.$1 == 'one:b/big' || c.$1 == 'two:b/big'),
      isEmpty,
    );
    for (final (path, opt) in store.statCalls) {
      if (path.contains('airclone-check-')) {
        expect(opt, isNotNull);
        expect(opt!['filesOnly'], isTrue, reason: path);
      }
    }
  }

  test(
    'huge same file and folder are found by a filesOnly mark, no listing',
    () async {
      final (store, places) = setup();
      expect(
        await places.isOneFile(
          (fs: 'one:', path: 'b/big/x'),
          (fs: 'two:', path: 'b/big/x'),
          compare: true,
          trusts: false,
        ),
        isTrue,
      );
      expectCleanMark(store, places);
      // The item folder big/sub is not huge itself and may be checked as before.
      final again = _Store()
        ..files['b/big/sub/inside'] = 'f'
        ..files['other/b/big/sub/inside'] = 'f';
      final folder = SamePlace(again, isHuge: _hugeBoth);
      expect(
        await folder.isOneFolder(
          (fs: 'one:', path: 'b/big/sub'),
          (fs: 'two:', path: 'b/big/sub'),
          trusts: false,
        ),
        isTrue,
      );
    },
  );

  test(
    'a huge folder that stays unknown keeps the file size-and-time rule',
    () async {
      final (store, places) = setup();
      store
        ..failPut = true
        ..modTimes['b/big/x'] = '2026-01-01T00:00:00.000Z';
      expect(
        await places.isOneFile(
          (fs: 'one:', path: 'b/big/x'),
          (fs: 'two:', path: 'b/big/x'),
          compare: true,
          trusts: false,
        ),
        isTrue,
      );
      // Different places with the same name and size but different times are
      // not the same file under the present size-and-time rule.
      store
        ..files['other/b/big/x'] = 'mine'
        ..modTimes['other/b/big/x'] = '2026-01-01T00:00:09.000Z';
      expect(
        await places.isOneFile(
          (fs: 'one:', path: 'b/big/x'),
          (fs: 'other:', path: 'b/big/x'),
          compare: true,
          trusts: false,
        ),
        isFalse,
      );
    },
  );

  test(
    'a huge folder that stays unknown refuses when time is missing',
    () async {
      final (_, places) = () {
        final (store, places) = setup();
        store.failPut = true;
        return (store, places);
      }();
      await expectLater(
        places.isOneFile(
          (fs: 'one:', path: 'b/big/x'),
          (fs: 'two:', path: 'b/big/x'),
          compare: true,
          trusts: false,
        ),
        throwsA(
          isA<SamePlaceUnknown>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('could not be checked'),
              contains('Nothing was changed'),
            ),
          ),
        ),
      );
      await expectLater(
        places.isOneFolder(
          (fs: 'one:', path: 'b/big'),
          (fs: 'two:', path: 'b/big'),
          trusts: false,
        ),
        throwsA(isA<SamePlaceUnknown>()),
      );
    },
  );

  test('a stat error on a partial side is unknown, not not-the-same', () async {
    final (_, places) = () {
      final (store, places) = setup();
      store.failStat.add(('two:', 'b/big/x'));
      return (store, places);
    }();
    await expectLater(
      places.isOneFile(
        (fs: 'one:', path: 'b/big/x'),
        (fs: 'two:', path: 'b/big/x'),
        compare: true,
        trusts: false,
      ),
      throwsA(isA<SamePlaceUnknown>()),
    );
  });

  test(
    'a stat error on an ordinary remote is ignored with the plain stat call',
    () async {
      final store = _Store()
        ..files['plain/x'] = 'mine'
        ..files['other/plain/x'] = 'mine'
        ..failStat.add(('one:', 'plain/x'));
      final places = SamePlace(store, isHuge: _hugeBoth);
      expect(
        await places.isOneFile(
          (fs: 'one:', path: 'plain/x'),
          (fs: 'other:', path: 'plain/x'),
          compare: true,
          trusts: false,
        ),
        isFalse,
      );
      final at = store.statCalls
          .where((c) => c.$1 == 'one::plain/x' || c.$1 == 'other::plain/x')
          .toList();
      // 6ccfcd96: one try around both plain stats; the error stops the pair
      // and is ignored rather than becoming SamePlaceUnknown.
      expect(at, hasLength(1));
      expect(at.single.$2, isNull, reason: 'ordinary stat has no filesOnly');
    },
  );

  test(
    'a new file in a huge folder is not the same file and leaves no mark',
    () async {
      for (final compare in [false, true]) {
        final store = _Store()..failPut = true;
        store.files['src/big/new.txt'] = 'new';
        final places = SamePlace(store, isHuge: _hugeBoth);
        expect(
          await places.isOneFile(
            (fs: 'one:', path: 'src/big/new.txt'),
            (fs: 'two:', path: 'b/big/new.txt'),
            compare: compare,
            trusts: false,
          ),
          isFalse,
        );
        expect(store.puts, 0, reason: 'no mark object may be written');
        expect(store.deletes, 0);
        expect(
          store.statCalls
              .where((c) => c.$1 == 'two::b/big/new.txt')
              .single
              .$2!['filesOnly'],
          isTrue,
        );
      }
    },
  );

  test('a huge parent with another name is not the same folder', () async {
    final store = _Store()
      ..failPut = true
      ..files['photos/pic.jpg'] = 'pic'
      ..files['b/big/pic.jpg'] = 'pic';
    final places = SamePlace(store, isHuge: _hugeBoth);
    expect(
      await places.isOneFile(
        (fs: 'one:', path: 'photos/pic.jpg'),
        (fs: 'two:', path: 'b/big/pic.jpg'),
        compare: false,
        trusts: false,
      ),
      isFalse,
    );
    expect(
      await places.areOne(
        (fs: 'one:', path: 'photos'),
        (fs: 'two:', path: 'b/big'),
      ),
      isFalse,
    );
    expect(store.puts, 0);
    expect(store.deletes, 0);
    expect(
      store.statCalls
          .where((c) => c.$1 == 'two::b/big/pic.jpg')
          .single
          .$2!['filesOnly'],
      isTrue,
    );
  });

  test('different buckets are known different and leave no mark', () async {
    final store = _Store()
      ..files['b/big/x'] = 'mine'
      ..files['other/b/big/x'] = 'mine';
    final places = SamePlace(store, isHuge: _hugeBoth);
    expect(
      await places.isOneFile(
        (fs: 'one:', path: 'b/big/x'),
        (fs: 'other:', path: 'b/big/x'),
        compare: true,
        trusts: false,
      ),
      isFalse,
    );
    expect(
      store.files.keys.where((k) => k.contains('airclone-check-')),
      isEmpty,
    );
    expect(store.deletes, greaterThan(0));
  });
}

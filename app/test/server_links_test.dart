// Links on an SFTP server. The server and the engine here are made up, and do
// what the real ones do: `server_links_engine_test.dart` asks those.
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/server_links.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone/src/ui/layout_kit/transfers.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

class _Ready extends EngineController {
  _Ready(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

/// An engine with one SFTP server, `srv:`. In [nodes] a folder is `/`, a file its
/// size, and a link `>` and where it leads to.
class _Engine implements RcloneClient, ObjectUploader {
  _Engine(this.nodes);

  /// As an rclone before 1.76: asked without links about a link, it says that
  /// there is a file, not that there is nothing.
  bool older = false;

  final Map<String, String> nodes;
  final config = <String, Map<String, Object?>>{
    'srv': {'type': 'sftp'},
  };
  final asked = <String>[];

  /// Whether files can be written.
  bool writes = true;

  /// Whether it deletes a folder with all that is in it to make room for a file.
  bool careless = false;

  /// The filter in the engine's own flags, as it tells it. Null: it does not.
  Map<String, Object?>? filter = {
    ...{'ExcludeRule': <String>[], 'IgnoreCase': false, 'HashFilter': ''},
    ...{'MinSize': -1, 'MaxAge': 9223372036854775807},
    'MetaRules': {'IncludeRule': <String>[]},
  };

  int checkers = 8;

  /// How long a listing takes.
  var wait = const Duration(milliseconds: 1);

  /// Whether all of the remotes can rename a folder.
  bool renames = true;

  /// The folder that the account may not read.
  String? shut;

  /// How many connections the server takes. The engine keeps those it has, for
  /// each way to write the remote.
  int most = 99;
  final kept = <String, int>{};
  final _using = <String, int>{};
  int get connections => kept.values.fold(0, (a, b) => a + b);

  Future<void> _connect(String fs) async {
    final using = _using[fs] = (_using[fs] ?? 0) + 1;
    try {
      if (using > (kept[fs] ?? 0)) {
        if (connections >= most) {
          throw RcloneException(
            'operations/list',
            "error in ListJSON: List: couldn't connect SSH: EOF",
            statusCode: 500,
          );
        }
        kept[fs] = using;
      }
      await Future<void>.delayed(wait);
    } finally {
      _using[fs] = _using[fs]! - 1;
    }
  }

  static String _up(String p) =>
      p.contains('/') ? p.substring(0, p.lastIndexOf('/')) : '';

  /// Where [path] leads to; the last name only with [last].
  String _real(String path, {bool last = true}) {
    var at = '';
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    for (final (i, name) in parts.indexed) {
      at = at.isEmpty ? name : '$at/$name';
      final node = nodes[at];
      if (node != null &&
          node.startsWith('>') &&
          (last || i < parts.length - 1)) {
        at = _real(node.substring(1));
      }
    }
    return at;
  }

  bool _isLink(String p) =>
      nodes[_real(p, last: false)]?.startsWith('>') ?? false;
  bool _isDir(String p) => p.isEmpty || nodes[_real(p)] == '/';

  Map<String, Object?> _item(String path) => {
    'Name': path.split('/').last,
    'Path': path,
    'IsDir': _isDir(path),
    'Size': int.tryParse(nodes[_real(path)] ?? '') ?? 0,
  };

  List<String> _names(String folder, {required bool links}) {
    final at = _real(folder);
    return [
      for (final p in nodes.keys)
        if (_up(p) == at && (links || !nodes[p]!.startsWith('>')))
          p.split('/').last,
    ];
  }

  static final _fs = RegExp(r'^srv(,skip_links=true)?(,idle_timeout=500ms)?:');

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const {};
    if (method == 'config/get') return {...?config[p['name']]};
    final fs = '${p['fs'] ?? p['dstFs'] ?? ''}';
    if (method == 'operations/fsinfo') {
      return {
        'String': fs.startsWith('srv') ? 'sftp://me@server/' : fs,
        'Name': fs.split(':').first,
        'Features': {'Overlay': fs.startsWith('env'), 'DirMove': renames},
      };
    }
    if (method == 'options/local') {
      return {
        'config': {'Checkers': checkers},
        'filter': ?filter,
      };
    }
    asked.add('$method $fs ${p['remote'] ?? p['dstRemote'] ?? ''}'.trim());
    if (!_fs.hasMatch(fs)) return {};
    final links = !fs.contains('skip_links');
    final root = fs.replaceFirst(_fs, '');
    String on(Object? path) =>
        [root, '$path'].where((p) => p.isNotEmpty).join('/');
    Never fail(String why) =>
        throw RcloneException(method, why, statusCode: 500);
    final path = on(p['remote'] ?? '');
    switch (method) {
      case 'operations/list':
        await _connect(fs.split(':').first);
        if (path == shut) {
          fail('error in ListJSON: error listing "$path": permission denied');
        }
        if (!_isDir(path)) fail('directory not found');
        return {
          'list': [
            for (final n in _names(path, links: links)) _item('$path/$n'),
          ],
        };
      case 'operations/stat':
        if (older && !links && _isLink(path)) {
          return {
            'item': {
              'Path': '${p['remote']}',
              'Name': '${p['remote']}'.split('/').last,
              'Size': 9,
              'IsDir': false,
            },
          };
        }
        final there =
            nodes.containsKey(_real(path, last: false)) &&
            (links || !_isLink(path) || nodes[_real(path)]?[0] != '/');
        final broken = _isLink(path) && nodes[_real(path)] == null;
        return {'item': there && (links || !broken) ? _item(path) : null};
      case 'operations/deletefile':
        if (_isDir(path) || nodes[_real(path)] == null) {
          fail('object not found');
        }
        nodes.remove(_real(path, last: false));
      case 'operations/rmdir':
        if (_isLink(path)) fail('file does not exist');
        nodes.remove(_real(path));
      case 'operations/movefile':
        final to = _real(on(p['dstRemote']), last: false);
        if (nodes[to] == '/' && !careless) fail('Failure');
        nodes.removeWhere((k, _) => k == to || k.startsWith('$to/'));
        nodes[to] = nodes.remove(_real(on(p['srcRemote'])))!;
      case 'operations/purge':
        void empty(String folder, int depth) {
          for (final n in _names(folder, links: links)) {
            final inner = '$folder/$n';
            if (_isDir(inner)) {
              if (depth < 9) empty(inner, depth + 1);
            } else {
              nodes.remove(_real(inner, last: false));
            }
          }
          if (!_isLink(folder) && _names(folder, links: true).isEmpty) {
            nodes.remove(_real(folder));
          }
        }
        empty(path, 0);
        if (nodes.containsKey(_real(path, last: false))) {
          fail('directory not empty');
        }
    }
    return {};
  }

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    if (!writes) throw RcloneException('upload', 'no', statusCode: 500);
    final path = _real(remote);
    if (!nodes.containsKey(_up(path))) nodes[_up(path)] = '/';
    nodes[path] = '$length';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

RcloneFile _entry(String name, {bool isDir = true}) =>
    RcloneFile(name: name, path: name, size: 0, isDir: isDir);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  _Engine engine() => _Engine({
    ...{'real': '/', 'real/sub': '/', 'real/keep.txt': '9'},
    ...{'real/sub/deep.txt': '9', 'box': '/', 'box/a.txt': '1'},
    ...{'box/in': '/', 'box/in/b.txt': '1', 'box/in/link': '>real'},
    ...{'box/up': '>box', 'box/file': '>real/keep.txt', 'box/gone': '>no'},
    ...{'top': '>real', 'plain': '/', 'plain/x': '/', 'plain/x/c.txt': '1'},
  });
  Map<String, String> real(_Engine e) => {
    for (final MapEntry(:key, :value) in e.nodes.entries)
      if (key.startsWith('real')) key: value,
  };
  final untouched = real(engine());

  ProviderContainer boxOf(RcloneClient client) {
    final c = ProviderContainer(
      overrides: [engineControllerProvider.overrideWith(() => _Ready(client))],
    );
    addTearDown(c.dispose);
    return c;
  }

  const srv = Remote(name: 'srv', type: 'sftp', fs: 'srv:');

  group('the links of a server are left out behind', () {
    final kinds = <String, Map<String, Object?>>{
      'mine': {'type': 'alias', 'remote': 'srv:a'},
      'twice': {'type': 'alias', 'remote': 'mine:b'},
      'locked': {'type': 'crypt', 'remote': 'srv:a'},
      'all': {'type': 'union', 'upstreams': 'srv:a:ro gdrive: "mine:b c:nc"'},
      'both': {'type': 'combine', 'upstreams': '"x=srv:a b" y=mine: z=gdrive:'},
      'parts': {'type': 'chunker', 'remote': 'gdrive:'},
      'disk': {'type': 'alias', 'remote': 'C:/files'},
      'gdrive': {'type': 'drive'},
      'odd': {'type': 'raid', 'remote': 'srv:'},
      'fine': {'type': 'raid', 'remote': 'gdrive:'},
      'loop': {'type': 'alias', 'remote': 'loop:'},
    };
    for (final (fs, expected) in [
      ('srv:', 'srv,skip_links=true:'),
      ('srv:a:b', 'srv,skip_links=true:a:b'),
      ('mine:x', 'mine,remote="srv,skip_links=true:a":x'),
      ('twice:', 'twice,remote="mine,remote=""srv,skip_links=true:a"":b":'),
      ('locked:x', 'locked,remote="srv,skip_links=true:a":x'),
      (
        'all:',
        'all,upstreams="srv,skip_links=true:a:ro gdrive: '
            '""mine,remote=""""srv,skip_links=true:a"""":b c:nc""":',
      ),
      (
        'both:x',
        'both,upstreams="""x=srv,skip_links=true:a b"" '
            '""y=mine,remote=""""srv,skip_links=true:a"""":"" z=gdrive:":x',
      ),
      ('parts:', 'parts:'),
      ('disk:', 'disk:'),
      ('gdrive:x', 'gdrive:x'),
      ('fine:', 'fine:'),
      ('C:/files', 'C:/files'),
      ('/home/me', '/home/me'),
      (':local,copy_links=true:C:/', ':local,copy_links=true:C:/'),
    ]) {
      test(fs, () async {
        final e = engine()..config.addAll(kinds);
        expect(await ServerLinks(e).without(fs), expected);
      });
    }
    // One of a kind that is not known, one that is set up in the environment,
    // and one that never ends.
    for (final fs in ['odd:', 'env:', 'loop:']) {
      test('$fs, which cannot be known', () {
        final e = engine()..config.addAll(kinds);
        expect(ServerLinks(e).without(fs), throwsA(isA<RcloneException>()));
      });
    }
  });

  group('deleting', () {
    test('a link takes the link', () async {
      final e = engine();
      await boxOf(e).read(fileOpsProvider).deleteEntry(srv, _entry('top'), '');
      expect(e.nodes.keys, isNot(contains('top')));
      expect(real(e), untouched);
      expect(e.nodes.keys.where((k) => k.contains('airclone')), isEmpty);
    });

    test('a folder takes the links in it', () async {
      final e = engine();
      await boxOf(e).read(fileOpsProvider).deleteEntry(srv, _entry('box'), '');
      expect(e.nodes.keys.where((k) => k.startsWith('box')), isEmpty);
      expect(real(e), untouched);
    });

    test('a folder without links costs one listing for each folder, and one '
        'more for each with folders in it', () async {
      final e = engine();
      final ops = boxOf(e).read(fileOpsProvider);
      await ops.deleteEntry(srv, _entry('plain'), '');
      expect(e.nodes.keys.where((k) => k.startsWith('plain')), isEmpty);
      expect(e.asked, [
        'operations/stat srv,skip_links=true: plain',
        'operations/list srv,idle_timeout=500ms: plain',
        'operations/list srv,skip_links=true,idle_timeout=500ms: plain',
        'operations/list srv,idle_timeout=500ms: plain/x',
        'operations/purge srv,skip_links=true: plain',
      ]);
    });

    for (final top in ['top', 'box']) {
      test('$top with an older rclone, which calls a link a file', () async {
        final e = engine()..older = true;
        await boxOf(e).read(fileOpsProvider).deleteEntry(srv, _entry(top), '');
        expect(e.nodes.keys.where((k) => k.startsWith(top)), isEmpty);
        expect(real(e), untouched);
      });
    }

    test('an older rclone still finds a link to a folder', () async {
      final e = engine()..older = true;
      expect(await ServerLinks(e).isLink((fs: 'srv:', path: 'top')), isTrue);
    });

    test('a link to nothing', () async {
      final e = engine();
      final ops = boxOf(e).read(fileOpsProvider);
      await ops.deleteEntry(srv, _entry('gone', isDir: false), 'box');
      expect(e.nodes.keys, isNot(contains('box/gone')));
      // But a file that is really not there is not a success.
      await expectLater(
        ops.deleteEntry(srv, _entry('never', isDir: false), 'box'),
        throwsA(isA<RcloneException>()),
      );
    });

    Future<void> refused(_Engine e, String says) async {
      final before = {...e.nodes};
      await expectLater(
        boxOf(e).read(fileOpsProvider).deleteEntry(srv, _entry('box'), ''),
        throwsA(
          isA<RcloneException>().having(
            (x) => x.message,
            'why',
            contains(says),
          ),
        ),
      );
      expect(e.nodes, before);
      expect(e.asked.where((a) => a.contains('purge')), isEmpty);
    }

    test('nothing, when a link cannot be removed', () async {
      await refused(engine()..writes = false, 'box/in/link');
    });

    test('nothing, on a server that is careless with folders', () async {
      await refused(engine()..careless = true, 'box/in/link');
    });

    test('nothing, when what is behind it cannot be known', () async {
      final e = engine()..config['srv'] = {'type': 'raid', 'remote': 'nas:'};
      e.config['nas'] = {'type': 'sftp'};
      await refused(e, 'Could not find out');
    });
  });

  test('a link is not renamed', () async {
    final e = engine();
    await expectLater(
      boxOf(e).read(fileOpsProvider).rename(srv, 'top', 'new', isDir: true),
      throwsA(isA<RcloneException>()),
    );
    expect(e.asked.where((a) => a.startsWith('sync/')), isEmpty);
  });

  group('a folder with a link in it is renamed', () {
    Future<Object?> rename(_Engine e) async {
      try {
        await boxOf(
          e,
        ).read(fileOpsProvider).rename(srv, 'box', 'new', isDir: true);
      } on RcloneException catch (x) {
        return x.message;
      }
      return null;
    }

    bool asked(_Engine e) => e.asked.any((a) => a.startsWith('sync/move'));

    test('when that is one step', () async {
      final e = engine();
      await rename(e);
      expect(asked(e), isTrue);
    });
    for (final (what, change) in <(String, void Function(_Engine))>[
      ('there is a filter', (e) => e.filter!['ExcludeRule'] = ['Thumbs.db']),
      ('there is a size', (e) => e.filter!['MinSize'] = 0),
      ('there is an age', (e) => e.filter!['MaxAge'] = 86400000000000),
      (
        'there is a rule for metadata',
        (e) => e.filter!['MetaRules'] = {
          'IncludeRule': ['a=b'],
        },
      ),
      ('there is one of a new kind', (e) => e.filter!['New'] = 'x'),
      ('the engine does not say', (e) => e.filter = null),
      ('one of the remotes cannot', (e) => e.renames = false),
    ]) {
      test('but not when $what', () async {
        final e = engine();
        change(e);
        expect(await rename(e), contains('"up" in it is a link'));
        expect(asked(e), isFalse);
        // Without a link it goes on.
        e.nodes
          ..remove('box/up')
          ..remove('box/in/link');
        await rename(e);
        expect(asked(e), isTrue);
      });
    }
  });

  group('the search', () {
    _Engine wide() => _Engine({
      'top': '/',
      for (var i = 0; i < 40; i++) ...{'top/$i': '/', 'top/$i/s': '/'},
      ...{'real': '/', 'top/39/s/lnk': '>real'},
    });
    const top = (fs: 'srv:', path: 'top');

    test('opens no more connections than the engine for one tree', () async {
      final e = wide();
      var folders = 0;
      expect(await ServerLinks(e).linkIn(top), '39/s/lnk');
      e.nodes.remove('top/39/s/lnk');
      expect(
        await ServerLinks(e).linkIn(top, looked: (n) => folders = n),
        isNull,
      );
      expect(folders, 81);
      expect(e.connections, 9);
    });

    test('and less when less is set', () async {
      final flag = wide()..checkers = 2;
      expect(await ServerLinks(flag).linkIn(top), '39/s/lnk');
      expect(flag.connections, 3);
      final option = wide()..config['srv']!['connections'] = '4';
      expect(await ServerLinks(option).linkIn(top), '39/s/lnk');
      expect(option.connections, 4);
    });

    for (final most in [2, 3, 6]) {
      test('gets to its end on a server that takes only $most', () async {
        final e = wide()..most = most;
        expect(await ServerLinks(e).linkIn(top), '39/s/lnk');
        e.nodes.remove('top/39/s/lnk');
        expect(await ServerLinks(e).linkIn(top), isNull);
        final ops = boxOf(e).read(fileOpsProvider);
        await ops.deleteEntry(srv, _entry('top'), '');
        expect(e.nodes.keys, ['real']);
      });
    }

    test('fails when nothing works at all', () {
      final e = wide()..most = 0;
      expect(ServerLinks(e).linkIn(top), throwsA(isA<RcloneException>()));
    });

    test('ends with Stop', () {
      var asked = 0;
      expect(
        ServerLinks(wide()).linkIn(top, stopped: () => ++asked > 5),
        throwsA(isA<RcloneException>()),
      );
    });

    test('is shown in the row of a sync, and ends with Stop', () async {
      final e = wide()..wait = const Duration(milliseconds: 60);
      e.nodes.remove('top/39/s/lnk');
      final box = boxOf(e);
      final seen = <int>{};
      box.listen(jobsControllerProvider, (_, jobs) {
        seen.addAll(jobs.map((j) => j.looked));
      });
      Future<void> sync() => box
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: 'C:/from',
            dstFs: 'srv:top',
            srcLabel: 'from',
            dstLabel: 'to',
            options: const TransferOptions(mode: TransferMode.sync),
          );
      Job last() => box.read(jobsControllerProvider).last;
      bool syncs() => e.asked.any((a) => a.startsWith('sync/sync'));

      await sync();
      while (last().looked == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(
        KitTransfer([last()]).lookingLabel,
        matches(RegExp(r'^Looking for links, \d+ folders done$')),
      );
      expect(syncs(), isFalse);
      await box.read(jobsControllerProvider.notifier).stop(last().id);
      final lists = e.asked.length;
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(last().status, JobStatus.canceled);
      expect(syncs(), isFalse);
      expect(e.asked.length, lessThan(lists + 15));

      await sync();
      while (!syncs()) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(last().lookingLabel, isNull);
      expect(seen.length, greaterThan(2));
    });

    // A transfer does not get into it either.
    test('passes over a folder that may not be read', () async {
      final e = wide()..shut = 'top/7';
      expect(await ServerLinks(e).linkIn(top), '39/s/lnk');
      e.nodes.remove('top/39/s/lnk');
      expect(await ServerLinks(e).linkIn(top), isNull);
      // But nothing is deleted then: there could be one in it.
      await expectLater(
        boxOf(e).read(fileOpsProvider).deleteEntry(srv, _entry('top'), ''),
        throwsA(isA<RcloneException>()),
      );
      expect(e.asked.where((a) => a.contains('purge')), isEmpty);
    });
  });

  group('a transfer that deletes does not begin:', () {
    Future<Job> ended(ProviderContainer box) async {
      while (true) {
        final job = box.read(jobsControllerProvider).lastOrNull;
        if (job != null && job.isFinished) return job;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    for (final (mode, from, to) in [
      (TransferMode.move, 'srv:box', 'gdrive:x'),
      (TransferMode.move, 'srv:top', 'gdrive:x'),
      (TransferMode.sync, 'gdrive:x', 'srv:box'),
      (TransferMode.bisync, 'gdrive:x', 'srv:box'),
      (TransferMode.bisync, 'srv:box', 'gdrive:x'),
    ]) {
      test('${mode.name} $from $to', () async {
        final e = engine();
        e.config['gdrive'] = {'type': 'drive'};
        final box = boxOf(e);
        await box
            .read(transferServiceProvider)
            .transferAdvancedRaw(
              srcFs: from,
              dstFs: to,
              srcLabel: from,
              dstLabel: to,
              options: TransferOptions(mode: mode),
            );
        final job = await ended(box);
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('link to another folder'));
        expect(e.asked.where((a) => a.startsWith('sync/')), isEmpty);
      });
    }

    test('a move of a link by hand', () async {
      final e = engine();
      final box = boxOf(e);
      await box
          .read(transferServiceProvider)
          .transfer(
            srcRemote: srv,
            srcPath: 'top',
            dstRemote: const Remote(name: 'g', type: 'drive', fs: 'gdrive:'),
            dstPath: 'top',
            type: JobType.move,
          );
      expect((await ended(box)).error, contains('link to another folder'));
      expect(e.asked.where((a) => a.startsWith('sync/')), isEmpty);
    });
  });
}

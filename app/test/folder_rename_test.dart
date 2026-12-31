import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

/// One folder of folders, each with its files. Moves run as jobs, and like the
/// real engine a move onto itself loses everything.
class _Client implements RcloneClient {
  _Client(this.dirs, {this.files = const [], this.ignoresCase = false});

  final Map<String, List<String>> dirs;
  final List<String> files;
  final bool ignoresCase;
  bool bucket = false;
  String os = 'linux';

  final moves = <String>[];
  final moveParams = <Map<String, dynamic>>[];
  final movedFiles = <String>[];

  /// By the number of the move, from 1: fail before, or half way through.
  final failAt = <int>{};
  final halfAt = <int>{};

  /// Moves that skip a file and still report success.
  final skipAt = <int>{};
  Object? probeError;
  Object? startError;
  Object statusError = RcloneException('job/status', 'transport error');
  int statusErrors = 0;

  final _jobs = <int, String?>{};

  static String _name(Object? fs) =>
      '$fs'.replaceFirst('gd:', '').replaceFirst(RegExp(r'/$'), '');

  String? _find(String name) {
    for (final d in dirs.keys) {
      if (d == name) return d;
      if (ignoresCase && d.toLowerCase() == name.toLowerCase()) return d;
    }
    return null;
  }

  String? _move(String from, String to) {
    final n = moves.length;
    if (failAt.contains(n)) return 'no permission';
    final src = _find(from);
    if (src == null) return 'directory not found';
    final dst = _find(to);
    if (src == dst) {
      dirs.remove(src);
      return null;
    }
    final target = dirs[dst ?? to] ??= [];
    final content = dirs[src]!;
    if (halfAt.contains(n) || skipAt.contains(n)) {
      target.add(content.removeAt(0));
      return halfAt.contains(n) ? 'connection lost' : null;
    }
    target.addAll(content);
    dirs.remove(src);
    return null;
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    Map<String, Object?> entry(String n, bool dir) => {
      'Name': n,
      'Path': n,
      'IsDir': dir,
      'Size': dir ? -1 : 1,
    };
    switch (method) {
      case 'core/version':
        return {'version': 'v1.75.1', 'os': os};
      case 'operations/list':
        if (params!['fs'] == 'gd:') {
          return {
            'list': [
              for (final d in dirs.keys) entry(d, true),
              for (final f in files) entry(f, false),
            ],
          };
        }
        if (probeError != null) throw probeError!;
        final dir = _find(_name(params['fs']));
        if (dir == null && !bucket) {
          throw RcloneException(
            method,
            'error in ListJSON: directory not found',
            statusCode: 404,
          );
        }
        return {
          'list': [for (final f in dirs[dir] ?? const []) entry(f, false)],
        };
      case 'operations/fsinfo':
        return {
          'Features': {
            'CaseInsensitive': ignoresCase,
            'CanHaveEmptyDirectories': !bucket,
          },
        };
      case 'operations/movefile':
        movedFiles.add('${params!['srcRemote']} -> ${params['dstRemote']}');
      case 'sync/move':
        if (startError != null) throw startError!;
        final (from, to) = (_name(params!['srcFs']), _name(params['dstFs']));
        moves.add('$from -> $to');
        moveParams.add(params);
        _jobs[moves.length] = _move(from, to);
        return {'jobid': moves.length};
      case 'job/status':
        if (statusErrors > 0) {
          statusErrors--;
          throw statusError;
        }
        final error = _jobs[params!['jobid']];
        return {
          'finished': true,
          'success': error == null,
          'error': error ?? '',
        };
    }
    return const {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The real engine, one process per call. A process can't be asked about a job
/// later, so the call is waited for and its result handed out as a job.
class _LiveClient implements RcloneClient {
  _LiveClient(this.exe);

  final String exe;
  String? _error;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'job/status') {
      return {'finished': true, 'success': _error == null, 'error': _error};
    }
    final args = {...?params};
    final job = args.remove('_async') == true;
    final res = await Process.run(
      exe,
      [
        ...['--config', Platform.isWindows ? 'NUL' : '/dev/null'],
        ...['rc', '--loopback', '--json', jsonEncode(args), method],
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    final out = '${res.stdout}'.trim();
    final body = out.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(out) as Map<String, dynamic>;
    final error = res.exitCode == 0 ? null : '${body['error'] ?? res.stderr}';
    if (job) {
      _error = error;
      return {'jobid': 1};
    }
    if (error != null) throw RcloneException(method, error, statusCode: 500);
    return body;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
  @override
  Future<void> bootstrap() async {}
}

const _remote = Remote(name: 'gd', type: 'drive', fs: 'gd:');

ProviderContainer _container(RcloneClient client) {
  final container = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _FakeEngine(client)),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Matcher _fails(String why) => throwsA(
  isA<RcloneException>().having((e) => e.message, 'message', contains(why)),
);

/// The same folder tree as [_Client], as a [ShellClient] for the Explorer
/// shell: what the menu of a folder does can be proved on screen.
class _MenuClient extends ShellClient {
  _MenuClient(this.dirs, {this.halfAt = const {}});
  final Map<String, List<String>> dirs;
  final Set<int> halfAt;
  final moves = <String>[];
  final _jobs = <int, String?>{};

  static String _name(Object? fs) =>
      '$fs'.replaceFirst('work:', '').replaceFirst(RegExp(r'/$'), '');

  String? _move(String from, String to) {
    final n = moves.length;
    if (!dirs.containsKey(from)) return 'directory not found';
    final target = dirs[to] ??= [];
    final content = dirs[from]!;
    if (halfAt.contains(n)) {
      target.add(content.removeAt(0));
      return 'connection lost';
    }
    target.addAll(content);
    dirs.remove(from);
    return null;
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    calls.add((method, params ?? const <String, dynamic>{}));
    Map<String, Object?> entry(String n, bool dir) => {
      'Name': n,
      'Path': n,
      'IsDir': dir,
      'Size': dir ? -1 : 1,
    };
    switch (method) {
      case 'core/version':
        return {'version': 'v1.75.1', 'os': 'linux'};
      case 'operations/list':
        if (params?['fs'] == 'work:') {
          return {
            'list': [for (final d in dirs.keys) entry(d, true)],
          };
        }
        final dir = _name(params?['fs']);
        if (!dirs.containsKey(dir)) {
          throw RcloneException(
            method,
            'error in ListJSON: directory not found',
            statusCode: 404,
          );
        }
        return {
          'list': [for (final f in dirs[dir]!) entry(f, false)],
        };
      case 'operations/fsinfo':
        return {
          'Features': {
            'CaseInsensitive': false,
            'CanHaveEmptyDirectories': true,
          },
        };
      case 'sync/move':
        final (from, to) = (_name(params!['srcFs']), _name(params['dstFs']));
        moves.add('$from -> $to');
        _jobs[moves.length] = _move(from, to);
        return {'jobid': moves.length};
      case 'job/status':
        final error = _jobs[params!['jobid']];
        return {
          'finished': true,
          'success': error == null,
          'error': error ?? '',
        };
    }
    return const {};
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      const ObjectRef('http://127.0.0.1:1/x', {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> rename(_Client client, String from, String to, {bool? isDir}) =>
      _container(
        client,
      ).read(fileOpsProvider).rename(_remote, from, to, isDir: isDir);

  test('the fs of a folder, for every way a remote can be written', () {
    String at(String fs, String path) =>
        folderFs(Remote(name: 'x', type: 'x', fs: fs), path);
    expect(at('gd:', 'a/b'), 'gd:a/b/');
    expect(at('gd:base', 'a'), 'gd:base/a/');
    expect(at('gd:base/', 'a'), 'gd:base/a/');
    expect(at('C:/', 'a'), 'C:/a/');
    expect(at('C:/Users', 'a'), 'C:/Users/a/');
    expect(at('/', 'a'), '/a/');
    expect(at(":sftp,host='h:1':", 'a'), ":sftp,host='h:1':a/");
    expect(at(':sftp,host=h:/srv', 'a'), ':sftp,host=h:/srv/a/');
  });

  group('a folder', () {
    test('is moved whole, empty folders too, and never by movefile', () async {
      final client = _Client({
        'old': ['a', 'b'],
      });
      await rename(client, 'old', 'new');
      expect(client.dirs, {
        'new': ['a', 'b'],
      });
      expect(client.movedFiles, isEmpty);
      expect(client.moveParams.single, {
        'srcFs': 'gd:old/',
        'dstFs': 'gd:new/',
        'createEmptySrcDirs': true,
        'deleteEmptySrcDirs': true,
        // Leaves alone what has come there since it was looked at.
        '_config': {'IgnoreExisting': true},
        '_async': true,
      });
    });

    test('keeps its checks: taken, by a file too, or not a name', () async {
      final client = _Client({'old': [], 'b': []}, files: ['c.txt']);
      await expectLater(rename(client, 'old', 'b'), _fails('already exists'));
      await expectLater(
        rename(client, 'old', 'c.txt'),
        _fails('already exists'),
      );
      await expectLater(rename(client, 'old', '..'), _fails('cannot be used'));
      expect(client.moves, isEmpty);
    });

    test('is not moved when the target answers although the listing does not '
        'show it, or gives no clear answer', () async {
      final hidden = _Client({
        'old': ['a'],
      })..bucket = true;
      // On a bucket every name answers, as an empty folder.
      await rename(hidden, 'old', 'new');
      expect(hidden.moves, ['old -> new']);

      final offline = _Client({
        'old': ['a'],
      })..probeError = RcloneException('operations/list', 'no such host');
      await expectLater(rename(offline, 'old', 'new'), _fails('check'));
      expect(offline.moves, isEmpty);
    });

    test('changes case through another name only where it has to', () async {
      final same = _Client({
        'photos': ['a'],
      }, ignoresCase: true);
      await rename(same, 'photos', 'Photos');
      expect(same.dirs, {
        'Photos': ['a'],
      });
      expect(same.moves, hasLength(2));

      final apart = _Client({
        'photos': ['a'],
      });
      await rename(apart, 'photos', 'Photos');
      expect(apart.moves, ['photos -> Photos']);
    });

    test('gets its name back when the second step fails', () async {
      final client = _Client({
        'photos': ['a', 'b'],
      }, ignoresCase: true)..failAt.add(2);
      await expectLater(
        rename(client, 'photos', 'Photos'),
        _fails('no permission'),
      );
      expect(client.dirs, {
        'photos': ['a', 'b'],
      });
    });

    test('says where it is when it cannot be moved back', () async {
      final client = _Client({
        'photos': ['a'],
      }, ignoresCase: true)..failAt.addAll([2, 3]);
      await expectLater(
        rename(client, 'photos', 'Photos'),
        _fails('is now called "airclone-rename-'),
      );
      expect(client.dirs.values.single, ['a']);
    });

    test('a failure half way names both places and deletes nothing', () async {
      final client = _Client({
        'old': ['a', 'b'],
      })..halfAt.add(1);
      await expectLater(
        rename(client, 'old', 'new'),
        _fails('split between "old" and "new". (connection lost)'),
      );
      expect(client.dirs, {
        'old': ['b'],
        'new': ['a'],
      });
    });

    test('a move that skipped something is not a success', () async {
      final client = _Client({
        'old': ['a', 'b'],
      })..skipAt.add(1);
      await expectLater(
        rename(client, 'old', 'new'),
        _fails('Not everything was moved'),
      );
    });

    test('outlives a few unanswered status calls', () async {
      final client = _Client({'old': []})..statusErrors = 2;
      await rename(client, 'old', 'new');
      expect(client.dirs.keys, ['new']);
    });

    test('is not moved back while the engine may still be busy', () async {
      final client = _Client(
        {
          'photos': ['a'],
        },
        ignoresCase: true,
      )..startError = RcloneException('sync/move', 'transport error');
      await expectLater(
        rename(client, 'photos', 'Photos'),
        _fails('did not answer'),
      );
      expect(client.moves, isEmpty);
    });

    test('is not moved back after an answer that is no answer', () async {
      // A proxy in front of a remote engine: an error page, or its own status.
      for (final error in [
        const FormatException('<html>'),
        RcloneException('sync/move', 'gateway timeout', statusCode: 504),
      ]) {
        final client = _Client({
          'photos': ['a'],
        }, ignoresCase: true)..startError = error;
        await expectLater(
          rename(client, 'photos', 'Photos'),
          _fails('did not answer'),
        );
      }
      final client = _Client({'old': []})
        ..statusErrors = 2
        ..statusError = const FormatException('<html>');
      await rename(client, 'old', 'new');
      expect(client.dirs.keys, ['new']);
    });

    test('with a backslash is refused on a Windows engine only', () async {
      final windows = _Client({'old': []})..os = 'windows';
      await expectLater(rename(windows, 'old', r'a\b'), _fails('cannot'));
      expect(windows.moves, isEmpty);
      final linux = _Client({'old': []});
      await rename(linux, 'old', r'a\b');
      expect(linux.dirs.keys, [r'a\b']);
    });

    test('that shares its name with a file is told apart by kind', () async {
      _Client make() => _Client({'x': []}, files: ['x']);
      await expectLater(rename(make(), 'x', 'y'), _fails('both a file and'));
      final folder = make();
      await rename(folder, 'x', 'y', isDir: true);
      expect(folder.moves, ['x -> y']);
      expect(folder.movedFiles, isEmpty);
      final file = make();
      await rename(file, 'x', 'y', isDir: false);
      expect(file.moves, isEmpty);
      expect(file.movedFiles, ['x -> y']);
    });
  });

  group('the menu', () {
    Future<void> renameInPane(WidgetTester t, _MenuClient client) async {
      await pumpShell(
        t,
        client: client,
        open: kDrive,
        size: const Size(1400, 900),
        prefs: const {
          'layout_desktop': 'explorer',
          'show_experimental_layouts': true,
        },
      );
      await t.tapAt(t.getCenter(find.text('old')), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      await t.tap(find.text('Rename'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, 'new');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
    }

    testWidgets('shows the folder under its new name', (t) async {
      await renameInPane(t, _MenuClient({'old': <String>[]}));
      expect(find.text('new'), findsOneWidget);
      expect(find.text('old'), findsNothing);
      expect(find.textContaining("Couldn't rename"), findsNothing);
    });

    testWidgets('says what went wrong and shows both halves', (t) async {
      await renameInPane(
        t,
        _MenuClient(
          {
            'old': ['a', 'b'],
          },
          halfAt: {1},
        ),
      );
      expect(find.textContaining("Couldn't rename old: Its"), findsOneWidget);
      expect(find.text('old'), findsOneWidget);
      expect(find.text('new'), findsOneWidget);
    });
  });

  // Opt-in, like the engine tests in packages/airclone_rc: set AIRCLONE_RCLONE
  // to an rclone executable. Uses no config, and only its own temp folder.
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group('the real engine', skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory home;
    late FileOps ops;
    setUp(() {
      home = Directory.systemTemp.createTempSync('airclone-rename');
      Directory('${home.path}/p/old/sub/none').createSync(recursive: true);
      Directory('${home.path}/p/hollow').createSync();
      File('${home.path}/p/old/a.txt').writeAsStringSync('a');
      File('${home.path}/p/old/sub/b.txt').writeAsStringSync('b');
      ops = _container(_LiveClient(exe)).read(fileOpsProvider);
    });
    tearDown(() => home.deleteSync(recursive: true));

    List<String> tree() => [
      for (final e in Directory('${home.path}/p').listSync(recursive: true))
        e.path.substring(home.path.length + 3).replaceAll(r'\', '/'),
    ]..sort();
    List<String> under(String n) =>
        ['hollow', n, '$n/a.txt', '$n/sub', '$n/sub/b.txt', '$n/sub/none']
          ..sort();

    test('renames in place, whichever way the disk is written', () async {
      final root = home.path.replaceAll(r'\', '/');
      final p = Remote(name: 'd', type: 'local', fs: '$root/', isLocal: true);
      await ops.rename(p, 'p/old', 'new');
      expect(tree(), under('new'));
      await ops.rename(p, 'p/new', 'New');
      expect(tree(), under('New'));
      final bare = Remote(
        name: 'd',
        type: 'local',
        fs: '$root/p',
        isLocal: true,
      );
      await ops.rename(bare, 'New', "it's a, b=c.");
      expect((await ops.isRootEmpty(folderFs(bare, "it's a, b=c."))), isFalse);
      await ops.rename(bare, "it's a, b=c.", 'old');
      await ops.rename(bare, 'hollow', 'Hollow');
      expect(tree(), containsAll(['Hollow', 'old/sub/none', 'old/sub/b.txt']));
    });

    test('renames inside a crypt remote', () async {
      final obscured = await Process.run(exe, ['obscure', 'test']);
      final root = home.path.replaceAll(r'\', '/');
      final crypt = Remote(
        name: 'c',
        type: 'crypt',
        fs: ":crypt,remote='$root/c',password='${'${obscured.stdout}'.trim()}':",
      );
      await ops.newFolder(crypt, '', 'old');
      await ops.newFolder(crypt, 'old', 'none');
      await ops.rename(crypt, 'old', 'Old');
      await ops.rename(crypt, 'Old', 'new');
      expect(await ops.isRootEmpty(folderFs(crypt, 'new')), isFalse);
      expect(await ops.isRootEmpty(folderFs(crypt, 'old')), isNull);
    });
  });
}

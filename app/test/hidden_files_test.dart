import 'dart:async';
import 'dart:io';

import 'package:airclone/src/native/native_probes.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/arranged_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/hidden_files.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

const _drive = Remote(name: 'work', type: 'drive', fs: 'work:');
const _disk = Remote(name: 'C:', type: 'local', fs: 'C:/', isLocal: true);
const _home = Remote(name: 'home', type: 'local', fs: '/home/', isLocal: true);

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 1,
};

class _Client implements RcloneClient {
  final folders = <String, List<Map<String, dynamic>>>{
    '': [
      _entry('.git', dir: true),
      _entry('Docs', dir: true),
      _entry('.env'),
      _entry('a.txt'),
      _entry('b.txt'),
      _entry('Desktop.ini'),
      _entry('Thumbs.db'),
    ],
    'Docs': [_entry('Docs/.secret'), _entry('Docs/a note.txt')],
    '.git': [_entry('.git/a config')],
  };

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    if (method == 'operations/list') {
      final all = (p['opt'] as Map?)?['recurse'] == true;
      return {
        'list': all
            ? [for (final f in folders.values) ...f]
            : folders[p['remote']] ?? const [],
      };
    }
    return switch (method) {
      'job/status' => {
        'finished': true,
        'success': true,
        'output': {
          'list': [for (final f in folders.values) ...f],
        },
      },
      _ => p['_async'] == true ? {'jobid': 1} : {},
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _Client());
}

/// Lets everything that is on its way arrive.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

ProviderContainer _container({
  bool shown = false,
  AppLayout layout = AppLayout.explorer,
  HiddenFlagsReader? flags,
}) {
  SharedPreferences.setMockInitialValues({});
  final c = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(_Engine.new),
      hiddenFlagsProvider.overrideWithValue(flags),
    ],
  );
  addTearDown(c.dispose);
  c.read(arrangedLayoutProvider.notifier).state = layout;
  c
      .read(layoutOptionsProvider.notifier)
      .change((o) => o.copyWith(hiddenItems: shown));
  c.listen(browserAProvider, (_, _) {});
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<String> names(List<RcloneFile> files) => [for (final f in files) f.name];

  Future<void> hide(ProviderContainer c, bool hide) async {
    c
        .read(layoutOptionsProvider.notifier)
        .change((o) => o.copyWith(hiddenItems: !hide));
    await _settle();
  }

  group('what is hidden', () {
    bool hidden(Remote on, String name, {Set<String>? flags}) => HiddenItems(
      mode: HiddenMode.show,
      flagged: {'x': ?flags},
    ).holds(on, 'x', name);

    test('on a remote: a leading dot and the files Windows leaves behind', () {
      for (final name in [
        '.git',
        'desktop.ini',
        'Desktop.INI',
        'Thumbs.db',
        r'$RECYCLE.BIN',
        'System Volume Information',
      ]) {
        expect(hidden(_drive, name), isTrue, reason: name);
      }
      for (final name in ['a.txt', 'my.desktop.ini', 'thumbs', r'$x']) {
        expect(hidden(_drive, name), isFalse, reason: name);
      }
    });

    test('on a Mac or Linux disk: a leading dot', () {
      expect(hidden(_home, '.bashrc'), isTrue);
      expect(hidden(_home, 'desktop.ini'), isFalse);
    });

    test('on a Windows disk: what Windows says, and a dot means nothing', () {
      expect(hidden(_disk, '.gitignore', flags: {'secret'}), isFalse);
      expect(hidden(_disk, 'secret', flags: {'secret'}), isTrue);
      expect(hidden(_disk, 'desktop.ini', flags: {}), isFalse);
      // Not asked, or it could not be: nothing but the well-known names.
      expect(hidden(_disk, '.gitignore'), isFalse);
      expect(hidden(_disk, 'desktop.ini'), isTrue);
      const share = Remote(
        name: 'nas',
        type: 'local',
        fs: '//nas/x/',
        isLocal: true,
      );
      expect(hidden(share, '.gitignore'), isFalse);
    });

    test('nothing in a layout that does not know of it', () {
      expect(const HiddenItems().holds(_drive, '', '.git'), isFalse);
    });
  });

  test(
    'left out: not listed and not selected, but still a taken name',
    () async {
      final c = _container();
      final pane = c.read(browserAProvider.notifier);
      BrowserState state() => c.read(browserAProvider);
      await pane.open(_drive);

      expect(names(state().visibleEntries), ['Docs', 'a.txt', 'b.txt']);
      expect(state().leftOutIn(''), 4);
      pane.selectAll();
      expect(state().selected, {'Docs', 'a.txt', 'b.txt'});
      expect(names(selectionGroups(state()).single.files), [
        'Docs',
        'a.txt',
        'b.txt',
      ]);
      pane.setSelection({'.env', 'a.txt'});
      expect(state().selected, {'a.txt'});
      pane.toggleSelect('.env');
      expect(names(state().selectedEntries), ['a.txt']);
      pane
        ..setSelection({'a.txt'})
        ..invertSelection();
      expect(state().selected, {'Docs', 'b.txt'});
      expect(state().knownNames, contains('.env'));
      pane.setFilter('.env');
      expect(state().visibleEntries, isEmpty);
    },
  );

  test(
    'switching them off deselects them, also in a tab at the back',
    () async {
      final c = _container(shown: true);
      final pane = c.read(browserAProvider.notifier);
      BrowserState state() => c.read(browserAProvider);
      await pane.open(_drive);
      expect(names(state().visibleEntries), hasLength(7));
      expect(state().leftOutIn(''), 0);
      pane.selectAll();
      expect(state().selected, hasLength(7));
      pane.newTab();
      await pane.open(_drive);
      pane.setSelection({'.env', 'b.txt'});

      await hide(c, true);
      expect(state().selected, {'b.txt'});
      pane.switchTab(0);
      expect(state().selected, {'Docs', 'a.txt', 'b.txt'});
      // They do not come back with the files.
      await hide(c, false);
      expect(state().selected, {'Docs', 'a.txt', 'b.txt'});
    },
  );

  test('in the tree a hidden folder goes with everything in it', () async {
    final c = _container(shown: true);
    final pane = c.read(browserAProvider.notifier);
    BrowserState state() => c.read(browserAProvider);
    await pane.open(_drive);
    pane.setViewMode(ViewMode.tree);
    await pane.expandNode('.git');
    await pane.expandNode('Docs');
    pane.selectAll();
    expect(state().tree.selected, containsAll(['.git/a config', '.git']));

    await hide(c, true);
    expect(state().tree.selected, {
      'Docs',
      'Docs/a note.txt',
      'a.txt',
      'b.txt',
    });
    pane.selectAll();
    expect(state().tree.selected, {
      'Docs',
      'Docs/a note.txt',
      'a.txt',
      'b.txt',
    });
    expect(state().leftOutIn('Docs'), 1);
  });

  group('in columns, as macOS Style has them,', () {
    Future<(ProviderContainer, BrowserController)> open({
      bool shown = false,
      Remote remote = _drive,
      HiddenFlagsReader? flags,
    }) async {
      final c = _container(shown: shown, layout: AppLayout.mac, flags: flags);
      final pane = c.read(browserAProvider.notifier);
      await pane.open(remote);
      pane.setViewMode(ViewMode.columns);
      await _settle();
      return (c, pane);
    }

    List<String> rows(ProviderContainer c, [String folder = '']) =>
        names(c.read(browserAProvider).columns!.rowsIn(folder)!);

    test('what is left out is in no column and in no selection', () async {
      final (c, pane) = await open();
      BrowserState state() => c.read(browserAProvider);
      expect(rows(c), ['Docs', 'a.txt', 'b.txt']);
      expect(state().leftOutIn(''), 4);
      expect(state().knownNamesIn(''), contains('.env'));
      pane.selectAll();
      expect(state().tree.selected, {'Docs', 'a.txt', 'b.txt'});
      pane
        ..clickInColumns('a.txt')
        ..invertSelection();
      expect(state().tree.selected, {'Docs', 'b.txt'});
      pane.clickInColumns('.env');
      expect(state().tree.selected, isNot(contains('.env')));
      // Another column, listed now.
      pane.clickInColumns('Docs');
      await _settle();
      expect(rows(c, 'Docs'), ['a note.txt']);
      expect(state().leftOutIn('Docs'), 1);
      // A filter comes on top, and goes again.
      pane.setFilter('e');
      expect(rows(c, 'Docs'), ['a note.txt']);
      pane.setFilter('secret');
      expect(rows(c, 'Docs'), isEmpty);
      pane.setFilter('');
      expect(rows(c, 'Docs'), ['a note.txt']);
      expect(rows(c), ['Docs', 'a.txt', 'b.txt']);
    });

    test('switching them off deselects them, also in a tab behind', () async {
      final (c, pane) = await open(shown: true);
      BrowserState state() => c.read(browserAProvider);
      expect(rows(c), hasLength(7));
      pane.selectAll();
      expect(state().tree.selected, hasLength(7));
      pane.newTab();
      await pane.open(_drive);
      pane.setViewMode(ViewMode.columns);
      await _settle();
      pane.clickInColumns('.env');
      expect(state().tree.selected, {'.env'});

      await hide(c, true);
      expect(state().tree.selected, isEmpty);
      expect(state().selectionCount, 0);
      pane.switchTab(0);
      expect(rows(c), ['Docs', 'a.txt', 'b.txt']);
      expect(state().tree.selected, {'Docs', 'a.txt', 'b.txt'});
      await hide(c, false);
      expect(rows(c), hasLength(7));
      expect(state().tree.selected, {'Docs', 'a.txt', 'b.txt'});
    });

    test('from another view and back, none comes along', () async {
      final (c, pane) = await open(shown: true);
      BrowserState state() => c.read(browserAProvider);
      pane
        ..setViewMode(ViewMode.grid)
        ..setSelection({'.env', 'a.txt'});
      await hide(c, true);
      pane.setViewMode(ViewMode.columns);
      await _settle();
      expect(state().tree.selected, {'a.txt'});
      expect(rows(c), ['Docs', 'a.txt', 'b.txt']);
      pane.setViewMode(ViewMode.grid);
      expect(names(state().visibleEntries), ['Docs', 'a.txt', 'b.txt']);
    });

    test('a file renamed to a hidden name is not selected any more', () async {
      final (c, pane) = await open();
      pane.clickInColumns('a.txt');
      unawaited(pane.entryRenamed('a.txt', '.a.txt'));
      expect(c.read(browserAProvider).tree.selected, isEmpty);
      expect(c.read(browserAProvider).hasSelection, isFalse);
      await _settle();
    });

    test('a hidden folder that is open stays, without its row', () async {
      final (c, pane) = await open(shown: true);
      pane.clickInColumns('.git');
      await _settle();
      await hide(c, true);
      final s = c.read(browserAProvider);
      expect(s.openFolder, '.git');
      expect(s.tree.selected, isEmpty);
      expect(rows(c), ['Docs', 'a.txt', 'b.txt']);
    });

    test('a Windows disk is asked before the rows show', () async {
      final answers = <String, Completer<Map<String, Set<String>>>>{};
      final (c, pane) = await open(
        shown: true,
        remote: _disk,
        flags: (folders) {
          if (folders.single == 'C:/') {
            return Future.value({
              'C:/': {'b.txt'},
            });
          }
          return (answers[folders.single] = Completer()).future;
        },
      );
      await hide(c, true);
      // A leading dot means nothing there.
      expect(rows(c), containsAll(['.env', 'a.txt']));
      expect(rows(c), isNot(contains('b.txt')));
      pane.clickInColumns('Docs');
      await _settle();
      final at = answers.keys.single;
      expect(c.read(browserAProvider).columns!.rowsIn('Docs'), isNull);
      expect(c.read(browserAProvider).openLoading, isTrue);
      answers[at]!.complete({
        at: {'a note.txt'},
      });
      await _settle();
      expect(rows(c, 'Docs'), ['.secret']);
    });
  });

  test('a search says how many it does not show', () async {
    final c = _container();
    final pane = c.read(browserAProvider.notifier);
    PaneSearch search() => c.read(browserAProvider).search;
    await pane.open(_drive);
    pane
      ..setFilter('a')
      ..setSearchScope(SearchScope.subfolders);
    for (var i = 0; i < 400 && search().status != SearchScanStatus.done; i++) {
      await _settle();
    }
    // "a config" is in a hidden folder; Thumbs.db has no "a".
    expect(
      [for (final h in search().hits) h.absPath],
      ['a.txt', 'Docs/a note.txt'],
    );
    expect(search().leftOut, 1);
    await hide(c, false);
    expect([
      for (final h in search().hits) h.absPath,
    ], contains('.git/a config'));
    expect(search().leftOut, 0);
    pane.selectSearchHit('.git/a config');
    await hide(c, true);
    expect(search().selectedPath, isNull);
  });

  test('the Airclone layout lists everything, whatever is chosen', () async {
    final c = _container(layout: AppLayout.airclone);
    final pane = c.read(browserAProvider.notifier);
    await pane.open(_drive);
    expect(c.read(browserAProvider).visibleEntries, hasLength(7));
    pane.selectAll();
    c.read(arrangedLayoutProvider.notifier).state = AppLayout.explorer;
    await _settle();
    expect(c.read(browserAProvider).selected, {'Docs', 'a.txt', 'b.txt'});
  });

  test('a Windows disk is asked once a folder, before its rows show', () async {
    final asked = <List<String>>[];
    final answer = Completer<Map<String, Set<String>>>();
    final c = _container(
      flags: (folders) {
        asked.add(folders);
        return answer.future;
      },
    );
    final pane = c.read(browserAProvider.notifier);
    unawaited(pane.open(_disk));
    await _settle();
    expect(asked, [
      ['C:/'],
    ]);
    expect(c.read(browserAProvider).entries, isEmpty);
    answer.complete({
      'C:/': {'a.txt'},
    });
    await _settle();
    expect(
      names(c.read(browserAProvider).visibleEntries),
      isNot(contains('a.txt')),
    );
    expect(names(c.read(browserAProvider).visibleEntries), contains('.env'));
    expect(asked, hasLength(1));
  });

  test('a search goes by what Windows says now, not by what it said', () async {
    var flags = {'b.txt'};
    final c = _container(
      flags: (folders) async => {for (final f in folders) f: flags},
    );
    final pane = c.read(browserAProvider.notifier);
    BrowserState state() => c.read(browserAProvider);
    await pane.open(_disk);
    expect(names(state().visibleEntries), isNot(contains('b.txt')));
    // No longer hidden, and the folder was not listed again.
    flags = {};
    pane
      ..setFilter('b.txt')
      ..setSearchScope(SearchScope.subfolders);
    for (
      var i = 0;
      i < 400 && state().search.status != SearchScanStatus.done;
      i++
    ) {
      await _settle();
    }
    expect([for (final h in state().search.hits) h.absPath], ['b.txt']);
  });

  test('what one disk hides says nothing about another', () async {
    const other = Remote(name: 'D:', type: 'local', fs: 'D:/', isLocal: true);
    final c = _container(
      flags: (folders) async => {
        // D: cannot be read.
        for (final f in folders)
          if (f.startsWith('C:')) f: {'b.txt'},
      },
    );
    final pane = c.read(browserAProvider.notifier);
    BrowserState state() => c.read(browserAProvider);
    await pane.open(_disk);
    expect(names(state().visibleEntries), isNot(contains('b.txt')));
    await pane.goTo(other, '');
    expect(names(state().visibleEntries), contains('b.txt'));
    pane.back();
    await _settle();
    expect(names(state().visibleEntries), isNot(contains('b.txt')));
    pane.forward();
    await _settle();
    expect(names(state().visibleEntries), contains('b.txt'));
  });

  test('coming from a layout that did not ask, it is asked then', () async {
    final c = _container(
      layout: AppLayout.airclone,
      flags: (folders) async => {
        for (final f in folders) f: {'b.txt'},
      },
    );
    final pane = c.read(browserAProvider.notifier);
    await pane.open(_disk);
    pane.setSelection({'a.txt', 'b.txt'});
    c.read(arrangedLayoutProvider.notifier).state = AppLayout.explorer;
    await _settle();
    expect(c.read(browserAProvider).selected, {'a.txt'});
  });

  test('reading the flags of real files', () async {
    final dir = Directory.systemTemp.createTempSync('airclone_hidden_');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final n in ['plain.txt', 'secrèt.txt', 'system.txt', '.dot']) {
      File('${dir.path}/$n').writeAsStringSync('x');
    }
    Process.runSync('attrib', ['+h', '${dir.path}\\secrèt.txt']);
    // Windows lists this one too, as it does folders with an icon of their own.
    Process.runSync('attrib', ['+s', '${dir.path}\\system.txt']);
    final path = dir.path.replaceAll(r'\', '/');
    final found = windowsHiddenNames([path, '$path/none', '$path/']);
    expect(found.keys, [path, '$path/']);
    expect(found[path]!.where((n) => n != '.' && n != '..'), ['secrèt.txt']);
    // As the app asks, off the main thread.
    expect(await compute(windowsHiddenNames, [path]), {path: found[path]});
  }, skip: !Platform.isWindows);
}

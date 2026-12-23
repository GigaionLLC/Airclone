/// The order files have in Linux Style, and what that means for a range, for
/// Select all and for a delete. A wrong answer here deletes the wrong file.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/arranged_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/entry_selection.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/hidden_files.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/state/linux_options.dart';
import 'package:airclone/src/state/view_memory.dart';
import 'package:airclone/src/ui/column_header.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

const _drive = Remote(name: 'work', type: 'drive', fs: 'work:');
const _disk = Remote(name: 'C:', type: 'local', fs: 'C:/', isLocal: true);

RcloneFile _file(
  String name, {
  bool dir = false,
  int size = 1,
  String? modified,
}) => RcloneFile.fromJson({
  'Name': name,
  'Path': name,
  'IsDir': dir,
  'Size': dir ? -1 : size,
  'ModTime': ?modified,
});

Map<String, dynamic> _entry(
  String path, {
  bool dir = false,
  int size = 1,
  String? modified,
}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : size,
  'ModTime': ?modified,
};

class _Client implements RcloneClient {
  final folders = <String, List<Map<String, dynamic>>>{
    '': [
      _entry('Beach', dir: true, modified: '2026-03-01T00:00:00Z'),
      _entry('Work', dir: true, modified: '2026-01-01T00:00:00Z'),
      _entry('.config', dir: true),
      _entry('.profile', size: 5),
      _entry('apple.txt', size: 30, modified: '2026-02-01T00:00:00Z'),
      _entry('coast 10.jpg', size: 10, modified: '2026-05-01T00:00:00Z'),
      _entry('coast 2.jpg', size: 20, modified: '2026-04-01T00:00:00Z'),
      _entry('zebra.pdf', size: -1),
    ],
    'Beach': [
      _entry('Beach/Sub', dir: true),
      _entry('Beach/.hidden'),
      _entry('Beach/a.txt'),
      _entry('Beach/tent.txt'),
    ],
  };

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => method == 'operations/list'
      ? {'list': folders[params?['remote']] ?? const []}
      : {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _Client());
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

ProviderContainer _container({
  AppLayout layout = AppLayout.linux,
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
  c.listen(browserAProvider, (_, _) {});
  return c;
}

/// As `layout_session.dart` changes from one layout to another.
Future<void> _use(ProviderContainer c, AppLayout to) async {
  final from = c.read(arrangedLayoutProvider);
  c.read(arrangedLayoutProvider.notifier).state = to;
  c
      .read(browserAProvider.notifier)
      .changeViewScope(viewScopeOf(from), viewScopeOf(to));
  await _settle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<String> names(Iterable<RcloneFile> files) => [
    for (final f in files) f.name,
  ];

  const byName = [
    'apple.txt',
    'Beach',
    'coast 2.jpg',
    'coast 10.jpg',
    'Work',
    'zebra.pdf',
    '.config',
    '.profile',
  ];

  group('the two sort functions', () {
    final files = [
      _file('b.txt', size: 2),
      _file('Dir', dir: true),
      _file('a.txt', size: 9),
      _file('Zoo', dir: true),
      _file('unknown.doc', size: -1),
    ];

    List<String> classic(SortKey key, bool up, {bool? foldersFirst}) => names(
      [...files]..sort(
        (a, b) => foldersFirst == null
            ? compareRcloneFiles(a, b, key, up)
            : compareRcloneFiles(a, b, key, up, foldersFirst: foldersFirst),
      ),
    );

    test('folders come first unless told otherwise', () {
      for (final up in [true, false]) {
        for (final key in SortKey.values) {
          expect(classic(key, up).take(2).toSet(), {'Dir', 'Zoo'});
          expect(
            names(explorerOrder(files, key: key, ascending: up)).take(2),
            unorderedEquals(['Dir', 'Zoo']),
          );
        }
      }
    });

    test('and stand between the files when told so', () {
      const mixed = ['a.txt', 'b.txt', 'Dir', 'unknown.doc', 'Zoo'];
      expect(classic(SortKey.name, true, foldersFirst: false), mixed);
      expect(
        names(
          explorerOrder(
            files,
            key: SortKey.name,
            ascending: true,
            foldersFirst: false,
          ),
        ),
        mixed,
      );
      expect(
        names(
          explorerOrder(
            files,
            key: SortKey.name,
            ascending: false,
            foldersFirst: false,
          ),
        ),
        mixed.reversed,
      );
    });

    test('a file and a folder with one name have one order', () {
      final twins = [_file('x'), _file('x', dir: true)];
      for (final list in [twins, twins.reversed.toList()]) {
        expect(
          explorerOrder(
            list,
            key: SortKey.name,
            ascending: true,
            foldersFirst: false,
          ).first.isDir,
          isTrue,
        );
        expect(
          ([...list]..sort(
                (a, b) => compareRcloneFiles(
                  a,
                  b,
                  SortKey.name,
                  true,
                  foldersFirst: false,
                ),
              ))
              .first
              .isDir,
          isTrue,
        );
      }
    });
  });

  test(
    'by name: folders between the files, 2 before 10, hidden last',
    () async {
      final c = _container();
      await c.read(browserAProvider.notifier).open(_drive);
      expect(names(c.read(browserAProvider).visibleEntries), byName);
      // The other way round hidden ones are still last.
      c.read(browserAProvider.notifier).setSort(SortKey.name);
      expect(names(c.read(browserAProvider).visibleEntries), [
        ...byName.take(6).toList().reversed,
        '.profile',
        '.config',
      ]);
    },
  );

  test('by size and date: what is not known is last both ways', () async {
    final c = _container();
    final pane = c.read(browserAProvider.notifier);
    await pane.open(_drive);
    List<String> sorted(SortKey key, bool up) {
      pane.setSort(key, ascending: up);
      return names(c.read(browserAProvider).visibleEntries).take(6).toList();
    }

    const noSize = ['Beach', 'Work', 'zebra.pdf'];
    expect(sorted(SortKey.size, true), [
      'coast 10.jpg',
      'coast 2.jpg',
      'apple.txt',
      ...noSize,
    ]);
    expect(sorted(SortKey.size, false), [
      'apple.txt',
      'coast 2.jpg',
      'coast 10.jpg',
      ...noSize,
    ]);
    expect(sorted(SortKey.modified, true), [
      'Work',
      'apple.txt',
      'Beach',
      'coast 2.jpg',
      'coast 10.jpg',
      'zebra.pdf',
    ]);
    expect(sorted(SortKey.modified, false).last, 'zebra.pdf');
    expect(sorted(SortKey.modified, false).first, 'coast 10.jpg');
  });

  test('by type: of the kind the Type column names', () async {
    final c = _container();
    await c.read(browserAProvider.notifier).open(_drive);
    c.read(browserAProvider.notifier).setSort(SortKey.type);
    final shown = names(c.read(browserAProvider).visibleEntries);
    expect(shown.indexOf('Work') - shown.indexOf('Beach'), 1);
    expect(shown.indexOf('coast 10.jpg') - shown.indexOf('coast 2.jpg'), 1);
    // "File" is before "File folder".
    expect(shown.sublist(6), ['.profile', '.config']);
  });

  test('folders before files is a switch, at once and for every tab', () async {
    final c = _container();
    final pane = c.read(browserAProvider.notifier);
    await pane.open(_drive);
    pane.newTab();
    await pane.open(_drive);
    c
        .read(linuxOptionsProvider.notifier)
        .change((o) => o.copyWith(foldersFirst: true));
    await _settle();
    const foldersFirst = [
      'Beach',
      'Work',
      'apple.txt',
      'coast 2.jpg',
      'coast 10.jpg',
      'zebra.pdf',
      '.config',
      '.profile',
    ];
    expect(names(c.read(browserAProvider).visibleEntries), foldersFirst);
    pane.switchTab(0);
    expect(names(c.read(browserAProvider).visibleEntries), foldersFirst);
  });

  test('hidden by Windows: last too, once Windows has said so', () async {
    final c = _container(
      flags: (folders) async => {
        for (final f in folders) f: {'apple.txt'},
      },
    );
    await c.read(browserAProvider.notifier).open(_disk);
    // A dot means nothing on a disk of Windows.
    expect(names(c.read(browserAProvider).visibleEntries).last, 'apple.txt');
    expect(names(c.read(browserAProvider).visibleEntries).first, '.config');
  });

  group('what a delete hits', () {
    Future<ProviderContainer> open({bool hidden = true}) async {
      final c = _container();
      c
          .read(layoutOptionsProvider.notifier)
          .change((o) => o.copyWith(hiddenItems: hidden));
      await c.read(browserAProvider.notifier).open(_drive);
      return c;
    }

    Map<String, Set<String>> targets(ProviderContainer c) => {
      for (final g in selectionGroups(c.read(browserAProvider)))
        g.parentPath: names(g.files).toSet(),
    };

    test('a range is what stands between its ends on the screen', () async {
      final c = await open();
      final order = names(c.read(browserAProvider).visibleEntries);
      final range = EntrySelection.only(
        'Beach',
      ).click(order, 'Work', extend: true);
      expect(range.selected, {'Beach', 'coast 2.jpg', 'coast 10.jpg', 'Work'});
      c.read(browserAProvider.notifier).setSelection(range.selected);
      expect(targets(c), {
        '': {'Beach', 'coast 2.jpg', 'coast 10.jpg', 'Work'},
      });
    });

    test('hidden files off: none of them, by range or Select all', () async {
      final c = await open(hidden: false);
      final pane = c.read(browserAProvider.notifier);
      expect(names(c.read(browserAProvider).visibleEntries), byName.take(6));
      expect(c.read(browserAProvider).leftOutIn(''), 2);
      pane.selectAll();
      expect(targets(c), {'': byName.take(6).toSet()});
      pane.setSelection({'.config', 'Work'});
      expect(targets(c), {
        '': {'Work'},
      });
      pane.clearSelection();
      expect(targets(c), isEmpty);
    });

    test('switched off while they are selected, they are let go', () async {
      final c = await open();
      c.read(browserAProvider.notifier).selectAll();
      expect(targets(c)['']!, contains('.config'));
      c
          .read(layoutOptionsProvider.notifier)
          .change((o) => o.copyWith(hiddenItems: false));
      await _settle();
      expect(targets(c), {'': byName.take(6).toSet()});
    });

    test('a new order moves no file into or out of the selection', () async {
      final c = await open();
      final pane = c.read(browserAProvider.notifier)
        ..setSelection({'Beach', 'zebra.pdf'});
      for (final key in SortKey.values) {
        pane.setSort(key);
        expect(targets(c), {
          '': {'Beach', 'zebra.pdf'},
        }, reason: key.name);
      }
      c
          .read(linuxOptionsProvider.notifier)
          .change((o) => o.copyWith(foldersFirst: true));
      await _settle();
      expect(targets(c), {
        '': {'Beach', 'zebra.pdf'},
      });
    });

    test('in an opened folder: that folder, never the pane\'s', () async {
      final c = await open(hidden: false);
      final pane = c.read(browserAProvider.notifier);
      c
          .read(linuxOptionsProvider.notifier)
          .change((o) => o.copyWith(foldersOpen: true));
      await _settle();
      expect(c.read(browserAProvider).viewMode, ViewMode.tree);
      await pane.expandNode('Beach');
      final rows = [
        for (final r in c.read(browserAProvider).treeRows)
          if (r.isEntry) r.path,
      ];
      expect(rows, [
        'apple.txt',
        'Beach',
        'Beach/a.txt',
        'Beach/Sub',
        'Beach/tent.txt',
        'coast 2.jpg',
        'coast 10.jpg',
        'Work',
        'zebra.pdf',
      ]);
      pane
        ..selectTreeOnly('Beach/a.txt')
        ..toggleTreeSelect('Beach/tent.txt');
      expect(targets(c), {
        'Beach': {'a.txt', 'tent.txt'},
      });
      // Closed again they are not on screen, and not selected.
      pane.collapseNode('Beach');
      expect(targets(c), isEmpty);
    });
  });

  group('folders that open in place', () {
    test('are a switch: a list without it, a tree with it', () async {
      final c = _container();
      final pane = c.read(browserAProvider.notifier);
      await pane.open(_drive);
      pane.setViewMode(ViewMode.tree);
      expect(c.read(browserAProvider).viewMode, ViewMode.list);
      pane.setSelection({'Work'});
      void folds(bool on) => c
          .read(linuxOptionsProvider.notifier)
          .change((o) => o.copyWith(foldersOpen: on));
      folds(true);
      await _settle();
      expect(c.read(browserAProvider).viewMode, ViewMode.tree);
      expect(c.read(browserAProvider).tree.selected, {'Work'});
      await pane.expandNode('Beach');
      pane.toggleTreeSelect('Beach/a.txt');
      folds(false);
      await _settle();
      final s = c.read(browserAProvider);
      expect(s.viewMode, ViewMode.list);
      // Not "a.txt" of the open folder.
      expect(s.selected, {'Work'});
    });

    test('do nothing to the grid, nor to another layout', () async {
      final c = _container();
      final pane = c.read(browserAProvider.notifier);
      await pane.open(_drive);
      pane.setViewMode(ViewMode.grid);
      void folds(bool on) => c
          .read(linuxOptionsProvider.notifier)
          .change((o) => o.copyWith(foldersOpen: on));
      folds(true);
      await _settle();
      expect(c.read(browserAProvider).viewMode, ViewMode.grid);
      await _use(c, AppLayout.airclone);
      pane.setViewMode(ViewMode.list);
      folds(false);
      folds(true);
      await _settle();
      expect(c.read(browserAProvider).viewMode, ViewMode.list);
    });
  });

  group('the other layouts', () {
    test('sort as before, whatever is chosen here', () async {
      final wanted = <AppLayout, List<String>>{};
      for (final foldersFirst in [false, true]) {
        for (final layout in AppLayout.values) {
          if (layout == AppLayout.linux) continue;
          final c = _container(layout: layout);
          c
              .read(linuxOptionsProvider.notifier)
              .change((o) => o.copyWith(foldersFirst: foldersFirst));
          await c.read(browserAProvider.notifier).open(_drive);
          final shown = names(c.read(browserAProvider).entries);
          expect(shown, [
            '.config',
            'Beach',
            'Work',
            '.profile',
            'apple.txt',
            'coast 10.jpg',
            'coast 2.jpg',
            'zebra.pdf',
          ], reason: '$layout');
          expect(wanted.putIfAbsent(layout, () => shown), shown);
        }
      }
    });

    test('going round all of them keeps folder, order and selection', () async {
      final c = _container(layout: AppLayout.airclone);
      final pane = c.read(browserAProvider.notifier);
      await pane.open(_drive);
      final before = names(c.read(browserAProvider).entries);
      pane.setSelection({'Beach', 'apple.txt'});
      for (final to in [
        AppLayout.linux,
        AppLayout.mac,
        AppLayout.linux,
        AppLayout.explorer,
        AppLayout.linux,
        AppLayout.airclone,
      ]) {
        await _use(c, to);
        final s = c.read(browserAProvider);
        expect(s.remote, _drive);
        expect(
          {for (final g in selectionGroups(s)) ...names(g.files)},
          {'Beach', 'apple.txt'},
          reason: '$to',
        );
        if (to == AppLayout.linux) expect(names(s.entries), byName);
      }
      expect(names(c.read(browserAProvider).entries), before);
    });

    test('never get an order or a size they do not have', () async {
      final c = _container();
      final pane = c.read(browserAProvider.notifier);
      await pane.open(_drive);
      pane
        ..setSort(SortKey.type)
        ..setViewMode(ViewMode.grid)
        ..setGridSize(256);
      await _use(c, AppLayout.airclone);
      expect(c.read(browserAProvider).sortKey, SortKey.name);
      expect(c.read(browserAProvider).gridSize, 180);
      await _use(c, AppLayout.linux);
      expect(c.read(browserAProvider).sortKey, SortKey.type);
      expect(c.read(browserAProvider).gridSize, 256);
    });
  });

  group('sizes', () {
    test('48 to 256 here, 80 to 180 elsewhere; the list has its own', () async {
      final c = _container();
      final pane = c.read(browserAProvider.notifier);
      await pane.open(_drive);
      pane.setGridSize(10);
      expect(c.read(browserAProvider).gridSize, 48);
      pane.setGridSize(999);
      expect(c.read(browserAProvider).gridSize, 256);
      expect(c.read(browserAProvider).listSize, 32);
      pane.setListSize(64);
      expect(c.read(browserAProvider).listSize, 64);
      expect(c.read(browserAProvider).gridSize, 256);
      // Remembered for the remote.
      await pane.open(_disk);
      pane.setListSize(16);
      await pane.open(_drive);
      expect(c.read(browserAProvider).listSize, 64);
      c.read(arrangedLayoutProvider.notifier).state = AppLayout.airclone;
      pane.setGridSize(999);
      expect(c.read(browserAProvider).gridSize, 180);
    });

    test('what was stored before there was a size for the list', () {
      final old = ViewPref.fromJson({'viewMode': 'grid', 'gridSize': 96});
      expect(old.listSize, 32);
      expect(ViewPref.fromJson(old.toJson()).gridSize, 96);
    });
  });
}

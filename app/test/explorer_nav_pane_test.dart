import 'dart:async';
import 'dart:convert';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/skin.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_row.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_tree.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/side_open.dart';
import 'support/explorer_names.dart';
import 'support/explorer_shot.dart';

const _drive = Remote(name: 'work', type: 'drive', fs: 'work:');
const _nas = Remote(name: 'Old NAS', type: 'sftp', fs: 'nas:');
const _c = LocalLocation(
  remote: Remote(name: 'Disk (C:)', type: 'local', fs: 'C:/', isLocal: true),
  kind: LocalKind.drive,
);
const _docs = LocalLocation(
  remote: Remote(
    name: 'Documents',
    type: 'local',
    fs: 'C:/Users/me/Documents/',
    isLocal: true,
  ),
  kind: LocalKind.documents,
);
const _pictures = LocalLocation(
  remote: Remote(
    name: 'Pictures',
    type: 'local',
    fs: 'C:/Users/me/Pictures/',
    isLocal: true,
  ),
  kind: LocalKind.pictures,
);

/// Folders by "fs path". A listing in [held] waits until it is let go.
class _Client implements RcloneClient {
  final asked = <String>[];
  final folders = <String, List<String>>{
    'work: ': ['Photos', 'Invoices', 'Report 10', 'Report 2'],
    'work: Photos': ['2025', '2026'],
    'work: Invoices': [],
    ':local,copy_links=true:C:/ ': ['Program Files', 'Users'],
    ':local,copy_links=true:C:/ Users': ['me'],
    ':local,copy_links=true:C:/ Users/me': ['Documents', 'Pictures'],
  };
  final held = <String, Completer<void>>{};

  /// Listings for the pane itself, not for the navigation pane.
  bool _isTree(Map<String, dynamic> p) => (p['opt'] as Map)['dirsOnly'] == true;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/list') return {};
    final at = '${params!['fs']} ${params['remote']}';
    if (_isTree(params)) {
      asked.add(at);
      await held[at]?.future;
    }
    final names = folders[at];
    if (names == null) throw Exception('dial tcp: no route to host');
    final path = params['remote'] as String;
    return {
      'list': [
        for (final n in names)
          {'Name': n, 'Path': joinPath(path, n), 'IsDir': true, 'Size': -1},
      ],
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this.client);
  final RcloneClient client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: client);
}

class _Locations extends UserLocations {
  @override
  List<LocalLocation> build() => const [_docs, _pictures];
}

class _Favorites extends BookmarksController {
  @override
  List<Bookmark> build() => const [
    Bookmark(name: 'work', type: 'drive', fs: 'work:', path: 'Photos/2026'),
  ];
}

class _Jobs extends JobsController {
  @override
  List<Job> build() => const [];
  void put(JobStatus status) => state = [
    Job(id: 1, type: JobType.copy, source: 'a', dest: 'b', status: status),
  ];
}

Future<(ProviderContainer, _Client)> _pump(
  WidgetTester t, {
  Brightness brightness = Brightness.light,
  bool realFont = false,
  ExplorerPlaceMenu? onMenu,
  VoidCallback? onAddRemote,
  ExplorerPlaceDrop? onDrop,
  Map<String, Object>? prefs = kSideOpen,
  List<Remote> remotes = const [_nas, _drive],
  _Client? on,
  bool settle = true,
}) async {
  // Null is the next start on the same computer.
  if (prefs != null) SharedPreferences.setMockInitialValues(prefs);
  t.view.physicalSize = const Size(260, 620);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final client = on ?? _Client();
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        engineControllerProvider.overrideWith(() => _Engine(client)),
        remotesProvider.overrideWith((_) => [...remotes, localHomeRemote()]),
        userLocationsProvider.overrideWith(_Locations.new),
        drivesProvider.overrideWithValue(const [_c]),
        bookmarksProvider.overrideWith(_Favorites.new),
        jobsControllerProvider.overrideWith(_Jobs.new),
      ],
      child: RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(Skin.windows, brightness),
          // The test font is twice as wide as a real one, which cuts labels short.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(realFont ? 1 : 0.5)),
            child: child!,
          ),
          home: Scaffold(
            body: Row(
              children: [
                ExplorerNavPane(
                  onMenu: onMenu,
                  onAddRemote: onAddRemote,
                  onDrop: onDrop,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  settle ? await t.pumpAndSettle() : await t.pump();
  return (
    ProviderScope.containerOf(t.element(find.byType(ExplorerNavPane))),
    client,
  );
}

Finder _row(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byType(ExplorerNavPaneRow),
);

/// The fold arrow of the row [label].
Future<void> _fold(WidgetTester t, String label) async {
  await t.tap(
    find.descendant(
      of: _row(label).first,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Tooltip && (w.message == 'Expand' || w.message == 'Collapse'),
      ),
    ),
  );
  await t.pump();
}

List<String> _labels(WidgetTester t) => [
  for (final r in t.widgetList<ExplorerNavPaneRow>(
    find.byType(ExplorerNavPaneRow),
  ))
    r.item.label,
];

String _current(WidgetTester t) => t
    .widgetList<ExplorerNavPaneRow>(find.byType(ExplorerNavPaneRow))
    .singleWhere((r) => r.current)
    .item
    .id;

Future<Map<String, dynamic>> _saved() async =>
    jsonDecode(
          (await SharedPreferences.getInstance()).getString('side_tree_v1')!,
        )
        as Map<String, dynamic>;

const _follows = {'layout_options_v1': '{"showOpenFolder":true}'};

void main() {
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  group('what stays open', () {
    testWidgets('a new user finds This PC closed, the clouds open', (t) async {
      final (_, client) = await _pump(t, prefs: {});
      expect(_labels(t), [
        'Quick access',
        '2026',
        'Documents',
        'Pictures',
        'This PC',
        'Cloud',
        'Old NAS',
        'work',
        'Add a remote',
        'Quick Connect',
      ]);
      expect(client.asked, isEmpty);
    }, variant: windows);

    testWidgets('each group, cloud and folder is as it was left', (t) async {
      await _pump(t, prefs: {});
      await _fold(t, 'This PC');
      await _fold(t, 'Quick access');
      await _fold(t, 'work');
      await t.pumpAndSettle();
      await _fold(t, 'Photos');
      await t.pumpAndSettle();
      final before = _labels(t);
      expect(
        before,
        containsAllInOrder(['Disk (C:)', 'work', 'Photos', '2025']),
      );
      expect(before, isNot(contains('Documents')));

      final (_, client) = await _pump(t, prefs: null);
      expect(_labels(t), before);
      expect(client.asked, ['work: ', 'work: Photos']);

      await _fold(t, 'Cloud');
      await _fold(t, 'This PC');
      final (_, quiet) = await _pump(t, prefs: null);
      expect(_labels(t), ['Quick access', 'This PC', 'Cloud']);
      expect(quiet.asked, isEmpty, reason: 'nothing of it is on the screen');

      // What was open in a closed group is still open in it.
      await _fold(t, 'Cloud');
      await t.pumpAndSettle();
      expect(
        _labels(t),
        containsAllInOrder(['work', 'Photos', '2025', '2026']),
      );
    }, variant: windows);

    testWidgets('one folder at a time, also of two clouds', (t) async {
      final client = _Client()..folders['nas: '] = ['backups'];
      await _pump(t, on: client);
      await _fold(t, 'work');
      await _fold(t, 'Old NAS');
      await t.pumpAndSettle();
      final next = _Client()..folders['nas: '] = ['backups'];
      next.held['nas: '] = Completer();
      await _pump(t, prefs: null, on: next, settle: false);
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      expect(next.asked, ['nas: ']);
      // It never answers: the other one does not wait for ever.
      await t.pump(const Duration(seconds: 20));
      await t.pumpAndSettle();
      expect(next.asked, ['nas: ', 'work: ']);
      expect(_labels(t), contains('Invoices'));
      expect(find.text('Could not load'), findsNothing);
    }, variant: windows);

    testWidgets('a cloud that is away is closed, without a word, and open '
        'again next time', (t) async {
      final client = _Client()..folders['nas: '] = ['backups'];
      await _pump(t, on: client);
      await _fold(t, 'Old NAS');
      await t.pumpAndSettle();
      expect(find.text('backups'), findsOneWidget);

      await _pump(t, prefs: null);
      expect(find.text('Could not load'), findsNothing);
      expect(find.text('backups'), findsNothing);
      // Asked for, it does say why.
      await _fold(t, 'Old NAS');
      await t.pumpAndSettle();
      expect(find.text('Could not load'), findsOneWidget);

      await _pump(t, prefs: null, on: client);
      expect(find.text('backups'), findsOneWidget);
    }, variant: windows);

    testWidgets('a removed cloud leaves nothing behind', (t) async {
      final (box, _) = await _pump(t);
      await _fold(t, 'work');
      await _fold(t, 'Disk (C:)');
      await t.pumpAndSettle();
      expect((await _saved())['rows'], ['cloud|@work:', 'pc|c:']);
      box.updateOverrides([
        engineControllerProvider.overrideWith(() => _Engine(_Client())),
        remotesProvider.overrideWith((_) => [_nas, localHomeRemote()]),
        userLocationsProvider.overrideWith(_Locations.new),
        drivesProvider.overrideWithValue(const [_c]),
        bookmarksProvider.overrideWith(_Favorites.new),
        jobsControllerProvider.overrideWith(_Jobs.new),
      ]);
      box.invalidate(remotesProvider);
      await t.pumpAndSettle();
      expect((await _saved())['rows'], ['pc|c:']);
    }, variant: windows);

    testWidgets('a server of Quick Connect is not written down', (t) async {
      const quick = Remote(
        name: 'example.org',
        type: 'sftp',
        fs: 'quick:',
        temporary: true,
      );
      final client = _Client()..folders['quick: '] = ['public'];
      await _pump(t, prefs: {}, remotes: [quick, _drive], on: client);
      await _fold(t, 'example.org');
      await t.pumpAndSettle();
      expect(find.text('public'), findsOneWidget);
      final p = await SharedPreferences.getInstance();
      expect('${p.get('side_tree_v1')}', isNot(contains('quick')));
    }, variant: windows);

    testWidgets('nonsense in the settings is like nothing', (t) async {
      for (final bad in <Object>['{', '[]', '{"groups":3,"rows":{}}', 7]) {
        await _pump(t, prefs: {'side_tree_v1': bad});
        expect(_labels(t), contains('work'), reason: '$bad');
        expect(_labels(t), isNot(contains('Disk (C:)')), reason: '$bad');
      }
    }, variant: windows);
  });

  group('the open folder', () {
    Future<void> goTo(ProviderContainer box, Remote remote, String path) =>
        box.read(paneProvider(0).notifier).goTo(remote, path);

    testWidgets('is only marked unless the setting is on', (t) async {
      final (box, client) = await _pump(t, prefs: {});
      await goTo(box, _drive, 'Photos/2025');
      await t.pumpAndSettle();
      expect(_current(t), 'cloud|@work:');
      expect(client.asked, isEmpty);
    }, variant: windows);

    testWidgets('is shown, and that is not remembered', (t) async {
      final (box, client) = await _pump(t, prefs: _follows);
      await goTo(box, _drive, 'Photos/2025');
      await t.pumpAndSettle();
      expect(_current(t), 'cloud|@work:/Photos/2025');
      expect(client.asked, ['work: ', 'work: Photos']);
      await goTo(box, _c.remote, 'Users/me');
      await t.pumpAndSettle();
      expect(_current(t), 'pc|c:/users/me');
      // What was open before stays.
      expect(_labels(t), contains('2025'));
      final p = await SharedPreferences.getInstance();
      expect(p.get('side_tree_v1'), isNull);
    }, variant: windows);

    testWidgets('stays closed when it is closed by hand', (t) async {
      final (box, _) = await _pump(t, prefs: _follows);
      await goTo(box, _drive, 'Photos/2025');
      await t.pumpAndSettle();
      await _fold(t, 'work');
      await t.pumpAndSettle();
      expect(_current(t), 'cloud|@work:');
      await goTo(box, _drive, 'Invoices');
      await t.pumpAndSettle();
      expect(_current(t), 'cloud|@work:/Invoices');
    }, variant: windows);

    testWidgets('without a row, or in a cloud that is away', (t) async {
      final (box, client) = await _pump(t, prefs: _follows);
      await goTo(box, _drive, 'Photos/secret/deep');
      await t.pumpAndSettle();
      expect(_current(t), 'cloud|@work:/Photos');
      client.asked.clear();
      await goTo(box, _nas, 'backups');
      await t.pumpAndSettle();
      expect(_current(t), 'cloud|@nas:');
      expect(client.asked, ['nas: ']);
      expect(find.text('Could not load'), findsNothing);
    }, variant: windows);
  });

  testWidgets('shows pins, disks and remotes and lists nothing', (t) async {
    final (_, client) = await _pump(t);
    expect(_labels(t), [
      'Quick access',
      '2026',
      'Documents',
      'Pictures',
      'This PC',
      'Disk (C:)',
      'Cloud',
      'Old NAS',
      'work',
      'Add a remote',
      'Quick Connect',
    ]);
    expect(client.asked, isEmpty);
  }, variant: windows);

  testWidgets('unfolding lists once, sorted, and keeps the answer', (t) async {
    final (_, client) = await _pump(t);
    await _fold(t, 'work');
    await t.pumpAndSettle();
    expect(_labels(t).skip(9), [
      'Invoices',
      'Photos',
      'Report 2',
      'Report 10',
      'Add a remote',
      'Quick Connect',
    ]);
    await _fold(t, 'work');
    await _fold(t, 'work');
    await t.pumpAndSettle();
    expect(find.text('Photos'), findsOneWidget);
    expect(client.asked, ['work: ']);
  }, variant: windows);

  testWidgets('asks a remote for one folder at a time', (t) async {
    final (_, client) = await _pump(t);
    await _fold(t, 'work');
    await t.pumpAndSettle();
    client.asked.clear();
    client.held['work: Photos'] = Completer();
    await _fold(t, 'Photos');
    await _fold(t, 'Invoices');
    await _fold(t, 'Disk (C:)');
    await t.pump();
    // The disk is another remote; Invoices waits for Photos.
    expect(client.asked, ['work: Photos', ':local,copy_links=true:C:/ ']);

    // Folding Invoices again takes it out of the queue.
    final tree = ProviderScope.containerOf(
      t.element(find.byType(ExplorerNavPane)),
    ).read(explorerNavTreeProvider.notifier);
    final item = t.widget<ExplorerNavPaneRow>(_row('Invoices')).item;
    tree.collapse(item.id, item.place);
    client.held['work: Photos']!.complete();
    await t.pumpAndSettle();
    expect(client.asked, hasLength(2));
    expect(find.text('2025'), findsOneWidget);
  }, variant: windows);

  testWidgets('a failure shows a row that tries again', (t) async {
    final (_, client) = await _pump(t);
    await _fold(t, 'Old NAS');
    await t.pumpAndSettle();
    expect(find.text('Could not load'), findsOneWidget);
    client.folders['nas: '] = ['backups'];
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('Could not load'), findsNothing);
    expect(find.text('backups'), findsOneWidget);
  }, variant: windows);

  testWidgets('a pane that lists a folder updates it here', (t) async {
    final (box, client) = await _pump(t);
    await _fold(t, 'work');
    await t.pumpAndSettle();
    client.folders['work: '] = ['Renamed'];
    await box.read(browserAProvider.notifier).open(_drive);
    await t.pumpAndSettle();
    expect(find.text('Renamed'), findsOneWidget);
    expect(find.text('Photos'), findsNothing);
    expect(client.asked, ['work: ']);
  }, variant: windows);

  testWidgets('a folder dropped here shows once it is copied', (t) async {
    final (box, client) = await _pump(t);
    await _fold(t, 'work');
    await t.pumpAndSettle();
    box.read(explorerNavTreeProvider.notifier).changesComing(_drive, '');
    final jobs = box.read(jobsControllerProvider.notifier) as _Jobs;
    jobs.put(JobStatus.running);
    client.folders['work: '] = ['Copied', 'Photos'];
    await t.pumpAndSettle();
    expect(find.text('Copied'), findsNothing);
    jobs.put(JobStatus.success);
    await t.pumpAndSettle();
    expect(find.text('Copied'), findsOneWidget);
  }, variant: windows);

  testWidgets('marks where the active pane is', (t) async {
    final (box, _) = await _pump(t);
    expect(_current(t), 'head:pc');
    final pane = box.read(browserAProvider.notifier);
    // On the pin, though the disk holds it too.
    await pane.open(_docs.remote);
    await t.pumpAndSettle();
    expect(_current(t), startsWith('pin:'));
    // The closest folder that is on screen.
    await pane.open(_drive, path: 'Invoices');
    await t.pumpAndSettle();
    expect(_current(t), 'cloud|@work:');
    await _fold(t, 'Cloud');
    await t.pumpAndSettle();
    expect(_current(t), 'head:cloud');
    // A console is not a place, least of all This PC.
    pane.newConsoleTab();
    await t.pumpAndSettle();
    expect(
      t
          .widgetList<ExplorerNavPaneRow>(find.byType(ExplorerNavPaneRow))
          .where((r) => r.current),
      isEmpty,
    );
  }, variant: windows);

  testWidgets('a click opens in the active pane, a middle click in a tab', (
    t,
  ) async {
    final (box, _) = await _pump(t);
    box.read(activePaneProvider.notifier).state = 1;
    await t.tap(find.text('2026'));
    await t.pumpAndSettle();
    expect(box.read(browserBProvider).remote, _drive);
    expect(box.read(browserBProvider).path, 'Photos/2026');
    await t.tap(find.text('This PC'));
    await t.pumpAndSettle();
    expect(box.read(browserBProvider).remote, isNull);

    box.read(windowTabsProvider.notifier).enter();
    await t.tap(find.text('work'), buttons: kMiddleMouseButton);
    await t.pumpAndSettle();
    expect(box.read(windowTabsProvider).tabs.last.label, 'work');
    box.read(windowTabsProvider.notifier).leave();
  }, variant: windows);

  testWidgets('menu, add and drop reach their callbacks', (t) async {
    final got = <String>[];
    await _pump(
      t,
      onMenu: (p, _) => got.add('menu ${p.kind.name} ${p.address}'),
      onAddRemote: () => got.add('add'),
      onDrop: (d, to, {move}) =>
          got.add('drop ${d.files.single.name} ${to.address}'),
    );
    await t.tap(find.text('work'), buttons: kSecondaryMouseButton);
    await t.tap(find.text('Add a remote'));
    const file = RcloneFile(name: 'a.txt', path: 'a.txt', isDir: false);
    t
        .widget<NativePaneDropRegion>(
          find.descendant(
            of: _row('Disk (C:)'),
            matching: find.byType(NativePaneDropRegion),
          ),
        )
        .onDrop!(const PaneDragData(_drive, '', [file]));
    expect(got, ['menu remote @work:', 'add', 'drop a.txt c:']);
  }, variant: windows);

  testWidgets('works from the keyboard', (t) async {
    final (box, _) = await _pump(t);
    await t.tap(find.text('This PC'));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(find.text('Users'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(box.read(browserAProvider).path, 'Program Files');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pumpAndSettle();
    expect(find.text('Users'), findsNothing);
  }, variant: windows);

  test('a folder cannot be dropped where it is or into itself', () {
    const photos = RcloneFile(name: 'Photos', path: 'Photos', isDir: true);
    const files = PaneDragData(_drive, '', [photos]);
    ExplorerPlace at(Remote r, String path) => ExplorerPlace(
      kind: ExplorerPlaceKind.folder,
      remote: r,
      path: path,
      label: path,
    );
    expect(explorerCanDrop(files, at(_drive, '')), isFalse);
    // With Ctrl, which makes a copy beside it.
    expect(explorerCanDrop(files, at(_drive, ''), copies: true), isTrue);
    expect(explorerCanDrop(files, at(_drive, 'Photos'), copies: true), isFalse);
    expect(explorerCanDrop(files, at(_drive, 'Photos')), isFalse);
    expect(explorerCanDrop(files, at(_drive, 'Photos/2026')), isFalse);
    expect(explorerCanDrop(files, at(_drive, 'Photos 2')), isTrue);
    expect(explorerCanDrop(files, at(_nas, '')), isTrue);
    // The same folder reached another way.
    expect(
      explorerCanDrop(
        PaneDragData(_c.remote, 'users/me/Documents', const [photos]),
        at(_docs.remote, ''),
      ),
      isFalse,
    );
  });

  for (final b in Brightness.values) {
    testWidgets('picture, ${b.name}', (t) async {
      await loadExplorerFonts();
      final (box, client) = await _pump(t, brightness: b, realFont: true);
      await _fold(t, 'Disk (C:)');
      await t.pumpAndSettle();
      await _fold(t, 'work');
      await _fold(t, 'Old NAS');
      await t.pumpAndSettle();
      client.held['work: Photos'] = Completer();
      await _fold(t, 'Photos');
      await box.read(browserAProvider.notifier).open(_drive, path: 'Invoices');
      await t.pump(const Duration(milliseconds: 300));
      // Colors fade in from the frame above.
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      await explorerShot(t, 'nav_pane_${b.name}');
      client.held['work: Photos']!.complete();
      await t.pumpAndSettle();
    }, variant: windows);
  }
}

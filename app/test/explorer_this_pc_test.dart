import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/skin.dart';
import 'package:airclone/src/ui/explorer/explorer_icons.dart';
import 'package:airclone/src/ui/explorer/explorer_this_pc.dart';
import 'package:airclone/src/ui/explorer/explorer_this_pc_tile.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_names.dart';
import 'support/explorer_shot.dart';

const _gb = 1024 * 1024 * 1024;

LocalLocation _local(String name, String fs, LocalKind kind) => LocalLocation(
  remote: Remote(name: name, type: 'local', fs: fs, isLocal: true),
  kind: kind,
);

const _remotes = [
  Remote(name: 'Archive', type: 's3', fs: 'Archive:'),
  Remote(name: 'Old NAS', type: 'sftp', fs: 'Old NAS:'),
  Remote(name: 'Personal', type: 'drive', fs: 'Personal:'),
  Remote(name: 'Photos', type: 'dropbox', fs: 'Photos:'),
];

class _Client implements RcloneClient {
  final asked = <String>[];

  /// When set, questions about remotes wait for it.
  Completer<void>? hold;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/about') return {'list': const []};
    final fs = params!['fs'] as String;
    asked.add(fs);
    if (!fs.endsWith('/')) await hold?.future;
    return switch (fs) {
      'C:/' => {'total': 930 * _gb, 'used': 799 * _gb, 'free': 131 * _gb},
      'D:/' => {'total': 1800 * _gb, 'used': 400 * _gb, 'free': 1400 * _gb},
      'Personal:' => {'total': 100 * _gb, 'used': 93 * _gb, 'free': 7 * _gb},
      'Photos:' => {'used': 12 * _gb},
      _ => throw Exception("doesn't support about"),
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
  List<LocalLocation> build() => [
    _local('Home', 'C:/Users/me/', LocalKind.home),
    _local('Desktop', 'C:/Users/me/Desktop/', LocalKind.desktop),
    _local('Documents', 'C:/Users/me/Documents/', LocalKind.documents),
    _local('Downloads', 'C:/Users/me/Downloads/', LocalKind.downloads),
    _local('Pictures', 'C:/Users/me/Pictures/', LocalKind.pictures),
  ];
}

class _Favorites extends BookmarksController {
  @override
  List<Bookmark> build() => const [
    Bookmark(name: 'Personal', type: 'drive', fs: 'Personal:', path: 'Work/Q1'),
  ];
}

Future<(ProviderContainer, _Client)> _pump(
  WidgetTester t, {
  Brightness brightness = Brightness.light,
  bool realFont = false,
  Size size = const Size(820, 620),
  List<Remote> remotes = _remotes,
  bool hold = false,
  ExplorerPlaceMenu? onMenu,
}) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final client = _Client();
  if (hold) client.hold = Completer();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        engineControllerProvider.overrideWith(() => _Engine(client)),
        remotesProvider.overrideWith((_) => remotes),
        userLocationsProvider.overrideWith(_Locations.new),
        drivesProvider.overrideWithValue([
          _local('Disk (C:)', 'C:/', LocalKind.drive),
          _local('Disk (D:)', 'D:/', LocalKind.drive),
        ]),
        bookmarksProvider.overrideWith(_Favorites.new),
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
            backgroundColor: brightness == Brightness.dark
                ? const Color(0xFF191919)
                : Colors.white,
            body: ExplorerThisPc(pane: 0, onMenu: onMenu, onAddRemote: () {}),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return (
    ProviderScope.containerOf(t.element(find.byType(ExplorerThisPc))),
    client,
  );
}

Finder _tile(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byType(ExplorerPlaceTile),
);

void main() {
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  testWidgets('a bar only where the size is known', (t) async {
    await _pump(t);
    Finder bar(String label) => find.descendant(
      of: _tile(label),
      matching: find.byType(ExplorerStorageBar),
    );
    expect(bar('Disk (C:)'), findsOneWidget);
    expect(find.text('131 GB free of 930 GB'), findsOneWidget);
    expect(
      t.widget<ExplorerStorageBar>(bar('Personal')).share,
      closeTo(.93, 1e-9),
    );
    expect(bar('Archive'), findsNothing);
    expect(bar('Photos'), findsNothing);
    expect(find.text('12 GB used'), findsOneWidget);
  }, variant: windows);

  testWidgets('asks two remotes at a time, and each once', (t) async {
    final (box, client) = await _pump(t, hold: true);
    List<String> remotes() => [
      for (final a in client.asked)
        if (!a.endsWith('/')) a,
    ];
    expect(remotes(), ['Archive:', 'Old NAS:']);
    // The disks did not wait for them.
    expect(find.text('131 GB free of 930 GB'), findsOneWidget);
    client.hold!.complete();
    await t.pumpAndSettle();
    expect(remotes(), hasLength(4));

    // Away and back.
    for (final fold in [true, false]) {
      box.read(explorerPcFoldedProvider.notifier).state = {
        if (fold) ExplorerPcGroup.cloud,
      };
      await t.pumpAndSettle();
    }
    expect(find.text('7.0 GB free of 100 GB'), findsOneWidget);
    expect(remotes(), hasLength(4));
  }, variant: windows);

  testWidgets('tiles out of sight are not asked for', (t) async {
    final (_, client) = await _pump(
      t,
      size: const Size(300, 400),
      remotes: [
        for (var i = 0; i < 60; i++)
          Remote(name: 'r$i', type: 'drive', fs: 'r$i:'),
      ],
    );
    expect(client.asked, isNot(contains('r59:')));
  }, variant: windows);

  test('a question nobody waits for any more is not asked', () async {
    final turns = ExplorerTurns(1);
    final first = Completer<int>();
    var asked = false;
    final a = turns.take(() => true, () => first.future);
    final b = turns.take(() => false, () async {
      asked = true;
      return 2;
    });
    final c = turns.take(() => true, () async => 3);
    first.complete(1);
    expect([await a, await b, await c], [1, null, 3]);
    expect(asked, isFalse);
  });

  testWidgets('typing goes to a place by its name, and Enter opens that', (
    t,
  ) async {
    final (box, _) = await _pump(t);
    String? selected() => box.read(explorerPcSelectedProvider(0))?.label;
    await t.tap(find.text('Archive'));
    await t.pump(const Duration(seconds: 1));
    await t.sendKeyEvent(LogicalKeyboardKey.keyP, character: 'p');
    expect(selected(), 'Personal', reason: 'the next one from here');
    await t.sendKeyEvent(LogicalKeyboardKey.keyH, character: 'h');
    expect(selected(), 'Photos');
    // A name nothing starts with changes nothing, and Backspace takes it back.
    await t.sendKeyEvent(LogicalKeyboardKey.keyX, character: 'x');
    expect(selected(), 'Photos');
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(selected(), 'Photos');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(box.read(browserAProvider).remote?.name, 'Photos');
    await t.pumpAndSettle();
  }, variant: windows);

  testWidgets('one click selects, two open, in this pane', (t) async {
    final (box, _) = await _pump(t);
    ExplorerPlace? selected() => box.read(explorerPcSelectedProvider(0));
    await t.tap(find.text('Archive'));
    await t.pump(const Duration(seconds: 1));
    expect(selected()?.label, 'Archive');
    expect(box.read(browserAProvider).remote, isNull);
    // Empty space clears it.
    await t.tapAt(const Offset(810, 610));
    await t.pump();
    expect(selected(), isNull);
    await t.tap(find.text('Q1'));
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.text('Q1'));
    await t.pumpAndSettle();
    expect(box.read(browserAProvider).remote?.name, 'Personal');
    expect(box.read(browserAProvider).path, 'Work/Q1');
  }, variant: windows);

  testWidgets('works from the keyboard, and scrolls to the tile', (t) async {
    final got = <String>[];
    final (box, _) = await _pump(
      t,
      size: const Size(560, 260),
      onMenu: (p, _) => got.add(p.label),
    );
    String? selected() => box.read(explorerPcSelectedProvider(0))?.label;
    await t.tapAt(const Offset(550, 10));
    await t.sendKeyEvent(LogicalKeyboardKey.home);
    expect(selected(), 'Q1');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(selected(), 'Desktop');
    await t.sendKeyEvent(LogicalKeyboardKey.end);
    await t.pumpAndSettle();
    expect(selected(), 'Photos');
    expect(t.getRect(_tile('Photos')).bottom, lessThanOrEqualTo(260));
    await t.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    expect(got, ['Photos']);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(box.read(browserAProvider).remote?.name, 'Photos');
  }, variant: windows);

  testWidgets('right-click selects and asks for a menu', (t) async {
    final got = <String>[];
    final (box, _) = await _pump(t, onMenu: (p, _) => got.add(p.kind.name));
    await t.tap(find.text('Disk (D:)'), buttons: kSecondaryMouseButton);
    expect(got, ['drive']);
    expect(box.read(explorerPcSelectedProvider(0))?.label, 'Disk (D:)');
  }, variant: windows);

  for (final b in Brightness.values) {
    testWidgets('picture, ${b.name}', (t) async {
      await loadExplorerFonts();
      await _pump(t, brightness: b, realFont: true);
      await t.tap(find.text('Disk (C:)'));
      await t.pump(const Duration(seconds: 1));
      // Colors fade in from the frame above.
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      await explorerShot(t, 'this_pc_${b.name}');
    }, variant: windows);
  }

  testWidgets('picture of the icons', (t) async {
    await loadExplorerFonts();
    t.view.physicalSize = const Size(900, 220);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    const names = [
      'a.jpg', 'a.mp4', 'a.mp3', 'a.pdf', 'a.docx', 'a.xlsx', 'a.pptx',
      'a.zip', 'a.dart', 'a.exe', 'a.xyz', //
    ];
    Widget icons(double size) => Wrap(
      spacing: 8,
      children: [
        ExplorerFileIcon.folder(size: size),
        for (final n in names)
          ExplorerFileIcon(
            file: RcloneFile(name: n, path: n, isDir: false),
            size: size,
          ),
        for (final k in LocalKind.values)
          ExplorerPlaceIcon(
            remote: _local('x', 'D:/', k).remote,
            kind: k,
            size: size,
          ),
        for (final type in ['drive', 's3', 'sftp', 'crypt'])
          ExplorerPlaceIcon(
            remote: Remote(name: 'x', type: type, fs: 'x:'),
            size: size,
          ),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        child: RepaintBoundary(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(Skin.windows, Brightness.light),
            home: Scaffold(
              body: Column(children: [icons(16), icons(24), icons(48)]),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await explorerShot(t, 'icons');
  }, variant: windows);

  test('services are called what people call them', () {
    expect(explorerServiceName('drive'), 'Google Drive');
    expect(explorerServiceName('sftp'), 'SFTP');
    // Many services speak S3, so it is not called Amazon's.
    expect(explorerServiceName('s3'), 'S3 storage');
    expect(explorerServiceName('someday'), 'Someday');
  });
}

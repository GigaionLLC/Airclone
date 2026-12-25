import 'package:airclone/src/native/explorer_places.dart';
import 'package:airclone/src/state/explorer_places.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_row.dart';
import 'package:airclone/src/ui/layout_kit/explorer_places_row.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:airclone/src/state/side_tree_memory.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_tree.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_files.dart';
import 'support/shell_harness.dart';

const _known = {
  'home': r'C:\Users\me',
  'documents': r'C:\Users\me\Documents',
  'music': r'D:\Music',
};
const List<ExplorerFolder> _folders = [
  (
    name: 'Me - Personal',
    path: r'C:\Users\me\OneDrive',
    program: 'OneDrive - Personal',
  ),
  (name: 'Documents', path: r'C:\Users\me\Documents', program: null),
  (name: 'Trips', path: r'D:\Trips', program: null),
  (
    name: 'Proton Drive',
    path: r'C:\Users\me\Proton Drive',
    program: 'Proton Drive',
  ),
  (
    name: 'iCloud Drive',
    path: r'C:\Users\me\iCloudDrive',
    program: 'iCloud Drive',
  ),
];

List<String> _rows(WidgetTester t) => [
  for (final r in t.widgetList<ExplorerNavPaneRow>(
    find.byType(ExplorerNavPaneRow),
  ))
    r.item.label,
];

Finder _row(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byType(ExplorerNavPaneRow),
);

Future<Shell> _pump(
  WidgetTester t, {
  Map<String, Object> prefs = kExplorerPrefs,
  ExplorerPlacesReader? read,
}) => pumpShell(
  t,
  skin: Skin.windows,
  size: const Size(1100, 900),
  prefs: prefs,
  overrides: [
    explorerPlacesReaderProvider.overrideWithValue(
      read ?? () async => (_folders, _known),
    ),
  ],
);

Future<void> _menuOf(WidgetTester t, String label) async {
  await t.tap(_row(label).first, buttons: kSecondaryButton);
  await t.pumpAndSettle();
}

void main() {
  test('folders become places, with their kind and their service', () {
    final all = explorerLocations([
      ..._folders,
      // The same again, something without a folder, and a server.
      (name: 'documents', path: r'c:\users\ME\documents\', program: null),
      (name: 'A phone', path: r'::{20D04FE0-3AEA}', program: 'A phone'),
      (name: 'Share', path: r'\\nas\share', program: null),
      (name: 'Boxes', path: r'D:\Boxes', program: 'Boxes'),
    ], _known);
    expect(
      [
        for (final l in all)
          (l.remote.name, l.remote.fs, l.kind, l.remote.service),
      ],
      [
        (
          'Me - Personal',
          'C:/Users/me/OneDrive/',
          LocalKind.folder,
          'onedrive',
        ),
        ('Documents', 'C:/Users/me/Documents/', LocalKind.documents, null),
        ('Trips', 'D:/Trips/', LocalKind.folder, null),
        (
          'Proton Drive',
          'C:/Users/me/Proton Drive/',
          LocalKind.folder,
          'protondrive',
        ),
        ('iCloud Drive', 'C:/Users/me/iCloudDrive/', LocalKind.folder, null),
        ('Share', '//nas/share/', LocalKind.folder, null),
        ('Boxes', 'D:/Boxes/', LocalKind.folder, null),
      ],
    );
    expect(all.every((l) => l.remote.isLocal), isTrue);
  });

  test('a list that cannot be read, or hangs, changes nothing', () async {
    var answers = 0;
    final box = ProviderContainer(
      overrides: [
        explorerPlacesReaderProvider.overrideWithValue(() async {
          answers++;
          throw StateError('no');
        }),
      ],
    );
    addTearDown(box.dispose);
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(box.read(explorerPlacesProvider), isEmpty);
    await pumpEventQueue();
    expect(box.read(explorerPlacesProvider), isEmpty);
    // Not again right away.
    await box.read(explorerPlacesProvider.notifier).refresh();
    expect(answers, 1);
  });

  testWidgets('its own group below Quick access, as Explorer orders it', (
    t,
  ) async {
    await _pump(t);
    final rows = _rows(t);
    final at = rows.indexOf(explorerPlacesName);
    expect(at, greaterThan(rows.indexOf('Quick access')));
    expect(at, lessThan(rows.indexOf('This PC')));
    expect(rows.sublist(at + 1, at + 1 + _folders.length), [
      for (final f in _folders) f.name,
    ]);
    await t.tap(_row('Trips'));
    await t.pumpAndSettle();
    expect(t.widget<ExplorerNavPaneRow>(_row('Trips').first).current, isTrue);
  }, variant: shellPlatform);

  testWidgets('a folder cannot be moved or taken out here', (t) async {
    await _pump(t);
    await _menuOf(t, 'Trips');
    final menu = [
      for (final w in t.widgetList<Text>(
        find.descendant(
          of: find.byWidgetPredicate((w) => w is KitMenuPanel),
          matching: find.byType(Text),
        ),
      ))
        w.data ?? '',
    ];
    expect(menu, isNotEmpty);
    expect(
      menu.where(
        (l) => l.startsWith('Move ') || l.contains('Remove') || l == 'Unpin',
      ),
      isEmpty,
    );
  }, variant: shellPlatform);

  testWidgets('hidden and shown again from a heading, and it stays so', (
    t,
  ) async {
    final shell = await _pump(t);
    await _menuOf(t, explorerPlacesName);
    await t.tap(find.text('Hide “$explorerPlacesName”'));
    await t.pumpAndSettle();
    expect(_rows(t), isNot(contains(explorerPlacesName)));
    expect(shell.container.read(explorerSidePlacesProvider), isEmpty);
    expect(
      LayoutOptions.fromJson(
        shell.container.read(layoutOptionsProvider).toJson(),
      ).explorerPlaces,
      isFalse,
    );
    await _menuOf(t, 'This PC');
    await t.tap(find.text('Show “$explorerPlacesName”'));
    await t.pumpAndSettle();
    expect(_rows(t), contains(explorerPlacesName));
  }, variant: shellPlatform);

  testWidgets('folded, it is still folded after a restart', (t) async {
    final shell = await _pump(t);
    await t.tap(_row(explorerPlacesName));
    await t.pumpAndSettle();
    expect(_rows(t), isNot(contains('Trips')));
    final memory = shell.container.read(sideTreeMemoryProvider);
    expect(memory.groups[ExplorerNavTree.explorerHead], isFalse);
    expect(SideTreeMemory.fromJson(memory.toJson()), memory);
    final options = shell.container.read(layoutOptionsProvider);
    expect(options.explorerPlaces, isTrue);
    expect(LayoutOptions.fromJson(options.toJson()), options);
  }, variant: shellPlatform);

  testWidgets('without Windows Explorer there is nothing of it', (t) async {
    await pumpShell(
      t,
      skin: Skin.windows,
      size: const Size(1100, 900),
      prefs: kExplorerPrefs,
    );
    expect(_rows(t), isNot(contains(explorerPlacesName)));
    await _menuOf(t, 'This PC');
    expect(find.textContaining(explorerPlacesName), findsNothing);
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        child: const MaterialApp(home: ExplorerPlacesSettingsRow()),
      ),
    );
    expect(find.byType(Switch), findsNothing);
  }, variant: shellPlatform);
}

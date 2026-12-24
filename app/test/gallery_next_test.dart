/// Next and Previous from the media gallery go by what it shows: the days, the
/// newest first, and no documents. In every look, and however it was opened.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/linux/linux_preview.dart';
import 'package:airclone/src/ui/mac/mac_quick_look.dart';
import 'package:airclone/src/ui/media_gallery.dart';
import 'package:airclone/src/ui/preview_dialog.dart';
import 'package:airclone/src/ui/quick_look.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_look_client.dart' show LookClient;
import 'support/shell_harness.dart';

RcloneFile _file(String name, [int? day]) => RcloneFile(
  name: name,
  path: name,
  isDir: false,
  modTime: day == null ? null : DateTime(2026, 12, day, 9),
);

/// By name, as a pane lists them.
final _files = [
  _file('a.jpg', 2),
  _file('b.mp4', 3),
  _file('c.jpg', 1),
  _file('d.pdf', 3),
  _file('e.jpg', 3),
  _file('f.mp4', 1),
  _file('g.jpg'),
];

/// The picture that is shown, of those a preview has built.
String _shown(WidgetTester t) => t
    .widgetList<PreviewContent>(find.byType(PreviewContent).hitTestable())
    .single
    .file
    .name;

void main() {
  group('beside a file', () {
    const gallery = BrowserState(viewMode: ViewMode.media);
    List<String> beside(BrowserState s, String name) => [
      for (final f in s.beside(_files.firstWhere((f) => f.name == name)))
        f.name,
    ];

    test('are the days on screen in the gallery', () {
      expect(beside(gallery.copyWith(entries: _files), 'a.jpg'), [
        ...['b.mp4', 'e.jpg', 'a.jpg', 'c.jpg', 'f.mp4', 'g.jpg'],
      ]);
      expect(
        beside(gallery.copyWith(entries: _files, filter: 'jpg'), 'a.jpg'),
        ['e.jpg', 'a.jpg', 'c.jpg', 'g.jpg'],
      );
    });

    test('is the plain list in another view, and for a document', () {
      final names = [for (final f in _files) f.name];
      expect(beside(BrowserState(entries: _files), 'a.jpg'), names);
      expect(beside(gallery.copyWith(entries: _files), 'd.pdf'), names);
    });

    test('a video still goes to the next video', () {
      final row = gallery
          .copyWith(entries: _files)
          .beside(_files.firstWhere((f) => f.name == 'b.mp4'));
      expect(row[sameKindNeighbour(row, 0, 1)!].name, 'f.mp4');
      expect(sameKindNeighbour(row, 4, 1), isNull);
      expect(row[sameKindNeighbour(row, 4, -1)!].name, 'b.mp4');
    });
  });

  LookClient client() => LookClient({
    '': [
      for (final (name, day) in [
        ('a.jpg', 2),
        ('b.pdf', 3),
        ('c.jpg', 1),
        ('d.jpg', 3),
      ])
        {
          ...LookClient.entry(name),
          'ModTime': DateTime(2026, 12, day, 9).toUtc().toIso8601String(),
        },
    ],
  });

  Future<Shell> gallery(WidgetTester t, String layout) async {
    final shell = await pumpShell(
      t,
      prefs: {'show_experimental_layouts': true, 'layout_desktop': layout},
      size: const Size(1400, 900),
      client: client(),
    );
    shell.pane(0).setViewMode(ViewMode.media);
    await t.pumpAndSettle();
    expect(find.byType(MediaGallery), findsOneWidget);
    return shell;
  }

  Future<void> walks(WidgetTester t) async {
    Future<void> press(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await t.pump();
      // Two of them wait before they load what is walked past.
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
    }

    expect(_shown(t), 'd.jpg');
    await press(LogicalKeyboardKey.arrowRight);
    expect(_shown(t), 'a.jpg');
    await press(LogicalKeyboardKey.arrowRight);
    expect(_shown(t), 'c.jpg');
    await press(LogicalKeyboardKey.arrowRight);
    expect(_shown(t), 'c.jpg', reason: 'the last one');
    await press(LogicalKeyboardKey.arrowLeft);
    expect(_shown(t), 'a.jpg');
  }

  CommandScope scope(WidgetTester t, {EntryLoc? clicked, int pane = 0}) {
    final home = t.element(find.byType(HomeScreen));
    return CommandScope(home, home as WidgetRef, pane: pane, clicked: clicked);
  }

  for (final layout in ['airclone', 'explorer', 'mac']) {
    testWidgets('$layout: a picture opened in the gallery', (t) async {
      final shell = await gallery(t, layout);
      t
          .widget<MediaGallery>(find.byType(MediaGallery))
          .onPreview(shell.state(0).entries.last);
      await t.pumpAndSettle();
      await walks(t);
    }, variant: shellPlatform);
  }

  for (final layout in ['airclone', 'explorer', 'mac', 'linux']) {
    testWidgets('$layout: a selected one, with Preview', (t) async {
      final shell = await gallery(t, layout);
      shell.pane(0).selectOnly('d.jpg');
      await t.pumpAndSettle();
      AppCommands.preview.call(scope(t));
      await t.pumpAndSettle();
      if (layout == 'linux') expect(find.byType(LinuxPreview), findsOneWidget);
      await walks(t);
    }, variant: shellPlatform);
  }

  // The other side shows the same files by name.
  for (final layout in ['airclone', 'explorer', 'mac', 'linux']) {
    testWidgets('$layout: on the right side of a split window', (t) async {
      final shell = await pumpShell(
        t,
        prefs: {'show_experimental_layouts': true, 'layout_desktop': layout},
        size: const Size(1400, 900),
        client: client(),
      );
      shell.set(singlePaneProvider, false);
      await shell.pane(1).open(kBox);
      shell.set(activePaneProvider, 1);
      await t.pumpAndSettle();
      shell.pane(1).setViewMode(ViewMode.media);
      await t.pumpAndSettle();
      expect(find.byType(MediaGallery), findsOneWidget);
      expect(shell.state(0).viewMode, isNot(ViewMode.media));
      shell.pane(1).selectOnly('d.jpg');
      await t.pumpAndSettle();
      AppCommands.preview.call(scope(t, pane: 1));
      await t.pumpAndSettle();
      await walks(t);
    }, variant: shellPlatform);
  }

  testWidgets('mac: several that are selected, with Quick Look', (t) async {
    final shell = await gallery(t, 'mac');
    shell.pane(0).setSelection({'a.jpg', 'c.jpg', 'd.jpg'});
    await t.pumpAndSettle();
    AppCommands.preview.call(scope(t));
    await t.pumpAndSettle();
    expect(find.byType(MacQuickLookPanel), findsOneWidget);
    await walks(t);
  }, variant: shellPlatform);
}

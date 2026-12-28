/// What the desktop shell looks like TODAY, under each skin.
///
/// This is a safety net for taking the shell apart, not a wish list. The
/// expected values are written out here instead of being read from `SkinChrome`,
/// because the fields there are about to be split up: a net that asked the
/// moved code what to expect would agree with whatever it did.
///
/// A failure after a refactor means something a user can see has moved.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/bw_schedule_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/scheduler_controller.dart';
import 'package:airclone/src/state/transfer_defaults.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/column_header.dart';
import 'package:airclone/src/ui/file_row.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:airclone/src/ui/jobs_dock.dart';
import 'package:airclone/src/ui/pane_search_box.dart';
import 'package:airclone/src/ui/path_bar.dart';
import 'package:airclone/src/ui/tab_strip.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

/// What differs between the skins today, beyond colour and row height.
class _Look {
  const _Look({
    required this.hoisted,
    required this.oneRowToolbar,
    required this.branded,
    required this.capsHeaders,
    required this.tileSubtitle,
    required this.tileInset,
    required this.tintedIcons,
    required this.newLabel,
    required this.viewSwitcher,
    required this.detailsButton,
    required this.statusViewButtons,
    required this.fixedSearch,
  });

  /// One pane: the toolbar runs across the window, above the sidebar.
  final bool hoisted;

  /// ...and is a single row rather than an address row over a command row.
  final bool oneRowToolbar;
  final bool branded;
  final bool capsHeaders;
  final bool tileSubtitle;
  final double tileInset;
  final bool tintedIcons;
  final String newLabel;
  final bool viewSwitcher;
  final bool detailsButton;
  final bool statusViewButtons;

  /// The search box is 150 px whatever the width of its row.
  final bool fixedSearch;

  static const of = {
    Skin.airclone: _Look(
      hoisted: false,
      oneRowToolbar: false,
      branded: true,
      capsHeaders: true,
      tileSubtitle: true,
      tileInset: 0,
      tintedIcons: false,
      newLabel: 'New folder',
      viewSwitcher: false,
      detailsButton: false,
      statusViewButtons: false,
      fixedSearch: true,
    ),
    Skin.windows: _Look(
      hoisted: true,
      oneRowToolbar: false,
      branded: false,
      capsHeaders: false,
      tileSubtitle: false,
      tileInset: 4,
      tintedIcons: true,
      newLabel: 'New',
      viewSwitcher: true,
      detailsButton: true,
      statusViewButtons: true,
      fixedSearch: false,
    ),
    Skin.macos: _Look(
      hoisted: true,
      oneRowToolbar: true,
      branded: false,
      capsHeaders: false,
      tileSubtitle: false,
      tileInset: 6,
      tintedIcons: true,
      newLabel: 'New folder',
      viewSwitcher: true,
      detailsButton: false,
      statusViewButtons: false,
      fixedSearch: false,
    ),
    Skin.gnome: _Look(
      hoisted: true,
      oneRowToolbar: false,
      branded: false,
      capsHeaders: false,
      tileSubtitle: false,
      tileInset: 4,
      tintedIcons: false,
      newLabel: 'New folder',
      viewSwitcher: true,
      detailsButton: false,
      statusViewButtons: false,
      fixedSearch: true,
    ),
  };
}

/// The engine of these tests is not the one that runs every command.
const _console =
    'Console (Ctrl+J)\n'
    'This version of Airclone runs only a part of the commands';
const _window = Rect.fromLTWH(0, 0, 1280, 800);
const _switcher = ['List', 'Icons', 'Gallery', 'Tree'];
const _selectionVerbs = [
  '1 selected',
  'Copy to the other side',
  'Move to the other side',
  'Copy / Move / Sync selection… (filters · dry-run)',
  'Clear selection',
];

/// Two sides are too narrow for the search, which is in the row below then.
List<String> _addressRow(String remote, {int? side}) => [
  'Back (Alt+←)',
  'Forward (Alt+→)',
  'Up (Alt+↑)',
  'Refresh',
  'New tab (Ctrl+T)',
  if (side == null) 'Split: show two folders at once (Ctrl+Shift+S)',
  if (side == 0) 'Close the split (Ctrl+Shift+S)',
  remote,
  'Edit path',
  if (side == null) 'Search this folder',
  'Home',
  if (side != null) 'Close this side',
];

/// The command row with room for every verb.
List<String> _commandRow(_Look look, {bool selection = false}) => [
  look.newLabel,
  'Cut',
  'Copy',
  'Paste',
  'Rename',
  'Delete',
  'Sort',
  if (look.viewSwitcher) ..._switcher,
  'View',
  'Tools',
  if (selection) ..._selectionVerbs,
  if (look.detailsButton) 'Details',
];

/// The command row of half a window: most verbs are behind the overflow button.
List<String> _compactRow(_Look look) => [
  look.newLabel,
  if (look.viewSwitcher) ..._switcher,
  'View',
  'Search this folder',
  'More actions',
  if (look.detailsButton) 'Details',
];

const _oneRow = [
  'Back (Alt+←)',
  'Forward (Alt+→)',
  'work',
  'Edit path',
  ..._switcher,
  'View',
  'Sort',
  'More actions',
  'Split: show two folders at once (Ctrl+Shift+S)',
  'Search this folder',
];

/// Where the regions of the shell are, asserting on the way that each one that
/// must exist does.
class _Regions {
  _Regions(this.tester);
  final WidgetTester tester;

  Rect get topBar =>
      bandAround(tester, find.byTooltip('Settings'), _window.width);
  Rect get statusBar => bandAround(
    tester,
    find.textContaining(RegExp('^engine ')),
    _window.width,
  );
  Rect get sidebar => bandAround(tester, find.byTooltip('Add a folder…'), 240);
  Rect pane(int i) => tester.getRect(find.byType(BrowserPane).at(i));
  Rect header(int i) => tester.getRect(find.byType(ColumnHeader).at(i));
  Rect get hoisted => tester.getRect(find.byType(PaneToolbar));
  Rect get dock => tester.getRect(find.byType(JobsDock));

  /// The toolbar a pane draws for itself: all of it above the column header.
  Rect ownToolbar(int i) =>
      Rect.fromLTRB(pane(i).left, pane(i).top, pane(i).right, header(i).top);
}

void main() {
  for (final skin in Skin.values) {
    final look = _Look.of[skin]!;
    final rowHeight = SkinTokens.of(skin).rowHeight;

    group(skin.name, () {
      for (final brightness in Brightness.values) {
        testWidgets('one pane, ${brightness.name}: regions and commands', (
          tester,
        ) async {
          await pumpShell(tester, skin: skin, brightness: brightness);
          final r = _Regions(tester);

          // Top bar and status bar span the window and close it off.
          expect(r.topBar, const Rect.fromLTWH(0, 0, 1280, 44));
          expect(r.statusBar, const Rect.fromLTWH(0, 776, 1280, 24));

          // Where the toolbar is decides where the sidebar starts.
          final Rect toolbar;
          if (look.hoisted) {
            toolbar = r.hoisted;
            expect(toolbar.topLeft, r.topBar.bottomLeft);
            expect(toolbar.width, _window.width);
            expect(r.sidebar.top, toolbar.bottom);
            expect(r.header(0).top, r.pane(0).top);
          } else {
            expect(find.byType(PaneToolbar), findsNothing);
            toolbar = r.ownToolbar(0);
            expect(r.sidebar.top, r.topBar.bottom);
            expect(toolbar.top, r.sidebar.top);
          }
          // 38 px a row and 44 for the single one, each over a 1 px line.
          expect(toolbar.height, look.oneRowToolbar ? 45 : 78);

          // Sidebar | 6 px handle | pane, over the dock, which stops at the
          // sidebar instead of running under it.
          expect(r.sidebar.left, 0);
          expect(r.sidebar.bottom, r.statusBar.top);
          expect(r.pane(0).left, r.sidebar.right + 6);
          expect(r.pane(0).right, _window.right);
          expect(r.pane(0).top, r.sidebar.top);
          expect(r.dock.left, r.pane(0).left);
          expect(r.dock.right, _window.right);
          expect(r.dock.height, 240);
          expect(r.dock.bottom, r.statusBar.top);
          expect(r.pane(0).bottom, r.dock.top - 8);

          // Not there until asked for.
          expect(find.byType(InspectorPanel), findsNothing);
          expect(find.byType(PaneTabStrip), findsNothing);
          expect(find.byType(SearchStrip), findsNothing);

          // Rows are the skin's height, packed directly under the header.
          final rows = find.byType(FileRow);
          expect(rows, findsNWidgets(4));
          expect(tester.getRect(rows.at(0)).top, r.header(0).bottom);
          for (var i = 0; i < 4; i++) {
            expect(tester.getSize(rows.at(i)).height, rowHeight);
          }
          expect(
            tester.getRect(rows.at(1)).top,
            tester.getRect(rows.at(0)).bottom,
          );

          expect(controlRow(tester, r.topBar), [
            'Hide sidebar',
            if (look.branded) ...['Airclone', 'v9.9.9'],
            'Bandwidth limit',
            'Show details (Ctrl+I)',
            _console,
            'Hide transfers',
            'Saved tasks',
            'Serve / Share on LAN',
            'Mount as a drive',
            'Keyboard shortcuts (F1)',
            'Settings',
          ]);
          expect(
            controlRows(tester, toolbar),
            look.oneRowToolbar
                ? [_oneRow]
                : [_addressRow('work'), _commandRow(look)],
          );
          expect(controlRow(tester, r.statusBar), [
            'engine ok · rclone v1.2.3',
            '4 items   ·   3.0 KB free of 4.0 KB',
            if (look.statusViewButtons) ...['Details view', 'Large thumbnails'],
          ]);

          // Painted from the palette of this skin AND this brightness.
          final c = AircloneColors.forSkin(skin, brightness);
          expect(
            fillBehind(tester, find.byTooltip('Settings')),
            look.branded ? c.surfaceRaised : c.surface,
          );
          expect(
            fillBehind(tester, find.textContaining('engine ok')),
            c.surfaceRaised,
          );
          expect(
            fillBehind(tester, find.byTooltip('Add a folder…')),
            c.surface,
          );
          expect(tester.takeException(), isNull);
        }, variant: shellPlatform);

        testWidgets('two panes, ${brightness.name}: regions and commands', (
          tester,
        ) async {
          await pumpShell(
            tester,
            skin: skin,
            brightness: brightness,
            dual: true,
          );
          final r = _Regions(tester);

          // Every skin puts the toolbars back inside their panes here, so the
          // sidebar runs the full height in all four.
          expect(find.byType(PaneToolbar), findsNothing);
          expect(find.byType(BrowserPane), findsNWidgets(2));
          expect(r.sidebar.topLeft, r.topBar.bottomLeft);
          expect(r.sidebar.bottom, r.statusBar.top);

          final left = r.pane(0);
          final right = r.pane(1);
          expect(left.left, r.sidebar.right + 6);
          expect(right.left, left.right + 1);
          expect(right.right, _window.right);
          expect(right.width, left.width);
          expect((left.top, left.bottom), (right.top, right.bottom));
          expect(left.top, r.topBar.bottom);
          // One dock under both.
          expect(r.dock.left, left.left);
          expect(r.dock.right, right.right);
          expect(left.bottom, r.dock.top - 8);

          for (final (i, remote) in ['work', 'box'].indexed) {
            // With the line that marks the side in use.
            expect(r.ownToolbar(i).height, 79);
            expect(controlRows(tester, r.ownToolbar(i)), [
              _addressRow(remote, side: i),
              _compactRow(look),
            ]);
          }
          expect(tester.takeException(), isNull);
        }, variant: shellPlatform);
      }

      testWidgets('the sidebar', (tester) async {
        await pumpShell(tester, skin: skin);
        final c = AircloneColors.forSkin(skin, Brightness.light);
        final side = _Regions(tester).sidebar;
        String header(String s) => look.capsHeaders ? s.toUpperCase() : s;
        List<String> tile(String name, String type) => [
          name,
          if (look.tileSubtitle) type,
        ];

        // Reading order. A two-line tile has its button between its lines, so
        // the buttons are counted apart.
        final all = [for (final row in controlRows(tester, side)) ...row];
        expect(all.where((s) => s != 'Actions'), [
          header('Locations'),
          'Add a folder…',
          ...tile('Projects', 'Local disk'),
          header('Disks'),
          ...tile('Disk (X:)', 'Local disk'),
          header('Cloud'),
          'Add or encrypt a remote',
          ...tile('box', 'Dropbox'),
          ...tile('work', 'Google Drive'),
        ]);
        // A disk too: it can be opened on the other side, and its group moved.
        expect(all.where((s) => s == 'Actions'), hasLength(4));

        Finder tileOf(String name) => find
            .ancestor(
              of: textIn(side, name),
              matching: find.byWidgetPredicate(
                (w) => w is Container && w.margin != null,
              ),
            )
            .first;
        BoxDecoration paint(String name) =>
            tester.widget<Container>(tileOf(name)).decoration! as BoxDecoration;

        // `work` is open, `box` is not.
        final solid = skin == Skin.macos;
        expect(
          paint('work').color,
          solid ? c.primary : c.primary.withValues(alpha: 0.12),
        );
        expect(
          tester.widget<Text>(textIn(side, 'work')).style!.color,
          solid ? Colors.white : c.text,
        );
        expect(
          (paint('work').border as Border?)?.left.color,
          skin == Skin.airclone ? c.primary : isNull,
        );
        expect(paint('box').color, isNull);
        expect(
          tester
              .widget<Container>(tileOf('box'))
              .margin!
              .resolve(TextDirection.ltr)
              .left,
          look.tileInset,
        );
        final folder = find.descendant(
          of: tileOf('Projects'),
          matching: find.byIcon(Icons.folder_outlined),
        );
        expect(
          tester.widget<Icon>(folder).color,
          look.tintedIcons ? const Color(0xFFE8C15A) : c.textMuted,
        );
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);

      testWidgets(
        'sidebar, dock and inspector open and close from the top bar',
        (tester) async {
          await pumpShell(tester, skin: skin);
          final r = _Regions(tester);
          final pane = r.pane(0);

          await tester.tap(find.byTooltip('Show details (Ctrl+I)'));
          await tester.pumpAndSettle();
          final inspector = tester.getRect(find.byType(InspectorPanel));
          expect(inspector.width, 300);
          expect(inspector.right, _window.right);
          // Beside the pane and a 1 px line, above the dock.
          expect((inspector.top, inspector.bottom), (pane.top, pane.bottom));
          expect(r.pane(0).right, inspector.left - 1);
          expect(r.dock.right, _window.right);
          await tester.tap(find.byTooltip('Hide details (Ctrl+I)'));
          await tester.pumpAndSettle();
          expect(find.byType(InspectorPanel), findsNothing);

          // The Windows look has a second way in, on the command row.
          if (look.detailsButton) {
            await tester.tap(find.text('Details'));
            await tester.pumpAndSettle();
            expect(find.byType(InspectorPanel), findsOneWidget);
            await tester.tap(find.text('Details'));
            await tester.pumpAndSettle();
          }

          await tester.tap(find.byTooltip('Hide sidebar'));
          await tester.pumpAndSettle();
          expect(find.byTooltip('Add a folder…'), findsNothing);
          expect(r.pane(0).left, 0);
          expect(r.dock.left, 0);
          await tester.tap(find.byTooltip('Show sidebar'));
          await tester.pumpAndSettle();

          await tester.tap(find.byTooltip('Hide transfers'));
          await tester.pumpAndSettle();
          expect(find.byType(JobsDock), findsNothing);
          expect(r.pane(0).bottom, r.statusBar.top);
          await tester.tap(find.byTooltip('Show transfers'));
          await tester.pumpAndSettle();
          expect(r.pane(0), pane);
          expect(tester.takeException(), isNull);
        },
        variant: shellPlatform,
      );

      testWidgets('the tab strip', (tester) async {
        final shell = await pumpShell(tester, skin: skin);
        shell.pane(0).newTab();
        shell.pane(0).switchTab(0);
        await tester.pumpAndSettle();
        final r = _Regions(tester);
        final strip = tester.getRect(find.byType(PaneTabStrip));
        expect(strip.topLeft, r.pane(0).topLeft);
        expect(strip.width, r.pane(0).width);
        expect(strip.height, 30);
        expect(controlRow(tester, strip), [
          'work',
          'New tab',
          'New tab (Ctrl+T)',
          'Console in a new tab',
        ]);
        // Under a hoisted toolbar, but over the pane's own.
        final address = tester.getRect(find.byType(PathBar));
        if (look.hoisted) {
          expect(r.hoisted.bottom, strip.top);
          expect(r.header(0).top, strip.bottom);
          expect(address.bottom, lessThan(strip.top));
        } else {
          expect(address.top, greaterThan(strip.bottom));
          expect(r.header(0).top - strip.bottom, 78);
        }
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);

      testWidgets('the search box and its strip', (tester) async {
        await pumpShell(tester, skin: skin);
        final r = _Regions(tester);
        final toolbar = look.hoisted ? r.hoisted : r.ownToolbar(0);
        final box = tester.getRect(find.byType(PaneSearchBox));
        final path = tester.getRect(find.byType(PathBar));
        expect(box.width, look.fixedSearch ? 150 : 220);
        expect(box.center.dy, path.center.dy);
        expect(box.left, greaterThanOrEqualTo(path.right));
        // Last on the single row; elsewhere only the pane's X comes after it.
        expect(
          toolbar.right - box.right,
          look.oneRowToolbar ? lessThan(10) : closeTo(40, 10),
        );

        await tester.enterText(find.byType(PaneSearchBox), 'al');
        await tester.pumpAndSettle();
        final strip = tester.getRect(find.byType(SearchStrip));
        final offer = tester.getRect(find.byType(SearchSubfoldersRow));
        // In the pane, whoever owns the toolbar: strip, header, rows, offer.
        expect(strip.left, r.pane(0).left);
        expect(
          strip.top,
          look.hoisted ? r.pane(0).top : r.pane(0).top + toolbar.height,
        );
        expect(r.header(0).top, strip.bottom);
        expect(find.byType(FileRow), findsOneWidget);
        expect(find.text('alpha.txt'), findsOneWidget);
        expect(offer.bottom, r.pane(0).bottom);
        expect(
          controlRow(tester, r.statusBar),
          contains(startsWith('1 items')),
        );
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);

      testWidgets('a selection adds its verbs', (tester) async {
        final shell = await pumpShell(tester, skin: skin);
        shell.pane(0).selectOnly('beta.txt');
        await tester.pumpAndSettle();
        final r = _Regions(tester);
        final toolbar = look.hoisted ? r.hoisted : r.ownToolbar(0);
        expect(
          controlRows(tester, toolbar),
          look.oneRowToolbar
              // Nothing appears: they live in its menu, tested below.
              ? [_oneRow]
              : [_addressRow('work'), _commandRow(look, selection: true)],
        );
        expect(
          controlRow(tester, r.statusBar),
          contains(contains('1 selected · 2.0 KB')),
        );
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);

      testWidgets('the overflow menu holds every verb the row dropped', (
        tester,
      ) async {
        // One pane for the single-row toolbar, half a window for the rest.
        await pumpShell(tester, skin: skin, dual: !look.oneRowToolbar);
        await tester.tap(find.byTooltip('More actions').first);
        await tester.pumpAndSettle();
        final items = find.byWidgetPredicate(
          (w) => w is MenuItemButton || w is SubmenuButton,
        );
        expect(
          [
            for (final e in items.evaluate())
              tester
                  .widget<Text>(
                    find.descendant(
                      of: find.byElementPredicate((x) => x == e),
                      matching: find.byType(Text),
                    ),
                  )
                  .data,
          ],
          [
            'Home',
            'New folder',
            'Cut',
            'Copy',
            'Paste',
            'Rename',
            'Delete',
            'Copy to the other side',
            'Move to the other side',
            'Copy / Move / Sync this folder…',
            'Sort by',
            'Compare with the other side',
            'Upload from URL…',
            'Open network stream…',
            'Folder size',
            'Empty trash…',
            'Refresh',
            'New tab',
            'Details',
          ],
        );
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);

      testWidgets(
        'without an engine the window stands as it does with one, and '
        'the card is over it',
        (tester) async {
          List<Rect> regions() {
            final r = _Regions(tester);
            return [
              r.topBar,
              r.sidebar,
              if (look.hoisted) r.hoisted,
              r.pane(0),
              r.dock,
              r.statusBar,
            ];
          }

          await pumpShell(tester, skin: skin, open: null);
          final ready = regions();
          expect(find.text('Set up the rclone engine'), findsNothing);
          // The same window from the start, not this one with another engine.
          await tester.pumpWidget(const SizedBox());
          await pumpShell(tester, skin: skin, phase: EnginePhase.notInstalled);
          expect(regions(), ready);
          final r = _Regions(tester);
          expect(controlRow(tester, r.statusBar), ['engine not installed']);
          final download = find.text('Download rclone engine').hitTestable();
          final card = tester.getRect(
            find
                .ancestor(
                  of: download,
                  matching: find.byType(SingleChildScrollView),
                )
                .first,
          );
          expect(card.right, _window.right);
          expect(card.bottom, lessThanOrEqualTo(r.statusBar.top));
          expect(card.left, greaterThan(r.sidebar.right));
          expect(card.top, greaterThan(r.pane(0).top));
          expect(tester.takeException(), isNull);
        },
        variant: shellPlatform,
      );

      testWidgets('every button of the top bar fits the narrowest window', (
        tester,
      ) async {
        // 1 is about twice as wide as real text here, so this is large text.
        for (final scale in [0.5, 1.0]) {
          final shell = await pumpShell(tester, skin: skin, textScale: scale);
          await shell.resize(const Size(700, 700));
          for (final name in ['Show details (Ctrl+I)', _console, 'Settings']) {
            expect(find.byTooltip(name).hitTestable(), findsOneWidget);
          }
          final edge = tester.getRect(find.byTooltip('Settings')).right;
          expect(edge, lessThanOrEqualTo(700), reason: '$scale');
          tester.takeException();
          await tester.pumpWidget(const SizedBox());
        }
      }, variant: shellPlatform);
    });
  }

  testWidgets(
    'a line in the accent color is under the header of the side in use',
    (tester) async {
      Iterable<Color?> lines() => tester
          .widgetList<ColoredBox>(find.byType(ColoredBox))
          .where(
            (w) => w.child is SizedBox && (w.child! as SizedBox).height == 2,
          )
          .map((w) => w.color);
      for (final skin in Skin.values) {
        final shell = await pumpShell(tester, skin: skin, dual: true);
        final c = AircloneColors.forSkin(skin, Brightness.light);
        expect(lines(), [c.primary, c.border]);
        shell.set(activePaneProvider, 1);
        await tester.pumpAndSettle();
        expect(lines(), [c.border, c.primary]);
        // The next skin starts from a fresh app, not this one re-themed.
        await tester.pumpWidget(const SizedBox());
      }
    },
    variant: shellPlatform,
  );

  group('resize handles', () {
    /// Drags from [from] and answers what [measure] read half way and at the
    /// end, [step] apart. Half way, because the first move is partly spent on
    /// being recognised as a drag.
    Future<(double, double)> drag(
      WidgetTester tester,
      Offset from,
      Offset step,
      double Function() measure,
    ) async {
      final g = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      await g.moveBy(step);
      await tester.pumpAndSettle();
      final half = measure();
      await g.moveBy(step);
      await tester.pumpAndSettle();
      final end = measure();
      await g.up();
      await tester.pumpAndSettle();
      return (half, end);
    }

    // One skin with the toolbar in the pane and one with it hoisted.
    for (final skin in [Skin.airclone, Skin.windows]) {
      testWidgets('${skin.name}: the sidebar and the dock follow the pointer', (
        tester,
      ) async {
        final shell = await pumpShell(tester, skin: skin);
        final r = _Regions(tester);
        double sidebar() => shell.container.read(sidebarWidthProvider);

        final (w1, w2) = await drag(
          tester,
          r.sidebar.centerRight + const Offset(3, 0),
          const Offset(30, 0),
          sidebar,
        );
        expect(w2 - w1, 30);
        // What is on screen, not only the number.
        expect(r.pane(0).left, w2 + 6);
        expect(r.dock.left, w2 + 6);

        // Up makes the dock taller, and its foot stays on the status bar.
        final (h1, h2) = await drag(
          tester,
          r.dock.topCenter - const Offset(0, 4),
          const Offset(0, -30),
          () => r.dock.height,
        );
        expect(h2 - h1, 30);
        expect(r.dock.bottom, r.statusBar.top);
        expect(r.pane(0).bottom, r.dock.top - 8);
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);
    }

    testWidgets('the divider between two panes follows the pointer', (
      tester,
    ) async {
      await pumpShell(tester, size: const Size(1600, 900), dual: true);
      final r = _Regions(tester);
      final (w1, w2) = await drag(
        tester,
        r.pane(0).centerRight,
        const Offset(30, 0),
        () => r.pane(0).width,
      );
      // The split is kept in thousandths of the width.
      expect(w2 - w1, closeTo(30, 1.5));
      expect(r.pane(1).left, r.pane(0).right + 1);
      expect(tester.takeException(), isNull);
    }, variant: shellPlatform);
  });

  group('shared regions follow the active pane', () {
    testWidgets('the hoisted toolbar', (tester) async {
      // Left in the right-hand pane, then back to one pane.
      final shell = await pumpShell(tester, skin: Skin.windows, dual: true);
      shell.set(activePaneProvider, 1);
      shell.set(singlePaneProvider, true);
      await tester.pumpAndSettle();
      final r = _Regions(tester);
      expect(tester.widget<BrowserPane>(find.byType(BrowserPane)).index, 1);
      expect(controlRows(tester, r.hoisted).first, _addressRow('box'));
      expect(tester.takeException(), isNull);
    }, variant: shellPlatform);

    testWidgets('the status bar and its view buttons', (tester) async {
      final shell = await pumpShell(
        tester,
        skin: Skin.windows,
        size: const Size(1600, 900),
        dual: true,
      );
      await shell.pane(1).navigateTo('Photos');
      await tester.pumpAndSettle();
      expect(find.textContaining('4 items   ·'), findsOneWidget);
      shell.set(activePaneProvider, 1);
      await tester.pumpAndSettle();
      expect(find.textContaining('4 items   ·'), findsNothing);
      expect(find.textContaining('2 items   ·'), findsOneWidget);

      await tester.tap(find.byTooltip('Large thumbnails'));
      await tester.pumpAndSettle();
      expect(shell.state(1).viewMode, ViewMode.grid);
      expect(shell.state(0).viewMode, ViewMode.list);
      await tester.tap(find.byTooltip('Details view'));
      await tester.pumpAndSettle();
      expect(shell.state(1).viewMode, ViewMode.list);
      expect(tester.takeException(), isNull);
    }, variant: shellPlatform);
  });

  testWidgets('the shell starts what runs behind it', (tester) async {
    // Lazy providers that own the scheduled tasks and the bandwidth schedule.
    // Unread, they simply never run, and nothing on screen says so.
    final shell = await pumpShell(tester);
    expect(shell.engineStarts, 1);
    expect(shell.container.exists(schedulerProvider), isTrue);
    expect(shell.container.exists(bwScheduleControllerProvider), isTrue);
    expect(shell.container.exists(bookmarksProvider), isTrue);
    expect(shell.container.exists(keepFileDetailsDefaultProvider), isTrue);
  }, variant: shellPlatform);

  testWidgets('the remembered transfer default is loaded at startup', (
    tester,
  ) async {
    final shell = await pumpShell(
      tester,
      prefs: const {'transfer_keep_file_details_default': true},
    );
    expect(shell.container.read(keepFileDetailsDefaultProvider), isTrue);
  }, variant: shellPlatform);

  testWidgets('a transfer that finishes lists both panes again', (
    tester,
  ) async {
    final shell = await pumpShell(tester, dual: true);
    final jobs = shell.container.read(jobsControllerProvider.notifier);
    final job = jobs.add(type: JobType.copy, source: 'a', dest: 'b');
    // One frame, not a settle: a running job's progress bar never rests.
    await tester.pump();
    final before = shell.client.sent('operations/list').length;
    jobs.update(job.id, status: JobStatus.success);
    await tester.pumpAndSettle();
    expect(
      shell.client.sent('operations/list').skip(before).map((p) => p['fs']),
      unorderedEquals(['work:', 'box:']),
    );
  }, variant: shellPlatform);

  testWidgets('the shell keeps clear of the system bars', (tester) async {
    // A tablet gets this shell too, with a clock above and a pill below.
    await pumpShell(tester);
    tester.view.padding = const FakeViewPadding(top: 30, bottom: 20);
    await tester.pumpAndSettle();
    final r = _Regions(tester);
    expect(r.topBar.top, 30);
    expect(r.statusBar.bottom, _window.bottom - 20);
    expect(tester.takeException(), isNull);
  }, variant: shellPlatform);

  group('keyboard', () {
    // Wide enough for both panes to spell out a folder in the test font.
    const wide = Size(1600, 900);

    Future<void> chord(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    /// Two panes in `Photos`, the RIGHT one made active the way a user does it.
    Future<Shell> twoPanes(WidgetTester tester) async {
      final shell = await pumpShell(tester, size: wide, dual: true);
      await shell.pane(0).navigateTo('Photos');
      await shell.pane(1).navigateTo('Photos');
      await tester.pumpAndSettle();
      final right = tester.getRect(find.byType(BrowserPane).at(1));
      await tester.tapAt(right.bottomCenter - const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(shell.container.read(activePaneProvider), 1);
      return shell;
    }

    testWidgets('Delete asks about the active pane, and only then deletes', (
      tester,
    ) async {
      final shell = await twoPanes(tester);
      shell.pane(0).selectOnly('one.txt');
      shell.pane(1).selectOnly('two.txt');
      await tester.pumpAndSettle();

      await press(tester, LogicalKeyboardKey.delete);
      expect(find.text('Delete "two.txt"?'), findsOneWidget);
      expect(shell.client.writes, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(shell.client.writes, isEmpty);

      await press(tester, LogicalKeyboardKey.delete);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(shell.client.writes, ['operations/deletefile']);
      expect(shell.client.sent('operations/deletefile').single, {
        'fs': 'box:',
        'remote': 'Photos/two.txt',
      });
    }, variant: shellPlatform);

    testWidgets('Ctrl+C takes from the active pane, Ctrl+V puts into it', (
      tester,
    ) async {
      final shell = await twoPanes(tester);
      shell.pane(0).selectOnly('one.txt');
      shell.pane(1).selectOnly('two.txt');
      await chord(tester, LogicalKeyboardKey.keyC);
      final clip = shell.container.read(clipboardControllerProvider);
      expect(
        (clip.remote, clip.parentPath, clip.isCut),
        (kBox, 'Photos', false),
      );
      expect(clip.files.map((f) => f.name), ['two.txt']);

      shell.set(activePaneProvider, 0);
      await shell.pane(0).navigateTo('');
      await tester.pumpAndSettle();
      await chord(tester, LogicalKeyboardKey.keyV);
      expect(shell.client.writes, ['operations/copyfile']);
      expect(
        shell.client.sent('operations/copyfile').single,
        allOf(
          containsPair('srcFs', 'box:'),
          containsPair('srcRemote', 'Photos/two.txt'),
          containsPair('dstFs', 'work:'),
          containsPair('dstRemote', 'two.txt'),
        ),
      );
    }, variant: shellPlatform);

    testWidgets('Backspace goes up in the active pane', (tester) async {
      final shell = await twoPanes(tester);
      await press(tester, LogicalKeyboardKey.backspace);
      expect(shell.state(0).path, 'Photos');
      expect(shell.state(1).path, '');
    }, variant: shellPlatform);

    testWidgets('Ctrl+T opens a tab in the active pane', (tester) async {
      final shell = await twoPanes(tester);
      await chord(tester, LogicalKeyboardKey.keyT);
      expect(shell.state(0).tabs, hasLength(1));
      expect(shell.state(1).tabs, hasLength(2));
      expect(shell.state(1).activeTab, 1);
    }, variant: shellPlatform);

    testWidgets('F2, F5, Ctrl+W and Ctrl+I reach the active pane', (
      tester,
    ) async {
      final shell = await twoPanes(tester);
      shell.pane(0).selectOnly('one.txt');
      shell.pane(1).selectOnly('two.txt');
      await tester.pumpAndSettle();

      await press(tester, LogicalKeyboardKey.f2);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextField, 'two.txt'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(shell.client.writes, isEmpty);

      final before = shell.client.sent('operations/list').length;
      await press(tester, LogicalKeyboardKey.f5);
      expect(
        shell.client.sent('operations/list').skip(before).map((p) => p['fs']),
        ['box:'],
      );

      shell.pane(0).newTab();
      shell.pane(1).newTab();
      await tester.pumpAndSettle();
      await chord(tester, LogicalKeyboardKey.keyW);
      expect(shell.state(0).tabs, hasLength(2));
      expect(shell.state(1).tabs, hasLength(1));

      // Beside the sidebar AND the inspector, half a window is too narrow for
      // the path bar in the test font.
      shell.set(sidebarVisibleProvider, false);
      await chord(tester, LogicalKeyboardKey.keyI);
      expect(find.byType(InspectorPanel), findsOneWidget);
      await chord(tester, LogicalKeyboardKey.keyI);
      expect(find.byType(InspectorPanel), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: shellPlatform);

    // One skin with the toolbar in the pane and one with it hoisted, since the
    // field sits in a different branch of the tree in each.
    for (final skin in [Skin.airclone, Skin.windows]) {
      for (final field in ['search box', 'address bar']) {
        testWidgets('${skin.name}: the $field keeps the editing keys', (
          tester,
        ) async {
          // What the operating system's clipboard holds.
          String? system = 'e.';
          final messenger = tester.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(SystemChannels.platform, (
            call,
          ) async {
            switch (call.method) {
              case 'Clipboard.setData':
                system = (call.arguments as Map)['text'] as String?;
              case 'Clipboard.getData':
                return {'text': system};
              case 'Clipboard.hasStrings':
                return {'value': system != null};
            }
            return null;
          });
          addTearDown(
            () => messenger.setMockMethodCallHandler(
              SystemChannels.platform,
              null,
            ),
          );

          final shell = await pumpShell(tester, skin: skin);
          await shell.pane(0).navigateTo('Photos');
          // Everything the keys could act on is there for the taking: a
          // selected file, a folder to leave, a file ready to paste.
          shell.pane(0).selectOnly('one.txt');
          shell.container
              .read(clipboardControllerProvider.notifier)
              .copy(kBox, '', shell.state(0).entries);
          final staged = shell.container.read(clipboardControllerProvider);
          await tester.pumpAndSettle();
          if (field == 'address bar') {
            await tester.tap(find.byTooltip('Edit path'));
            await tester.pumpAndSettle();
          }
          final input = find.descendant(
            of: find.byType(field == 'address bar' ? PathBar : PaneSearchBox),
            matching: find.byType(EditableText),
          );
          await tester.tap(input);
          await tester.enterText(input, 'one');
          await tester.pumpAndSettle();
          final text = tester.widget<EditableText>(input).controller;
          void nothingHappened() {
            expect(find.byType(AlertDialog), findsNothing);
            expect(shell.client.writes, isEmpty);
            expect(shell.state(0).path, 'Photos');
            expect(shell.state(0).selected, {'one.txt'});
            expect(
              shell.container.read(clipboardControllerProvider),
              same(staged),
            );
          }

          text.selection = const TextSelection.collapsed(offset: 0);
          await press(tester, LogicalKeyboardKey.delete);
          expect(text.text, 'ne');
          nothingHappened();

          text.selection = const TextSelection.collapsed(offset: 2);
          await press(tester, LogicalKeyboardKey.backspace);
          expect(text.text, 'n');
          nothingHappened();

          await chord(tester, LogicalKeyboardKey.keyV);
          expect(text.text, 'ne.');
          nothingHappened();

          text.selection = const TextSelection(baseOffset: 0, extentOffset: 2);
          await chord(tester, LogicalKeyboardKey.keyC);
          expect(system, 'ne');
          nothingHappened();
          expect(tester.takeException(), isNull);
        }, variant: shellPlatform);
      }
    }

    // Unlike the keys above, Ctrl+T means nothing to a text field, so the shell
    // answers it wherever the focus is. Pinned because it is the other half of
    // the rule: moving it in with the keys that yield would lose it here.
    testWidgets('Ctrl+T still opens a tab from the search box', (tester) async {
      final shell = await pumpShell(tester);
      await tester.tap(find.byType(PaneSearchBox));
      await tester.pumpAndSettle();
      await chord(tester, LogicalKeyboardKey.keyT);
      expect(shell.state(0).tabs, hasLength(2));
    }, variant: shellPlatform);
  });
}

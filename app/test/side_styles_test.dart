/// The same side bar in every style: pins, clouds and groups are put somewhere
/// else, and folders are pinned by dropping them.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/mac_bookmarks.dart';
import 'package:airclone/src/state/side_bar_order.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/side_list.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';
import 'support/side_rig.dart';

typedef _K = LogicalKeyboardKey;

/// A style, and how its side bar is while nobody has changed it.
class _Style {
  const _Style(
    this.name, {
    required this.skin,
    this.layout,
    required this.pinTo,
    required this.rows,
    this.headings = true,
  });

  final String name;
  final Skin skin;
  final AppLayout? layout;
  final String pinTo;

  /// With the folders a and b pinned.
  final List<String> rows;
  final bool headings;

  Future<SideRig> pump(WidgetTester t, {bool pins = true}) async {
    final shell = await pumpShell(
      t,
      skin: skin,
      prefs: {'show_experimental_layouts': true, 'mac_enter_hint_seen': true},
    );
    if (layout case final layout?) {
      await shell.container
          .read(savedLayoutsProvider.notifier)
          .set(DeviceForm.desktop, layout);
      await t.pumpAndSettle();
    }
    final rig = SideRig(t, shell);
    if (pins) await rig.pin(['a', 'b']);
    return rig;
  }
}

const _styles = [
  _Style(
    'Windows Style',
    skin: Skin.windows,
    layout: AppLayout.explorer,
    pinTo: 'Pin to Quick access',
    rows: [
      ...['[pins]', 'a', 'b', 'Projects'],
      ...['[computer]', 'Disk (X:)'],
      ...['[clouds]', 'box', 'work'],
    ],
  ),
  _Style(
    'macOS Style',
    skin: Skin.macos,
    layout: AppLayout.mac,
    pinTo: 'Add to Favorites',
    rows: [
      ...['[pins]', 'a', 'b', 'Projects'],
      ...['[clouds]', 'box', 'work'],
      ...['[computer]', 'Disk (X:)'],
    ],
  ),
  _Style(
    'Linux Style',
    skin: Skin.gnome,
    layout: AppLayout.linux,
    pinTo: 'Add to Bookmarks',
    headings: false,
    rows: ['Projects', 'a', 'b', 'box', 'work', 'Disk (X:)'],
  ),
  _Style(
    'Airclone Style',
    skin: Skin.airclone,
    pinTo: 'Pin to the sidebar',
    rows: [
      ...['[pins]', 'Projects', 'a', 'b'],
      ...['[computer]', 'Disk (X:)'],
      ...['[clouds]', 'box', 'work'],
    ],
  ),
];

void main() {
  for (final style in _styles) {
    group(style.name, () {
      testWidgets('a pin is dragged somewhere else', (t) async {
        final rig = await style.pump(t);
        expect(rig.rows, style.rows);
        final hand = await rig.grab(rig.row('a'));
        await hand.moveTo(rig.at(rig.row('b'), At.bottom));
        await t.pump();
        expect(rig.state.aim, isNotNull);
        expect(rig.state.says, isNull, reason: 'it is a pin already');
        // Back out of the list: nothing would happen.
        await hand.moveTo(const Offset(900, 300));
        await t.pump();
        expect(rig.state.aim, isNull);
        await hand.moveTo(rig.at(rig.row('b'), At.bottom));
        await t.pump();
        await hand.up();
        await t.pumpAndSettle();
        final pins = rig.pinned;
        expect(pins.indexOf('a'), pins.indexOf('b') + 1);
        expect(pins, hasLength(3));
        expect(rig.shell.state(0).path, '', reason: 'nothing was opened');
        expect(rig.shell.client.writes, isEmpty);

        // To the very top, before the folder of the computer.
        await rig.drag(rig.row('a'), rig.row(pins.first), At.top);
        expect(rig.pinned.first, 'a');
      }, variant: shellPlatform);

      testWidgets('with the keys, and the focus goes along', (t) async {
        final rig = await style.pump(t);
        final row = find.descendant(of: rig.row('b'), matching: find.text('b'));
        // The rows of Windows Style have one focus together.
        style.layout == AppLayout.explorer
            ? await t.tap(row)
            : Focus.of(t.element(row)).requestFocus();
        await t.pumpAndSettle();
        final before = rig.pinned.indexOf('b');
        await rig.step(_K.arrowUp);
        expect(rig.pinned.indexOf('b'), before - 1);
        if (style.layout != AppLayout.explorer) {
          expect(
            FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<KitSideRow>()
                ?.place
                ?.label,
            'b',
          );
        }
        await rig.step(_K.arrowDown);
        expect(rig.pinned.indexOf('b'), before);
      }, variant: shellPlatform);

      testWidgets('with the menu', (t) async {
        final rig = await style.pump(t);
        final before = rig.pinned.indexOf('a');
        await t.tap(rig.row('a'), buttons: kSecondaryButton);
        await t.pumpAndSettle();
        await t.tap(find.text('Move down'));
        await t.pumpAndSettle();
        expect(rig.pinned.indexOf('a'), before + 1);
      }, variant: shellPlatform);

      testWidgets('its group too, in the menu of a place', (t) async {
        final rig = await style.pump(t);
        Future<void> pick(String what) async {
          await t.tap(rig.row('a'), buttons: kSecondaryButton);
          await t.pumpAndSettle();
          await t.tap(find.textContaining('Move the group'));
          await t.pumpAndSettle();
          await t.tap(find.text(what).last);
          await t.pumpAndSettle();
        }

        final first = style.rows.firstWhere((r) => r != 'a' && r != '[pins]');
        await pick('Move down');
        expect(rig.rows, isNot(style.rows));
        expect(rig.rows.toSet(), style.rows.toSet());
        expect(
          rig.rows.indexOf('a'),
          greaterThan(
            rig.rows.indexOf(
              style.name == 'macOS Style' || style.name == 'Linux Style'
                  ? 'work'
                  : 'Disk (X:)',
            ),
          ),
          reason: '$first is above it now',
        );
        await pick('Reset the order');
        expect(rig.rows, style.rows);
      }, variant: shellPlatform);

      testWidgets('folders are pinned where they are dropped', (t) async {
        final rig = await style.pump(t);
        final files = boxDrag(['x', 'y'], files: ['file.txt']);
        await rig.hold(files, rig.row('b'), At.top);
        expect(rig.said, ['${style.pinTo} (2)']);
        expect(rig.takes(rig.row('b')), isTrue);
        await rig.drop(files, rig.row('b'), At.top);
        final pins = rig.pinned;
        expect(pins.sublist(pins.indexOf('a')).take(4), ['a', 'x', 'y', 'b']);
        expect(rig.shell.client.writes, isEmpty);
        expect(rig.said, isEmpty);
      }, variant: shellPlatform);

      testWidgets('on a row they go into it, and the label says so', (t) async {
        final rig = await style.pump(t);
        final files = boxDrag(['x']);
        await rig.hold(files, rig.row('b'));
        expect(rig.said.single, startsWith('Copy to '));
        expect(rig.state.aim, isNull);
        await rig.drop(files, rig.row('b'));
        expect(rig.pinned, hasLength(3));
        final sent = rig.shell.client.calls
            .where((c) => c.$1 == 'operations/copyfile')
            .single
            .$2;
        expect((sent['srcRemote'], sent['dstRemote']), ('x', 'b/x'));
        await t.pump(const Duration(seconds: 2));
      }, variant: shellPlatform);

      testWidgets('a hand that slips off a gap copies nothing', (t) async {
        final rig = await style.pump(t);
        final files = boxDrag(['x']);
        await rig.hold(files, rig.row('b'), At.top);
        // Still for the gap: this is no more than a tremble.
        await rig.drop(files, rig.row('b'));
        expect(rig.pinned, contains('x'));
        expect(rig.shell.client.writes, isEmpty);
        // Resting there means the folder after all.
        await rig.hold(files, rig.row('b'), At.top);
        await rig.hold(files, rig.row('b'));
        expect(rig.said.single, startsWith(style.pinTo));
        await t.pump(KitSideListState.settle * 2);
        await t.pump();
        expect(rig.said.single, startsWith('Copy to '));
      }, variant: shellPlatform);

      testWidgets('files are never pinned', (t) async {
        final rig = await style.pump(t);
        final files = boxDrag([], files: ['file.txt']);
        await rig.hold(files, rig.row('b'), At.top);
        expect(rig.state.aim, isNull);
        expect(rig.said.single, startsWith('Copy to '));
      }, variant: shellPlatform);

      testWidgets('what is pinned already moves', (t) async {
        final rig = await style.pump(t);
        await rig.drop(workDrag(['b']), rig.row('a'), At.top);
        final pins = rig.pinned;
        expect(pins, hasLength(3));
        expect(pins.indexOf('b'), pins.indexOf('a') - 1);
        expect(rig.shell.client.writes, isEmpty);
      }, variant: shellPlatform);

      testWidgets('there is a spot with nothing pinned', (t) async {
        final rig = await style.pump(t, pins: false);
        final projects = rig.row('Projects');
        await t.tap(projects, buttons: kSecondaryButton);
        await t.pumpAndSettle();
        await t.tap(find.textContaining('Remove from').last);
        await t.pumpAndSettle();
        expect(rig.pinned, isEmpty);
        final files = boxDrag(['x']);
        if (!style.headings) {
          // Its only words are the ones that come with the folder.
          await rig.hold(files, rig.room.last);
        }
        await rig.hold(files, rig.room.first);
        expect(rig.said, [style.pinTo]);
        await rig.drop(files, rig.room.first);
        expect(rig.pinned, ['x']);
        expect(rig.shell.client.writes, isEmpty);
      }, variant: shellPlatform);

      testWidgets('clouds have an order of their own', (t) async {
        final rig = await style.pump(t);
        await rig.drag(rig.row('box'), rig.row('work'), At.bottom);
        expect([for (final p in rig.clouds) p.label], ['work', 'box']);
        expect(rig.pinned, hasLength(3));
        // Dropped among the pins, one of them is a pin as well.
        await rig.drag(rig.row('box'), rig.row('b'), At.top);
        expect(rig.pinned, contains('box'));
        expect(rig.clouds, hasLength(2));
      }, variant: shellPlatform);

      testWidgets('a folder of another program', (t) async {
        final rig = await style.pump(t);
        final outside = KitOutsideDrag.instance;
        addTearDown(() => outside.hasFolders = null);
        outside.hasFolders = true;
        await rig.hold(null, rig.row('b'), At.top);
        expect(rig.said, [style.pinTo]);
        // The Mac App Store build gets no lasting permission with it, and says
        // so. A folder of the app itself can still be pinned there.
        debugBookmarksRequired = true;
        addTearDown(() => debugBookmarksRequired = null);
        await rig.hold(null, rig.row('b'), At.top);
        expect(rig.said, [kitNoPinByDrop]);
        expect(rig.state.aim, isNull);
        expect(rig.takes(rig.row('b')), isFalse);
        await rig.hold(boxDrag(['x']), rig.row('b'), At.top);
        expect(rig.said, [style.pinTo]);
        debugBookmarksRequired = null;
        outside.hasFolders = false;
        await rig.hold(null, rig.row('b'), At.top);
        expect(rig.state.says, isNull);
      }, variant: shellPlatform);

      if (!style.headings) return;

      testWidgets('a group is dragged by its heading', (t) async {
        final rig = await style.pump(t);
        final last = style.rows.lastWhere((r) => r.startsWith('['));
        final hand = await rig.grab(rig.row('[pins]'));
        await hand.moveTo(rig.at(rig.row(style.rows.last), At.bottom));
        await t.pump();
        expect(rig.state.aim, (list: SideBarList.groups, before: null));
        await hand.up();
        await t.pumpAndSettle();
        expect(rig.rows.lastWhere((r) => r.startsWith('[')), '[pins]');
        expect(rig.rows.toSet(), style.rows.toSet());
        expect(last, isNot('[pins]'));

        // And back, from the menu of the heading.
        await t.tap(rig.row('[pins]'), buttons: kSecondaryButton);
        await t.pumpAndSettle();
        await t.tap(find.text('Reset the order'));
        await t.pumpAndSettle();
        expect(rig.rows, style.rows);
      }, variant: shellPlatform);
    });
  }

  testWidgets('the order is one for all styles', (t) async {
    final rig = await _styles[0].pump(t);
    await rig.drag(rig.row('Projects'), rig.row('a'), At.top);
    await rig.drag(rig.row('b'), rig.row('a'), At.top);
    for (final layout in [AppLayout.mac, AppLayout.linux, AppLayout.airclone]) {
      await rig.shell.container
          .read(savedLayoutsProvider.notifier)
          .set(DeviceForm.desktop, layout);
      await t.pumpAndSettle();
      expect(rig.pinned, ['Projects', 'b', 'a'], reason: layout.name);
    }
  }, variant: shellPlatform);
}

/// The side bar where there is no mouse, and what is dragged to it from the rest
/// of the window: fingers on a tablet, the menus of a phone, and a television.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/side_bar_order.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/layout_kit/side_list.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/ui/touch.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_shot.dart';
import 'support/mac_touch_rig.dart' show FakeDevice;
import 'support/shell_harness.dart';
import 'support/side_rig.dart';
import 'support/tv_remote.dart';

const _layouts = {
  AppLayout.explorer: Skin.windows,
  AppLayout.mac: Skin.macos,
  AppLayout.linux: Skin.gnome,
  AppLayout.airclone: Skin.airclone,
};

/// With the folders a and b of "work" pinned.
Future<SideRig> _pump(
  WidgetTester t,
  AppLayout layout, {
  DeviceForm form = DeviceForm.desktop,
  Size size = const Size(1280, 800),
  Remote? open = kDrive,
}) async {
  debugDragsInApp = true;
  addTearDown(() => debugDragsInApp = null);
  final prefs = <String, Object>{
    'show_experimental_layouts': true,
    'mac_enter_hint_seen': true,
    for (final f in DeviceForm.values) 'layout_${f.name}': layout.name,
  };
  SharedPreferences.setMockInitialValues(prefs);
  final loaded = await loadLayoutPreferences();
  final shell = await pumpShell(
    t,
    skin: _layouts[layout]!,
    size: size,
    open: open,
    prefs: prefs,
    overrides: [
      layoutPreferencesProvider.overrideWithValue(loaded),
      deviceFormProvider.overrideWith(() => FakeDevice(form)),
    ],
  );
  final rig = SideRig(t, shell);
  await rig.pin(['a', 'b']);
  return rig;
}

/// With `--dart-define=shots=true` it leaves pictures behind.
Future<void> phoneShot(WidgetTester t, AppLayout layout, String name) async {
  if (tvShots) await explorerShot(t, 'side_${layout.name}_$name', whole: true);
}

void main() {
  for (final layout in _layouts.keys) {
    final name = layout.label;

    testWidgets('$name: a finger that rested on a pin moves it', (t) async {
      final rig = await _pump(
        t,
        layout,
        form: DeviceForm.tablet,
        size: const Size(1280, 900),
      );
      final hand = await rig.grab(rig.row('a'), kind: PointerDeviceKind.touch);
      await hand.moveTo(rig.at(rig.row('b'), At.bottom));
      await t.pump();
      expect(rig.state.aim?.list, SideBarList.pins);
      expect(find.text('Move down'), findsNothing, reason: 'the menu is gone');
      await hand.up();
      await t.pumpAndSettle();
      expect(rig.pinned.indexOf('a'), rig.pinned.indexOf('b') + 1);
      expect(rig.shell.client.writes, isEmpty);
      expect(rig.shell.state(0).path, '');

      if (layout == AppLayout.airclone) return;
      // Without a move it is the menu, as before.
      await t.longPress(rig.row('a'));
      await t.pumpAndSettle();
      expect(find.text('Move up'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('$name on a phone: the menu of a pin', (t) async {
      final rig = await _pump(
        t,
        layout,
        form: DeviceForm.phone,
        size: const Size(390, 844),
        open: null,
      );
      Future<void> pick(String what) async {
        await t.tap(find.text(what).hitTestable().first);
        await t.pumpAndSettle();
      }

      Future<void> menu() async {
        // Its bookmarks are in the side bar, which is over the page there.
        if (layout == AppLayout.linux) {
          await t.tapAt(const Offset(30, 28));
          await t.pumpAndSettle();
        }
        await phoneShot(t, layout, 'phone_rest');
        await t.ensureVisible(find.text('b').first);
        await t.pumpAndSettle();
        final b = find.text('b').hitTestable();
        if (layout == AppLayout.airclone) {
          await t.tap(
            find.descendant(
              of: find.ancestor(of: b, matching: find.byType(ListTile)),
              matching: find.byTooltip('Actions'),
            ),
          );
        } else {
          await t.longPress(b.first);
        }
        await t.pumpAndSettle();
      }

      List<String> pins() => [
        for (final p in rig.shell.container.read(pinnedPlacesProvider)) p.label,
      ];
      await menu();
      await phoneShot(t, layout, 'phone_menu');
      await pick('Move up');
      expect(pins().indexOf('b'), pins().indexOf('a') - 1);
      expect(rig.shell.state(0).remote, isNull, reason: 'it was not opened');
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);

    if (layout == AppLayout.airclone) continue;

    testWidgets('$name: a folder of the file area, with the mouse', (t) async {
      final rig = await _pump(t, layout);
      final photos = find
          .text('Photos')
          .evaluate()
          .where((e) => e.findAncestorWidgetOfExactType<KitSideList>() == null)
          .first;
      // Beside a name there is room to draw a frame around files.
      final at =
          t.getRect(find.byWidget(photos.widget)).centerLeft +
          const Offset(6, 0);
      final hand = await t.startGesture(at, kind: PointerDeviceKind.mouse);
      await hand.moveBy(const Offset(0, 12));
      await t.pump();
      await hand.moveBy(const Offset(0, 12));
      await t.pump();
      await hand.moveTo(rig.at(rig.row('b'), At.middle));
      await t.pump();
      expect(rig.state.aim, isNull);
      expect(rig.said.single, startsWith('Copy to '));
      await hand.moveTo(rig.at(rig.row('b'), At.top));
      await t.pump();
      expect(rig.said, [rig.state.widget.side.pinTo]);
      await hand.up();
      await t.pumpAndSettle();
      expect(rig.pinned.indexOf('Photos'), rig.pinned.indexOf('b') - 1);
      expect(rig.shell.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('$name: a place of the start page', (t) async {
      final rig = await _pump(t, layout);
      rig.shell.pane(0).goHome();
      await t.pumpAndSettle();
      final tile = find.byWidgetPredicate(
        (w) =>
            w is KitSideDraggable &&
            w.place?.label == 'box' &&
            w.place?.kind == KitPlaceKind.remote,
      );
      final onPage = tile
          .evaluate()
          .where((e) => e.findAncestorWidgetOfExactType<KitSideList>() == null)
          .single
          .widget;
      final hand = await rig.grab(find.byWidget(onPage));
      await hand.moveTo(rig.at(rig.row('b'), At.top));
      await t.pump();
      expect(rig.said, [rig.state.widget.side.pinTo]);
      await hand.up();
      await t.pumpAndSettle();
      expect(rig.pinned.indexOf('box'), rig.pinned.indexOf('b') - 1);
      expect([for (final p in rig.clouds) p.label], ['box', 'work']);
      expect(rig.shell.state(0).remote, isNull, reason: 'it was not opened');
    }, variant: shellPlatform);

    testWidgets('$name on a television: the menu of the rail', (t) async {
      final r = await TvRemote.start(
        t,
        layout: layout,
        prefs: {
          'bookmarks':
              '[{"name":"work","type":"drive","fs":"work:","path":"a"},'
              '{"name":"work","type":"drive","fs":"work:","path":"b"}]',
        },
      );
      List<String> pins() => [
        for (final p in r.container.read(pinnedPlacesProvider)) p.label,
      ];
      expect(pins(), ['a', 'b', 'Projects']);
      // On the start page only the place itself.
      await r.goTo('a');
      await r.menu();
      expect(find.text('Move down'), findsOneWidget);
      expect(find.textContaining('Move the group'), findsNothing);
      await r.goTo('Move down');
      await r.ok();
      expect(pins(), ['b', 'a', 'Projects']);
      // The rail is on the left, with a place of the same name.
      await r.left(5);
      await r.up(12);
      for (var i = 0; i < 12 && r.at != 'a'; i++) {
        await r.down();
      }
      await r.menu();
      await r.goTo('Move the group');
      await r.ok();
      await r.goTo('Move down');
      await r.ok();
      expect(
        r.container.read(sideBarOrderProvider).of(SideBarList.groups),
        isNot('pins'),
      );
      expect(
        r.container
            .read(sideBarOrderProvider)
            .of(SideBarList.groups)
            .indexOf('pins'),
        greaterThan(0),
      );
      expect(r.at, startsWith('a'), reason: 'the focus went along');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, variant: tvPlatform);
  }
}

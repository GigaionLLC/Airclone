/// Pictures of the side bar of every style, to look at: at rest, while things are
/// dragged, with the groups in another order, and its menus. Only made with
/// `--dart-define=shots=true`; they go to `build/explorer_shots/side_*.png`.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/mac_bookmarks.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/side_bar_order.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/ui/touch.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_shot.dart';
import 'support/linux_rig.dart' show loadLinuxFonts;
import 'support/mac_rig.dart' show loadMacFonts;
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
const _clouds = [
  kBox,
  Remote(name: 'photos-cloud', type: 'onedrive', fs: 'photos-cloud:'),
  kDrive,
];
const _pins = ['Trips', 'Invoices', 'Photos 2026'];

Future<SideRig> _pump(
  WidgetTester t,
  AppLayout layout,
  Brightness brightness, {
  DeviceForm form = DeviceForm.desktop,
  Size size = const Size(1100, 640),
  Remote? open = kDrive,
  List<Override> overrides = const [],
}) async {
  await loadLinuxFonts();
  await loadMacFonts();
  debugDragsInApp = form != DeviceForm.desktop;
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
    brightness: brightness,
    size: size,
    open: open,
    textScale: 1,
    prefs: prefs,
    overrides: [
      layoutPreferencesProvider.overrideWithValue(loaded),
      deviceFormProvider.overrideWith(() => FakeDevice(form)),
      remotesProvider.overrideWith((_) => _clouds),
      ...overrides,
    ],
  );
  final rig = SideRig(t, shell);
  await rig.pin(_pins);
  return rig;
}

void main() {
  if (!tvShots) {
    test('pictures', () {}, skip: 'only with --dart-define=shots=true');
    return;
  }

  // With --dart-define=AIRCLONE_MAS=true as well: the version for the Mac App
  // Store, with the app's name on top and no folder of the Mac yet.
  for (final b in Brightness.values) {
    if (!kInMacAppStore) break;
    testWidgets('mac app store ${b.name}', (t) async {
      Future<void> shot(String name) =>
          explorerShot(t, 'side_store_${b.name}_$name', whole: true);
      final rig = await _pump(
        t,
        AppLayout.mac,
        b,
        overrides: [
          foldersNeedGrantProvider.overrideWithValue(true),
          drivesProvider.overrideWithValue(const []),
        ],
      );
      final c = rig.shell.container;
      c.read(userLocationsProvider.notifier).remove('/p/');
      for (final width in [160.0, 200.0, 460.0]) {
        c.read(sidebarWidthProvider.notifier).state = width;
        await t.pumpAndSettle();
        await shot('${width.round()}');
      }
      c.read(sidebarWidthProvider.notifier).state = 200;
      for (final p in _pins) {
        c.read(bookmarksProvider.notifier).remove('work:', p);
      }
      await t.pumpAndSettle();
      await shot('no_pins');
      debugBookmarksRequired = true;
      KitOutsideDrag.instance.hasFolders = true;
      await rig.hold(null, rig.room.first);
      await t.pump(const Duration(milliseconds: 300));
      await shot('refused');
      debugBookmarksRequired = null;
      KitOutsideDrag.instance.hasFolders = null;
      await rig.shell.resize(const Size(800, 640));
      final home = t.element(find.byType(HomeScreen));
      AppCommands.navPane.call(CommandScope(home, home as WidgetRef));
      await t.pumpAndSettle();
      await shot('drawer');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, variant: shellPlatform);
  }

  for (final layout in _layouts.keys) {
    for (final b in Brightness.values) {
      Future<void> shot(WidgetTester t, String name) =>
          explorerShot(t, 'side_${layout.name}_${b.name}_$name', whole: true);

      testWidgets('${layout.name} ${b.name} window', (t) async {
        final rig = await _pump(t, layout, b);
        await shot(t, '1_rest');

        var hand = await rig.grab(rig.row('Trips'));
        await hand.moveTo(rig.at(rig.row('Photos 2026'), At.bottom));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        await shot(t, '2_pin_dragged');
        await hand.cancel();
        await t.pumpAndSettle();

        final one = boxDrag(['Garden']);
        await rig.hold(one, rig.row('Photos 2026'), At.top);
        await t.pump(const Duration(milliseconds: 300));
        await shot(t, '3_to_be_pinned');
        await t.pump(const Duration(milliseconds: 100));
        await rig.hold(one, rig.row('Photos 2026'));
        await t.pump(const Duration(milliseconds: 300));
        await t.pump(const Duration(milliseconds: 300));
        await shot(t, '4_to_be_copied');
        t.widget<KitDragWatch>(rig.watch(rig.row('Photos 2026'))).onLeft();
        await t.pump(const Duration(milliseconds: 400));

        debugBookmarksRequired = true;
        KitOutsideDrag.instance.hasFolders = true;
        await rig.hold(null, rig.row('Photos 2026'), At.top);
        await t.pump(const Duration(milliseconds: 300));
        await shot(t, '5_mac_app_store');
        t.widget<KitDragWatch>(rig.watch(rig.row('Photos 2026'))).onLeft();
        debugBookmarksRequired = null;
        KitOutsideDrag.instance.hasFolders = null;
        await t.pump(const Duration(milliseconds: 400));

        final headings = layout != AppLayout.linux;
        if (headings) {
          hand = await rig.grab(rig.row('[pins]'));
          await hand.moveTo(rig.at(rig.row('work'), At.bottom));
          await t.pump();
          await t.pump(const Duration(milliseconds: 300));
          await shot(t, '6_group_dragged');
          await hand.cancel();
          await t.pumpAndSettle();

          final many = [for (var i = 1; i < 30; i++) 'Year ${1990 + i}'];
          await rig.pin(many);
          final list = t.getRect(rig.list);
          rig.shell.container
              .read(sideBarOrderProvider.notifier)
              .move(
                SideBarList.groups,
                ['computer'],
                before: 'pins',
                shown: [for (final g in SideBarGroup.values) g.name],
              );
          await t.pumpAndSettle();
          hand = await rig.grab(rig.row('[computer]'));
          await hand.moveTo(Offset(list.center.dx, list.bottom - 100));
          await t.pump();
          await t.pump(const Duration(milliseconds: 300));
          await shot(t, '6b_group_below_a_long_one');
          await hand.cancel();
          await t.pumpAndSettle();
          rig.shell.container.read(sideBarOrderProvider.notifier).reset();
          for (final p in many) {
            rig.shell.container
                .read(bookmarksProvider.notifier)
                .remove('work:', p);
          }
          await t.pumpAndSettle();
        }
        rig.shell.container
            .read(sideBarOrderProvider.notifier)
            .move(
              SideBarList.groups,
              ['pins'],
              before: null,
              shown: [for (final g in SideBarGroup.values) g.name],
            );
        await t.pumpAndSettle();
        await shot(t, '7_groups_in_another_order');

        await t.tap(
          rig.row(headings ? '[pins]' : 'Trips'),
          buttons: kSecondaryButton,
        );
        await t.pumpAndSettle();
        await shot(t, '8_menu');
        await t.tapAt(const Offset(700, 600));
        await t.pumpAndSettle();
        await t.tapAt(const Offset(700, 600));
        await t.pumpAndSettle();

        rig.shell.container.read(sideBarOrderProvider.notifier).reset();
        for (final p in _pins) {
          rig.shell.container
              .read(bookmarksProvider.notifier)
              .remove('work:', p);
        }
        rig.shell.container.read(userLocationsProvider.notifier).remove('/p/');
        await t.pumpAndSettle();
        await shot(t, '9_nothing_pinned');
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      }, variant: shellPlatform);

      testWidgets('${layout.name} ${b.name} tablet', (t) async {
        final rig = await _pump(
          t,
          layout,
          b,
          form: DeviceForm.tablet,
          size: const Size(1100, 760),
        );
        final hand = await rig.grab(
          rig.row('Trips'),
          kind: PointerDeviceKind.touch,
        );
        await hand.moveTo(rig.at(rig.row('Photos 2026'), At.bottom));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        await shot(t, 'tablet_1_finger_drags');
        await hand.cancel();
        await t.pumpAndSettle();
        layout == AppLayout.airclone
            ? await t.tap(
                find.descendant(
                  of: rig.row('Trips'),
                  matching: find.byTooltip('Actions'),
                ),
              )
            : await t.longPress(rig.row('Trips'));
        await t.pumpAndSettle();
        await shot(t, 'tablet_2_menu');
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      }, variant: shellPlatform);

      testWidgets('${layout.name} ${b.name} phone', (t) async {
        await _pump(
          t,
          layout,
          b,
          form: DeviceForm.phone,
          size: const Size(390, 844),
          open: null,
        );
        if (layout == AppLayout.linux) {
          await t.tapAt(const Offset(30, 28));
          await t.pumpAndSettle();
        }
        await shot(t, 'phone_1_rest');
        final pin = find.text('Trips').hitTestable().first;
        layout == AppLayout.airclone
            ? await t.tap(
                find.descendant(
                  of: find.ancestor(of: pin, matching: find.byType(ListTile)),
                  matching: find.byTooltip('Actions'),
                ),
              )
            : await t.longPress(pin);
        await t.pumpAndSettle();
        await shot(t, 'phone_2_menu');
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      }, variant: shellPlatform);

      if (layout == AppLayout.airclone) continue;
      testWidgets('${layout.name} ${b.name} television', (t) async {
        final r = await TvRemote.start(
          t,
          layout: layout,
          brightness: b,
          overrides: [remotesProvider.overrideWith((_) => _clouds)],
        );
        for (final p in _pins) {
          r.container
              .read(bookmarksProvider.notifier)
              .add(Bookmark(name: 'work', type: 'drive', fs: 'work:', path: p));
        }
        await r.settle();
        await r.left(5);
        await r.up(12);
        for (var i = 0; i < 12 && r.at != 'Trips'; i++) {
          await r.down();
        }
        await r.menu();
        await r.goTo('Move down');
        await shot(t, 'tv_1_menu');
        await r.goTo('Move the group');
        await r.ok();
        await r.goTo('Move down');
        await r.ok();
        await shot(t, 'tv_2_group_moved');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      }, variant: tvPlatform);
    }
  }
}

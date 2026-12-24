/// Going from any layout to any other keeps what the user was doing, and each
/// layout comes back the way it was left.
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/arranged_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/home_screen.dart' show HomeScreen;
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:airclone/src/ui/layouts/layout_spec.dart';
import 'package:airclone/src/ui/linux/linux_icons.dart';
import 'package:airclone/src/ui/linux/linux_shell.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/mac/mac_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _on = {'show_experimental_layouts': true};
final _all = layoutSpecs.keys.toList();

extension on Shell {
  /// [moving] when something on screen never stops, such as a transfer.
  Future<void> use(AppLayout layout, {bool moving = false}) async {
    await container
        .read(savedLayoutsProvider.notifier)
        .set(DeviceForm.desktop, layout);
    if (moving) {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    } else {
      await tester.pumpAndSettle();
    }
    expect(container.read(arrangedLayoutProvider), layout);
  }

  WindowTabsState get tabs => container.read(windowTabsProvider);

  /// The names selected in the left pane, whatever its view.
  Set<String> get picked => {
    for (final g in selectionGroups(state(0))) ...g.names,
  };
}

void main() {
  for (final from in _all) {
    for (final to in _all) {
      if (from == to) continue;
      testWidgets('${from.name} to ${to.name} and back', (t) async {
        final shell = await pumpShell(t, prefs: _on);
        await shell.use(from);
        final pane = shell.pane(0);
        await pane.navigateTo('Photos');
        pane.selectOnly('two.txt');
        await t.pumpAndSettle();
        final entries = shell.state(0).entries;
        final id = shell.tabs.tabs.firstOrNull?.id;

        for (final layout in [to, from]) {
          await shell.use(layout);
          final s = shell.state(0);
          expect((s.remote, s.path), (kDrive, 'Photos'));
          expect(shell.picked, {'two.txt'});
          expect(s.entries, same(entries));
          expect(shell.tabs.enabled, layoutSpec(layout).windowTabs);
        }
        if (id != null) expect(shell.tabs.tabs.single.id, id);
        expect(t.takeException(), isNull);
      }, variant: shellPlatform);
    }
  }

  testWidgets('tabs, a split tab, selections and a running transfer go round '
      'all layouts', (t) async {
    final shell = await pumpShell(t, prefs: _on);
    await shell.use(AppLayout.explorer);
    final tabs = shell.container.read(windowTabsProvider.notifier);
    await shell.pane(0).navigateTo('Photos');
    shell.pane(0).toggleSelect('one.txt');
    tabs.openNew(remote: kBox);
    await t.pumpAndSettle();
    tabs.setSplit(true);
    await t.pumpAndSettle();
    await shell.pane(1).open(kDrive, path: 'Photos');
    shell.pane(0).toggleSelect('beta.txt');
    tabs.openNew(remote: kDrive);
    await t.pumpAndSettle();
    shell.pane(0).toggleSelect('gamma.txt');
    await t.pumpAndSettle();

    List<Object> seen() => [
      for (final w in shell.tabs.tabs)
        (w.id, w.side, w.sides.map((s) => s.location).join(' | ')),
      shell.tabs.current,
      shell.picked.join(),
    ];
    final before = seen();
    expect(before, hasLength(5));

    final jobs = shell.container.read(jobsControllerProvider.notifier);
    final job = jobs.add(type: JobType.copy, source: 'work:a', dest: 'box:a');
    final started = shell.engineStarts;
    shell.client.calls.clear();

    // Every layout with window tabs, there and back.
    final windowTabs = [
      for (final l in _all)
        if (layoutSpec(l).windowTabs) l,
    ];
    for (final layout in [
      ...windowTabs,
      ...windowTabs.reversed,
      AppLayout.explorer,
    ]) {
      await shell.use(layout, moving: true);
      expect(seen(), before, reason: layout.name);
    }
    // Airclone has no window tabs, but nothing may be closed or lost.
    await shell.use(AppLayout.airclone, moving: true);
    await shell.use(_all.last, moving: true);
    final again = seen();
    expect(
      {for (final w in shell.tabs.tabs) ...w.sides.map((s) => s.location)},
      {'work:Photos', 'box:', 'work:'},
      reason: '$again',
    );
    final running = shell.container.read(jobsControllerProvider).single;
    expect((running.id, running.status), (job.id, JobStatus.running));
    expect(shell.engineStarts, started);
    expect(shell.client.sent('job/stop'), isEmpty);
    expect(shell.client.writes, isEmpty);
    expect(t.takeException(), isNull);
    jobs.remove(job.id);
    await t.pump(const Duration(seconds: 5));
  }, variant: shellPlatform);

  for (final layout in _all.skip(2)) {
    testWidgets('${layout.name}: works, with its own keys', (t) async {
      final shell = await pumpShell(t, prefs: _on);
      await shell.use(layout);
      final own = layout == AppLayout.mac ? MacShell : LinuxWideShell;
      expect(find.byType(own), findsOneWidget);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyT);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(shell.tabs.tabs, hasLength(2));
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(shell.state(0).remote, kDrive);

      shell.pane(0).selectOnly('alpha.txt');
      await t.pumpAndSettle();
      await t.sendKeyEvent(
        layout == AppLayout.mac
            ? LogicalKeyboardKey.enter
            : LogicalKeyboardKey.f2,
      );
      await t.pumpAndSettle();
      // Where it stands, or in a dialog.
      expect(
        layout == AppLayout.mac
            ? find.byType(KitRenameField)
            : find.text('Rename'),
        findsWidgets,
      );
      await shell.resize(const Size(400, 800));
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);
  }

  testWidgets('Enter presses the button that has the keyboard', (t) async {
    final shell = await pumpShell(t, prefs: _on);
    await shell.use(AppLayout.linux);
    shell.pane(0).toggleSelect('Photos');
    await t.pumpAndSettle();
    Focus.of(
      t.element(
        find.descendant(
          of: find.byTooltip('Show as icons (Ctrl+2)'),
          matching: find.byType(LinuxIcon),
        ),
      ),
    ).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(shell.state(0).path, '');
    expect(shell.state(0).viewMode, ViewMode.grid);
  }, variant: shellPlatform);

  testWidgets('Go to folder opens what was typed, or says why not', (t) async {
    final shell = await pumpShell(t, prefs: _on);
    await shell.use(AppLayout.explorer);
    final home = t.element(find.byType(HomeScreen));
    AppCommands.goToFolder.call(CommandScope(home, home as WidgetRef));
    await t.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(t.widget<TextField>(field).controller!.text, 'work:');
    await t.enterText(field, 'nowhere:x');
    await t.tap(find.text('Go'));
    await t.pumpAndSettle();
    expect(find.text('There is no remote called "nowhere".'), findsOneWidget);
    await t.enterText(field, 'box:Photos');
    await t.tap(find.text('Go'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect((shell.state(0).remote, shell.state(0).path), (kBox, 'Photos'));
    expect(shell.pane(0).canBack, isTrue);
  }, variant: shellPlatform);

  testWidgets(
    'while typing on a Mac, Option and an arrow move in the text',
    (t) async {
      final shell = await pumpShell(t, prefs: _on);
      await shell.use(AppLayout.explorer);
      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      final home = t.element(find.byType(HomeScreen));
      CommandScope scope() => CommandScope(home, home as WidgetRef);
      AppCommands.search.call(scope());
      await t.pumpAndSettle();
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pumpAndSettle();
      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      expect(shell.state(0).path, mac ? 'Photos' : '');
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets('views, sizes and switches belong to the layout', (t) async {
    final shell = await pumpShell(t, prefs: _on);
    const linux = AppLayout.linux;
    shell.set(sidebarWidthProvider, 300.0);
    shell.set(inspectorVisibleProvider, true);
    await shell.container.read(paneSplitRatioProvider.notifier).set(.3);
    await shell.use(linux);
    // As wide as the window says, until it is dragged.
    expect(shell.container.read(sidebarWidthProvider), 0);
    expect(shell.container.read(inspectorVisibleProvider), isFalse);
    expect(shell.container.read(paneSplitRatioProvider), .5);
    shell.set(sidebarWidthProvider, 200.0);
    shell.set(sidebarVisibleProvider, false);
    await shell.container.read(paneSplitRatioProvider.notifier).set(.7);
    shell.pane(0).setViewMode(ViewMode.grid);
    await t.pumpAndSettle();

    await shell.use(AppLayout.airclone);
    expect(shell.container.read(sidebarWidthProvider), 300);
    expect(shell.container.read(sidebarVisibleProvider), isTrue);
    expect(shell.container.read(inspectorVisibleProvider), isTrue);
    expect(shell.container.read(paneSplitRatioProvider), .3);
    expect(shell.state(0).viewMode, ViewMode.list);

    await shell.use(linux);
    expect(shell.container.read(sidebarWidthProvider), 200);
    expect(shell.container.read(sidebarVisibleProvider), isFalse);
    expect(shell.container.read(paneSplitRatioProvider), .7);
    expect(shell.state(0).viewMode, ViewMode.grid);
    final p = await SharedPreferences.getInstance();
    expect(p.getDouble('linux_nav_width'), 200);
    expect(p.getBool('linux_sidebar'), false);
    expect(p.getDouble('linux_pane_split_ratio'), .7);
    expect(p.getDouble('pane_split_ratio'), .3);
  }, variant: shellPlatform);

  if (kMacLayoutInBuild) {
    testWidgets('the columns never show up in another layout', (t) async {
      final shell = await pumpShell(t, prefs: _on);
      await shell.use(AppLayout.mac);
      shell.pane(0).setViewMode(ViewMode.columns);
      await shell.pane(0).openColumn('Photos');
      shell.pane(0).selectTreeOnly('Photos/two.txt');
      await t.pumpAndSettle();
      for (final layout in [AppLayout.airclone, AppLayout.explorer]) {
        await shell.use(layout);
        final s = shell.state(0);
        expect(s.viewMode, ViewMode.list);
        expect(s.path, 'Photos');
        expect(s.selected, {'two.txt'});
        await shell.use(AppLayout.mac);
        expect(shell.state(0).viewMode, ViewMode.columns);
        expect(shell.state(0).tree.selected, {'Photos/two.txt'});
      }
    }, variant: shellPlatform);
  }

  test('a device without a form of the layout is arranged as Airclone', () {
    for (final form in DeviceForm.values) {
      expect(arrangementOf(AppLayout.explorer, form), AppLayout.explorer);
      expect(arrangementOf(AppLayout.linux, form), AppLayout.linux);
      expect(
        arrangementOf(AppLayout.mac, form),
        kMacLayoutInBuild ? AppLayout.mac : AppLayout.airclone,
      );
    }
  });

  // Run it also with --dart-define=AIRCLONE_MAS=true, with
  // --dart-define=AIRCLONE_MAS_WEB=true and with
  // --dart-define=AIRCLONE_IOS_STORE=true.
  test('which builds have macOS Style', () {
    expect(
      kMacLayoutInBuild,
      kIosAppStoreBuild
          ? isFalse
          : kInMacAppStore
          ? kMacStyleInMacAppStore
          : isTrue,
    );
    expect(layoutSpecs.containsKey(AppLayout.mac), kMacLayoutInBuild);
    for (final form in DeviceForm.values) {
      expect(
        AppLayout.mac.statusOn(form),
        kMacLayoutInBuild
            ? isNot(LayoutStatus.unsupported)
            : LayoutStatus.unsupported,
      );
      // Stored by a build that has it, and asking for unfinished ones too.
      expect(
        resolveLayout(savedName: 'mac', form: form, showExperimental: true),
        kMacLayoutInBuild
            ? (layout: AppLayout.mac, reason: LayoutReason.chosen)
            : (
                layout: AppLayout.airclone,
                reason: LayoutReason.unsupportedOnForm,
              ),
      );
    }
  });

  test('every lane that builds for an Apple store says so', () {
    const ios = '--dart-define=AIRCLONE_IOS_STORE=true';
    const mac = '--dart-define=AIRCLONE_MAS=true';
    // With `mac` a browser would look for the config where only the app has it.
    const macWeb = '--dart-define=AIRCLONE_MAS_WEB=true';
    final lanes = Directory(
      '../.github/workflows',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.yml'));
    final found = <String, int>{};
    for (final lane in lanes) {
      final name = lane.uri.pathSegments.last;
      final forMac = name.startsWith('mas-');
      for (final line in lane.readAsLinesSync()) {
        final text = line.trim();
        // A test run with a flag builds nothing.
        if (text.startsWith('#') || text.startsWith('flutter test ')) continue;
        final wants = text.contains('flutter build ios --release')
            ? ios
            : text.contains('flutter build macos') && forMac
            ? mac
            : text.contains('flutter build web') && forMac
            ? macWeb
            : null;
        for (final flag in [ios, mac, macWeb]) {
          expect(
            text.contains(flag),
            flag == wants,
            reason: '$name: $flag in "$text"',
          );
        }
        if (wants != null) found[wants] = (found[wants] ?? 0) + 1;
      }
    }
    expect(found, {ios: 2, mac: 3, macWeb: 1});
  });
}

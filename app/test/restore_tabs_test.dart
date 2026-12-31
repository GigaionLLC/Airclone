/// The tabs of the last run: what is kept of them, when they come back, and that
/// a start that goes wrong does not lose them.
library;

import 'dart:async';
import 'dart:convert';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/state/look_preview.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/restore_tabs.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/home_screen.dart' show HomeScreen;
import 'package:airclone/src/ui/restore_tabs_row.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _key = 'window_tabs_v1';
const _disk = Remote(name: 'Disk', type: 'local', fs: 'C:/', isLocal: true);

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

class _Engine extends EngineController {
  _Engine(this.client, this.ready);
  final ShellClient client;
  bool ready;
  @override
  EngineUi build() => ready
      ? EngineUi(phase: EnginePhase.ready, client: client)
      : const EngineUi(phase: EnginePhase.locating);
  void isReady() {
    ready = true;
    state = build();
  }
}

/// Folders that macOS has not opened for the app yet.
class _Folders extends UserLocations {
  _Folders(this.opened);
  final Future<void> opened;
  @override
  List<LocalLocation> build() {
    ready = opened;
    return const [];
  }
}

/// One run of the app, without its window.
class _Run {
  _Run({
    DeviceForm form = DeviceForm.tablet,
    List<Remote> remotes = const [kDrive, kBox],
    bool ready = true,
    bool listFails = false,
    Future<void>? grants,
    LookStart? lookStart,
  }) {
    c = ProviderContainer(
      overrides: [
        deviceFormProvider.overrideWith(() => _Device(form)),
        engineControllerProvider.overrideWith(() => _Engine(client, ready)),
        remotesProvider.overrideWith(
          (_) async => listFails ? throw StateError('no list') : remotes,
        ),
        if (grants != null) ...[
          foldersNeedGrantProvider.overrideWithValue(true),
          userLocationsProvider.overrideWith(() => _Folders(grants)),
        ],
        if (lookStart != null) lookStartProvider.overrideWithValue(lookStart),
      ],
    );
    addTearDown(c.dispose);
    c.read(windowTabsProvider.notifier).enter();
    c.read(tabKeeperProvider.notifier).start();
  }
  final client = ShellClient();
  late final ProviderContainer c;

  WindowTabs get win => c.read(windowTabsProvider.notifier);
  WindowTabsState get ui => c.read(windowTabsProvider);
  List<String> get tabs => [
    for (final t in ui.tabs)
      '${[for (final s in t.sides) s.location].join(' + ')}'
          '${t.split ? ' @${t.side}' : ''}',
  ];
  List<Object?> get listed => [
    for (final p in client.sent('operations/list')) '${p['fs']}${p['remote']}',
  ];
}

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// A run that leaves three tabs, the split one in front.
Future<List<String>> _firstRun() async {
  final r = _Run();
  await _settle();
  r.win.openNew(remote: kDrive, path: 'Photos');
  r.win.openNew(remote: _disk, path: 'Work');
  r.win.setSplit(true);
  await r.c.read(paneProvider(1).notifier).open(kBox);
  r.win.setSide(1);
  r.win.openNew(remote: kDrive, background: true);
  await _settle();
  return r.tabs;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'tabs, splits and the one in front come back; only it is listed',
    () async {
      final before = await _firstRun();
      expect(before, contains('C:/Work + box: @1'));
      final r = _Run();
      await _settle();
      expect(r.tabs, before);
      expect(r.tabs[r.ui.current], 'C:/Work + box: @1');
      expect(r.c.read(singlePaneProvider), isFalse);
      expect(r.c.read(activePaneProvider), 1);
      expect(r.listed, hasLength(2));
      expect(
        r.ui.canReopen,
        isFalse,
        reason: 'the empty tab is not a closed one',
      );
      // Another one is listed when it is selected.
      r.win.select(r.ui.tabs[1].id);
      await _settle();
      expect(r.listed, hasLength(3));
    },
  );

  test(
    'the look page open: saved tabs are there at once and X keeps them',
    () async {
      final before = await _firstRun();
      final stored = (await SharedPreferences.getInstance()).getString(_key);
      const oldPage = LookStart(isNew: false, seen: 0);
      final r = _Run(lookStart: oldPage);
      await _settle();
      expect(r.c.read(lookIntroProvider), isTrue);
      expect(r.c.read(lookPreviewProvider), isNull, reason: 'nothing tried');
      // The saved tabs come back at once; the open page writes nothing.
      expect(r.tabs, before);
      expect((await SharedPreferences.getInstance()).getString(_key), stored);
      // Closing with X (no look accepted) leaves the tabs there.
      await r.c.read(lookIntroProvider.notifier).answered();
      await _settle();
      expect(r.c.read(lookIntroProvider), isFalse);
      expect(r.tabs, before);
      expect((await SharedPreferences.getInstance()).getString(_key), stored);
    },
  );

  test(
    'quitting while the look page is open keeps the saved tabs for the next start',
    () async {
      final before = await _firstRun();
      final stored = (await SharedPreferences.getInstance()).getString(_key);
      const oldPage = LookStart(isNew: false, seen: 0);
      final first = _Run(lookStart: oldPage);
      await _settle();
      expect(first.c.read(lookIntroProvider), isTrue);
      expect(first.tabs, before);
      expect((await SharedPreferences.getInstance()).getString(_key), stored);
      // The next start, with the page still due, still has the saved tabs.
      final next = _Run(lookStart: oldPage);
      await _settle();
      expect(next.c.read(lookIntroProvider), isTrue);
      expect(next.tabs, before);
      expect((await SharedPreferences.getInstance()).getString(_key), stored);
    },
  );

  test(
    'a run with no look page restores and writes the session as before',
    () async {
      final before = await _firstRun();
      final r = _Run();
      await _settle();
      expect(r.c.read(lookIntroProvider), isFalse);
      expect(r.c.read(lookPreviewProvider), isNull);
      expect(r.tabs, before);
      r.win.openNew(
        remote: const Remote(
          name: 'Other',
          type: 'local',
          fs: 'E:/',
          isLocal: true,
        ),
      );
      await _settle();
      final p = await SharedPreferences.getInstance();
      expect(p.getString(_key), contains('E:/'));
    },
  );

  test('in a sandbox they wait until macOS has opened the folders', () async {
    final before = await _firstRun();
    final stored = (await SharedPreferences.getInstance()).getString(_key);
    final grants = Completer<void>();
    final r = _Run(grants: grants.future);
    await _settle();
    // What the start page is called depends on the kind of device.
    expect(r.tabs, hasLength(1));
    expect(r.tabs, isNot(before));
    expect(r.listed, isEmpty);
    expect((await SharedPreferences.getInstance()).getString(_key), stored);
    grants.complete();
    await _settle();
    expect(r.tabs, before);
    expect(r.listed, hasLength(2));
  });

  test(
    'local tabs open early, cloud identities wait, and settings survive',
    () async {
      final before = await _firstRun();
      final stored = (await SharedPreferences.getInstance()).getString(_key);
      final r = _Run(ready: false);
      await _settle();
      expect(r.tabs, [
        for (final location in before)
          location
              .replaceAll('work:Photos', 'Cloud folder:')
              .replaceAll('work:', 'Cloud folder:')
              .replaceAll('box:', 'Cloud folder:'),
      ]);
      expect(r.listed, isEmpty);
      expect(r.tabs[r.ui.current], 'C:/Work + Cloud folder: @1');
      expect((await SharedPreferences.getInstance()).getString(_key), stored);
      (r.c.read(engineControllerProvider.notifier) as _Engine).isReady();
      await _settle();
      expect(r.tabs, before);
    },
  );

  test('while the list of clouds fails, tabs are still kept', () async {
    final before = await _firstRun();
    final r = _Run(listFails: true);
    await _settle();
    expect(r.tabs, before, reason: 'it is not known that a cloud is gone');
    r.win.openNew(
      remote: const Remote(
        name: 'Other',
        type: 'local',
        fs: 'E:/',
        isLocal: true,
      ),
    );
    await _settle();
    final next = _Run();
    await _settle();
    expect(next.tabs, r.tabs);
    expect(next.tabs, containsAll([...before, 'E:/']));
  });

  test('a cloud tab copied, closed and reopened before the engine runs is '
      'the cloud it was', () async {
    await _firstRun();
    final r = _Run(ready: false);
    await _settle();
    final cloud = r.ui.tabs.firstWhere(
      (t) => t.sides.first.location != 'C:/Work' && !t.sides.first.isHome,
    );
    final waiting = r.tabs.where((t) => t == 'Cloud folder:').length;
    r.win.duplicate(cloud.id);
    r.win.close(r.ui.tabs[r.ui.current].id);
    expect(r.ui.canReopen, isTrue);
    expect(r.win.reopenClosed().reopened, isTrue);
    expect(r.tabs.where((t) => t == 'Cloud folder:'), hasLength(waiting + 1));
    expect(r.tabs.join(), isNot(contains('work')));
    (r.c.read(engineControllerProvider.notifier) as _Engine).isReady();
    await _settle();
    expect(r.tabs.join(), isNot(contains('Cloud folder')));
    expect(r.tabs.where((t) => t == 'work:Photos'), hasLength(2));
  });

  test('a place on a remote that is gone is left out', () async {
    await _firstRun();
    final r = _Run(remotes: const [kDrive]);
    await _settle();
    expect(r.tabs, isNot(contains(contains('box:'))));
    expect(r.tabs, contains('C:/Work'));
    expect(r.tabs[r.ui.current], 'C:/Work');
  });

  test(
    'something that is open already stays, and nothing comes back',
    () async {
      await _firstRun();
      final r = _Run(ready: false);
      r.win.openNew(remote: kDrive);
      (r.c.read(engineControllerProvider.notifier) as _Engine).isReady();
      await _settle();
      expect(r.tabs, ['This tablet', 'work:']);
    },
  );

  test('on a computer it is off, and nothing is written down', () async {
    for (final (form, on) in [
      (DeviceForm.phone, true),
      (DeviceForm.tablet, true),
      (DeviceForm.desktop, false),
      (DeviceForm.tv, false),
      (DeviceForm.web, false),
    ]) {
      expect(_Run(form: form).c.read(restoreTabsProvider), on, reason: '$form');
    }
    SharedPreferences.setMockInitialValues({});
    final r = _Run(form: DeviceForm.desktop);
    await _settle();
    r.win.openNew(remote: kDrive);
    await _settle();
    final p = await SharedPreferences.getInstance();
    expect(p.containsKey(_key), isFalse);
    // Switched on it starts at once, switched off it leaves nothing behind.
    await r.c.read(restoreTabsProvider.notifier).set(true);
    await _settle();
    expect(p.getString(_key), contains('work:'));
    final next = _Run(form: DeviceForm.desktop);
    await _settle();
    expect(next.tabs, r.tabs);
    await next.c.read(restoreTabsProvider.notifier).set(false);
    await _settle();
    expect(p.containsKey(_key), isFalse);
  });

  test('damaged data is the same as none', () async {
    for (final bad in ['', '{', '[]', '{"tabs":[{"a":3}],"current":0}']) {
      SharedPreferences.setMockInitialValues({_key: bad});
      final r = _Run();
      await _settle();
      expect(r.tabs, ['This tablet'], reason: bad);
      r.win.openNew(remote: kDrive);
      await _settle();
      final p = await SharedPreferences.getInstance();
      expect((jsonDecode(p.getString(_key)!) as Map)['tabs'], hasLength(2));
    }
  });

  testWidgets(
    'the real window, with its switch in Settings',
    variant: shellPlatform,
    (t) async {
      const place = {
        'name': 'work',
        'type': 'drive',
        'fs': 'work:',
        'isLocal': false,
        'path': 'Photos',
      };
      final shell = await pumpShell(
        t,
        skin: Skin.windows,
        open: null,
        size: const Size(1280, 1400),
        prefs: {
          'layout_desktop': 'explorer',
          'show_experimental_layouts': true,
          'restore_tabs': true,
          _key: jsonEncode({
            'current': 0,
            'tabs': [
              {'a': place, 'b': null, 'side': 0},
              {'a': null},
            ],
          }),
        },
      );
      await t.pumpAndSettle();
      final tabs = shell.container.read(windowTabsProvider);
      expect(tabs.tabs, hasLength(2));
      expect(tabs.tabs.first.split, isTrue);
      expect(shell.state(0).path, 'Photos');
      expect(find.text('one.txt'), findsOneWidget);

      showSettingsDialog(t.element(find.byType(HomeScreen)));
      await t.pumpAndSettle();
      final row = find.byType(RestoreTabsSettingsRow);
      expect(find.text('Continue where I left off'), findsOneWidget);
      await t.tap(find.descendant(of: row, matching: find.byType(Switch)));
      await t.pumpAndSettle();
      final p = await SharedPreferences.getInstance();
      expect(p.getBool('restore_tabs'), isFalse);
      expect(p.containsKey(_key), isFalse);
    },
  );
}

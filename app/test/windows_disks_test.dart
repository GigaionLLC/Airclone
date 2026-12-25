/// A disk that is plugged in while Airclone runs appears, and one that is pulled
/// out goes, without the window ever waiting for a disk.
library;

import 'dart:async';
import 'dart:io';

import 'support/side_open.dart';

import 'package:airclone/src/native/native_probes.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/windows_disks.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_tree.dart';
import 'package:airclone/src/ui/layout_kit/folder_failed.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

const _stick = Remote(
  name: 'Disk (E:)',
  type: 'local',
  fs: 'E:/',
  isLocal: true,
);
const _work = Remote(name: 'work', type: 'drive', fs: 'work:');

/// The computer: which roots answer, throw, or never say anything.
class _Pc {
  final there = <String>{'C:/', 'D:/'};
  final notReady = <String>{};
  final silent = <String, Completer<bool>>{};

  /// The number of the volume in each, and which are made to be taken out.
  final volumes = <String, int>{};
  final removable = <String>{};
  final asked = <String>[];
  int bits = 0xC;

  Future<bool> stat(String root) {
    asked.add(root);
    if (silent[root] case final wait?) return wait.future;
    if (notReady.contains(root)) {
      return Future.error(
        FileSystemException(
          'Exists failed',
          root,
          const OSError('The device is not ready', 21),
        ),
      );
    }
    return Future.value(there.contains(root));
  }

  Future<DiskVolume> volume(String root) async =>
      (serial: volumes[root], removable: removable.contains(root));

  /// A card in a reader, which has its letter with and without one.
  void putIn(int card) {
    bits |= _bit('E');
    there.add('E:/');
    removable.add('E:/');
    volumes['E:/'] = card;
  }

  void takeOut() => there.remove('E:/');

  void plugIn(String letter) {
    there.add('$letter:/');
    bits |= _bit(letter);
  }

  void pull(String letter) {
    there.remove('$letter:/');
    bits &= ~_bit(letter);
  }

  static int _bit(String letter) => 1 << (letter.codeUnitAt(0) - 65);
}

/// The engine, whose disks are those of [pc].
class _Client implements RcloneClient {
  _Client(this.pc);
  final _Pc pc;
  final listed = <String>[];
  List<String> onStick = ['Trip', 'Notes'];
  Completer<void>? hold;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/list') return const {};
    // A disk is listed with an option in its name: `E:/` in one form or another.
    final fs = '${params!['fs']}';
    final path = '${params['remote']}';
    final disk = fs.contains('E:/');
    listed.add('${disk ? 'E:/' : fs}|$path');
    if (hold case final wait?) await wait.future;
    if (disk && !pc.there.contains('E:/')) {
      throw RcloneException(method, 'directory not found');
    }
    return {
      'list': [
        for (final n in disk ? onStick : ['Photos'])
          {
            'Name': n,
            'Path': path.isEmpty ? n : '$path/$n',
            'IsDir': true,
            'Size': -1,
          },
      ],
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(kSideOpen));

  /// Runs [body] with the disks of a computer being watched.
  void pcTest(
    String name,
    Future<void> Function(WidgetTester t, _Pc pc, ProviderContainer c) body, {
    void Function(_Pc pc)? before,
  }) => testWidgets(name, (t) async {
    final pc = _Pc();
    before?.call(pc);
    final c = ProviderContainer(
      overrides: [
        diskStatProvider.overrideWithValue(pc.stat),
        diskBitsProvider.overrideWithValue(() => pc.bits),
        diskVolumeProvider.overrideWithValue(pc.volume),
        engineControllerProvider.overrideWith(() => _Engine(_Client(pc))),
      ],
    );
    c.read(windowsDisksProvider.notifier).start();
    await t.pump();
    await body(t, pc, c);
    // Before the test looks for timers that were left.
    c.dispose();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  String disks(ProviderContainer c) => c.read(windowsDisksProvider);
  _Client engine(ProviderContainer c) =>
      c.read(engineControllerProvider).client! as _Client;

  group('the list of disks', () {
    pcTest('a stick appears and goes by itself', (t, pc, c) async {
      expect(disks(c), 'CD');
      pc.plugIn('E');
      await t.pump(kDiskWatch);
      expect(disks(c), 'CDE');
      pc.pull('E');
      await t.pump(kDiskWatch);
      expect(disks(c), 'CD');
    });

    pcTest('nothing is read while nothing changes', (t, pc, c) async {
      pc.asked.clear();
      await t.pump(const Duration(minutes: 1));
      expect(pc.asked, isEmpty);
    });

    pcTest('a new disk may need a moment', (t, pc, c) async {
      pc.plugIn('E');
      pc.notReady.add('E:/');
      await t.pump(kDiskWatch);
      expect(disks(c), 'CD');
      pc.notReady.clear();
      await t.pump(kDiskWatch);
      expect(disks(c), 'CDE');
    });

    pcTest('the window getting the focus is a reason to look', (
      t,
      pc,
      c,
    ) async {
      // A card in a reader that had its letter all along.
      pc.there.add('F:/');
      await t.pump(const Duration(minutes: 1));
      expect(disks(c), 'CD');
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pump();
      expect(disks(c), 'CDF');
    });

    pcTest('watched beside another window, and while hidden', (t, pc, c) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      pc.plugIn('E');
      await t.pump(kDiskWatch);
      expect(disks(c), 'CDE');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      pc.pull('E');
      await t.pump(kDiskWatch);
      expect(disks(c), 'CD');
      await t.pump(const Duration(minutes: 1));
      pc.asked.clear();
      await t.pump(const Duration(minutes: 5));
      expect(pc.asked, isEmpty, reason: 'no disk is read for nothing');
    });

    pcTest(
      'a dead network drive holds up no other, and is asked once at a time',
      before: (pc) => pc.silent['N:/'] = Completer(),
      (t, pc, c) async {
        expect(disks(c), 'CD');
        final watch = c.read(windowsDisksProvider.notifier);
        for (var i = 0; i < 20; i++) {
          unawaited(watch.look());
        }
        pc.plugIn('E');
        await t.pump(kDiskWatch);
        expect(disks(c), 'CDE');
        expect(pc.asked.where((r) => r == 'N:/'), hasLength(1));
        // Its server is back: that answer counts, and so does what came after.
        pc.there.add('N:/');
        pc.silent.remove('N:/')!.complete(true);
        await t.pump();
        expect(disks(c), 'CDEN');
        expect(pc.asked.where((r) => r == 'N:/'), hasLength(2));
      },
    );
  });

  test('a disk keeps the name and the root its settings go by', () {
    expect(
      [for (final d in windowsDrives('CE')) (d.remote.name, d.remote.fs)],
      [('Disk (C:)', 'C:/'), ('Disk (E:)', 'E:/')],
    );
    expect(windowsDrives(''), isEmpty);
  });

  test('Windows itself says which letters it uses', () {
    final bits = windowsDriveLetters();
    if (!Platform.isWindows) return expect(bits, isNull);
    final here = Directory.current.path.toUpperCase().codeUnitAt(0) - 65;
    expect(bits! & (1 << here), isNot(0));
  });

  test('the volume in a disk has a number', () {
    final volume = windowsVolume(Directory.current.path.substring(0, 2));
    if (!Platform.isWindows) return expect(volume.serial, isNull);
    expect(volume.serial, isNotNull);
    expect(windowsVolume(r'\\?\nothing').serial, isNull);
  });

  test('which remotes are on a disk with a letter', () {
    Remote at(String fs, {bool local = true}) =>
        Remote(name: 'x', type: 'local', fs: fs, isLocal: local);
    expect(diskLetterOf(at('e:/Photos/')), 'E');
    expect(diskLetterOf(at('//server/share/')), isNull);
    expect(diskLetterOf(at('/')), isNull);
    // A remote that is called "e".
    expect(diskLetterOf(at('e:', local: false)), isNull);
    expect(diskLetterOf(null), isNull);
  });

  group('a tab on a disk that is pulled out', () {
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 10));
      }
    }

    String? why(BrowserState s) => s.error == null
        ? null
        : folderFailureReason(
            s.error!,
            remote: s.remote!.name,
            isLocal: true,
            atTop: s.path.isEmpty,
          );

    for (final mode in [ViewMode.list, ViewMode.tree, ViewMode.columns]) {
      pcTest('says so, and opens again with the disk (${mode.name})', (
        t,
        pc,
        c,
      ) async {
        pc.plugIn('E');
        await t.pump(kDiskWatch);
        final pane = c.read(browserAProvider.notifier);
        BrowserState s() => c.read(browserAProvider);
        c.listen(browserAProvider, (_, _) {});
        pane.setViewMode(mode);
        await pane.open(_stick);
        await settle(t);
        expect(s().entries, hasLength(2));
        if (!mode.byPath) pane.selectAll();
        // Another tab, on a cloud, has nothing to do with it.
        pane.newTab();
        await pane.open(_work);
        pane.switchTab(0);
        await settle(t);
        engine(c).listed.clear();

        pc.pull('E');
        await t.pump(kDiskWatch);
        await settle(t);
        expect(s().entries, isEmpty);
        expect(s().hasSelection, isFalse);
        expect(why(s()), contains('The disk "E:" is not connected.'));
        expect(s().error, contains('directory not found'));

        // Another stick with the same letter: its own files, not the old ones.
        engine(c).onStick = ['Music'];
        pc.plugIn('E');
        await t.pump(kDiskWatch);
        await settle(t);
        expect(s().error, isNull);
        expect([for (final e in s().entries) e.name], ['Music']);
        expect(
          engine(c).listed.where((l) => l.startsWith('work:')),
          isEmpty,
          reason: 'a cloud is not asked because of a disk',
        );
      });
    }

    // Two memory cards that both have a folder DCIM: Delete must not reach the
    // second one through the rows of the first.
    pcTest('another stick put in while the window is hidden', (t, pc, c) async {
      pc.plugIn('E');
      await t.pump(kDiskWatch);
      c.listen(browserAProvider, (_, _) {});
      await c.read(browserAProvider.notifier).open(_stick);
      await settle(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      pc.pull('E');
      await t.pump(kDiskWatch);
      engine(c).onStick = ['Music'];
      pc.plugIn('E');
      await t.pump(kDiskWatch);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(t);
      expect(
        [for (final e in c.read(browserAProvider).entries) e.name],
        ['Music'],
      );
    });

    void focus(WidgetTester t, List<AppLifecycleState> states) =>
        states.forEach(t.binding.handleAppLifecycleStateChanged);

    List<String> names(ProviderContainer c) => [
      for (final e in c.read(browserAProvider).entries) e.name,
    ];

    /// A tab on a card with the folders DCIM and One, both selected.
    Future<void> openCard(
      WidgetTester t,
      _Pc pc,
      ProviderContainer c,
      ViewMode mode,
    ) async {
      pc.putIn(1);
      engine(c).onStick = ['DCIM', 'One'];
      // Until a new letter is no longer a reason to look.
      await t.pump(kDiskWatch * 5);
      c.listen(browserAProvider, (_, _) {});
      final pane = c.read(browserAProvider.notifier)..setViewMode(mode);
      await pane.open(_stick);
      await settle(t);
      switch (mode) {
        case ViewMode.tree:
          pane.toggleTreeSelect('DCIM');
          pane.toggleTreeSelect('One');
        case ViewMode.columns:
          pane.columnView!.selectAll();
        default:
          pane.selectAll();
      }
      expect(c.read(browserAProvider).hasSelection, isTrue);
    }

    for (final mode in [ViewMode.list, ViewMode.tree, ViewMode.columns]) {
      // The letter is there all the time, with either card and with none.
      pcTest('another card in the same reader (${mode.name})', (
        t,
        pc,
        c,
      ) async {
        await openCard(t, pc, c, mode);
        focus(t, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
        pc.takeOut();
        await t.pump(const Duration(minutes: 1));
        pc.putIn(2);
        engine(c).onStick = ['DCIM', 'Two'];
        final hold = engine(c).hold = Completer();
        await t.pump(const Duration(minutes: 1));
        focus(t, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
        await settle(t);
        expect(names(c), isEmpty, reason: 'not even while the new one is read');
        expect(c.read(browserAProvider).hasSelection, isFalse);
        engine(c).hold = null;
        hold.complete();
        await settle(t);
        expect(names(c), ['DCIM', 'Two']);
        expect(c.read(browserAProvider).hasSelection, isFalse);
        expect(c.read(browserAProvider).error, isNull);
        expect(disks(c), 'CDE');
      });
    }

    pcTest('another card while Airclone is in front', (t, pc, c) async {
      await openCard(t, pc, c, ViewMode.list);
      pc.putIn(2);
      engine(c).onStick = ['DCIM', 'Two'];
      await t.pump(kDiskRecheck);
      await settle(t);
      expect(names(c), ['DCIM', 'Two']);
      expect(c.read(browserAProvider).hasSelection, isFalse);
    });

    pcTest('the same card is left alone', (t, pc, c) async {
      await openCard(t, pc, c, ViewMode.list);
      engine(c).listed.clear();
      for (var i = 0; i < 3; i++) {
        focus(t, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
        await t.pump(kDiskRecheck);
      }
      expect(engine(c).listed, isEmpty);
      expect(c.read(browserAProvider).hasSelection, isTrue);
    });

    for (final card in [true, false]) {
      pcTest('back with a letter that never went '
          '(${card ? 'a card' : 'a network drive'})', (t, pc, c) async {
        await openCard(t, pc, c, ViewMode.list);
        if (!card) pc.removable.clear();
        pc.takeOut();
        focus(t, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
        await settle(t);
        expect(
          why(c.read(browserAProvider)),
          contains('The disk "E:" is not connected.'),
        );
        await t.pump(const Duration(minutes: 5));
        pc.putIn(1);
        await t.pump(kDiskRecheck);
        await settle(t);
        expect(disks(c), 'CDE');
        expect(names(c), ['DCIM', 'One']);
      });
    }

    pcTest('a tab on a reader that was empty all along', (t, pc, c) async {
      pc.bits |= 1 << 4;
      await t.pump(const Duration(minutes: 1));
      c.listen(browserAProvider, (_, _) {});
      await c.read(browserAProvider.notifier).open(_stick);
      await settle(t);
      expect(why(c.read(browserAProvider)), contains('is not connected.'));
      pc.putIn(1);
      await t.pump(kDiskRecheck);
      await settle(t);
      expect(names(c), hasLength(2));
    });

    pcTest('looking again stays cheap', (t, pc, c) async {
      await openCard(t, pc, c, ViewMode.list);
      // Its server is gone: that question takes long, and is not asked twice.
      pc.takeOut();
      await t.pump(kDiskRecheck);
      final dead = pc.silent['E:/'] = Completer();
      pc.asked.clear();
      await t.pump(const Duration(minutes: 5));
      expect(pc.asked, ['E:/']);
      pc.silent.clear();
      dead.complete(false);
      await t.pump();
      expect(pc.asked, ['E:/']);
      focus(t, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
      pc.asked.clear();
      await t.pump(const Duration(minutes: 5));
      expect(pc.asked, isEmpty, reason: 'nobody sees the window');
    });

    pcTest('a folder below its top says it too', (t, pc, c) async {
      pc.plugIn('E');
      await t.pump(kDiskWatch);
      c.listen(browserAProvider, (_, _) {});
      await c.read(browserAProvider.notifier).open(_stick, path: 'Trip/Day 1');
      pc.pull('E');
      await t.pump(kDiskWatch);
      await settle(t);
      final s = c.read(browserAProvider);
      expect(why(s), contains('The disk "E:" is not connected.'));
      expect(s.path, 'Trip/Day 1');
    });

    pcTest('noticed first by a click in it', (t, pc, c) async {
      pc.plugIn('E');
      await t.pump(kDiskWatch);
      c.listen(browserAProvider, (_, _) {});
      final pane = c.read(browserAProvider.notifier);
      await pane.open(_stick);
      pc.pull('E');
      await pane.navigateTo('Trip');
      await settle(t);
      expect(
        why(c.read(browserAProvider)),
        contains('The disk "E:" is not connected.'),
      );
    });

    pcTest('a missing folder on a disk that is there is another matter', (
      t,
      pc,
      c,
    ) async {
      final said =
          '${RcloneException('operations/list', 'directory not found')}';
      final disk = windowsDrives('D').single.remote;
      final failure = Provider((ref) => listingFailure(ref, disk, said));
      expect(c.read(failure), said);
      expect(diskGoneReason(said), isNull);
      expect(diskGoneReason('one\n\ntwo'), isNull);
    });

    pcTest('the navigation pane forgets the folders of the last stick', (
      t,
      pc,
      c,
    ) async {
      pc.plugIn('E');
      await t.pump(kDiskWatch);
      c.listen(explorerNavTreeProvider, (_, _) {});
      final tree = c.read(explorerNavTreeProvider.notifier);
      const place = KitPlace(
        kind: KitPlaceKind.drive,
        remote: _stick,
        label: 'Disk (E:)',
      );
      tree.expand('pc|e:', place);
      await settle(t);
      expect(c.read(explorerNavTreeProvider).folders['e:'], hasLength(2));
      pc.pull('E');
      await t.pump(kDiskWatch);
      final now = c.read(explorerNavTreeProvider);
      expect(now.folders, isNot(contains('e:')));
      expect(now.open, isNot(contains('pc|e:')));
      expect(now.open, contains(ExplorerNavTree.pcHead));
    });
  });
}

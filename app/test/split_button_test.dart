/// The Split button and two sides, in the whole app: every look, on every kind
/// of screen. What is behind it is in `split_sides_test.dart`, how two sides
/// share their room in `kit_sides_test.dart`.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/state/task_kind.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/ui/backup_actions.dart';
import 'package:airclone/src/ui/browser_pane.dart';
import 'package:airclone/src/ui/mac/mac_button.dart' show MacCommandButton;
import 'package:airclone/src/ui/path_bar.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/explorer/explorer_columns.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs_tab.dart';
import 'package:airclone/src/ui/icons/app_glyph.dart';
import 'package:airclone/src/ui/commands/split_commands.dart';
import 'package:airclone/src/ui/layout_kit/sides_fit.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/console_rig.dart' show kPhotos;
import 'support/shell_harness.dart';
import 'support/split_rig.dart';
import 'support/tv_remote.dart';

const _looks = ['airclone', 'explorer', 'mac', 'linux'];

/// Those with tabs for the whole window.
const _windowed = ['explorer', 'mac', 'linux'];

const _backup = TransferTask(
  id: '1',
  name: 'Back up Docs',
  srcFs: 'box:Docs',
  srcLabel: 'box:Docs',
  dstFs: 'work:Trips',
  dstLabel: 'work:Trips',
  options: TransferOptions(),
  kind: TaskKind.backup,
);

const _screens = [
  (DeviceForm.desktop, Size(1280, 800)),
  (DeviceForm.desktop, Size(960, 640)),
  (DeviceForm.desktop, Size(700, 500)),
  (DeviceForm.desktop, Size(600, 420)),
  (DeviceForm.tablet, Size(768, 1024)),
  (DeviceForm.tablet, Size(1024, 768)),
  (DeviceForm.phone, Size(320, 568)),
  (DeviceForm.phone, Size(360, 640)),
  (DeviceForm.phone, Size(360, 800)),
  (DeviceForm.phone, Size(412, 915)),
  (DeviceForm.phone, Size(800, 360)),
];

String _name(DeviceForm d, Size s) =>
    '${d.name} ${s.width.round()}x${s.height.round()}';

extension on Shell {
  bool get split => !container.read(singlePaneProvider);
  int get active => container.read(activePaneProvider);
  SidesFit get fit => container.read(sidePanesProvider).sides;
  WindowTabs get win => container.read(windowTabsProvider.notifier);
  WindowTabsState get tabs => container.read(windowTabsProvider);

  Future<void> press(Finder what) async {
    await tester.tap(what.hitTestable().first);
    await tester.pumpAndSettle();
  }

  Future<void> pressSplit() => press(splitButton);

  /// Splits, with `work:Trips` on the new side.
  Future<void> two() async {
    await pressSplit();
    await pane(1).open(kDrive);
    await pane(1).navigateTo('Trips');
    await tester.pumpAndSettle();
  }

  Future<void> keySplit() async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }
}

/// The button is all there, large enough, and says what it is and does.
void _expectButton(
  WidgetTester t, {
  required bool on,
  required DeviceForm device,
  required String why,
}) {
  final button = splitButton.hitTestable();
  expect(button, findsWidgets, reason: why);
  final rect = t.getRect(button.first);
  final screen = Offset.zero & t.view.physicalSize;
  expect(
    screen.contains(rect.topLeft) &&
        screen.contains(rect.bottomRight - const Offset(.01, .01)),
    isTrue,
    reason: '$rect, $why',
  );
  // Whether a finger is what people use comes from the computer it runs on in
  // the Airclone layout.
  final least = device == DeviceForm.desktop ? 24.0 : 28.0;
  expect(rect.shortestSide, greaterThanOrEqualTo(least), reason: why);
  final tip = t.widget<Tooltip>(button.first).message!;
  expect(tip, startsWith(on ? 'Close the split' : 'Split'), reason: why);
  if (device == DeviceForm.desktop) {
    expect(tip, contains('Ctrl+Shift+S'), reason: why);
  }
  expect(
    t.getSemantics(find.bySemanticsLabel(SplitButtonLook.label).first),
    isSemantics(isButton: true, hasToggledState: true, isToggled: on),
    reason: why,
  );
}

Future<void> _fits(
  WidgetTester t,
  String look,
  DeviceForm device,
  Size size, {
  double textScale = 0.5,
  Brightness brightness = Brightness.light,
  TextDirection direction = TextDirection.ltr,
}) async {
  final handle = t.ensureSemantics();
  final shell = await pumpSplit(
    t,
    look,
    device: device,
    size: size,
    textScale: textScale,
    brightness: brightness,
    direction: direction,
  );
  final why = '$look, ${_name(device, size)}';
  expect(t.takeException(), isNull, reason: why);
  _expectButton(t, on: false, device: device, why: why);
  final reason = splitButton.hitTestable().evaluate().first.widget as Tooltip;
  await shell.pressSplit();
  expect(t.takeException(), isNull, reason: '$why, split');
  if (reason.message!.contains('\n')) {
    // It says why, in the tooltip and to a finger.
    expect(shell.split, isFalse, reason: why);
    final said = reason.message!.split('\n').last;
    expect(
      said,
      anyOf(startsWith('Make'), startsWith('Turn'), endsWith('sides')),
    );
    expect(find.text('$said.'), findsOneWidget, reason: why);
    handle.dispose();
    return;
  }
  expect(shell.split, isTrue, reason: why);
  expect(shell.active, 1, reason: why);
  expect(chooseForSide.hitTestable(), findsOneWidget, reason: why);
  expect(shell.state(0).path, 'Trips/2026', reason: why);
  expect(shell.state(1).remote, isNull, reason: why);
  _expectButton(t, on: true, device: device, why: '$why, split');
  final both = shell.fit.both;
  expect(
    closeSide(0).hitTestable(),
    both ? findsOneWidget : findsNothing,
    reason: why,
  );
  expect(closeSide(1).hitTestable(), findsOneWidget, reason: why);

  // A folder on both, and then the new one away again.
  await shell.pane(1).open(kDrive);
  await t.pumpAndSettle();
  expect(t.takeException(), isNull, reason: '$why, two folders');
  await shell.press(closeSide(1));
  expect(shell.split, isFalse, reason: why);
  expect(shell.state(shell.active).path, 'Trips/2026', reason: why);
  expect(t.takeException(), isNull, reason: '$why, closed');
  handle.dispose();
}

final _wider = find.text('Make the window wider to show two sides.');

void main() {
  group('the button', () {
    for (final look in _looks) {
      for (final (device, size) in _screens) {
        testWidgets('$look, ${_name(device, size)}', (t) async {
          await _fits(t, look, device, size);
        }, variant: shellPlatform);
      }
    }
  });

  group('with text twice as large, dark and right to left', () {
    for (final look in _looks) {
      for (final (device, size) in _screens) {
        testWidgets('$look, ${_name(device, size)}', (t) async {
          await _fits(
            t,
            look,
            device,
            size,
            textScale: 1,
            brightness: Brightness.dark,
            direction: TextDirection.rtl,
          );
        }, variant: shellPlatform);
      }
    }
  });

  group('while the window gets smaller', () {
    for (final look in _looks) {
      testWidgets('$look: the button never goes away', (t) async {
        final shell = await pumpSplit(t, look);
        for (final split in [false, true]) {
          if (split) {
            await shell.resize(const Size(1280, 800));
            await shell.two();
          }
          for (var w = 1280.0; w >= 420; w -= 43) {
            await shell.resize(Size(w, 800));
            final why = '$look at $w, ${split ? 'two sides' : 'one side'}';
            expect(t.takeException(), isNull, reason: why);
            expect(splitButton.hitTestable(), findsWidgets, reason: why);
          }
        }
      }, variant: shellPlatform);

      testWidgets('$look: without room for both there is one at a time', (
        t,
      ) async {
        final shell = await pumpSplit(t, look);
        await shell.two();
        expect(shell.fit, SidesFit.beside);
        // Not enough for two in any way, whatever is beside them.
        await shell.resize(const Size(440, 320));
        expect(t.takeException(), isNull);
        expect(shell.split, isTrue);
        expect(shell.fit, SidesFit.oneAtATime);
        expect(splitButton.hitTestable(), findsWidgets);
        expect(closeSide(0), findsNothing);
        expect(closeSide(1).hitTestable(), findsOneWidget);
        await shell.press(find.text('2026'));
        expect(shell.active, 0);
        expect(closeSide(0).hitTestable(), findsOneWidget);
        await shell.resize(const Size(1280, 800));
        expect(shell.fit, SidesFit.beside);
        expect(shell.state(0).path, 'Trips/2026');
        expect(shell.state(1).path, 'Trips');
      }, variant: shellPlatform);
    }
  });

  group('two sides', () {
    for (final look in _looks) {
      testWidgets('$look: the button closes the split again', (t) async {
        final shell = await pumpSplit(t, look);
        await shell.pressSplit();
        await shell.pressSplit();
        expect(shell.split, isFalse);
        expect(shell.state(shell.active).path, 'Trips/2026');
        expect(chooseForSide, findsNothing);
      }, variant: shellPlatform);

      for (final closed in [0, 1]) {
        for (final active in [0, 1]) {
          testWidgets('$look: the x of side $closed keeps the other, with side '
              '$active in use', (t) async {
            final shell = await pumpSplit(t, look);
            await shell.two();
            shell.set(activePaneProvider, active);
            await t.pumpAndSettle();
            expect(
              find.descendant(
                of: closeSide(closed),
                matching: find.byTooltip('Close this side'),
              ),
              findsWidgets,
            );
            await shell.press(closeSide(closed));
            expect(shell.split, isFalse);
            expect(
              shell.state(shell.active).path,
              ['Trips/2026', 'Trips'][1 - closed],
            );
          }, variant: shellPlatform);
        }
      }

      testWidgets('$look: pressing a side makes it the one in use', (t) async {
        final shell = await pumpSplit(t, look);
        await shell.two();
        await t.tapAt(t.getCenter(find.text('plan.txt').first));
        await t.pumpAndSettle();
        expect(shell.active, 0);
        await t.tapAt(t.getCenter(find.text('2025').first));
        await t.pumpAndSettle();
        expect(shell.active, 1);
      }, variant: shellPlatform);

      testWidgets('$look: the side that was there keeps its place', (t) async {
        final shell = await pumpSplit(t, look, size: const Size(1280, 420));
        double at() {
          final list = Scrollable.of(
            t.element(find.text('old town.jpg').first),
          );
          return list.position.pixels;
        }

        Scrollable.of(
          t.element(find.text('old town.jpg').first),
        ).position.jumpTo(20);
        await t.pumpAndSettle();
        final was = at();
        await shell.press(find.text('old town.jpg'));
        expect(shell.state(0).selectionCount, 1);
        await shell.pressSplit();
        expect(at(), was);
        expect(shell.state(0).selectionCount, 1);
        await shell.press(closeSide(1));
        expect(at(), was);
        expect(shell.state(0).selectionCount, 1);
      }, variant: shellPlatform);
    }

    for (final look in _windowed) {
      testWidgets('$look: a closed side can be opened again', (t) async {
        final shell = await pumpSplit(t, look);
        await shell.two();
        await shell.press(closeSide(1));
        await shell.pressSplit();
        await shell.press(find.text('Open "Trips" again'));
        expect(shell.split, isTrue);
        expect(shell.state(1).path, 'Trips');
        expect(chooseForSide, findsNothing);
      }, variant: shellPlatform);

      testWidgets('$look: the arrow keys go on in the side that stays', (
        t,
      ) async {
        final shell = await pumpSplit(t, look);
        await shell.two();
        await shell.press(closeSide(1));
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pumpAndSettle();
        expect(shell.state(0).hasSelection, isTrue);
      }, variant: shellPlatform);

      testWidgets('$look: only the tab that was split is', (t) async {
        final shell = await pumpSplit(t, look);
        await shell.two();
        final first = shell.tabs.tabs.first.id;
        shell.win.openNew(remote: kBox);
        await t.pumpAndSettle();
        expect(
          t.widget<Tooltip>(splitButton.first).message,
          startsWith('Split'),
        );
        expect(closeSide(0), findsNothing);
        shell.win.select(first);
        await t.pumpAndSettle();
        expect(
          t.widget<Tooltip>(splitButton.first).message,
          startsWith('Close'),
        );
        expect(closeSide(0), findsOneWidget);
        expect(closeSide(1), findsOneWidget);
        expect(shell.state(1).path, 'Trips');
      }, variant: shellPlatform);

      testWidgets('$look: a split comes back with the tabs of last time', (
        t,
      ) async {
        const size = Size(1024, 768);
        var shell = await pumpSplit(
          t,
          look,
          device: DeviceForm.tablet,
          size: size,
        );
        await shell.two();
        await t.pump(const Duration(seconds: 5));
        final prefs = await SharedPreferences.getInstance();
        final kept = {
          for (final k in prefs.getKeys())
            if (k.startsWith('window_tabs')) k: prefs.get(k)!,
        };
        expect(kept, isNotEmpty);
        await t.pumpWidget(const SizedBox());
        SharedPreferences.resetStatic();
        SharedPreferences.setMockInitialValues({
          ...kept,
          'show_experimental_layouts': true,
          'layout_tablet': look,
        });
        shell = await pumpShell(
          t,
          size: size,
          open: null,
          prefs: {
            ...kept,
            'show_experimental_layouts': true,
            'layout_tablet': look,
          },
          overrides: [
            deviceFormProvider.overrideWith(
              () => FixedDevice(DeviceForm.tablet),
            ),
            remotesProvider.overrideWith((_) => const [kBox, kPhotos, kDrive]),
          ],
        );
        expect(shell.split, isTrue);
        expect(closeSide(0).hitTestable(), findsOneWidget);
        expect(closeSide(1).hitTestable(), findsOneWidget);
        expect(shell.state(1).path, 'Trips');
      }, variant: shellPlatform);
    }
  });

  group('the key', () {
    for (final look in _looks) {
      testWidgets('$look: splits and closes the split', (t) async {
        final shell = await pumpSplit(t, look);
        await shell.keySplit();
        expect(shell.split, isTrue);
        expect(chooseForSide, findsOneWidget);
        await shell.keySplit();
        expect(shell.split, isFalse);
      }, variant: shellPlatform);

      testWidgets('$look: also while something is typed', (t) async {
        final shell = await pumpSplit(t, look);
        shell.pane(0).openSearchBox();
        await t.pumpAndSettle();
        final field = find.byType(EditableText).hitTestable();
        if (field.evaluate().isEmpty) {
          await t.tap(find.bySemanticsLabel(RegExp('^Search')).first);
          await t.pumpAndSettle();
        }
        await t.showKeyboard(find.byType(EditableText).hitTestable().first);
        await t.enterText(
          find.byType(EditableText).hitTestable().first,
          'lake',
        );
        await t.pumpAndSettle();
        await shell.keySplit();
        expect(shell.split, isTrue);
        expect(shell.state(0).filter, 'lake');
      }, variant: shellPlatform);

      if (look == 'airclone') {
        testWidgets('$look: the key says why as well', (t) async {
          final shell = await pumpSplit(t, look, size: const Size(720, 400));
          expect(shell.fit, SidesFit.no);
          await shell.keySplit();
          expect(shell.split, isFalse);
          expect(_wider, findsOneWidget);
        }, variant: shellPlatform);
      }

      testWidgets('$look: without room it says why', (t) async {
        final shell = await pumpSplit(t, look, size: const Size(440, 330));
        expect(shell.fit, SidesFit.no);
        // So narrow, the Airclone layout is its phone page, without keys.
        await (look == 'airclone' ? shell.pressSplit() : shell.keySplit());
        expect(shell.split, isFalse);
        expect(_wider, findsOneWidget);
      }, variant: shellPlatform);
    }
  });

  group('open on the other side', () {
    final entry = find.textContaining(
      RegExp('^Open on the other side', caseSensitive: false),
    );
    Future<void> rightClick(WidgetTester t, Finder what) async {
      await t.tapAt(t.getCenter(what), buttons: kSecondaryButton);
      await t.pumpAndSettle();
    }

    for (final look in _looks) {
      testWidgets('$look: a folder, splitting for it', (t) async {
        final shell = await pumpSplit(t, look);
        await rightClick(t, find.text('Coast').first);
        // One entry with the three ways to open a folder.
        if (look == 'linux') await shell.press(find.text('Open'));
        await shell.press(entry);
        expect(shell.split, isTrue);
        expect(shell.state(0).path, 'Trips/2026');
        expect(shell.state(1).path, 'Trips/2026/Coast');
        // In a split it goes to the side that is there.
        await rightClick(t, find.text('Mountains').first);
        if (look == 'linux') await shell.press(find.text('Open'));
        await shell.press(entry);
        expect(shell.state(1).path, 'Trips/2026/Mountains');
      }, variant: shellPlatform);

      testWidgets('$look: a place of the side bar', (t) async {
        final shell = await pumpSplit(t, look);
        await rightClick(t, find.text('box').first);
        await shell.press(entry);
        expect(shell.split, isTrue);
        expect(shell.state(0).path, 'Trips/2026');
        expect(shell.state(1).remote, kBox);
      }, variant: shellPlatform);

      testWidgets('$look: a backup to restore from', (t) async {
        final shell = await pumpSplit(t, look);
        final home = t.element(find.byType(HomeScreen));
        final said = await openBackupForRestore(home as WidgetRef, _backup);
        await t.pumpAndSettle();
        expect(said, isNull);
        expect(shell.split, isTrue);
        expect(shell.state(0).path, 'Trips/2026');
        expect(shell.state(1).remote, kDrive);
        expect(shell.state(1).path, 'Trips');
      }, variant: shellPlatform);
    }
  });

  group('the Airclone layout, whose sides keep tabs of their own', () {
    /// `work:Family` on the right, closed again.
    Future<Shell> hidden(WidgetTester t, {bool console = false}) async {
      final shell = await pumpSplit(t, 'airclone');
      await shell.pressSplit();
      await shell.pane(1).open(kDrive);
      await shell.pane(1).navigateTo('Family');
      shell.pane(1).selectOnly('garden.jpg');
      if (console) shell.pane(1).newConsoleTab();
      await t.pumpAndSettle();
      await shell.press(closeSide(1));
      expect(shell.split, isFalse);
      return shell;
    }

    testWidgets('a side comes back with nothing selected', (t) async {
      final shell = await hidden(t);
      shell.pane(0).selectOnly('plan.txt');
      await t.pumpAndSettle();
      await shell.keySplit();
      expect(shell.state(1).path, 'Family');
      expect(shell.state(1).hasSelection, isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.delete);
      await t.pumpAndSettle();
      expect(find.textContaining('garden.jpg'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    }, variant: shellPlatform);

    testWidgets('a folder is not opened behind a console', (t) async {
      final shell = await hidden(t, console: true);
      await t.tapAt(
        t.getCenter(find.text('Coast').first),
        buttons: kSecondaryButton,
      );
      await t.pumpAndSettle();
      await shell.press(find.textContaining('Open on the other side'));
      expect(shell.state(1).activeIsConsole, isFalse);
      expect(find.text('dune.jpg').hitTestable(), findsOneWidget);
      expect(shell.state(1).tabs, hasLength(3));
    }, variant: shellPlatform);

    testWidgets('nor is a backup', (t) async {
      final shell = await hidden(t, console: true);
      final home = t.element(find.byType(HomeScreen));
      expect(await openBackupForRestore(home as WidgetRef, _backup), isNull);
      await t.pumpAndSettle();
      expect(shell.state(1).activeIsConsole, isFalse);
      expect(shell.state(1).path, 'Trips');
      expect(find.text('2025').hitTestable(), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('Back returns to what the other side had open', (t) async {
      final shell = await hidden(t);
      await t.tapAt(
        t.getCenter(find.text('Coast').first),
        buttons: kSecondaryButton,
      );
      await t.pumpAndSettle();
      await shell.press(find.textContaining('Open on the other side'));
      expect(shell.state(1).path, 'Trips/2026/Coast');
      shell.pane(1).back();
      await t.pumpAndSettle();
      expect(shell.state(1).remote, kDrive);
      expect(shell.state(1).path, 'Family');
    }, variant: shellPlatform);

    testWidgets('the keys work after a side with the keyboard is closed', (
      t,
    ) async {
      final shell = await pumpSplit(t, 'airclone');
      await shell.two();
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await shell.press(closeSide(1));
      await shell.keySplit();
      expect(shell.split, isTrue);
    }, variant: shellPlatform);

    testWidgets('with the transfers open in a small window they give way, and '
        'come back', (t) async {
      final shell = await pumpSplit(t, 'airclone', size: const Size(800, 600));
      expect(shell.container.read(jobsDockExpandedProvider), isTrue);
      expect(shell.fit, SidesFit.no);
      expect(
        t.widget<Tooltip>(splitButton.first).message,
        startsWith('Split: show two folders'),
      );
      await shell.pressSplit();
      expect(shell.fit, SidesFit.stacked);
      expect(chooseForSide.hitTestable(), findsOneWidget);
      expect(closeSide(0).hitTestable(), findsOneWidget);
      expect(closeSide(1).hitTestable(), findsOneWidget);
      expect(shell.container.read(jobsDockExpandedProvider), isFalse);
      await shell.press(closeSide(1));
      expect(shell.container.read(jobsDockExpandedProvider), isTrue);
      expect(shell.split, isFalse);
    }, variant: shellPlatform);

    testWidgets('the side in use has a bold name over a line of its color', (
      t,
    ) async {
      final shell = await pumpSplit(t, 'airclone');
      await shell.two();
      FontWeight? weight(int pane, String name) => t
          .widget<Text>(
            find.descendant(
              of: find.descendant(
                of: find.byType(BrowserPane).at(pane),
                matching: find.byType(PathBar),
              ),
              matching: find.text(name),
            ),
          )
          .style!
          .fontWeight;
      expect(weight(1, 'work'), FontWeight.w600);
      expect(weight(0, 'photos-cloud'), FontWeight.w400);
      await shell.press(find.text('plan.txt'));
      expect(weight(1, 'work'), FontWeight.w400);
      expect(weight(0, 'photos-cloud'), FontWeight.w600);
    }, variant: shellPlatform);

    testWidgets('on a phone the name of a folder has room', (t) async {
      for (final width in [320.0, 360.0, 412.0]) {
        final shell = await pumpSplit(
          t,
          'airclone',
          device: DeviceForm.phone,
          size: Size(width, 800),
        );
        await shell.pane(0).navigateTo('Trips/2026/Mountains');
        await shell.pressSplit();
        final name = find.text('Mountains').hitTestable();
        expect(name, findsOneWidget, reason: '$width');
        expect(find.text('Pick a location'), findsNothing);
        final home = find.widgetWithIcon(IconButton, Icons.home_outlined);
        if (home.evaluate().isNotEmpty) {
          await shell.press(home);
        } else {
          await shell.press(find.byTooltip('More actions'));
          await shell.press(find.text('All locations'));
        }
        expect(shell.state(0).remote, isNull, reason: '$width');
        await t.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);
  });

  group('the console', () {
    for (final look in _looks) {
      testWidgets('$look: stays with its side when that is split', (t) async {
        final shell = await pumpSplit(t, look);
        shell.pane(0).toggleConsole();
        await t.pumpAndSettle();
        final id = shell.state(0).consolePanel;
        expect(id, isNotNull);
        await shell.pressSplit();
        expect(t.takeException(), isNull);
        expect(shell.state(0).consolePanel, id);
        expect(shell.state(1).consolePanel, isNull);
        await shell.pressSplit();
        expect(shell.state(shell.active).consolePanel, id);
      }, variant: shellPlatform);
    }
  });

  group('Back', () {
    for (final look in _looks) {
      testWidgets('$look, phone: closes the side with nothing open', (t) async {
        final shell = await pumpSplit(
          t,
          look,
          device: DeviceForm.phone,
          size: const Size(360, 800),
        );
        await shell.pressSplit();
        expect(shell.split, isTrue);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(shell.split, isFalse);
        expect(shell.state(shell.active).path, 'Trips/2026');
      }, variant: shellPlatform);
    }
  });

  group('the look of the button', () {
    final word = find.descendant(
      of: splitButton,
      matching: find.text(SplitButtonLook.label),
    );

    for (final (look, device, size) in [
      ('explorer', DeviceForm.desktop, const Size(800, 600)),
      ('mac', DeviceForm.desktop, const Size(800, 600)),
      ('mac', DeviceForm.tablet, const Size(768, 1024)),
      ('mac', DeviceForm.phone, const Size(360, 800)),
      ('linux', DeviceForm.desktop, const Size(800, 600)),
      ('linux', DeviceForm.tablet, const Size(768, 1024)),
      ('linux', DeviceForm.phone, const Size(800, 360)),
      ('explorer', DeviceForm.phone, const Size(800, 360)),
    ]) {
      testWidgets('$look, ${_name(device, size)}: it has its word and stays in '
          'its place', (t) async {
        final shell = await pumpSplit(t, look, device: device, size: size);
        expect(word.hitTestable(), findsOneWidget);
        final before = t.getRect(splitButton.first);
        await shell.pressSplit();
        expect(word.hitTestable(), findsOneWidget);
        // On a phone the search comes into the bar, before it.
        expect(t.getRect(splitButton.first), before);
      }, variant: shellPlatform);
    }

    testWidgets('mac: a tablet keeps the same buttons in a split', (t) async {
      final shell = await pumpSplit(
        t,
        'mac',
        device: DeviceForm.tablet,
        size: const Size(768, 1024),
      );
      List<String> bar() => [
        for (final b in t.widgetList<MacCommandButton>(
          find.byType(MacCommandButton),
        ))
          b.command.id,
      ];
      final before = bar();
      expect(before, contains('view.folders'));
      await shell.pressSplit();
      expect(bar(), before);
    }, variant: shellPlatform);

    for (final scale in [1.5, 2.0]) {
      testWidgets('explorer: text $scale times as large fits in it', (t) async {
        await pumpSplit(t, 'explorer', textScale: scale);
        final button = t.getRect(splitButton.first);
        final text = t.getRect(word);
        expect(text.top, greaterThanOrEqualTo(button.top));
        expect(text.bottom, lessThanOrEqualTo(button.bottom));
        expect(text.center.dy, moreOrLessEquals(button.center.dy, epsilon: 1));
      }, variant: shellPlatform);
    }
  });

  testWidgets('explorer: names have room on a side of a tablet', (t) async {
    final shell = await pumpSplit(
      t,
      'explorer',
      device: DeviceForm.tablet,
      size: const Size(768, 1024),
    );
    await shell.two();
    final columns = shell.container.read(explorerColumnsProvider(0));
    expect(shell.fit, SidesFit.beside);
    expect(columns.fit(368)[ExplorerColumn.name], 230);
  }, variant: shellPlatform);

  testWidgets('explorer: Copy and Move lose their words before Sort, View and '
      'the console leave', (t) async {
    final shell = await pumpSplit(t, 'explorer', size: const Size(800, 600));
    await shell.two();
    for (final id in ['copyToOther', 'moveToOther', 'view', 'console']) {
      expect(
        find.byKey(ValueKey(id)).hitTestable(),
        findsOneWidget,
        reason: id,
      );
    }
  }, variant: shellPlatform);

  testWidgets('explorer: only a tab behind has the sign of a split', (t) async {
    final shell = await pumpSplit(t, 'explorer');
    await shell.pressSplit();
    final sign = find.descendant(
      of: find.byType(ExplorerTabChip),
      matching: find.byWidgetPredicate(
        (w) => w is AppGlyph && w.glyph == Glyph.splitView,
      ),
    );
    expect(sign, findsNothing);
    shell.win.openNew();
    await t.pumpAndSettle();
    expect(sign, findsOneWidget);
  }, variant: shellPlatform);

  // In Windows Style it is in line with the arrows before them.
  for (final (look, heading) in [
    ('airclone', 'THIS COMPUTER'),
    ('linux', 'Remotes'),
  ]) {
    testWidgets('$look: the sentence is in line with the headings', (t) async {
      final shell = await pumpSplit(t, look);
      await shell.pressSplit();
      expect(
        t.getTopLeft(chooseForSide).dx,
        moreOrLessEquals(
          t.getTopLeft(find.text(heading).hitTestable().last).dx,
          epsilon: 2,
        ),
      );
    }, variant: shellPlatform);
  }

  group('on a television', () {
    for (final look in _windowed) {
      for (final text in [1.0, 2.0]) {
        testWidgets('$look, text ${text.round()}00%: one side at a time', (
          t,
        ) async {
          final r = await TvRemote.start(
            t,
            layout: AppLayout.values.byName(look),
            text: text,
          );
          bool split() => !r.container.read(singlePaneProvider);
          await r.left();
          await r.goTo('work');
          await r.ok();
          await r.goTo('Split');
          await r.ok();
          expect(split(), isTrue);
          expect(find.textContaining('Side 2 of 2'), findsOneWidget);
          expect(chooseForSide, findsOneWidget);
          await r.goTo('box');
          await r.ok();
          expect(r.pane.remote?.name, 'box');
          final other = RegExp('Other side', caseSensitive: false);
          await r.goTo(other);
          await r.ok();
          expect(r.pane.remote?.name, 'work');
          expect(find.textContaining('Side 1 of 2'), findsOneWidget);
          await r.goTo(other);
          await r.ok();
          expect(r.pane.remote?.name, 'box');
          // What is there, and how to close this one, without a menu.
          expect(
            find.textContaining(
              RegExp('Other side: work', caseSensitive: false),
            ),
            findsOneWidget,
          );
          await r.goTo(RegExp('Close this side', caseSensitive: false));
          await r.ok();
          expect(split(), isFalse);
          expect(r.pane.remote?.name, 'work');
          await endTv(t);
        }, variant: tvPlatform);
      }

      testWidgets('$look: a folder opens on the other side', (t) async {
        final r = await TvRemote.start(
          t,
          layout: AppLayout.values.byName(look),
        );
        await r.left();
        await r.goTo('work');
        await r.ok();
        await r.goTo('Films');
        await r.menu();
        await r.goTo(RegExp('Open on the other side', caseSensitive: false));
        await r.ok();
        expect(r.container.read(singlePaneProvider), isFalse);
        expect(r.container.read(paneProvider(1)).path, 'Films');
        expect(r.container.read(paneProvider(0)).path, '');
        // Back goes up first, then closes the side.
        r.container.read(activePaneProvider.notifier).state = 1;
        await r.settle();
        await r.back();
        expect(r.pane.path, '');
        await endTv(t);
      }, variant: tvPlatform);
    }

    testWidgets('airclone: its button', (t) async {
      final r = await TvRemote.start(t, layout: AppLayout.airclone);
      expect(splitButton, findsWidgets);
      await t.tap(splitButton.first);
      await r.settle();
      expect(r.container.read(singlePaneProvider), isFalse);
      expect(chooseForSide, findsOneWidget);
      await endTv(t);
    }, variant: tvPlatform);
  });
}

/// The card that asks for the password, or says why there is no engine, over a
/// window that can be used beside it. With `--dart-define=shots=true` it leaves
/// pictures in `build/explorer_shots/gate/`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/android_native.dart'
    show androidIsTelevision;
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/engine_gate.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/home_view.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_shot.dart' show loadExplorerFonts;
import 'support/shell_harness.dart';

class _Engine extends EngineController {
  final unlocked = <String>[];

  @override
  EngineUi build() => const EngineUi(phase: EnginePhase.locating);

  @override
  Future<void> bootstrap() async {}

  @override
  Future<void> unlockAndStart(String password) async => unlocked.add(password);

  void phase(EnginePhase phase, {String? message}) => state = EngineUi(
    phase: phase,
    client: phase == EnginePhase.ready ? ShellClient() : null,
    message:
        message ??
        (phase == EnginePhase.error ? 'The engine did not answer.' : null),
  );
}

class _Form extends DeviceFormController {
  _Form(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

const _desk = Size(1280, 800);

void main() {
  late _Engine engine;
  late Completer<void> listed;

  Future<WidgetRef> open(
    WidgetTester t,
    String layout,
    DeviceForm form,
    Size size, {
    double text = 0.5,
  }) async {
    engine = _Engine();
    listed = Completer<void>();
    await pumpApp(
      t,
      size: size,
      textScale: text,
      prefs: {
        'layout_${form.name}': layout,
        'show_experimental_layouts': true,
        'look_intro_seen': 1000000,
        'mac_enter_hint_seen': true,
      },
      overrides: [
        engineControllerProvider.overrideWith(() => engine),
        deviceFormProvider.overrideWith(() => _Form(form)),
        remotesProvider.overrideWith((ref) async {
          // As the real one: nothing without an engine, and then it is asked.
          if (ref.watch(engineControllerProvider).client == null) return [];
          await listed.future;
          return const <Remote>[];
        }),
      ],
    );
    await t.pump(const Duration(milliseconds: 500));
    return t.state<ConsumerState<HomeScreen>>(find.byType(HomeScreen)).ref;
  }

  Finder card() => find.descendant(
    of: find.byType(EngineGate),
    matching: find.byType(Container),
  );
  final field = find.descendant(
    of: find.byType(EngineGate),
    matching: find.byType(EditableText),
  );
  TextEditingController typed(WidgetTester t) =>
      t.widget<EditableText>(field).controller;

  for (final (layout, form, size) in [
    ('airclone', DeviceForm.desktop, _desk),
    ('explorer', DeviceForm.desktop, _desk),
    ('mac', DeviceForm.desktop, _desk),
    ('linux', DeviceForm.desktop, _desk),
    ('explorer', DeviceForm.tablet, const Size(1024, 800)),
    ('explorer', DeviceForm.tv, const Size(960, 540)),
  ]) {
    testWidgets(
      'the password can be typed and pasted at once, $layout on ${form.name}',
      variant: shellPlatform,
      (t) async {
        await open(t, layout, form, size);
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => switch (call.method) {
            'Clipboard.getData' => {'text': 'from the clipboard'},
            'Clipboard.hasStrings' => {'value': true},
            _ => null,
          },
        );
        addTearDown(
          () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        engine.phase(EnginePhase.needsPassword);
        await t.pumpAndSettle();
        // Nobody has clicked it.
        expect(t.widget<EditableText>(field).focusNode.hasPrimaryFocus, isTrue);
        t.testTextInput.enterText('wrong');
        await t.pump();
        expect(typed(t).text, 'wrong');

        Future<void> ctrl(LogicalKeyboardKey key) async {
          await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await t.sendKeyEvent(key);
          await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await t.pump();
        }

        await ctrl(LogicalKeyboardKey.keyA);
        expect(
          typed(t).selection,
          const TextSelection(baseOffset: 0, extentOffset: 5),
        );
        await ctrl(LogicalKeyboardKey.keyV);
        expect(typed(t).text, 'from the clipboard');
        await t.sendKeyEvent(LogicalKeyboardKey.backspace);
        await t.pump();
        expect(typed(t).text, 'from the clipboar');
        await t.testTextInput.receiveAction(TextInputAction.done);
        expect(engine.unlocked, ['from the clipboar']);
      },
    );
  }

  for (final (layout, size) in [
    ('airclone', const Size(390, 800)),
    ('airclone', const Size(690, 390)),
    ('explorer', const Size(390, 800)),
    ('mac', const Size(390, 800)),
    ('linux', const Size(390, 800)),
  ]) {
    testWidgets(
      'the tabs of a phone stay free, and the keyboard, $layout $size',
      (t) async {
        await open(t, layout, DeviceForm.phone, size);
        final view = find.descendant(
          of: find.byType(EngineGate),
          matching: find.byType(Scrollable),
        );
        for (final phase in [
          EnginePhase.notInstalled,
          EnginePhase.error,
          EnginePhase.needsPassword,
        ]) {
          engine.phase(phase);
          await t.pumpAndSettle();
          final bar = find.byType(NavigationBar);
          final free = bar.evaluate().isEmpty
              ? size.height - 64
              : t.getRect(bar).top;
          expect(t.getRect(view.first).bottom, lessThanOrEqualTo(free));
        }
        t.view.viewInsets = const FakeViewPadding(bottom: 200);
        addTearDown(t.view.resetViewInsets);
        await t.pumpAndSettle();
        expect(
          t.getRect(view.first).bottom,
          lessThanOrEqualTo(size.height - 200),
        );
        expect(t.getRect(field).bottom, lessThan(size.height - 200));
        expect(t.takeException(), isNull);
      },
    );
  }

  for (final (layout, form, size) in [
    ('airclone', DeviceForm.desktop, _desk),
    ('explorer', DeviceForm.desktop, _desk),
    ('mac', DeviceForm.desktop, _desk),
    ('linux', DeviceForm.desktop, _desk),
    ('airclone', DeviceForm.tablet, const Size(1024, 800)),
    ('airclone', DeviceForm.phone, const Size(390, 800)),
    ('explorer', DeviceForm.phone, const Size(390, 800)),
    ('mac', DeviceForm.phone, const Size(390, 800)),
    ('linux', DeviceForm.phone, const Size(390, 800)),
    ('explorer', DeviceForm.tv, const Size(960, 540)),
  ]) {
    testWidgets(
      'after a wrong password the card asks again, $layout on ${form.name}',
      variant: shellPlatform,
      (t) async {
        await open(t, layout, form, size);
        engine.phase(EnginePhase.needsPassword);
        await t.pumpAndSettle();
        for (var i = 1; i <= 2; i++) {
          t.testTextInput.enterText('wrong');
          await t.testTextInput.receiveAction(TextInputAction.done);
          expect(engine.unlocked, List.filled(i, 'wrong'));
          engine.phase(EnginePhase.starting);
          // Long and short, so also when it is back before the card is gone.
          await t.pump(Duration(milliseconds: i == 1 ? 1000 : 20));
          engine.phase(
            EnginePhase.needsPassword,
            message: 'Wrong password, try again',
          );
          await t.pumpAndSettle();
          expect(find.text('Wrong password, try again'), findsOneWidget);
          expect(typed(t).text, isEmpty);
          expect(
            t.widget<EditableText>(field).focusNode.hasPrimaryFocus,
            isTrue,
          );
        }
      },
    );
  }

  // The engine can answer within one frame, and then the card never went away.
  testWidgets('a wrong password is gone, also from a card that stayed', (
    t,
  ) async {
    await open(t, 'airclone', DeviceForm.phone, const Size(390, 800));
    engine.phase(EnginePhase.needsPassword);
    await t.pumpAndSettle();
    t.testTextInput.enterText('wrong');
    await t.testTextInput.receiveAction(TextInputAction.done);
    engine.phase(
      EnginePhase.needsPassword,
      message: 'Wrong password, try again',
    );
    await t.pumpAndSettle();
    expect(find.text('Wrong password, try again'), findsOneWidget);
    expect(typed(t).text, isEmpty);
    expect(t.widget<EditableText>(field).focusNode.hasPrimaryFocus, isTrue);
  });

  testWidgets('a remote gets to the card, away from it and back', (t) async {
    final ref = await open(t, 'explorer', DeviceForm.tv, const Size(960, 540));
    engine.phase(EnginePhase.error);
    await t.pumpAndSettle();
    bool inCard() =>
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<EngineGate>() !=
        null;
    expect(inCard(), isTrue, reason: 'the button has it at first');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pumpAndSettle();
    expect(inCard(), isFalse);
    for (var i = 0; i < 8 && !inCard(); i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
    }
    expect(inCard(), isTrue);
    expect(ref.read(browserAProvider).remote, isNull);
    expect(card(), findsWidgets);
    expect(t.takeException(), isNull);
  });

  for (final layout in ['airclone', 'explorer', 'mac', 'linux']) {
    testWidgets('at a desk the status bar stays free, $layout', (t) async {
      await open(t, layout, DeviceForm.desktop, _desk);
      engine.phase(EnginePhase.error);
      await t.pumpAndSettle();
      final view = find.descendant(
        of: find.byType(EngineGate),
        matching: find.byType(Scrollable),
      );
      expect(t.getRect(view.first).bottom, lessThanOrEqualTo(800 - 28));
    });
  }

  testWidgets('each phase says why a command has to wait', (t) async {
    final ref = await open(t, 'explorer', DeviceForm.desktop, _desk);
    final home = t.element(find.byType(HomeScreen));
    for (final (phase, why) in [
      (EnginePhase.starting, 'The engine is still starting'),
      (EnginePhase.provisioning, 'The engine is still being set up'),
      (EnginePhase.needsPassword, 'Unlock your config first'),
      (EnginePhase.notInstalled, 'The rclone engine is not installed'),
      (EnginePhase.error, 'The engine could not start'),
    ]) {
      engine.phase(phase);
      await t.pump();
      expect(AppCommands.addRemote.blocked(CommandScope(home, ref)), why);
    }
  });

  testWidgets('what only touches the window works without the engine', (
    t,
  ) async {
    final ref = await open(t, 'explorer', DeviceForm.desktop, _desk);
    final scope = CommandScope(t.element(find.byType(HomeScreen)), ref);
    // On Home nothing is selected, so what depends on a folder waits too. An id
    // that is new belongs in here, unless it needs no engine.
    expect(
      {
        for (final c in AppCommands.all)
          if (c.blockedBeforeEngine(scope) != null) c.id,
      },
      {
        ...{'newFolder', 'uploadFile', 'uploadUrl', 'addRemote'},
        ...{'quickConnect', 'importRemotes', 'encryptRemote'},
        ...{'cut', 'copy', 'paste', 'moveHere', 'pasteInto', 'duplicate'},
        ...{'rename', 'share', 'delete', 'deleteForGood'},
        ...{'open', 'openItem', 'openFile', 'preview', 'openWith'},
        ...{'openExternal', 'openNewTab', 'openOtherPane', 'showInFolder'},
        ...{'reveal', 'openTerminal', 'openTerminalHere', 'copyPath'},
        ...{'publicLink', 'checksums', 'properties', 'getInfo', 'pin'},
        ...{'searchSubfolders', 'saveQuick', 'disconnectQuick'},
        ...{'testRemote', 'editRemote', 'signInAgain', 'duplicateRemote'},
        ...{'deleteRemote', 'loadAllThumbnails', 'reloadThumbnails'},
        ...{'rebuildThumbnails', 'showThumbnail'},
        ...{'transfer', 'copyTo', 'moveTo', 'copyToOther', 'moveToOther'},
        ...{'sync', 'setSyncSource', 'syncToHere', 'compare', 'download'},
        ...{'compress', 'extractHere', 'extractTo', 'listArchive'},
        ...{'folderSize', 'storageBreakdown', 'findDuplicates', 'emptyTrash'},
        ...{'calculateFolder', 'calculateFolderSizes', 'undo'},
        ...{'networkStream', 'console', 'consoleTab', 'mount', 'serve'},
        ...{'savedTasks', 'backupWizard', 'bandwidth', 'unmount'},
      },
    );
    // In a folder of this device, some of those work.
    const disk = Remote(name: 'Disk', type: 'local', fs: '/tmp', isLocal: true);
    final place = CommandScope(
      t.element(find.byType(HomeScreen)),
      ref,
      place: const CommandPlace(PlaceKind.location, disk),
    );
    for (final c in [
      AppCommands.open,
      AppCommands.openNewTab,
      AppCommands.copyPath,
      AppCommands.pin,
    ]) {
      expect(c.blockedBeforeEngine(place), isNull, reason: c.id);
    }
    final cloud = CommandPlace(PlaceKind.cloud, kDrive);
    final away = CommandScope(
      t.element(find.byType(HomeScreen)),
      ref,
      place: cloud,
    );
    expect(AppCommands.open.blocked(away), isNotNull);
    expect(AppCommands.copyPath.blocked(away), isNotNull);

    // By key as well.
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyT);
    await t.sendKeyEvent(LogicalKeyboardKey.digit1);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    final tabs = ref.read(windowTabsProvider);
    expect((tabs.tabs.length, tabs.current), (2, 0));
  });

  testWidgets('Settings does not count the clouds of a locked config', (
    t,
  ) async {
    await open(t, 'airclone', DeviceForm.desktop, _desk);
    engine.phase(EnginePhase.needsPassword);
    unawaited(showSettingsDialog(t.element(find.byType(HomeScreen))));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    final settings = find.byType(Dialog);
    Finder says(String text) => find.descendant(
      of: settings,
      matching: find.textContaining(text, skipOffstage: false),
    );
    expect(says('Unlock your config to see your clouds'), findsOneWidget);
    expect(says('0 remotes'), findsNothing);
    expect(says('Not encrypted'), findsNothing);
    engine.phase(EnginePhase.starting);
    await t.pump();
    expect(says('counting remotes'), findsOneWidget);
    engine.phase(EnginePhase.ready);
    listed.complete();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(says('0 remotes'), findsOneWidget);
  });

  // On a television every layout but the classic one has one page.
  for (final (layout, form, size) in [
    for (final layout in ['airclone', 'explorer', 'mac', 'linux']) ...[
      (layout, DeviceForm.desktop, _desk),
      (layout, DeviceForm.phone, const Size(390, 800)),
      (layout, DeviceForm.tablet, const Size(1024, 768)),
      (layout, DeviceForm.tv, const Size(960, 540)),
    ],
  ]) {
    testWidgets(
      'no list says that there are no clouds before it is known, '
      '$layout on ${form.name}',
      variant: TargetPlatformVariant.only(
        form == DeviceForm.desktop
            ? TargetPlatform.windows
            : TargetPlatform.android,
      ),
      (t) async {
        androidIsTelevision = form == DeviceForm.tv;
        addTearDown(() => androidIsTelevision = false);
        await open(t, layout, form, size);
        const locked = 'Unlock your config to see your clouds';
        const later = 'Your clouds show here once the engine runs';
        final none = find.textContaining(
          RegExp('no (cloud )?remotes|first remote', caseSensitive: false),
        );
        for (final (phase, note) in [
          (EnginePhase.idle, null),
          (EnginePhase.locating, null),
          (EnginePhase.starting, null),
          (EnginePhase.needsPassword, locked),
          (EnginePhase.notInstalled, later),
          (EnginePhase.provisioning, later),
          (EnginePhase.error, later),
          (EnginePhase.starting, null),
        ]) {
          engine.phase(phase);
          await t.pump();
          await t.pump(const Duration(seconds: 1));
          for (final text in [locked, later]) {
            expect(
              find.text(text),
              text == note ? findsWidgets : findsNothing,
              reason: '$phase',
            );
            if (layout == 'airclone' && form == DeviceForm.desktop) {
              expect(
                find.descendant(
                  of: find.byType(HomeView),
                  matching: find.text(text),
                ),
                text == note ? findsOneWidget : findsNothing,
                reason: 'on Home as well as in the side bar',
              );
            }
          }
          expect(none, findsNothing, reason: '$phase');
        }
        // The engine runs, and has not said yet what there is.
        engine.phase(EnginePhase.ready);
        await t.pump();
        expect(none, findsNothing);
        await t.pump(const Duration(milliseconds: 500));
        expect(none, findsNothing);
        listed.complete();
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        expect(find.text(locked), findsNothing);
        expect(find.text(later), findsNothing);
        if (layout == 'airclone' || layout == 'linux' && form.name != 'tv') {
          expect(none, findsWidgets, reason: 'now it is known');
        }
      },
    );
  }

  for (final (layout, form, size) in [
    ('airclone', DeviceForm.phone, const Size(390, 800)),
    ('explorer', DeviceForm.phone, const Size(390, 800)),
    ('mac', DeviceForm.phone, const Size(390, 800)),
    ('linux', DeviceForm.phone, const Size(390, 800)),
    ('explorer', DeviceForm.tablet, const Size(1024, 768)),
    ('airclone', DeviceForm.desktop, _desk),
    ('explorer', DeviceForm.desktop, _desk),
    ('mac', DeviceForm.desktop, _desk),
    ('linux', DeviceForm.desktop, _desk),
    ('explorer', DeviceForm.tv, const Size(960, 540)),
    ('airclone', DeviceForm.tv, const Size(960, 540)),
  ]) {
    testWidgets(
      'nothing is cut off, $layout on ${form.name}',
      variant: TargetPlatformVariant.only(
        form == DeviceForm.desktop
            ? TargetPlatform.windows
            : TargetPlatform.android,
      ),
      (t) async {
        androidIsTelevision = form == DeviceForm.tv;
        addTearDown(() => androidIsTelevision = false);
        await loadExplorerFonts();
        await open(t, layout, form, size, text: 1);
        for (final phase in [
          EnginePhase.needsPassword,
          EnginePhase.notInstalled,
          EnginePhase.error,
        ]) {
          engine.phase(phase);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          expect(find.byType(EngineGate), findsOneWidget);
          // Room for the keyboard of a television is made for a field only.
          if (form == DeviceForm.tv && phase != EnginePhase.needsPassword) {
            expect(t.getRect(find.byType(EngineGate)).top, greaterThan(0));
          }
          await _shot(t, size, '$layout-${form.name}-${phase.name}');
        }
        if (form == DeviceForm.phone) {
          engine.phase(EnginePhase.needsPassword);
          t.view.viewInsets = const FakeViewPadding(bottom: 300);
          addTearDown(t.view.resetViewInsets);
          await t.pumpAndSettle();
          await _shot(t, size, '$layout-${form.name}-keyboard');
        }
      },
    );
  }
}

Future<void> _shot(WidgetTester t, Size size, String name) async {
  if (!const bool.fromEnvironment('shots')) return;
  // ignore: invalid_use_of_protected_member
  final layer = t.binding.renderViews.first.layer! as OffsetLayer;
  await t.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('build/explorer_shots/gate/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

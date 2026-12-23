/// The key table of every layout, on a Windows, a Mac and a browser keyboard.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/layout_keys.dart';
import 'package:airclone/src/ui/commands/primary_key.dart';
import 'package:airclone/src/ui/explorer/explorer_keys.dart';
import 'package:airclone/src/ui/layouts/layout_spec.dart';
import 'package:airclone/src/ui/linux/linux_keys.dart';
import 'package:airclone/src/ui/mac/mac_keys.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _systems = [
  TargetPlatform.windows,
  TargetPlatform.linux,
  TargetPlatform.android,
  TargetPlatform.macOS,
  TargetPlatform.iOS,
];

void _on(TargetPlatform system, void Function() body) {
  debugDefaultTargetPlatformOverride = system;
  try {
    body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

const _sides = {
  'ctrl': LogicalKeyboardKey.controlLeft,
  'meta': LogicalKeyboardKey.metaLeft,
  'alt': LogicalKeyboardKey.altLeft,
  'shift': LogicalKeyboardKey.shiftLeft,
};

/// The command [keys] run for a press with [held] down, or null.
Future<String?> _runs(
  WidgetTester t,
  LayoutKeys keys,
  LogicalKeyboardKey key, [
  String held = '',
]) async {
  final mods = [
    for (final m in held.split(' '))
      if (m.isNotEmpty) _sides[m]!,
  ];
  for (final m in mods) {
    await t.sendKeyDownEvent(m, platform: 'windows');
  }
  final event = KeyDownEvent(
    logicalKey: key,
    physicalKey: PhysicalKeyboardKey.f24,
    timeStamp: Duration.zero,
  );
  final ids = [
    for (final id in keys.table.keys)
      if (keys
          .of(id)
          .any(
            (k) => k.accepts(
              event,
              HardwareKeyboard.instance,
              ctrlToo: keys.ctrlToo,
            ),
          ))
        id,
  ];
  for (final m in mods.reversed) {
    await t.sendKeyUpEvent(m, platform: 'windows');
  }
  expect(ids.length, lessThan(2), reason: '$held ${key.debugName}: $ids');
  return ids.firstOrNull;
}

void main() {
  final ids = {for (final c in AppCommands.all) c.id};

  for (final MapEntry(key: layout, value: spec) in layoutSpecs.entries) {
    test('${layout.name}: only commands there are, and no key twice', () {
      expect(ids, containsAll(spec.keys.table.keys));
      for (final system in _systems) {
        _on(system, () {
          final words = [
            for (final id in spec.keys.table.keys)
              for (final k in spec.keys.of(id)) k.words,
          ];
          expect(words.toSet().length, words.length, reason: '$words');
        });
      }
    });
  }

  test('what the menus say', () {
    String? first(LayoutKeys keys, String id) => keys.wordsOf(id).firstOrNull;
    _on(TargetPlatform.windows, () {
      expect(first(explorerKeys, 'newFolder'), 'Ctrl+Shift+N');
      expect(first(explorerKeys, 'back'), 'Alt+Left');
      expect(first(explorerKeys, 'delete'), 'Del');
      expect(first(explorerKeys, 'view.list'), 'Ctrl+Shift+6');
      expect(explorerKeys.wordsOf('delete'), ['Del', 'Ctrl+D']);
      // Past the bin, in every layout.
      for (final layout in layoutSpecs.values) {
        expect(first(layout.keys, 'deleteForGood'), 'Shift+Del');
      }
      expect(linuxKeys.wordsOf('delete'), ['Del'], reason: 'not Ctrl+D');
      expect(first(macKeys, 'rename'), 'Enter');
      expect(first(macKeys, 'delete'), 'Ctrl+Del');
      expect(first(macKeys, 'navPane'), 'Ctrl+Alt+S');
      expect(first(linuxKeys, 'rename'), 'F2');
      expect(first(linuxKeys, 'openItem'), 'Enter');
    });
    _on(TargetPlatform.macOS, () {
      expect(first(aircloneKeys, 'copy'), 'Ctrl+C');
      expect(first(explorerKeys, 'copy'), 'Cmd+C');
      expect(first(explorerKeys, 'back'), 'Option+Left');
      expect(first(explorerKeys, 'delete'), 'Cmd+Backspace');
      for (final keys in [explorerKeys, macKeys, linuxKeys]) {
        expect(first(keys, 'deleteForGood'), 'Cmd+Option+Backspace');
      }
      expect(explorerKeys.wordsOf('delete'), isNot(contains('Cmd+D')));
      expect(first(explorerKeys, 'rename'), 'F2');
      expect(first(macKeys, 'rename'), 'Enter');
      expect(first(macKeys, 'navPane'), 'Ctrl+Cmd+S');
      expect(first(macKeys, 'duplicate'), 'Cmd+D');
      expect(macKeys.wordsOf('up'), ['Cmd+Up']);
    });
  });

  testWidgets('Explorer: Ctrl on Windows', (t) async {
    const k = LogicalKeyboardKey.keyC;
    expect(await _runs(t, explorerKeys, k, 'ctrl'), 'copy');
    expect(await _runs(t, explorerKeys, k, 'meta'), isNull);
    expect(await _runs(t, explorerKeys, k, 'ctrl meta'), isNull);
    expect(await _runs(t, explorerKeys, k, 'ctrl shift'), 'copyPath');
    expect(await _runs(t, explorerKeys, k), isNull);
    expect(
      await _runs(t, explorerKeys, LogicalKeyboardKey.keyD, 'ctrl'),
      'delete',
    );
    expect(await _runs(t, explorerKeys, LogicalKeyboardKey.backspace), 'back');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'Explorer: Cmd on a Mac and an iPad, and Ctrl still works',
    (t) async {
      const k = LogicalKeyboardKey.keyC;
      expect(await _runs(t, explorerKeys, k, 'meta'), 'copy');
      expect(await _runs(t, explorerKeys, k, 'ctrl'), 'copy');
      expect(await _runs(t, explorerKeys, k, 'ctrl meta'), isNull);
      for (final held in ['meta', 'ctrl']) {
        expect(
          await _runs(t, explorerKeys, LogicalKeyboardKey.keyD, held),
          null,
        );
      }
      expect(
        await _runs(t, explorerKeys, LogicalKeyboardKey.backspace, 'meta'),
        'delete',
      );
      expect(
        await _runs(t, explorerKeys, LogicalKeyboardKey.backspace),
        'back',
      );
      // The Finder's keys leave Ctrl to the system.
      expect(await _runs(t, macKeys, k, 'meta'), 'copy');
      expect(await _runs(t, macKeys, k, 'ctrl'), isNull);
      expect(
        await _runs(t, macKeys, LogicalKeyboardKey.keyS, 'ctrl meta'),
        'navPane',
      );
      expect(await _runs(t, macKeys, LogicalKeyboardKey.backspace), isNull);
      expect(
        await _runs(t, macKeys, LogicalKeyboardKey.backspace, 'meta'),
        'delete',
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('a digit with Shift counts under any name', (t) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    const press = KeyDownEvent(
      logicalKey: LogicalKeyboardKey.exclamation,
      physicalKey: PhysicalKeyboardKey.digit1,
      timeStamp: Duration.zero,
    );
    expect(
      explorerKeys
          .of('view.icons168')
          .single
          .accepts(press, HardwareKeyboard.instance),
      isTrue,
    );
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  });

  test('the main modifier', () {
    for (final system in _systems) {
      _on(system, () {
        expect(
          isAppleKeys,
          system == TargetPlatform.macOS || system == TargetPlatform.iOS,
        );
      });
    }
    expect(layoutSpec(AppLayout.airclone).keys, same(aircloneKeys));
  });
}

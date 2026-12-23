/// Properties in the Linux Style layout: what they say of a file, several items,
/// a folder and a place, and that they ask a remote for no more than was wanted.
library;

import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/linux/linux_facts.dart';
import 'package:airclone/src/ui/linux/linux_properties.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_look_client.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

final _card = find.byType(LinuxProperties);

Finder _says(String text) =>
    find.descendant(of: _card, matching: find.text(text));

/// The rows, as label and value.
Map<String, String> _facts(WidgetTester t) => {
  for (final r in t.widgetList<LinuxFactRow>(find.byType(LinuxFactRow)))
    r.label: r.value,
};

void main() {
  testWidgets('a file: what the listing says, and what the remote keeps', (
    t,
  ) async {
    final client = LookClient()
      ..features = {'PublicLink': true}
      ..kept = {
        'btime': '2026-02-01T12:00:00Z',
        'owner': 'jo',
        'mode': '100644',
        'description': ' ',
      };
    final shell = await pumpLinux(t, client: client);
    await shell.pane(0).navigateTo('Photos');
    shell.pane(0).selectOnly('two.txt');
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.enter, alt: true);
    expect(_says('two.txt'), findsOneWidget);
    expect(_says('2.0 KB'), findsOneWidget);
    final facts = _facts(t);
    expect(facts['Location'], 'work:Photos');
    expect(facts['Stored on'], 'work (Google Drive)');
    expect(facts['Modified'], contains('2026'));
    expect(facts['Created'], contains('2026'));
    expect(facts['Owner'], 'jo');
    expect(facts['Permissions'], 'rw-r--r--');
    // Nothing is made up for what it does not know.
    expect(facts.keys, isNot(contains('Accessed')));
    expect(facts.keys, isNot(contains('Description')));
    expect(
      [
        for (final p in client.sent('operations/stat'))
          '${p['fs']}${p['remote']}',
      ],
      ['work:Photos/two.txt'],
    );
    expect(client.sent('operations/size'), isEmpty);

    // It stays about that file.
    shell.pane(0).selectOnly('a.txt');
    await t.pumpAndSettle();
    expect(_says('two.txt'), findsOneWidget);
    await t.ensureVisible(_says('Public link'));
    await t.tap(_says('Public link'));
    await t.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.textContaining('two.txt')),
      findsOneWidget,
    );
  }, variant: shellPlatform);

  testWidgets('a remote that keeps nothing: the rest is there', (t) async {
    final shell = await pumpLinux(t, client: LookClient());
    shell.pane(0).selectOnly('d.bin');
    await t.pumpAndSettle();
    showLinuxProperties(shell.scope());
    await t.pumpAndSettle();
    expect(_facts(t).keys, containsAll(['Location', 'Modified']));
    expect(_says('Public link'), findsNothing);
    // Closed by a press beside it, and the selection is as it was.
    await t.tapAt(const Offset(8, 400));
    await t.pumpAndSettle();
    expect(_card, findsNothing);
    expect(shell.state(0).selected, {'d.bin'});
  }, variant: shellPlatform);

  testWidgets(
    'a folder is measured only when asked, and again after a failure',
    (t) async {
      final client = LookClient()..size = null;
      final shell = await pumpLinux(t, client: client);
      shell.pane(0).selectOnly('Photos');
      await t.pumpAndSettle();
      showLinuxProperties(shell.scope());
      await t.pumpAndSettle();
      expect(_says('Folder'), findsOneWidget);
      expect(client.sent('operations/size'), isEmpty);
      await t.tap(_says('Work out'));
      await t.pumpAndSettle();
      expect(find.textContaining('quota exceeded'), findsOneWidget);
      client.size = {'count': 3, 'bytes': 4096, 'sizeless': 1};
      await t.tap(_says('Try again'));
      await t.pumpAndSettle();
      expect(_facts(t)['Size'], 'at least 4.0 KB, 3 files');
      expect(
        [for (final p in client.sent('operations/size')) p['fs']],
        ['work:Photos', 'work:Photos'],
      );
    },
    variant: shellPlatform,
  );

  testWidgets('several items: count and sum, folders added on request', (
    t,
  ) async {
    final client = LookClient();
    final shell = await pumpLinux(t, client: client);
    shell.pane(0).setSelection({'a.txt', 'b.txt'});
    await t.pumpAndSettle();
    showLinuxProperties(shell.scope());
    await t.pumpAndSettle();
    expect(_says('a.txt, b.txt'), findsOneWidget);
    expect(_says('2 items, 4.0 KB in total'), findsOneWidget);
    expect(_says('Work out'), findsNothing);
    expect(_says('Checksums'), findsNothing);
    await shell.press(LogicalKeyboardKey.escape);

    shell.pane(0).selectAll();
    await t.pumpAndSettle();
    showLinuxProperties(shell.scope());
    await t.pumpAndSettle();
    expect(find.textContaining('and 1 more'), findsOneWidget);
    expect(_says('5 items, at least 8.0 KB in total'), findsOneWidget);
    await t.tap(_says('Work out'));
    await t.pumpAndSettle();
    expect(_facts(t)['Size'], '12 KB, 7 files');
  }, variant: shellPlatform);

  testWidgets('a place, the open folder, and an entry that was only clicked', (
    t,
  ) async {
    final shell = await pumpLinux(t, client: LookClient());
    showLinuxProperties(
      shell.scope(place: const CommandPlace(PlaceKind.cloud, kBox)),
    );
    await t.pumpAndSettle();
    expect(_says('box'), findsOneWidget);
    expect(_says('Dropbox'), findsOneWidget);
    expect(_facts(t)['Capacity'], '4.0 KB');
    await shell.press(LogicalKeyboardKey.escape);

    shell.pane(0).selectOnly('a.txt');
    await shell.pane(0).navigateTo('Photos');
    await t.pumpAndSettle();
    showLinuxProperties(shell.scope(background: true));
    await t.pumpAndSettle();
    expect(_says('Photos'), findsOneWidget);
    expect(_facts(t)['Items'], '2');
    await shell.press(LogicalKeyboardKey.escape);

    final s = shell.state(0);
    shell.pane(0).selectOnly('a.txt');
    showLinuxProperties(
      shell.scope(
        clicked: EntryLoc(
          parentPath: 'Photos',
          file: s.entries.last,
          siblings: s.entries,
          visibleSiblings: s.entries,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(_says('two.txt'), findsOneWidget);
  }, variant: shellPlatform);

  test('permissions', () {
    expect(linuxPermissions('100755'), 'rwxr-xr-x');
    expect(linuxPermissions('40700'), 'rwx------');
    expect(linuxPermissions('abc'), isNull);
    expect(linuxPermissions(null), isNull);
  });

  for (final size in const [Size(700, 480), Size(1280, 800)]) {
    testWidgets('it fits ${size.width} wide with text at 200%', (t) async {
      final shell = await pumpLinux(
        t,
        size: size,
        textScale: 1,
        client: LookClient()..features = {'PublicLink': true},
      );
      // Of the layout the app starts in.
      t.takeException();
      await shell.resize(const Size(1280, 800));
      await shell.resize(size);
      expect(t.takeException(), isNull);
      shell.pane(0).selectAll();
      await t.pumpAndSettle();
      showLinuxProperties(shell.scope());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(
        t.getRect(find.byTooltip('Close').last).right,
        lessThan(size.width),
      );
    }, variant: shellPlatform);
  }
}

/// Settings → Assistant access in all four styles, light and dark, narrow and
/// large, by keyboard and with a screen reader; paused places, changes from
/// outside, a failed write and Add folder.
library;

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/client_snippets.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_page_rig.dart';
import 'support/explorer_shot.dart' show loadExplorerFonts;

Finder switchOf(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(Switch),
);

const enabledHelp =
    'A program you start on this computer (for example an AI chat app) can '
    'ask Airclone to look at and change files through MCP. Airclone opens no '
    'network port for this; the program talks to Airclone on this computer '
    'only. Off until you turn it on.';
const askLine =
    'Always ask me in an Airclone window: Delete · Replace · Sync';
const askHelp =
    'These always ask in an Airclone window, even when the assistant may '
    'change files. If Airclone is not open, it opens a window to ask. If it '
    'cannot show a window, the action is refused.';
const cliHelp =
    'Airclone commands you type in a terminal can use all saved places and '
    'actions. Delete, replace and sync still ask in an Airclone window. Any '
    'program that can run commands on this computer can use this switch too.';

void main() {
  setUpAll(loadExplorerFonts);

  testWidgets('all exact texts are here', (tester) async {
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig);

    expect(find.text('Assistant access'), findsOneWidget);
    expect(
      find.text('Let an assistant on this computer use Airclone'),
      findsOneWidget,
    );
    expect(find.text(enabledHelp), findsOneWidget);
    expect(find.text('What it may do'), findsOneWidget);
    for (final label in [
      'Look only',
      'Look and read',
      'Organize',
      'Everything',
      'Own choice',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(
      find.text(
        'Only what you tick here is possible. Nothing is allowed until you '
        'tick a place below.',
      ),
      findsOneWidget,
    );
    expect(find.text('Where it may work'), findsOneWidget);
    expect(
      find.text(
        'The assistant can use only the places you tick here, and nothing '
        'outside them. Nothing is allowed until you tick it.',
      ),
      findsOneWidget,
    );
    expect(find.text(askLine), findsOneWidget);
    expect(find.text(askHelp), findsOneWidget);
    expect(find.text('Commands in a terminal'), findsOneWidget);
    expect(find.text('Let commands in a terminal use Airclone'), findsOneWidget);
    expect(find.text(cliHelp), findsOneWidget);
    expect(find.text('How to connect'), findsOneWidget);
    expect(find.text('airclone-cli --mcp'), findsOneWidget);
    expect(
      find.text(
        'No port is opened; only programs you start on this computer can '
        'talk to it.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'airclone-cli --mcp --only look can only narrow what is allowed here.',
      ),
      findsOneWidget,
    );
    for (final name in [
      'Claude Desktop',
      'Claude Code',
      'Cursor',
      'VS Code / Copilot',
      'Codex',
      'Gemini CLI',
      'opencode',
      'LM Studio',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    // One copy button per program.
    expect(find.byIcon(Icons.copy_outlined), findsNWidgets(8));
    expect(
      find.text(
        'Command line changes (airclone-cli mcp status|allow|deny|off, '
        'airclone-cli cli status|on|off) need a real terminal and a typed '
        'yes. A program that controls your whole computer can change any '
        'setting; Airclone cannot stop that.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Turning this off stops new requests at once.'),
      findsOneWidget,
    );
    expect(find.text('What the assistant did'), findsOneWidget);
    expect(find.text('Clear list'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final skin in Skin.values) {
    for (final brightness in Brightness.values) {
      testWidgets('${skin.name} ${brightness.name} renders the whole page', (
        tester,
      ) async {
        final rig = AssistantPageRig();
        await rig.allow(
          'gd',
          {Permission.look, Permission.read, Permission.add},
          shared: true,
        );
        await rig.settings.change(
          (now) async => now.copyWith(cliEnabled: true),
        );
        await rig.log.add(
          ActivityEntry(
            time: DateTime(2026, 12, 26, 10, 30),
            client: 'robot 1',
            action: 'copy',
            place: 'gd',
            path: 'Work/a.txt',
            outcome: Outcome.done,
            looking: false,
            ms: 12,
          ),
        );
        await pumpAssistant(
          tester,
          rig,
          skin: skin,
          brightness: brightness,
          size: const Size(620, 900),
        );
        expect(find.text('Assistant access'), findsOneWidget);
        expect(find.byIcon(Icons.copy_outlined), findsNWidgets(8));
        expect(find.text('copy'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('narrow window does not overflow, even under Own choice', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    await rig.allow('gd', {
      Permission.look,
      Permission.read,
      Permission.add,
    });
    await pumpAssistant(tester, rig, size: const Size(320, 800));
    expect(tester.takeException(), isNull);
  });

  testWidgets('large Interface size does not overflow', (tester) async {
    final rig = AssistantPageRig();
    await rig.allow('gd', {
      Permission.look,
      Permission.read,
      Permission.add,
    });
    await pumpAssistant(
      tester,
      rig,
      size: const Size(360, 900),
      textScale: 2.0,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keyboard activation and screen reader labels', (tester) async {
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig);
    final semantics = tester.ensureSemantics();

    expect(
      find.bySemanticsLabel(RegExp('Let an assistant on this computer')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Let commands in a terminal')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Others can add files or see them')),
      findsWidgets,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('assistant.copy.claude-desktop')),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Copy setup for Claude Desktop'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Copy setup for Claude Desktop'),
      findsOneWidget,
    );

    await tester.ensureVisible(switchOf('assistant.enabled'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect((await rig.settings.load()).enabled, isTrue);
    expect(tester.widget<Switch>(switchOf('assistant.enabled')).value, isTrue);
    semantics.dispose();
  });

  testWidgets('a copy button copies the whole snippet for that program', (
    tester,
  ) async {
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding
          .instance
          .defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig);
    final button = find.byKey(const ValueKey('assistant.copy.claude-desktop'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    final expected = assistantSnippets(assistantCommand())
        .singleWhere((s) => s.id == 'claude-desktop')
        .text;
    expect(copied, expected);
    expect(copied, contains('airclone-cli'));
    expect(copied, contains('"--mcp"'));
  });

  testWidgets('a failed write is said and the switch goes back', (
    tester,
  ) async {
    final rig = AssistantPageRig(failingWrites: true);
    await pumpAssistant(tester, rig);
    expect(tester.widget<Switch>(switchOf('assistant.enabled')).value, isFalse);
    await tester.tap(switchOf('assistant.enabled'));
    await tester.pumpAndSettle();
    expect(
      find.text('The change could not be saved. Nothing was changed.'),
      findsOneWidget,
    );
    expect(tester.widget<Switch>(switchOf('assistant.enabled')).value, isFalse);
  });

  testWidgets('a place that changed is paused and only a new tick opens it', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    final id = await rig.allow('gd', {
      Permission.look,
      Permission.read,
    });
    await pumpAssistant(tester, rig);
    expect(tester.widget<Checkbox>(find.byKey(ValueKey('assistant.tick.$id'))).value, isTrue);

    // The account behind the remote changed: the old grant no longer binds.
    rig.engine.config['gd'] = {
      'type': 'drive',
      'token': '{"refresh_token":"two","expiry":"a"}',
    };
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    final paused = find.text(
      'This place changed since it was allowed: gd. It is paused until you '
      'tick it again.',
    );
    expect(paused, findsOneWidget);
    expect(
      tester.widget<Checkbox>(find.byKey(ValueKey('assistant.tick.$id'))).value,
      isFalse,
    );
    // Looking did not tick it again.
    expect((await rig.settings.load()).places.single.binding, isNotEmpty);

    final tick = find.byKey(ValueKey('assistant.tick.$id'));
    await tester.ensureVisible(tick);
    await tester.pumpAndSettle();
    await tester.tap(tick);
    await tester.pumpAndSettle();
    expect(paused, findsNothing);
    expect(
      tester.widget<Checkbox>(find.byKey(ValueKey('assistant.tick.$id'))).value,
      isTrue,
    );
    final now = await rig.settings.load();
    expect(now.places.single.allow, {Permission.look, Permission.read});
    final catalog = await rig.catalogOf(rig.engine);
    expect(await now.places.single.placeIn(catalog), isNotNull);
  });

  testWidgets('changes made outside show on focus and on the list revision', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig);
    expect(tester.widget<Switch>(switchOf('assistant.enabled')).value, isFalse);

    // Another process (the command line) changes the same file.
    final now = await rig.settings.load();
    rig.settings.writtenElsewhere(now.copyWith(cliEnabled: true));
    await tester.pump();
    expect(
      tester.widget<Switch>(switchOf('assistant.cliEnabled')).value,
      isFalse,
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Switch>(switchOf('assistant.cliEnabled')).value,
      isTrue,
    );

    // A command-line change is in the list too, whose revision refreshes it.
    rig.settings.writtenElsewhere(
      (await rig.settings.load()).copyWith(enabled: true),
    );
    await rig.log.add(
      ActivityEntry(
        time: DateTime(2026, 12, 26, 11),
        client: 'airclone-cli 1',
        action: 'cli.on',
        outcome: Outcome.done,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(switchOf('assistant.enabled')).value, isTrue);
  });

  testWidgets('Add folder only takes a folder resolveInPlace accepts', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig);
    final gd = await rig.place('gd');
    final addButton = find.byKey(ValueKey('assistant.addFolder.${gd.id}'));
    await tester.ensureVisible(addButton);
    await tester.pumpAndSettle();
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Add folder'),
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), '../outside');
    await tester.tap(find.byKey(const ValueKey('assistant.addFolder.submit')));
    await tester.pumpAndSettle();
    expect(
      find.text('That path is outside the places shared with assistants.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'Missing');
    await tester.tap(find.byKey(const ValueKey('assistant.addFolder.submit')));
    await tester.pumpAndSettle();
    expect(find.text('There is no folder there.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Work/Projects');
    await tester.tap(find.byKey(const ValueKey('assistant.addFolder.submit')));
    await tester.pumpAndSettle();
    expect(find.text('gd:Work/Projects'), findsOneWidget);
    final now = await rig.settings.load();
    expect(now.places.single.root, 'Work/Projects');
  });

  testWidgets('places show label and kind', (tester) async {
    final rig = AssistantPageRig();
    rig.local = [
      const Remote(
        name: 'Projects',
        type: 'local',
        fs: '/projects/',
        isLocal: true,
      ),
      const Remote(name: 'Disk (X:)', type: 'local', fs: 'X:/', isLocal: true),
    ];
    await pumpAssistant(tester, rig);
    expect(find.text('gd'), findsOneWidget);
    expect(find.text('s3'), findsOneWidget);
    expect(find.text('Projects'), findsOneWidget);
    expect(find.text('Disk (X:)'), findsOneWidget);
    expect(find.text('Cloud remote'), findsNWidgets(2));
    expect(find.text('Folder of this computer'), findsOneWidget);
    expect(find.text('Drive'), findsOneWidget);
  });
}

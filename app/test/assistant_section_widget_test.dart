/// Settings → Assistant access after the first review: short when off, one
/// line per unticked place, chips for Own choice, one program chooser, a lazy
/// full list, the paused place starts over, displayName, three styles.
library;

import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/client_snippets.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/gate.dart';
import 'package:airclone/src/assistant/host.dart';
import 'package:airclone/src/assistant/look_actions.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/assistant_settings_provider.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_page_rig.dart';
import 'support/explorer_shot.dart' show loadExplorerFonts;

Finder switchOf(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(Switch),
);

const assistantShort =
    'Airclone has no AI of its own. This lets AI apps you use on this computer '
    '(Claude Desktop, opencode and others) work with it.';
const cliShort =
    'Commands you type can use all your clouds and folders. Airclone still '
    'asks before it deletes, replaces or syncs.';
const assistantLong =
    'AI apps on this computer can ask Airclone to look at and change files. '
    'Airclone opens no network port; the app talks to Airclone on this '
    'computer only. Off until you turn it on.';
const cliLong =
    'Commands you type in a terminal can use all saved places and actions. '
    'Delete, replace and sync still ask in an Airclone window. Any program '
    'that can run commands on this computer can use this switch too.';
const alwaysAsk =
    'Always ask me in an Airclone window: Delete · Replace · Sync';
const honest =
    'Settings changes need a real terminal and a typed yes. A program that '
    'controls your whole computer can change any setting; Airclone cannot '
    'stop that.';

void main() {
  setUpAll(loadExplorerFonts);

  test('guide and page share the plain first line, names and limit wording', () {
    final guide = File('../docs/guide/ai-assistants.md').readAsStringSync();
    expect(
      guide,
      contains(
        'Airclone has no AI of its own. AI apps you use on this computer '
        '(Claude Desktop, opencode and others) can work with it',
      ),
    );
    expect(guide, contains("Airclone limits only Airclone's own tools"));
    expect(guide, contains('config password'));
    expect(
      guide,
      contains("Airclone's tools cannot see or use a place you did not tick."),
    );
    expect(
      guide,
      contains(
        "Airclone's tools cannot leave a ticked place by a path or a link they "
        'can see.',
      ),
    );
    expect(
      guide,
      isNot(contains('It cannot see or use a place you did not tick')),
    );
    expect(guide, isNot(contains('It cannot leave a ticked place')));
    const command = AssistantCommand(
      program: 'airclone-cli',
      arguments: ['--mcp'],
    );
    for (final snippet in assistantSnippets(command)) {
      expect(guide, contains(snippet.name), reason: snippet.name);
    }
    expect(guide, contains('Another program'));
  });

  testWidgets('both switches off: short page; More about this opens in place', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig);

    expect(
      find.text('Let an assistant on this computer use Airclone'),
      findsOneWidget,
    );
    expect(find.text(assistantShort), findsOneWidget);
    expect(
      find.text('Let commands in a terminal use Airclone'),
      findsOneWidget,
    );
    expect(find.text(cliShort), findsOneWidget);
    expect(find.text('More about this'), findsOneWidget);
    for (final hidden in [
      'What it may do',
      'Where it may work',
      'How to connect',
      alwaysAsk,
      'What the assistant did',
      'Copy',
    ]) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }
    expect(find.text(assistantLong), findsNothing);

    await tester.tap(find.byKey(const ValueKey('assistant.more')));
    await tester.pumpAndSettle();
    expect(find.text('Less about this'), findsOneWidget);
    expect(find.text(assistantLong), findsOneWidget);
    expect(find.text(cliLong), findsOneWidget);
    expect(find.text(honest), findsOneWidget);
    expect(
      find.text('Turning this off stops new requests at once.'),
      findsOneWidget,
    );
    // Shortened: the old extra paragraphs are gone.
    expect(
      find.text(
        'airclone-cli --mcp --only look can only narrow what is allowed here.',
      ),
      findsNothing,
    );
    expect(
      find.textContaining('No port is opened; only programs'),
      findsNothing,
    );
  });

  testWidgets('when on: sets, places, one program chooser and Copy', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    rig.local = const [
      Remote(name: 'Projects', type: 'local', fs: '/projects/', isLocal: true),
      Remote(name: 'Disk (X:)', type: 'local', fs: 'X:/', isLocal: true),
    ];
    final id = await rig.allow('gd', {Permission.look});
    await rig.settings.change(
      (now) async => now.copyWith(set: AssistantSet.lookOnly),
    );
    await pumpAssistant(tester, rig, size: const Size(620, 1200));

    for (final label in [
      'What it may do',
      'Look only',
      'Look and read',
      'Organize',
      'Everything',
      'Own choice',
      'Where it may work',
      'How to connect',
      'Which program do you use?',
      alwaysAsk,
      'Copy',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Adds reading text files.'), findsOneWidget);
    expect(find.text('See names, add, move and rename.'), findsOneWidget);
    expect(
      find.text(
        'Adds deleting, replacing and saved tasks. Airclone still asks before '
        'it deletes, replaces or syncs.',
      ),
      findsOneWidget,
    );
    expect(find.text('Cloud'), findsNWidgets(2));
    expect(
      find.textContaining('.config/Claude/claude_desktop_config.json'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('assistant.copy')), findsOneWidget);
    // Places: one line each, ticked one first.
    expect(find.text('gd'), findsOneWidget);
    expect(find.text('s3'), findsOneWidget);
    expect(find.text('Projects'), findsOneWidget);
    expect(find.text('Folder of this computer'), findsOneWidget);
    expect(find.text('Drive'), findsOneWidget);
    // Permissions only for the ticked one; summary and shared checkbox only there.
    expect(find.text('Allowed here: see names and details'), findsOneWidget);
    expect(find.text('Others can add files or see them'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('gd')).dy,
      lessThan(tester.getTopLeft(find.text('s3')).dy),
    );
    // Own choice: six short chips for the ticked place, description as tooltip.
    await tester.ensureVisible(find.text('Own choice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Own choice'));
    await tester.pumpAndSettle();
    expect((await rig.settings.load()).places.single.allow, {Permission.look});
    for (final label in [
      'Names and details',
      'Read files',
      'Add',
      'Move and rename',
      'Delete and replace',
      'Run saved tasks',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(
      find.byTooltip('See names, sizes and dates, and search.'),
      findsOneWidget,
    );
    expect(find.text('See names, sizes and dates, and search.'), findsNothing);
    final tick = find.byKey(ValueKey('assistant.tick.$id'));
    expect(tester.widget<Checkbox>(tick).value, isTrue);

    // Another program shows program and arguments as separate lines.
    await tester.ensureVisible(find.byKey(const ValueKey('assistant.program')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('assistant.program')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Another program').last);
    await tester.pumpAndSettle();
    expect(find.text('Program'), findsOneWidget);
    expect(find.text('Arguments'), findsOneWidget);
    expect(find.byKey(const ValueKey('assistant.programLine')), findsOneWidget);
    expect(find.byKey(const ValueKey('assistant.argsLine')), findsOneWidget);
    expect(find.text('--mcp'), findsOneWidget);
  });

  testWidgets('more than 8 places: ticked first, then Show all (n)', (
    tester,
  ) async {
    final config = <String, Object?>{
      for (var i = 1; i <= 9; i++) 'r$i': {'type': 's3', 'provider': 'Other'},
    };
    final rig = AssistantPageRig(config: config);
    await rig.allow('r9', {Permission.look});
    await pumpAssistant(tester, rig);
    expect(find.text('r9'), findsOneWidget);
    expect(find.text('r8'), findsNothing);
    expect(find.text('Show all (9)'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('r9')).dy,
      lessThan(tester.getTopLeft(find.text('r1')).dy),
    );
    final showAll = find.byKey(const ValueKey('assistant.showAllPlaces'));
    await tester.ensureVisible(showAll);
    await tester.pumpAndSettle();
    await tester.tap(showAll);
    await tester.pumpAndSettle();
    expect(find.text('r8'), findsOneWidget);
    expect(find.text('r1'), findsOneWidget);
    expect(find.text('Show fewer'), findsOneWidget);
  });

  testWidgets('a hidden sign in a place name shows as U+XXXX (displayName)', (
    tester,
  ) async {
    final rig = AssistantPageRig(
      config: {
        'g\u202Ed': {'type': 's3'},
      },
    );
    await rig.settings.change((now) async => now.copyWith(enabled: true));
    await pumpAssistant(tester, rig);
    expect(find.textContaining('U+202E'), findsOneWidget);
  });

  testWidgets('copy button copies the whole snippet for that program', (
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
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final rig = AssistantPageRig();
    await rig.settings.change((now) async => now.copyWith(enabled: true));
    await pumpAssistant(tester, rig);
    final button = find.byKey(const ValueKey('assistant.copy'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    final expected = assistantSnippets(
      assistantCommand(),
    ).singleWhere((s) => s.id == 'claude-desktop').text;
    expect(copied, expected);
    expect(copied, contains('airclone-cli'));
    expect(copied, contains('"--mcp"'));
  });

  for (final skin in Skin.values) {
    for (final brightness in Brightness.values) {
      testWidgets('${skin.name} ${brightness.name} renders the page', (
        tester,
      ) async {
        final rig = AssistantPageRig();
        await rig.allow(
          'gd',
          {Permission.look, Permission.read, Permission.add},
          shared: true,
          dryRunOnly: true,
        );
        await rig.settings.change(
          (now) async => now.copyWith(enabled: true, cliEnabled: true),
        );
        await rig.log.add(
          ActivityEntry(
            time: DateTime.now(),
            client: 'robot 1',
            action: 'copy',
            place: 'gd',
            path: 'Work/a.txt',
            outcome: Outcome.done,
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
        expect(find.text('What it may do'), findsOneWidget);
        expect(find.text('Copied gd / Work/a.txt'), findsOneWidget);
        expect(find.text('Copy'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('narrow window does not overflow', (tester) async {
    final rig = AssistantPageRig();
    await rig.allow('gd', {Permission.look, Permission.read, Permission.add});
    await pumpAssistant(tester, rig, size: const Size(320, 800));
    expect(tester.takeException(), isNull);
  });

  testWidgets('large Interface size does not overflow', (tester) async {
    final rig = AssistantPageRig();
    await rig.allow('gd', {Permission.look, Permission.read, Permission.add});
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
    await rig.allow('gd', {Permission.look, Permission.read});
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
    expect(find.bySemanticsLabel(RegExp('gd')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Names and details')), findsWidgets);
    await tester.ensureVisible(find.byKey(const ValueKey('assistant.copy')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add folder'), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Copy')), findsOneWidget);

    await tester.ensureVisible(switchOf('assistant.enabled'));
    await tester.pumpAndSettle();
    // The assistant is on already from allow(); turn it off by keyboard.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect((await rig.settings.load()).enabled, isFalse);
    semantics.dispose();
  });

  testWidgets('a change here lets assistants ask again, one elsewhere not', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig);
    Future<AssistantCode?> ask({bool? answer}) async {
      AssistantCode? code;
      final asked = rig.approvals
          .ask(
            const Question(
              caller: Caller(name: 'robot 1', cli: false),
              title: 'Delete?',
              place: 'gd',
              paths: ['a'],
            ),
            CallStop(),
          )
          .then(
            (_) {},
            onError: (Object e) {
              code = (e as AssistantError).code;
            },
          );
      await tester.pump();
      if (rig.approvals.open case final open? when answer != null) {
        rig.approvals.answer(open, allow: answer);
      }
      await tester.pump();
      await asked;
      return code;
    }

    await ask(answer: false);
    await ask(answer: false);
    expect(await ask(), AssistantCode.askedEnough);
    await rig.core.changeSettings(
      const Caller(name: 'airclone-cli 1', cli: true),
      'cli.on',
      {},
    );
    await tester.pumpAndSettle();
    expect(await ask(), AssistantCode.askedEnough);
    await tester.tap(switchOf('assistant.enabled'));
    await tester.pumpAndSettle();
    expect(await ask(answer: true), null);
  });

  testWidgets('a failed write is said and the switch goes back', (
    tester,
  ) async {
    final rig = AssistantPageRig(failingWrites: true);
    await pumpAssistant(tester, rig);
    await tester.tap(switchOf('assistant.enabled'));
    await tester.pumpAndSettle();
    expect(
      find.text('The change could not be saved. Nothing was changed.'),
      findsOneWidget,
    );
    expect(tester.widget<Switch>(switchOf('assistant.enabled')).value, isFalse);
  });

  testWidgets('paused place ticked again starts with Names and details only', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    final id = await rig.allow('gd', {...Permission.values}, shared: true);
    await pumpAssistant(tester, rig);
    final tick = find.byKey(ValueKey('assistant.tick.$id'));
    expect(tester.widget<Checkbox>(tick).value, isTrue);
    final oldBinding = (await rig.settings.load()).places.single.binding;

    rig.engine.config['gd'] = {
      'type': 'drive',
      'token': '{"refresh_token":"two","expiry":"a"}',
    };
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This place changed since it was allowed: gd. It is paused until you '
        'tick it again.',
      ),
      findsOneWidget,
    );
    expect(tester.widget<Checkbox>(tick).value, isFalse);

    await tester.ensureVisible(tick);
    await tester.pumpAndSettle();
    await tester.tap(tick);
    await tester.pumpAndSettle();
    final now = await rig.settings.load();
    expect(now.places.single.allow, {Permission.look});
    expect(now.places.single.shared, isTrue);
    expect(now.places.single.binding, isNot(oldBinding));
    expect(
      await now.places.single.placeIn(await rig.catalogOf(rig.engine)),
      isNotNull,
    );
  });

  testWidgets('changes made outside show on focus and on the list revision', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig);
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
    rig.settings.writtenElsewhere(
      (await rig.settings.load()).copyWith(enabled: true),
    );
    await rig.log.add(
      ActivityEntry(
        time: DateTime.now(),
        client: 'airclone-cli 1',
        action: 'cli.on',
        outcome: Outcome.done,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(switchOf('assistant.enabled')).value, isTrue);
    expect(find.text('What it may do'), findsOneWidget);
  });

  test('Add folder result still goes through checkFolder', () async {
    final rig = AssistantPageRig();
    final container = ProviderContainer(
      overrides: [assistantCoreProvider.overrideWith((_) async => rig.core)],
    );
    addTearDown(container.dispose);
    final sub = container.listen(assistantSettingsProvider, (_, _) {});
    addTearDown(sub.close);
    final ctrl = container.read(assistantSettingsProvider.notifier);
    await ctrl.reload();
    final gd = await rig.place('gd');
    expect(
      (await ctrl.checkFolder(gd, '../outside')).error,
      'That path is outside the places shared with assistants. Paths start at '
      'the top of the place without a leading "/".',
    );
    expect(
      (await ctrl.checkFolder(gd, 'Missing')).error,
      'There is no folder there.',
    );
    expect((await ctrl.checkFolder(gd, 'Work')).error, isNull);
    const s3 = Remote(name: 's3', type: 's3', fs: 's3:');
    expect(
      await ctrl.addPickedFolder(gd, remote: s3, path: 'Work'),
      contains('Choose a folder inside'),
    );
    expect(
      await ctrl.addPickedFolder(gd, remote: gd.remote, path: 'Other/Work'),
      'There is no folder there.',
    );
    expect(
      await ctrl.addPickedFolder(gd, remote: gd.remote, path: 'Work'),
      isNull,
    );
    final now = await rig.settings.load();
    expect(now.places.single.root, 'Work');
  });

  test(
    'Add folder keeps old permissions only when the binding is the same',
    () async {
      final rig = AssistantPageRig();
      final container = ProviderContainer(
        overrides: [assistantCoreProvider.overrideWith((_) async => rig.core)],
      );
      addTearDown(container.dispose);
      final sub = container.listen(assistantSettingsProvider, (_, _) {});
      addTearDown(sub.close);
      final ctrl = container.read(assistantSettingsProvider.notifier);
      await ctrl.reload();
      final gd = await rig.place('gd');
      expect(await ctrl.addFolder(gd, 'Work'), isNull);
      await rig.settings.change((now) async {
        final g = now.places.single;
        return now.copyWith(
          set: AssistantSet.custom,
          places: [
            PlaceGrant(
              label: g.label,
              remote: g.remote,
              root: g.root,
              binding: g.binding,
              allow: {Permission.look, Permission.delete},
              shared: true,
            ),
          ],
        );
      });
      // Same folder, same binding: its permissions stay.
      expect(await ctrl.addFolder(gd, 'Work'), isNull);
      var now = await rig.settings.load();
      expect(now.places.single.allow, {Permission.look, Permission.delete});
      expect(now.places.single.shared, isTrue);
      final oldBinding = now.places.single.binding;

      // The place leads elsewhere now: the folder starts over as new.
      rig.engine.config['gd'] = {
        'type': 'drive',
        'token': '{"refresh_token":"two","expiry":"a"}',
      };
      await ctrl.reload();
      expect(await ctrl.addFolder(gd, 'Work'), isNull);
      now = await rig.settings.load();
      expect(now.places.single.allow, {Permission.look});
      expect(now.places.single.shared, isFalse);
      expect(now.places.single.binding, isNot(oldBinding));
    },
  );

  testWidgets('whole disk or home folder warning when more than look', (
    tester,
  ) async {
    const warning =
        'This is your whole disk. Better tick only the folders that are needed.';
    Future<void> check(String label, Set<Permission> allow, int count) async {
      final rig = AssistantPageRig();
      rig.local = const [
        Remote(name: 'Disk (X:)', type: 'local', fs: 'X:/', isLocal: true),
        Remote(name: 'Home', type: 'local', fs: '/home/me/', isLocal: true),
        Remote(
          name: 'Projects',
          type: 'local',
          fs: '/home/me/projects/',
          isLocal: true,
        ),
      ];
      await rig.allow(label, allow);
      await pumpAssistant(tester, rig);
      expect(find.text(warning), findsNWidgets(count), reason: '$label $allow');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }

    await check('Disk (X:)', {Permission.look}, 0);
    await check('Disk (X:)', {Permission.look, Permission.read}, 1);
    await check('Home', {Permission.look, Permission.read}, 1);
    await check('Projects', {Permission.look, Permission.read}, 0);
  });

  testWidgets('Add folder opens the app folder chooser at that place', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    await rig.settings.change((now) async => now.copyWith(enabled: true));
    await pumpAssistant(tester, rig, size: const Size(620, 1200));
    final gd = await rig.place('gd');
    final button = find.byKey(ValueKey('assistant.addFolder.${gd.id}'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Add folder'), findsOneWidget);
    expect(find.text('Select this folder'), findsOneWidget);
    expect(find.text('Work'), findsOneWidget);
    await tester.tap(find.text('Work'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select this folder'));
    await tester.pumpAndSettle();
    final now = await rig.settings.load();
    expect(now.places.single.root, 'Work');
    expect(now.places.single.label, 'gd:Work');
    expect(find.text('gd:Work'), findsOneWidget);
  });

  testWidgets(
    'rclone commands in the terminal switch sits under the terminal switch, needs it on',
    (tester) async {
      final rig = AssistantPageRig();
      await pumpAssistant(tester, rig);
      expect(find.text('rclone commands in the terminal'), findsOneWidget);
      expect(
        find.text(
          'These commands reach all your clouds and folders and never ask before '
          'they delete or overwrite, and any program that can run commands on '
          'this computer can use them.',
        ),
        findsOneWidget,
      );
      final key = const ValueKey('assistant.consoleEnabled');
      await tester.ensureVisible(find.byKey(key));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Switch>(switchOf('assistant.consoleEnabled')).value,
        isFalse,
      );
      expect(
        tester.widget<Switch>(switchOf('assistant.consoleEnabled')).onChanged,
        isNull,
      );
      await tester.tap(switchOf('assistant.cliEnabled'));
      await tester.pumpAndSettle();
      expect((await rig.settings.load()).cliEnabled, isTrue);
      expect(
        tester.widget<Switch>(switchOf('assistant.consoleEnabled')).onChanged,
        isNotNull,
      );
      await tester.tap(switchOf('assistant.consoleEnabled'));
      await tester.pumpAndSettle();
      expect((await rig.settings.load()).consoleEnabled, isTrue);
      expect(
        tester.widget<Switch>(switchOf('assistant.consoleEnabled')).value,
        isTrue,
      );
      // Turning the terminal switch off makes it unusable again.
      await tester.ensureVisible(
        find.byKey(const ValueKey('assistant.cliEnabled')),
      );
      await tester.pumpAndSettle();
      await tester.tap(switchOf('assistant.cliEnabled'));
      await tester.pumpAndSettle();
      expect((await rig.settings.load()).cliEnabled, isFalse);
      expect(
        tester.widget<Switch>(switchOf('assistant.consoleEnabled')).onChanged,
        isNull,
      );
    },
  );
}

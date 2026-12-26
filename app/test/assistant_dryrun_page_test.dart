/// Settings → Assistant access: the Dry run only tick beside the shared tick.
library;

import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_page_rig.dart';

const dryText =
    'The assistant can plan changes here, but Airclone does not make them.';

void main() {
  testWidgets(
    'the tick shows when it may change something, keeps its value and starts off anew',
    (tester) async {
      final rig = AssistantPageRig();
      final id = await rig.allow('gd', {Permission.look});
      await pumpAssistant(tester, rig, size: const Size(620, 1400));
      expect(find.byKey(ValueKey('assistant.dryRunOnly.$id')), findsNothing);

      await tester.ensureVisible(find.text('Organize'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Organize'));
      await tester.pumpAndSettle();

      final box = find.byKey(ValueKey('assistant.dryRunOnly.$id'));
      expect(box, findsOneWidget);
      expect(find.text(dryText), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(box).value, false);
      expect(
        find.byKey(ValueKey('assistant.dryRunOnlyLabel.$id')),
        findsNothing,
      );

      await tester.ensureVisible(box);
      await tester.pumpAndSettle();
      await tester.tap(box);
      await tester.pumpAndSettle();
      expect((await rig.settings.load()).places.single.dryRunOnly, true);
      expect(tester.widget<CheckboxListTile>(box).value, true);
      expect(find.text('Dry run only'), findsOneWidget);
      expect(
        find.byKey(ValueKey('assistant.dryRunOnlyLabel.$id')),
        findsNothing,
      );

      // It survives choosing another set of rights.
      await tester.ensureVisible(find.text('Everything'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Everything'));
      await tester.pumpAndSettle();
      expect((await rig.settings.load()).places.single.dryRunOnly, true);
      expect(tester.widget<CheckboxListTile>(box).value, true);

      // Under Own choice, editing one permission keeps it too.
      await tester.ensureVisible(find.text('Own choice'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Own choice'));
      await tester.pumpAndSettle();
      final add = find.byKey(ValueKey('assistant.perm.$id.add'));
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(
        (await rig.settings.load()).places.single.allow.contains(
          Permission.add,
        ),
        false,
      );
      expect((await rig.settings.load()).places.single.dryRunOnly, true);

      // A newly ticked place starts off.
      final tick = find.byKey(ValueKey('assistant.tick.$id'));
      await tester.ensureVisible(tick);
      await tester.pumpAndSettle();
      await tester.tap(tick);
      await tester.pumpAndSettle();
      expect((await rig.settings.load()).places, isEmpty);
      await tester.tap(tick);
      await tester.pumpAndSettle();
      final fresh = (await rig.settings.load()).places.single;
      expect(fresh.dryRunOnly, false);
      expect(
        find.byKey(ValueKey('assistant.dryRunOnlyLabel.$id')),
        findsNothing,
      );
      // Under Organize the tick is shown again, off.
      await tester.ensureVisible(find.text('Organize'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Organize'));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(box).value, false);
    },
  );

  testWidgets('200% text and narrow window do not overflow', (tester) async {
    final rig = AssistantPageRig();
    final id = await rig.allow('gd', {
      Permission.look,
      Permission.read,
      Permission.add,
      Permission.move,
    }, dryRunOnly: true);
    await pumpAssistant(
      tester,
      rig,
      size: const Size(360, 1200),
      textScale: 2.0,
    );
    expect(find.text(dryText), findsOneWidget);
    expect(find.byKey(ValueKey('assistant.dryRunOnly.$id')), findsOneWidget);
    expect(find.byKey(ValueKey('assistant.dryRunOnlyLabel.$id')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a paused place says Dry run only in its row', (tester) async {
    final rig = AssistantPageRig();
    final id = await rig.allow('gd', {
      Permission.look,
      Permission.add,
    }, dryRunOnly: true);
    await pumpAssistant(tester, rig, size: const Size(620, 1200));
    expect(find.byKey(ValueKey('assistant.dryRunOnly.$id')), findsOneWidget);
    expect(find.byKey(ValueKey('assistant.dryRunOnlyLabel.$id')), findsNothing);
    rig.engine.config['gd'] = {
      'type': 'drive',
      'token': '{"refresh_token":"two","expiry":"a"}',
    };
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('assistant.dryRunOnly.$id')), findsNothing);
    expect(
      find.byKey(ValueKey('assistant.dryRunOnlyLabel.$id')),
      findsOneWidget,
    );
  });

  testWidgets('keyboard and screen reader reach the tick', (tester) async {
    final rig = AssistantPageRig();
    final id = await rig.allow('gd', {Permission.look, Permission.add});
    await pumpAssistant(tester, rig, size: const Size(620, 1200));
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('Dry run only')), findsWidgets);
    final box = find.byKey(ValueKey('assistant.dryRunOnly.$id'));
    await tester.ensureVisible(box);
    await tester.pumpAndSettle();
    var reached = false;
    for (var i = 0; i < 30 && !reached; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final context = FocusManager.instance.primaryFocus?.context;
      reached =
          context?.findAncestorWidgetOfExactType<CheckboxListTile>()?.key ==
          ValueKey('assistant.dryRunOnly.$id');
    }
    expect(reached, true, reason: 'the tick can be reached with Tab');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect((await rig.settings.load()).places.single.dryRunOnly, true);
    semantics.dispose();
  });

  testWidgets('every look shows the tick and its text', (tester) async {
    for (final skin in Skin.values) {
      for (final brightness in Brightness.values) {
        final rig = AssistantPageRig();
        final id = await rig.allow('gd', {
          Permission.look,
          Permission.add,
        }, dryRunOnly: true);
        await pumpAssistant(
          tester,
          rig,
          skin: skin,
          brightness: brightness,
          size: const Size(620, 1000),
        );
        expect(find.text(dryText), findsOneWidget, reason: '$skin $brightness');
        expect(
          find.byKey(ValueKey('assistant.dryRunOnly.$id')),
          findsOneWidget,
          reason: '$skin $brightness',
        );
        expect(tester.takeException(), isNull, reason: '$skin $brightness');
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    }
  });
}

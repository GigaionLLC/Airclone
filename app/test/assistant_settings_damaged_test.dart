/// A damaged or newer settings file: both switches off, said plainly, and
/// starting anew puts it aside only when the user asks.
library;

import 'package:airclone/src/ui/assistant_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_page_rig.dart';

const damagedText =
    'Assistant settings could not be read (damaged or unknown version), so '
    'the switches are off.';

Finder switchOf(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(Switch),
);

void main() {
  testWidgets('damaged file: message, both switches off and locked', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    rig.settings.markDamaged();
    await pumpAssistant(tester, rig);

    expect(find.text(damagedText), findsOneWidget);
    final on = tester.widget<Switch>(switchOf('assistant.enabled'));
    final cli = tester.widget<Switch>(switchOf('assistant.cliEnabled'));
    final console = tester.widget<Switch>(switchOf('assistant.consoleEnabled'));
    expect(on.value, isFalse);
    expect(cli.value, isFalse);
    expect(console.value, isFalse);
    expect(on.onChanged, isNull);
    expect(cli.onChanged, isNull);
    expect(console.onChanged, isNull);
    expect(find.text('Start fresh'), findsOneWidget);
    // Nothing was rewritten by merely looking at it.
    expect((await rig.settings.load()).damaged, isTrue);
    expect(rig.settings.damagedSetAside, isFalse);
  });

  testWidgets('Start fresh puts the damaged file aside and everything is off', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    rig.settings.markDamaged();
    await pumpAssistant(tester, rig);

    await tester.tap(find.byKey(const ValueKey('assistant.startAnew')));
    await tester.pumpAndSettle();

    expect(find.text(damagedText), findsNothing);
    expect(rig.settings.damagedSetAside, isTrue);
    expect(rig.settings.startedAnew, 1);
    expect((await rig.settings.load()).damaged, isFalse);
    expect((await rig.settings.load()).enabled, isFalse);
    expect((await rig.settings.load()).cliEnabled, isFalse);
    expect(
      tester.widget<Switch>(switchOf('assistant.enabled')).onChanged,
      isNotNull,
    );

    await tester.tap(switchOf('assistant.enabled'));
    await tester.pumpAndSettle();
    expect((await rig.settings.load()).enabled, isTrue);
  });

  testWidgets('no damaged message when there is no file yet', (tester) async {
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig);
    expect(find.text(damagedText), findsNothing);
    expect(find.byType(AssistantSection), findsOneWidget);
    expect(tester.widget<Switch>(switchOf('assistant.enabled')).value, isFalse);
    expect(
      tester.widget<Switch>(switchOf('assistant.cliEnabled')).value,
      isFalse,
    );
  });
}

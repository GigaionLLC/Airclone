/// The warning for a place that can be read and written, and what Own choice
/// keeps from a ready-made set.
library;

import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/ui/assistant_section.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_page_rig.dart';

const warningText =
    'The assistant can read files here and can put files here. If other '
    'people can add files to or see this place, a file may contain hidden '
    'instructions that tell the assistant to send data somewhere. Only allow '
    'this on places you control.';

void main() {
  testWidgets('shown for read and add on a cloud place, stronger when shared', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    final id = await rig.allow('gd', {
      Permission.look,
      Permission.read,
      Permission.add,
    });
    await pumpAssistant(tester, rig);
    expect(find.text(warningText), findsOneWidget);
    final c = AircloneTheme.of(tester.element(find.byType(AssistantSection)));
    Color color() {
      final box = tester.widget<Container>(
        find
            .descendant(
              of: find.byKey(ValueKey('assistant.warning.$id')),
              matching: find.byType(Container),
            )
            .first,
      );
      return (box.decoration! as BoxDecoration).color!;
    }

    expect(color(), c.warningBg);
    final sharedBox = find.byKey(ValueKey('assistant.shared.$id'));
    await tester.ensureVisible(sharedBox);
    await tester.pumpAndSettle();
    await tester.tap(sharedBox);
    await tester.pumpAndSettle();
    expect(color(), c.errorBg);
    expect((await rig.settings.load()).places.single.shared, isTrue);
  });

  testWidgets('shown for read and move too', (tester) async {
    final rig = AssistantPageRig();
    await rig.allow('gd', {
      Permission.look,
      Permission.read,
      Permission.move,
    });
    await pumpAssistant(tester, rig);
    expect(find.text(warningText), findsOneWidget);
  });

  testWidgets('not shown when there is no read, or no add/move', (
    tester,
  ) async {
    final look = AssistantPageRig();
    await look.allow('gd', {Permission.look, Permission.add});
    await pumpAssistant(tester, look);
    expect(find.text(warningText), findsNothing);

    final read = AssistantPageRig();
    await read.allow('gd', {Permission.look, Permission.read});
    await pumpAssistant(tester, read);
    expect(find.text(warningText), findsNothing);
  });

  testWidgets('not shown for a folder of this computer unless marked shared', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    const remote = Remote(
      name: 'Projects',
      type: 'local',
      fs: '/projects/',
      isLocal: true,
    );
    rig.local = [remote];
    await rig.allow(
      'Projects',
      {Permission.look, Permission.read, Permission.add},
    );
    await pumpAssistant(tester, rig);
    expect(find.text(warningText), findsNothing);

    final id = (await rig.place('Projects')).id;
    final sharedBox = find.byKey(ValueKey('assistant.shared.$id'));
    await tester.ensureVisible(sharedBox);
    await tester.pumpAndSettle();
    await tester.tap(sharedBox);
    await tester.pumpAndSettle();
    expect(find.text(warningText), findsOneWidget);
  });

  testWidgets('Everything on a cloud place shows the warning', (tester) async {
    final rig = AssistantPageRig();
    await rig.settings.change(
      (now) async => now.copyWith(enabled: true, set: AssistantSet.lookOnly),
    );
    final id = await rig.allow('gd', {});
    await rig.settings.change(
      (now) async => now.copyWith(set: AssistantSet.lookOnly),
    );
    await pumpAssistant(tester, rig);

    expect(find.byKey(ValueKey('assistant.tick.$id')), findsOneWidget);
    expect(find.text(warningText), findsNothing);
    await tester.ensureVisible(find.text('Everything'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Everything'));
    await tester.pumpAndSettle();
    expect((await rig.settings.load()).set, AssistantSet.everything);
    expect(find.text(warningText), findsOneWidget);
  });

  testWidgets('Own choice keeps what a ready-made set allowed', (tester) async {
    final rig = AssistantPageRig();
    final id = await rig.allow('gd', {});
    await rig.settings.change(
      (now) async => now.copyWith(set: AssistantSet.organize),
    );
    await pumpAssistant(tester, rig);

    await tester.ensureVisible(find.text('Own choice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Own choice'));
    await tester.pumpAndSettle();
    final now = await rig.settings.load();
    expect(now.set, AssistantSet.custom);
    expect(now.places.single.allow, AssistantSet.organize.allow);
    expect(now.places.single.id, id);
  });
}

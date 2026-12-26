/// Pictures of Settings → Assistant access in all four styles, to look at.
/// Written to `build/assistant_shots/` only when asked for:
/// `flutter test --dart-define=ASSISTANT_SHOTS=true test/assistant_page_shots_test.dart`
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/host.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/ui/assistant_section.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_page_rig.dart';
import 'support/explorer_shot.dart' show loadExplorerFonts;

const _wanted = bool.fromEnvironment('ASSISTANT_SHOTS');

void main() {
  setUpAll(loadExplorerFonts);

  for (final skin in Skin.values) {
    for (final brightness in Brightness.values) {
      final name = '${skin.name}_${brightness.name}';
      testWidgets(
        name,
        (tester) async {
          final rig = AssistantPageRig();
          await rig.allow(
            'gd',
            {Permission.look, Permission.read, Permission.add},
            shared: true,
          );
          await rig.settings.change(
            (now) async => now.copyWith(
              enabled: true,
              cliEnabled: true,
              set: AssistantSet.custom,
            ),
          );
          await rig.log.add(
            ActivityEntry(
              time: DateTime(2026, 12, 26, 10, 30),
              client: 'robot 1',
              action: 'copy',
              place: 'gd',
              path: 'Work/report.txt',
              outcome: Outcome.done,
              ms: 42,
            ),
          );
          await rig.log.add(
            ActivityEntry(
              time: DateTime(2026, 12, 26, 10, 31),
              client: 'robot 1',
              action: 'list',
              place: 'gd',
              path: 'Work',
              outcome: Outcome.done,
              looking: true,
              count: 12,
              repeats: 3,
              ms: 4,
            ),
          );

          debugDisableShadows = false;
          addTearDown(() => debugDisableShadows = true);
          const width = 620.0;
          tester.view.physicalSize = const Size(width, 900);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);
          tester.platformDispatcher.textScaleFactorTestValue = 1.0;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          Future<void> pump() async {
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  assistantCoreProvider.overrideWith((_) async => rig.core),
                ],
                child: MaterialApp(
                  theme: AppTheme.build(skin, brightness),
                  home: const Scaffold(
                    body: SingleChildScrollView(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: AssistantSection(),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
          }

          await pump();
          final height =
              tester.getSize(find.byType(AssistantSection)).height + 32;
          tester.view.physicalSize = Size(width, height.ceilToDouble());
          await pump();
          expect(tester.takeException(), isNull);
          await tester.runAsync(() async {
            final view = tester.binding.renderViews.first;
            final layer = view.debugLayer! as OffsetLayer;
            final image = await layer.toImage(
              Offset.zero & Size(width, height.ceilToDouble()),
            );
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            File('build/assistant_shots/$name.png')
              ..createSync(recursive: true)
              ..writeAsBytesSync(png!.buffer.asUint8List());
          });
        },
        skip: !_wanted,
      );
    }
  }
}

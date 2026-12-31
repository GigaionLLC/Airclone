/// Pictures of Settings → Assistant access in all three styles, light and dark:
/// (a) all off, (b) on with 1 of 6 places ticked, (c) Own choice with a warning
/// (also at width 1000), (d) the full list. Written to `build/assistant_shots/`
/// only when asked for:
/// `flutter test --dart-define=ASSISTANT_SHOTS=true test/assistant_page_shots_test.dart`
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/host.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/ui/assistant_section.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_page_rig.dart';
import 'support/explorer_shot.dart' show loadExplorerFonts;

const _wanted = bool.fromEnvironment('ASSISTANT_SHOTS');

Future<void> _loadMono() async {
  for (final path in const [
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf',
  ]) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = ByteData.sublistView(file.readAsBytesSync());
    await (FontLoader('monospace')..addFont(Future.value(bytes))).load();
    return;
  }
}

const _sixConfig = {
  'archive': {'type': 's3', 'provider': 'Other'},
  'backups': {'type': 's3', 'provider': 'Other'},
  'gd': {'type': 'drive', 'token': '{"refresh_token":"one","expiry":"a"}'},
  's3': {'type': 's3', 'provider': 'Other'},
};

Future<AssistantPageRig> _rigFor(String scenario) async {
  final rig = AssistantPageRig(config: _sixConfig);
  rig.local = const [
    Remote(name: 'Projects', type: 'local', fs: '/projects/', isLocal: true),
    Remote(name: 'Disk (X:)', type: 'local', fs: 'X:/', isLocal: true),
  ];
  switch (scenario) {
    case 'a_off':
      break;
    case 'b_one_of_six':
      await rig.allow('gd', {Permission.look});
      await rig.settings.change(
        (now) async => now.copyWith(set: AssistantSet.organize),
      );
      break;
    case 'c_own_warning':
      await rig.allow('gd', {
        Permission.look,
        Permission.read,
        Permission.add,
      }, shared: true);
      break;
    case 'e_dry_run_only':
      await rig.allow('gd', {
        Permission.look,
        Permission.read,
        Permission.add,
      }, dryRunOnly: true);
      await rig.settings.change(
        (now) async => now.copyWith(set: AssistantSet.organize),
      );
      await rig.log.add(
        ActivityEntry(
          time: DateTime.now(),
          client: 'robot 1',
          action: 'copy',
          place: 'gd',
          path: 'Work/a.txt',
          outcome: Outcome.done,
          looking: true,
          dryRun: true,
          ms: 12,
        ),
      );
      break;
    case 'd_full_list':
      await rig.allow('gd', {Permission.look});
      await rig.settings.change(
        (now) async => now.copyWith(set: AssistantSet.lookOnly),
      );
      final base = DateTime.now();
      for (final (i, e) in [
        (0, 'copy'),
        (1, 'rename'),
        (2, 'delete'),
        (3, 'move'),
        (4, 'new_folder'),
        (5, 'read_file'),
        (6, 'list'),
        (7, 'search'),
      ]) {
        final refused = e == 'delete';
        await rig.log.add(
          ActivityEntry(
            time: base.subtract(Duration(minutes: i)),
            client: i.isEven ? 'robot 1' : 'airclone-cli 1',
            action: e,
            place: 'gd',
            path: e == 'list' || e == 'search' ? 'Work' : 'Work/report.txt',
            outcome: refused ? Outcome.refused : Outcome.done,
            error: refused ? 'approval_declined' : null,
            looking: e == 'list' || e == 'search' || e == 'read_file',
            count: e == 'list' ? 12 : null,
            ms: 20 + i,
          ),
        );
      }
      break;
    default:
      throw StateError(scenario);
  }
  return rig;
}

void main() {
  setUpAll(() async {
    await loadExplorerFonts();
    await _loadMono();
  });

  final scenarios = <(String, double)>[
    ('a_off', 620),
    ('b_one_of_six', 620),
    ('c_own_warning', 620),
    ('c_own_warning', 1000),
    ('d_full_list', 620),
    ('e_dry_run_only', 620),
    ('e_dry_run_only', 360),
  ];

  for (final skin in Skin.values) {
    for (final brightness in Brightness.values) {
      for (final (scenario, width) in scenarios) {
        final name =
            '${scenario}_${skin.name}_${brightness.name}_${width.round()}';
        testWidgets(name, (tester) async {
          final rig = await _rigFor(scenario);
          debugDisableShadows = false;
          tester.view.physicalSize = Size(width, 820);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);
          tester.platformDispatcher.textScaleFactorTestValue = 1.0;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final colors = AircloneColors.forSkin(skin, brightness);
          Future<void> pump(double height) async {
            tester.view.physicalSize = Size(width, height);
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  assistantCoreProvider.overrideWith((_) async => rig.core),
                ],
                child: MaterialApp(
                  theme: AppTheme.build(skin, brightness),
                  home: Scaffold(
                    backgroundColor: colors.surface,
                    body: SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'ASSISTANT ACCESS',
                              style: TextStyle(
                                color: colors.textFaint,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                              ),
                            ),
                            const SizedBox(height: Space.x3),
                            const AssistantSection(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
          }

          if (scenario == 'd_full_list') {
            await pump(820);
            final showAll = find.byKey(const ValueKey('assistant.showAll'));
            await tester.ensureVisible(showAll);
            await tester.pumpAndSettle();
            await tester.tap(showAll);
            await tester.pumpAndSettle();
            final height = 820.0;
            expect(tester.takeException(), isNull);
            await tester.runAsync(() async {
              final view = tester.binding.renderViews.first;
              final layer = view.debugLayer! as OffsetLayer;
              final image = await layer.toImage(
                Offset.zero & Size(width, height),
              );
              final png = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              image.dispose();
              File('build/assistant_shots/$name.png')
                ..createSync(recursive: true)
                ..writeAsBytesSync(png!.buffer.asUint8List());
            });
            debugDisableShadows = true;
            return;
          }

          await pump(900);
          final contentHeight =
              tester.getSize(find.byType(Column).first).height + 48;
          final height = contentHeight.ceilToDouble();
          await pump(height);
          expect(tester.takeException(), isNull);
          await tester.runAsync(() async {
            final view = tester.binding.renderViews.first;
            final layer = view.debugLayer! as OffsetLayer;
            final image = await layer.toImage(
              Offset.zero & Size(width, height),
            );
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            File('build/assistant_shots/$name.png')
              ..createSync(recursive: true)
              ..writeAsBytesSync(png!.buffer.asUint8List());
          });
          debugDisableShadows = true;
        }, skip: !_wanted);
      }
    }
  }
}

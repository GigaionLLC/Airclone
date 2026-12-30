/// A finished transfer on a phone: its names and what it says can be read.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/jobs_panel.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _notice =
    'What this first sync replaced is kept in "Phone/Airclone kept '
    '2026-12-30 064630" and "Cloud/Airclone kept 2026-12-30 064630". A folder '
    'is there only where something was replaced.';

class _One extends JobsController {
  @override
  List<Job> build() => const [
    Job(
      id: 1,
      type: JobType.sync,
      source: 'Phone',
      dest: 'Cloud',
      status: JobStatus.success,
      bytes: 55,
      total: 55,
      notice: _notice,
    ),
  ];
}

void main() {
  for (final (width, scale) in [(360.0, 1.0), (360.0, 1.3), (320.0, 1.3)]) {
    testWidgets('at $width wide and text $scale', (tester) async {
      tester.view.physicalSize = Size(width, 760);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [jobsControllerProvider.overrideWith(_One.new)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: JobsPanel()),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      // The whole notice, across the width of the row.
      final said = tester.widget<Text>(find.text(_notice));
      expect(said.maxLines, isNull);
      expect(tester.getSize(find.text(_notice)).width, greaterThan(width - 60));
    });
  }
}

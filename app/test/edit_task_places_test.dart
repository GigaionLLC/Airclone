/// Edit on a saved task opens with both places filled in, also a folder of the
/// phone, and saving without a change leaves the task as it was.
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/task_places.dart';
import 'package:airclone/src/state/task_schedule.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/ui/tasks_panel.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Remote _disk(String name, String fs) =>
    Remote(name: name, type: 'local', fs: fs, isLocal: true);

class _Chosen extends UserLocations {
  _Chosen(this.fs);
  final String fs;
  @override
  List<LocalLocation> build() => [
    LocalLocation(remote: _disk('Holiday', fs), kind: LocalKind.folder),
  ];
}

class _One extends TasksController {
  _One(this.task);
  final TransferTask task;
  @override
  List<TransferTask> build() => [task];
}

void main() {
  late Directory storage;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    storage = Directory.systemTemp.createTempSync('edit-places');
    Directory('${storage.path}/Download/proof').createSync(recursive: true);
    Directory('${storage.path}/Holiday').createSync();
    File('${storage.path}/Download/one.txt').writeAsStringSync('1');
  });
  tearDown(() => storage.deleteSync(recursive: true));

  // (what, source below the storage or a whole fs, its saved name, gone)
  for (final (what, source, label, gone) in [
    ('a folder of the phone storage', 'Download/proof', 'Phone', false),
    ('a chosen folder', 'Holiday/', 'Holiday:', false),
    ('a single file', 'Download/one.txt', 'Download:one.txt', false),
    ('a folder that is gone', 'Download/was here', 'Old:was here', true),
    ('a remote that was removed', 'gone:photos', 'gone:photos', true),
  ]) {
    testWidgets(what, (tester) async {
      final fs = source.startsWith('gone:')
          ? source
          : '${storage.path}/$source';
      final task = TransferTask(
        id: 't',
        name: 'Both',
        srcFs: fs,
        srcLabel: label,
        dstFs: 'cloud:bkt/proof',
        dstLabel: 'Cloud',
        options: const TransferOptions(
          mode: TransferMode.bisync,
          baselineEstablished: true,
          excludes: ['*.tmp'],
        ),
        schedule: const TaskSchedule(kind: ScheduleKind.daily, hour: 2),
        history: [TaskRunRecord(at: DateTime(2026, 1, 1), ok: true)],
      );
      final before = jsonEncode(task.toJson());
      late ProviderContainer container;
      tester.view.physicalSize = const Size(411, 890);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tasksProvider.overrideWith(() => _One(task)),
            remotesProvider.overrideWith(
              (ref) async => const [
                Remote(name: 'cloud', type: 's3', fs: 'cloud:'),
              ],
            ),
            userLocationsProvider.overrideWith(
              () => _Chosen('${storage.path}/Holiday/'),
            ),
            drivesProvider.overrideWithValue([
              LocalLocation(
                remote: _disk('Internal storage', '${storage.path}/'),
                kind: LocalKind.drive,
              ),
            ]),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context);
                  return TextButton(
                    onPressed: () => editTask(context, ref, task),
                    child: const Text('edit'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit task'), findsOneWidget);
      expect(find.text('Not chosen yet'), findsNothing);
      expect(find.text(label), findsOneWidget);
      expect(find.text('Cloud'), findsOneWidget);
      expect(
        find.text('This cannot be opened now.'),
        gone ? findsOneWidget : findsNothing,
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Run'), findsNothing);
      expect(find.text('Dry run'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      final after = container.read(tasksProvider).single;
      expect(identical(after, task), isFalse, reason: 'it was saved');
      expect(jsonEncode(after.toJson()), before);
    });
  }

  test('the longest known start of a path names the place', () {
    final known = [
      _disk('Internal storage', '/storage/emulated/0/'),
      _disk('Download', '/storage/emulated/0/Download/'),
    ];
    final got = savedPlace('/storage/emulated/0/Download/a/b', 'x', known);
    expect(got.ref.remote.name, 'Download');
    expect(got.ref.path, 'a/b');
  });
}

/// The Linux Style layout as a whole, at the sizes and in the states that were
/// measured, each reached by mouse and keys. Nothing may be cut off in any of
/// them. With `--dart-define=shots=true` it leaves a picture of each in
/// `build/explorer_shots/linux_whole_*.png`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/google_sign_in.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/linux/linux_jobs_bubble.dart';
import 'package:airclone/src/ui/linux/linux_jobs_row.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone_rc/airclone_rc.dart' show ObjectRef;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';
import 'support/whole_names.dart' show kLongNames, kLongRemotes;

typedef _K = LogicalKeyboardKey;

const _shots = bool.fromEnvironment('shots');

const _mb = 1024 * 1024;

Job _job(int id, String name, JobStatus status, int done, int total) => Job(
  id: id,
  type: JobType.copy,
  source: 'work:Projects/$name',
  dest: 'box:Backup/$name',
  status: status,
  bytes: done * _mb,
  total: total * _mb,
  speedBps: 2.0 * _mb,
  jobid: 100 + id,
  rcMethod: 'operations/copyfile',
  rcParams: const {},
);

/// The real controller, started with these jobs and without its poll.
class _Jobs extends JobsController {
  _Jobs(this.start);
  final List<Job> start;
  @override
  List<Job> build() => start;
}

class _Real extends HttpOverrides {}

/// Serves one drawing as every file.
class _Photos extends LinuxFilesClient {
  _Photos(this.server, List<int> png) {
    folders = linuxSample().folders;
    unawaited(
      server.forEach((r) {
        r.response
          ..headers.contentType = ContentType('image', 'png')
          ..add(png);
        unawaited(r.response.close());
      }),
    );
  }
  final HttpServer server;

  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:${server.port}/x.jpg', const {});

  static Future<List<int>> draw() async {
    final recorder = ui.PictureRecorder();
    const size = Size(1200, 800);
    Canvas(recorder)
      ..drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            const Offset(0, 600),
            const [Color(0xFF6FA8D8), Color(0xFFF6D9A8)],
          ),
      )
      ..drawCircle(
        const Offset(850, 300),
        70,
        Paint()..color = const Color(0xFFFFF3D0),
      )
      ..drawPath(
        Path()..addPolygon(const [
          Offset(0, 800),
          Offset(0, 560),
          Offset(300, 420),
          Offset(620, 640),
          Offset(900, 470),
          Offset(1200, 620),
          Offset(1200, 800),
        ], true),
        Paint()..color = const Color(0xFF2F5D50),
      );
    final image = await recorder.endRecording().toImage(1200, 800);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  }
}

void main() {
  if (_shots) setUpAll(loadLinuxFonts);

  for (final b in Brightness.values) {
    Future<Shell> pump(WidgetTester t, {List<Job> jobs = const []}) async {
      final shell = await pumpLinux(
        t,
        client: linuxSample(),
        brightness: b,
        textScale: _shots ? 1 : 0.5,
        overrides: [
          if (jobs.isNotEmpty)
            jobsControllerProvider.overrideWith(() => _Jobs(jobs)),
        ],
      );
      await shell.pane(0).navigateTo('Projects');
      await t.pumpAndSettle();
      return shell;
    }

    Future<void> shot(WidgetTester t, String name) async {
      expect(t.takeException(), isNull, reason: name);
      if (_shots) await linuxShot(t, 'whole_${b.name}_$name');
    }

    testWidgets('both views at each width, ${b.name}', (t) async {
      final shell = await pump(t);
      for (final (width, height) in [(1280, 800), (1000, 700), (700, 700)]) {
        await shell.resize(Size(width.toDouble(), height.toDouble()));
        await shell.press(_K.digit2, ctrl: true);
        await shell.click('Projects/Photo 1.jpg');
        await shot(t, 'grid_$width');
        await shell.press(_K.digit1, ctrl: true);
        await shell.press(_K.arrowDown);
        await shot(t, 'list_$width');
      }
    }, variant: shellPlatform);

    testWidgets('menus, windows and fields, ${b.name}', (t) async {
      final shell = await pump(t);
      Future<void> away() => shell.press(_K.escape);
      await shell.press(_K.digit2, ctrl: true);
      await shell.click('Projects/Letter.odt', buttons: kSecondaryButton);
      expect(find.text('Delete\u2026'), findsOneWidget);
      await shot(t, 'menu_file');
      await away();
      await shell.click('Projects/Budget', buttons: kSecondaryButton);
      await shot(t, 'menu_folder_item');
      await away();
      await shell.press(_K.f10);
      await shot(t, 'menu_folder');
      await away();
      await t.tap(find.byTooltip('View menu'));
      await t.pumpAndSettle();
      await shot(t, 'menu_view');
      await away();
      await t.tap(find.byTooltip('Main menu'));
      await t.pumpAndSettle();
      await shot(t, 'menu_main');
      await away();
      await t.tapAt(
        t.getCenter(
          find.descendant(
            of: find.byType(LinuxSidebar),
            matching: find.text('box'),
          ),
        ),
        buttons: kSecondaryButton,
      );
      await t.pumpAndSettle();
      await shot(t, 'menu_place');
      await away();
      await shell.click('Projects/Photo 1.jpg');
      await shell.press(_K.enter, alt: true);
      await shot(t, 'properties');
      await away();
      await shell.press(_K.space);
      await shot(t, 'preview_failed');
      await away();
      await shell.press(_K.f2);
      await shot(t, 'rename');
      await away();
      await shell.press(_K.keyT, ctrl: true);
      await shell.click('Projects/Budget', times: 2);
      expect(shell.state(0).path, 'Projects/Budget');
      await shot(t, 'tabs');
      await shell.press(_K.keyL, ctrl: true);
      await t.enterText(find.byType(TextField).first, 'work:Projects/B');
      await t.pumpAndSettle();
      await shot(t, 'path');
      await away();
      await shell.press(_K.keyW, ctrl: true);
      await shell.type(_K.keyO, 'o');
      await shot(t, 'search');
      await away();
      await t.tap(find.text('All locations').first);
      await t.pumpAndSettle();
      await shot(t, 'places');
    }, variant: shellPlatform);

    testWidgets(
      'a photo in the preview, ${b.name}',
      (t) async {
        final (server, png, http) = (await t.runAsync(
          () async => (
            await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
            await _Photos.draw(),
            // The one of the test binding answers nothing.
            HttpOverrides.runZoned(
              HttpClient.new,
              createHttpClient: (c) => _Real().createHttpClient(c),
            ),
          ),
        ))!;
        debugNetworkImageHttpClientProvider = () => http;
        final shell = await pumpLinux(
          t,
          client: _Photos(server, png),
          brightness: b,
          textScale: 1,
        );
        await shell.pane(0).navigateTo('Projects');
        await t.pumpAndSettle();
        await shell.press(_K.digit2, ctrl: true);
        await shell.click('Projects/Photo 1.jpg');
        await t.sendKeyEvent(_K.space);
        for (var i = 0; i < 12; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await t.pump(const Duration(milliseconds: 300));
        }
        expect(find.text('Could not load image'), findsNothing);
        await shot(t, 'preview');
        debugNetworkImageHttpClientProvider = null;
        // Its connection waits 15 seconds for another request.
        http.close(force: true);
        await t.pump(const Duration(seconds: 16));
        await t.runAsync(() => server.close(force: true));
      },
      variant: shellPlatform,
      skip: !_shots,
    );

    for (final large in [false, true]) {
      final text = large ? 200 : 100;
      testWidgets('names that differ at the end, ${b.name}, $text%', (t) async {
        const longest = 'Accounting-and-invoices_offsite_Frankfurt-2026';
        final shared = Remote(
          name: 'photos-drive',
          type: 'drive',
          fs: 'photos-drive:',
          sharesGoogleSignIn: true,
        );
        final shell = await pumpLinux(
          t,
          client: linuxSample(),
          brightness: b,
          textScale: _shots ? text / 100 : text / 200,
          open: null,
          overrides: [
            jobsControllerProvider.overrideWith(() => _Jobs(const [])),
            remotesProvider.overrideWith(
              (_) => [
                shared,
                ...kLongRemotes,
                const Remote(name: longest, type: 's3', fs: 'longest:'),
              ],
            ),
          ],
        );
        Future<void> take(String what) => shot(t, 'names_${text}_$what');
        await take('places');
        await shell.pane(0).goTo(kLongRemotes[1], 'Projects/Budget');
        await t.pumpAndSettle();
        await take('path');
        await shell.pane(0).goTo(shared, 'Projects');
        await t.pumpAndSettle();
        await take('notice');
        shell.container
            .read(googleNoticeClosedProvider.notifier)
            .close(shared.name);
        await shell.pane(0).goTo(kLongRemotes[1], 'Projects');
        final jobs = shell.container.read(jobsControllerProvider.notifier);
        for (final f in ['Film.mp4', 'Song.mp3']) {
          final job = jobs.add(
            type: JobType.copy,
            source: '${kLongNames[1]}:Projects/$f',
            dest: '${kLongNames[2]}:$f',
          );
          jobs.update(job.id, bytes: 9 * _mb, total: 24 * _mb, speedBps: 2e6);
        }
        await t.pumpAndSettle();
        // It opened by itself.
        expect(find.byType(LinuxJobsBubble), findsOneWidget);
        await take('transfers');
        await shell.resize(const Size(860, 700));
        await shell.press(_K.f9);
        await take('no_sidebar');
        await shell.press(_K.f9);
        await shell.resize(const Size(700, 700));
        await take('700');
        await shell.resize(const Size(400, 700));
        await take('400');
      }, variant: shellPlatform);
    }

    testWidgets('split, details and jobs, ${b.name}', (t) async {
      final shell = await pump(
        t,
        jobs: [
          _job(1, 'Film.mp4', JobStatus.running, 9, 24),
          _job(2, 'Song.mp3', JobStatus.queued, 0, 4),
        ],
      );
      await t.tap(find.byType(LinuxJobsRow));
      await t.pumpAndSettle();
      await shot(t, 'jobs');
      await shell.press(_K.escape);
      await shell.press(_K.f9);
      await shot(t, 'no_sidebar');
      await shell.press(_K.f9);
      await t.tap(find.byTooltip('Main menu'));
      await t.pumpAndSettle();
      await t.tap(find.text('Split').last);
      await t.pumpAndSettle();
      await shot(t, 'split');
      await t.tap(find.byTooltip('Main menu'));
      await t.pumpAndSettle();
      await t.tap(find.text('Split').last);
      await t.pumpAndSettle();
      await shell.click('Projects/Notes.txt');
      await t.tap(find.byTooltip('View menu'));
      await t.pumpAndSettle();
      await t.tap(find.text('Details pane'));
      await t.pumpAndSettle();
      await shot(t, 'details');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pumpAndSettle();
      await shot(t, 'not_in_front');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
    }, variant: shellPlatform);
  }
}

/// What OK acts on, in every layout with a television form of the kit: the item
/// that had the focus when it was pressed, or nothing.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/layout_kit/kit_tv_menu.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/tv_remote.dart';

const _ok = LogicalKeyboardKey.select;

void main() {
  for (final layout in [AppLayout.explorer, AppLayout.mac, AppLayout.linux]) {
    void tv(String name, Future<void> Function(TvRemote r) body) =>
        testWidgets('${layout.label}: $name', (t) async {
          final r = await TvRemote.start(t, layout: layout);
          await r.left();
          await r.goTo('work');
          await r.ok();
          expect(r.at, startsWith('Films'));
          await body(r);
          await endTv(t);
        }, variant: tvPlatform);

    /// Lists the open folder again, which now has [names] in it.
    Future<void> listed(TvRemote r, List<Map<String, dynamic>> now) async {
      r.client.folders = {...tvFolders(), '': now};
      await r.container.read(paneProvider(0).notifier).refresh();
      await r.settle();
    }

    tv('a press does not open what took the place of a folder', (r) async {
      for (final (what, now) in [
        ('deleted', [tvEntry('Holiday photos', dir: true)]),
        (
          'moved down',
          [tvEntry('Aardvarks', dir: true), tvEntry('Films', dir: true)],
        ),
      ]) {
        await listed(r, tvFolders()['']!);
        await r.goTo('Films');
        await r.t.sendKeyDownEvent(_ok);
        await listed(r, now);
        await r.t.sendKeyUpEvent(_ok);
        await r.settle();
        expect(r.pane.path, isIn(['', 'Films']), reason: what);
        if (r.pane.path.isNotEmpty) await r.back();
        r.expectFocus('after $what');
      }
    });

    tv('nor what has its name in another folder', (r) async {
      r.client.folders = {
        ...tvFolders(),
        'Films': [tvEntry('Films/Films', dir: true)],
      };
      await r.t.sendKeyDownEvent(_ok);
      await r.container.read(paneProvider(0).notifier).navigateTo('Films');
      await r.settle();
      expect(r.at, startsWith('Films'));
      await r.t.sendKeyUpEvent(_ok);
      await r.settle();
      expect(r.pane.path, 'Films');
    });

    tv('holding OK opens no menu of what came in its place', (r) async {
      await r.goTo('Budget');
      await r.t.sendKeyDownEvent(_ok);
      await r.t.pump(const Duration(milliseconds: 100));
      r.client.folders = {
        '': [tvEntry('Other.txt')],
      };
      await r.container.read(paneProvider(0).notifier).refresh();
      await r.settle(10);
      expect(find.byType(KitTvMenuPanel), findsNothing);
      await r.t.sendKeyUpEvent(_ok);
      await r.settle();
      expect(r.at, startsWith('Other.txt'));
      r.expectFocus('on the other');
    });

    tv('a new transfer does not take the focus from the one it is on', (
      r,
    ) async {
      final jobs = r.container.read(jobsControllerProvider.notifier);
      Job job(int id, String name) => Job(
        id: id,
        type: id.isEven ? JobType.move : JobType.copy,
        source: 'work:$name',
        dest: 'box:$name',
        status: JobStatus.running,
        bytes: 1,
        total: 100,
      );
      // ignore: invalid_use_of_protected_member
      jobs.state = [job(1, 'first.mkv')];
      await r.settle();
      await r.left();
      await r.goTo('Transfers');
      await r.ok();
      expect(r.at, startsWith('Copying first.mkv'));
      await r.t.sendKeyDownEvent(_ok);
      // ignore: invalid_use_of_protected_member
      jobs.state = [job(1, 'first.mkv'), job(2, 'second.mkv')];
      // Not for as long as holding it takes.
      await r.t.pump(const Duration(milliseconds: 100));
      await r.t.pump(const Duration(milliseconds: 100));
      expect(r.at, startsWith('Copying first.mkv'));
      await r.t.sendKeyUpEvent(_ok);
      await r.settle();
      expect(
        r.t.widget<KitTvMenuPanel>(find.byType(KitTvMenuPanel)).title,
        'Copying first.mkv',
      );
      await r.goTo('Cancel');
      await r.ok();
      final now = r.container.read(jobsControllerProvider);
      expect(now.first.status, JobStatus.canceled);
      expect(now.last.status, JobStatus.running);
      // ignore: invalid_use_of_protected_member
      jobs.state = const [];
      await r.settle();
    });
  }
}

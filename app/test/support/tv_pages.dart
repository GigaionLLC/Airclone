/// Every page of the television form of the kit, for the layouts that look
/// different there but work the same.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/layout_kit/kit_tv_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tv_remote.dart';

const _jobs = [
  Job(
    id: 1,
    type: JobType.copy,
    source: 'box:Photos/Summer',
    dest: 'work:Backup/Summer',
    status: JobStatus.success,
    bytes: 100,
    total: 100,
  ),
  Job(
    id: 2,
    type: JobType.move,
    source: 'work:Films/A very long film name that goes on and on.mkv',
    dest: 'X:/Films/A very long film name that goes on and on.mkv',
    status: JobStatus.failed,
    error: 'dial tcp: i/o timeout',
  ),
  Job(
    id: 3,
    type: JobType.copy,
    source: 'work:Films/Third film.mp4',
    dest: 'box:Films/Third film.mp4',
    status: JobStatus.running,
    bytes: 450 << 20,
    total: 1000 << 20,
    speedBps: 12.0 * (1 << 20),
  ),
];

/// The smallest letters that are painted now.
void _expectLetters(WidgetTester t, String where) {
  void look(InlineSpan span, double scale, TextStyle? above) {
    if (span is! TextSpan) return;
    final style = above?.merge(span.style) ?? span.style;
    // Icons are letters too.
    final icon = style?.fontFamily?.contains('Icons') ?? false;
    if ((span.text ?? '').trim().isNotEmpty && !icon) {
      expect(
        (style?.fontSize ?? 14) * scale,
        greaterThanOrEqualTo(15.99),
        reason: '"${span.text}" is too small, $where',
      );
    }
    for (final s in span.children ?? const <InlineSpan>[]) {
      look(s, scale, style);
    }
  }

  for (final e in find.byType(RichText).hitTestable().evaluate()) {
    final p = e.renderObject! as RenderParagraph;
    look(p.text, p.textScaler.scale(100) / 100, null);
  }
}

/// Every page at both usual sizes, light and dark, at normal and at twice the text
/// size. With `--dart-define=shots=true` it leaves pictures of all of them. The rest
/// are the words of the layout.
void testTvPages(
  AppLayout layout, {
  required String thisFolder,
  required String rows,
  required String pictures,
  required String info,
}) {
  for (final screen in const [Size(960, 540), Size(1920, 1080)]) {
    for (final brightness in Brightness.values) {
      for (final text in const [1.0, 2.0]) {
        final name =
            '${screen.width.round()}_${brightness.name}_${text.round()}00';
        testWidgets('${layout.label}: every page, $name', (t) async {
          final r = await TvRemote.start(
            t,
            brightness: brightness,
            text: text,
            layout: layout,
            screen: screen,
          );
          expect(find.byType(KitTvApp), findsOneWidget);
          Future<void> page(String page) {
            _expectLetters(t, page);
            return r.shot('${layout.name}_${name}_$page');
          }

          r.expectFocus('at the start');
          await page('home');
          await r.menu();
          await page('place_menu');
          await r.walk(LogicalKeyboardKey.arrowDown);
          await r.back();
          // Not through the engine, which would finish them at once.
          final jobs = r.container.read(jobsControllerProvider.notifier);
          // ignore: invalid_use_of_protected_member
          jobs.state = _jobs;
          await r.settle();
          await page('home_line');
          await r.left();
          await r.goTo('work');
          await page('rail');
          await r.ok();
          await r.down();
          await page('files');
          await r.goTo('Budget');
          await r.menu();
          await page('item_menu');
          await r.goTo('Delete');
          await r.ok();
          expect(find.byType(AlertDialog), findsOneWidget);
          expect(find.textContaining('cannot be undone'), findsOneWidget);
          await page('question');
          await r.back();
          await r.menu();
          await r.goTo(thisFolder);
          await r.ok();
          await r.goTo('View');
          await r.ok();
          expect(r.at, '$rows, on');
          await page('view_menu');
          await r.goTo(pictures);
          await r.ok();
          await page('pictures');
          await r.menu();
          await r.goTo(info);
          await r.ok();
          await page('info');
          await r.walk(LogicalKeyboardKey.arrowDown, most: 6);
          await r.back();
          expect(r.at, startsWith('Budget'));
          await r.menu();
          await r.goTo('Select');
          await r.ok();
          await page('selected');
          await r.back();
          await r.left();
          await r.goTo('Transfers');
          await r.ok();
          expect(r.at, startsWith('Copying Third film.mp4'));
          await page('transfers');
          await r.walk(LogicalKeyboardKey.arrowDown);
          await r.left();
          await r.goTo('Settings');
          await r.ok();
          await page('settings');
          final seen = await r.walk(LogicalKeyboardKey.arrowDown);
          expect(seen.length, greaterThan(8), reason: 'to its end: $seen');
          await page('settings_end');
          await r.back();
          r.expectFocus('back on the files');
          await endTv(t);
        }, variant: tvPlatform);
      }
    }
  }
}

/// On a television: what OK on a header button acts on when the
/// header changes under it, and what a keyboard's keys act on in the results of
/// a search in subfolders.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shell_harness.dart' show kDrive;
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

    ClipboardItems clip(TvRemote r) =>
        r.container.read(clipboardControllerProvider);

    /// "Budget" of the top folder is cut, "Films" is open with one file in it
    /// selected, and the focus is on "Clear".
    Future<void> onClear(TvRemote r) async {
      final budget = r.pane.entries.firstWhere(
        (f) => f.name.startsWith('Budget'),
      );
      r.container.read(clipboardControllerProvider.notifier).cut(kDrive, '', [
        budget,
      ]);
      await r.settle();
      await r.goTo('Films');
      await r.ok();
      expect(r.pane.path, 'Films');
      await r.goTo('A quiet film');
      await r.menu();
      await r.goTo('Select');
      await r.ok();
      expect(r.pane.selected, {'A quiet film.mp4'});
      await r.goTo('Clear');
      expect(r.at, 'Clear');
      expect(r.client.writes, isEmpty);
    }

    tv('OK twice on Clear moves nothing', (r) async {
      await onClear(r);
      await r.ok();
      expect(r.pane.hasSelection, isFalse);
      final then = r.at;
      await r.ok();
      await r.settle(10);
      expect(r.client.writes, isEmpty, reason: 'the focus went to "$then"');
      expect(clip(r).isCut, isTrue);
    });

    tv('one OK on Clear moves nothing when the selected file goes away', (
      r,
    ) async {
      await onClear(r);
      await r.t.sendKeyDownEvent(_ok);
      r.client.folders = {
        ...tvFolders(),
        'Films': [tvEntry('Films/Third film.mp4')],
      };
      await r.container.read(paneProvider(0).notifier).refresh();
      await r.settle();
      expect(r.pane.hasSelection, isFalse, reason: 'it went with its file');
      final then = r.at;
      await r.t.sendKeyUpEvent(_ok);
      await r.settle(10);
      expect(r.client.writes, isEmpty, reason: 'the focus went to "$then"');
    });

    /// Results 4 and 40 are listed; with [details], those of 4 were shown.
    Future<void> resultsAfterDetails(
      TvRemote r, {
      required bool details,
    }) async {
      await r.up();
      await r.goTo('Search');
      await r.ok();
      r.t.testTextInput.enterText('notes 4');
      await r.settle();
      await r.goTo('Search subfolders');
      await r.ok();
      await r.settle(10);
      expect(r.pane.search.inSubfolders, isTrue);
      await r.goTo('Meeting notes 4.md');
      if (details) {
        await r.menu();
        await r.goTo(layout == AppLayout.mac ? 'Get Info' : 'Properties');
        await r.ok();
        await r.back();
        expect(r.pane.search.inSubfolders, isTrue);
      }
      await r.goTo('Meeting notes 40.md');
    }

    Future<void> cutKey(TvRemote r) async {
      await r.t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await r.t.sendKeyEvent(LogicalKeyboardKey.keyX);
      await r.t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await r.settle();
    }

    for (final details in [false, true]) {
      final when = details ? 'after the details of another' : 'by itself';
      tv('Ctrl+X on a result never cuts another, $when', (r) async {
        await resultsAfterDetails(r, details: details);
        final on = r.at;
        await cutKey(r);
        expect(
          [for (final f in clip(r).files) f.name],
          anyOf(isEmpty, ['Meeting notes 40.md']),
          reason: 'the focus is on "$on"',
        );
      });
    }

    tv('Delete on a result never asks about another', (r) async {
      await resultsAfterDetails(r, details: true);
      final on = r.at;
      await r.t.sendKeyEvent(LogicalKeyboardKey.delete);
      await r.settle();
      final said = [
        for (final e
            in find
                .descendant(
                  of: find.byType(AlertDialog),
                  matching: find.byType(Text),
                )
                .evaluate())
          (e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText(),
      ].join(' | ');
      expect(
        said,
        isNot(contains('Meeting notes 4.md')),
        reason: 'the focus is on "$on"',
      );
    });
  }
}

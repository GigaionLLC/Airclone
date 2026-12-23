/// What a walk with a real remote control through the television form found.
library;

import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/ui/explorer/explorer_tv_parts.dart';
import 'package:airclone/src/ui/explorer/explorer_tv_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/tv_remote.dart';

void _tv(
  String name,
  Future<void> Function(TvRemote r) body, {
  Map<String, Object> prefs = const {},
}) => testWidgets(name, (t) async {
  await body(await TvRemote.start(t, prefs: prefs));
  await endTv(t);
}, variant: tvPlatform);

Future<void> _work(TvRemote r) async {
  await r.left();
  await r.goTo('work');
  await r.ok();
}

void main() {
  _tv('after a search the row one is on is in sight', (r) async {
    await _work(r);
    await r.up();
    await r.goTo('Search');
    await r.ok();
    r.t.testTextInput.enterText('notes');
    await r.settle();
    await r.goTo('Meeting notes 9.md');
    // press() and back() look whether the focus is on the screen.
    await r.back();
    expect(r.at, startsWith('Meeting notes 9.md'));
    r.expectFocus('with the text gone');
    await r.back();
    expect(r.at, startsWith('Meeting notes 9.md'));
    r.expectFocus('with the box gone');
  });

  for (final (word, first) in [
    ('notes 1', 'Meeting notes 1.md'),
    ('udget', 'Budget'),
  ]) {
    _tv('Enter in the search goes to the first of what it found: $word', (
      r,
    ) async {
      await _work(r);
      await r.up();
      await r.goTo('Search');
      await r.ok();
      r.t.testTextInput.enterText(word);
      await r.settle();
      await r.t.testTextInput.receiveAction(TextInputAction.search);
      await r.settle();
      expect(r.at, startsWith(first));
      r.expectFocus('after Enter');
    });
  }

  _tv('the first Down after a search that was not used moves', (r) async {
    await _work(r);
    final first = r.at;
    await r.up();
    await r.goTo('Search');
    await r.ok();
    await r.back();
    expect(r.at, first);
    await r.down();
    expect(r.at, isNot(first));
  });

  _tv('Up from the files is not Paste, and not where they were copied', (
    r,
  ) async {
    await _work(r);
    final pane = r.pane;
    r.container.read(clipboardControllerProvider.notifier).copy(
      pane.remote!,
      '',
      [pane.entries.last],
    );
    await r.settle();
    expect(find.text('Paste'), findsNothing);
    await r.goTo('Films');
    await r.ok();
    expect(find.text('Paste'), findsOneWidget);
    await r.up();
    expect(r.at, isNot('Paste'));
  });

  _tv('what begins with a dot comes after the films', (r) async {
    r.client.folders = {
      '': [
        tvEntry('.thumbnails', dir: true),
        tvEntry('Trips', dir: true),
        tvEntry('A film.mp4'),
      ],
    };
    await _work(r);
    expect(r.at, startsWith('Trips'));
    await r.down(2);
    expect(r.at, startsWith('.thumbnails'));
  });

  _tv('a folder of the device says where it is, not "local"', (r) async {
    await r.goTo('Projects');
    await r.ok();
    expect(r.pane.remote!.isLocal, isTrue);
    expect(find.text('local'), findsNothing);
    expect(find.text(r.pane.remote!.fs), findsOneWidget);
  });

  _tv('Down on This PC goes to the next line, however short', (r) async {
    double top() => r.rect.top;
    await r.goTo('Projects');
    await r.right();
    final start = r.rect;
    final tops = {
      for (final n in FocusScope.of(
        FocusManager.instance.primaryFocus!.context!,
      ).traversalDescendants)
        if (n.rect.top > start.bottom - 4) n.rect.top,
    }.toList()..sort();
    for (final next in tops) {
      final before = top();
      await r.press(LogicalKeyboardKey.arrowDown);
      expect(top(), greaterThan(before), reason: 'line at $next');
    }
    expect(r.at, isNot(startsWith('Projects')));
  });

  testWidgets('the rail shows where one is, and that it goes on', (t) async {
    final r = await TvRemote.start(t, text: 2);
    final rail = find.byType(ExplorerTvRail);
    final list = t
        .widget<SingleChildScrollView>(
          find
              .descendant(
                of: rail,
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        )
        .controller!;
    expect(list.position.maxScrollExtent, greaterThan(0));
    await _work(r);
    expect(list.offset, greaterThan(0));
    await r.back();
    expect(r.pane.remote, isNull);
    expect(list.offset, 0, reason: 'This PC is the first row');
    final here = t.getRect(
      find.descendant(
        of: rail,
        matching: find.byWidgetPredicate(
          (w) => w is ExplorerTvItem && w.selected,
        ),
      ),
    );
    expect(here.top, greaterThanOrEqualTo(0));
    await endTv(t);
  }, variant: tvPlatform);
}

/// Texts, photos and transport keys in the fullscreen preview, by remote and by
/// touch.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/android_native.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/ui/quick_look.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/tv.dart';
import 'package:airclone/src/ui/tv_player_keys.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/config_flow_fixtures.dart';
import 'tv_playback_fake.dart';

class _Client implements RcloneClient {
  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/$remote', const {});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

RcloneFile _file(String name) =>
    RcloneFile(name: name, path: name, isDir: false, size: 10, mimeType: '');

final _android = TargetPlatformVariant.only(TargetPlatform.android);

Future<void> _open(
  WidgetTester t,
  List<String> names, {
  bool tv = true,
  bool light = false,
  String text = 'sample',
}) async {
  androidIsTelevision = tv;
  addTearDown(() => androidIsTelevision = false);
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = tv ? const Size(960, 540) : const Size(400, 800)
    ..padding = tv ? FakeViewPadding.zero : const FakeViewPadding(top: 40);
  addTearDown(t.view.reset);
  final files = [for (final n in names) _file(n)];
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        engineControllerProvider.overrideWith(() => FakeEngine(_Client())),
      ],
      child: MaterialApp(
        theme: light ? AppTheme.light() : AppTheme.dark(),
        builder: (_, child) => tv ? TvShell(child: child!) : child!,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showQuickLook(
                context,
                const Remote(name: 'r', type: 'drive', fs: 'r:'),
                '',
                files,
                0,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await http.runWithClient(() async {
    await t.tap(find.text('open'));
    await _settle(t);
  }, () => MockClient((_) async => http.Response(text, 200)));
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _press(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyEvent(key);
  await _settle(t);
}

Rect _barRect(WidgetTester t) => t.getRect(
  find.byWidgetPredicate((w) => '${w.runtimeType}' == '_TopBar').hitTestable(),
);

void main() {
  final lines = [for (var i = 1; i <= 120; i++) 'line $i'].join('\n');

  for (final tv in [true, false]) {
    testWidgets('a text starts below the bar, tv: $tv', (t) async {
      await _open(t, ['a.txt'], tv: tv);
      final text = t.getRect(find.byType(SelectableText));
      final bar = t.getRect(find.byTooltip('Close').hitTestable());
      expect(text.top, greaterThan(bar.bottom));
      if (tv) {
        expect(text.left, greaterThanOrEqualTo(tvOverscan.left));
        expect(bar.top, greaterThanOrEqualTo(tvOverscan.top));
        expect(bar.left, greaterThanOrEqualTo(tvOverscan.left));
      } else {
        expect(bar.top, greaterThanOrEqualTo(40));
      }
      expect(_barRect(t).bottom, lessThanOrEqualTo(text.top));
    }, variant: _android);
  }

  testWidgets('a remote reads a text to its end, and gets to the bar', (
    t,
  ) async {
    await _open(t, ['a.txt'], text: lines);
    final view = find
        .descendant(
          of: find.byType(PageView),
          matching: find.byType(SingleChildScrollView),
        )
        .first;
    final scroll = t.widget<SingleChildScrollView>(view).controller!;
    expect(scroll.offset, 0);
    await _press(t, LogicalKeyboardKey.arrowDown);
    expect(scroll.offset, greaterThan(40));
    final one = scroll.offset;
    await _press(t, LogicalKeyboardKey.channelDown);
    expect(scroll.offset, greaterThan(one + 200));
    for (var i = 0; i < 40; i++) {
      await _press(t, LogicalKeyboardKey.arrowDown);
    }
    expect(scroll.offset, scroll.position.maxScrollExtent);
    expect(t.getRect(view).bottom, lessThanOrEqualTo(540 - tvOverscan.bottom));

    scroll.jumpTo(0);
    await _press(t, LogicalKeyboardKey.arrowUp);
    // The back arrow, and from there on to the menu, as before.
    await _press(t, LogicalKeyboardKey.arrowRight);
    await _press(t, LogicalKeyboardKey.select);
    expect(find.text('Copy path'), findsOneWidget);
  }, variant: _android);

  testWidgets('left, right and the track keys go through the photos', (
    t,
  ) async {
    await _open(t, ['1.png', '2.png', '3.png']);
    expect(find.text('1 / 3'), findsOneWidget);
    await _press(t, LogicalKeyboardKey.arrowRight);
    expect(find.text('2 / 3'), findsOneWidget);
    await _press(t, LogicalKeyboardKey.mediaTrackNext);
    expect(find.text('3 / 3'), findsOneWidget);
    await _press(t, LogicalKeyboardKey.arrowRight);
    expect(find.text('3 / 3'), findsOneWidget);
    await _press(t, LogicalKeyboardKey.arrowLeft);
    expect(find.text('2 / 3'), findsOneWidget);
    // Down from the bar is the photo again.
    await _press(t, LogicalKeyboardKey.arrowUp);
    await _press(t, LogicalKeyboardKey.arrowDown);
    await _press(t, LogicalKeyboardKey.arrowLeft);
    expect(find.text('1 / 3'), findsOneWidget);
  }, variant: _android);

  testWidgets('what cannot be shown says so on a ground it can be read on', (
    t,
  ) async {
    await _open(t, ['Budget.xlsx'], light: true);
    final said = find.text('No preview available');
    final ground = t
        .widgetList<Container>(
          find.ancestor(of: said, matching: find.byType(Container)),
        )
        .map((w) => w.color)
        .nonNulls
        .first;
    final letters = t.widget<Text>(said).style!.color!;
    double lum(Color c) => c.computeLuminance() + .05;
    expect(lum(ground) / lum(letters), greaterThan(4.5));
  }, variant: _android);

  testWidgets('one press of a transport key is one press', (t) async {
    // Through the real dispatch: Flutter gives a key to the global handlers and
    // to the focus, whatever the first of them answers.
    final target = FakeTarget();
    var next = 0;
    final c = TvPlaybackController(target: target, onNext: () => next++);
    addTearDown(c.dispose);
    await t.pumpWidget(
      TvPlaybackKeys(
        controller: c,
        child: const Focus(autofocus: true, child: SizedBox.expand()),
      ),
    );
    await t.pump();
    for (final (key, playing) in [
      (LogicalKeyboardKey.mediaPlayPause, false),
      (LogicalKeyboardKey.mediaPlayPause, true),
      (LogicalKeyboardKey.mediaPause, false),
      (LogicalKeyboardKey.mediaPlay, true),
      (LogicalKeyboardKey.mediaStop, false),
    ]) {
      await t.sendKeyEvent(key);
      expect(target.playing, playing, reason: key.debugName);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.mediaTrackNext);
    expect(next, 1);
    await t.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
    expect(c.pendingTarget, const Duration(minutes: 5, seconds: 30));
    c.commitPending();
    await t.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
    expect(target.seeks, [const Duration(minutes: 5, seconds: 30)]);
    c.commitPending();
    expect(target.seeks, hasLength(2));
  });
}

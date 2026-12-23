/// "Reduce motion" on the device (DESIGN.md rule 5): the app's own animations
/// finish at once instead of playing.
library;

import 'dart:io';
import 'dart:math';

import 'package:airclone/src/ui/pane_split.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {required bool reduced}) => MaterialApp(
  theme: AppTheme.light(),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: Scaffold(body: child),
    ),
  ),
);

/// Scrolls from didUpdateWidget, as the tree does when its cursor moves.
class _Follower extends StatefulWidget {
  const _Follower(this.controller, this.offset);
  final ScrollController controller;
  final double offset;
  @override
  State<_Follower> createState() => _FollowerState();
}

class _FollowerState extends State<_Follower> {
  @override
  void didUpdateWidget(_Follower old) {
    super.didUpdateWidget(old);
    widget.controller.glideTo(
      context,
      widget.offset,
      duration: const Duration(milliseconds: 150),
    );
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: widget.controller,
    child: ListView.builder(
      controller: widget.controller,
      itemExtent: 50,
      itemBuilder: (_, i) => Text('$i'),
    ),
  );
}

void main() {
  const normal = Duration(milliseconds: 150);

  testWidgets('a duration is kept, or dropped to nothing', (tester) async {
    late BuildContext context;
    Widget probe() => Builder(
      builder: (c) {
        context = c;
        return const SizedBox();
      },
    );
    await tester.pumpWidget(_app(probe(), reduced: false));
    expect(motionDuration(context, normal), normal);
    await tester.pumpWidget(_app(probe(), reduced: true));
    expect(motionDuration(context, normal), Duration.zero);
  });

  testWidgets('scrolling arrives at once', (tester) async {
    final sc = ScrollController();
    addTearDown(sc.dispose);
    await tester.pumpWidget(_app(_Follower(sc, 0), reduced: true));
    await tester.pumpWidget(_app(_Follower(sc, 400), reduced: true));
    expect(sc.offset, 400);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling still glides otherwise', (tester) async {
    final sc = ScrollController();
    addTearDown(sc.dispose);
    await tester.pumpWidget(_app(_Follower(sc, 0), reduced: false));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_app(_Follower(sc, 400), reduced: false));
    await tester.pump(const Duration(milliseconds: 50));
    expect(sc.offset, lessThan(400));
    await tester.pumpAndSettle();
    expect(sc.offset, 400);
  });

  testWidgets('a pager turns at once', (tester) async {
    final pager = PageController();
    addTearDown(pager.dispose);
    late BuildContext context;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (c) {
            context = c;
            return PageView(
              controller: pager,
              children: const [Text('one'), Text('two')],
            );
          },
        ),
        reduced: true,
      ),
    );
    pager.glideToPage(context, 1, duration: normal);
    await tester.pump();
    expect(find.text('two'), findsOneWidget);
    expect(find.text('one'), findsNothing);
  });

  testWidgets('a cross-fade swaps at once', (tester) async {
    Widget fade(String text) => _app(
      Builder(
        builder: (c) => AnimatedSwitcher(
          duration: motionDuration(c, normal),
          child: Text(text, key: ValueKey(text)),
        ),
      ),
      reduced: true,
    );
    await tester.pumpWidget(fade('old'));
    await tester.pumpWidget(fade('new'));
    await tester.pump();
    expect(find.text('old'), findsNothing);
    expect(find.text('new'), findsOneWidget);
  });

  testWidgets('the pane divider follows the setting', (tester) async {
    Widget handle() => ResizeHandle(axis: Axis.horizontal, onDelta: (_) {});
    Duration shown() => tester
        .widget<AnimatedContainer>(find.byType(AnimatedContainer))
        .duration;
    await tester.pumpWidget(_app(handle(), reduced: false));
    expect(shown(), greaterThan(Duration.zero));
    await tester.pumpWidget(_app(handle(), reduced: true));
    expect(shown(), Duration.zero);
  });

  test('every animation in the app goes through the helper', () {
    final offenders = <String>[];
    final scroll = RegExp(r'\.animateTo(Page)?\(');
    final widget = RegExp(r'\bAnimated[A-Z]\w*\(');
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('motion.dart')) continue;
      final src = f.readAsStringSync();
      for (final m in scroll.allMatches(src)) {
        offenders.add('${f.path}: ${m[0]}');
      }
      for (final m in widget.allMatches(src)) {
        // AnimatedBuilder and AnimatedIcon take a running animation, not a
        // duration of their own.
        if (m[0] == 'AnimatedBuilder(' || m[0] == 'AnimatedIcon(') continue;
        final rest = src.substring(m.end);
        final at = rest.indexOf('duration:');
        // explorerHoverTime is motionDuration with the hover time filled in.
        if (at < 0 ||
            !RegExp(
              r'duration: (motionDuration|explorerHoverTime)\(',
            ).hasMatch(rest.substring(at, min(at + 40, rest.length)))) {
          offenders.add('${f.path}: ${m[0]}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}

/// [OverflowName]: the name of a remote is never cut. `whole_names_test.dart`
/// asks every layout whether it uses it.
library;

import 'package:airclone/src/ui/overflow_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/whole_names.dart';

/// It differs from the others of its kind only at the end.
final _long = kLongNames.first;

Widget _host(
  String name,
  double width, {
  double scale = 1,
  TextDirection direction = TextDirection.ltr,
  TextAlign align = TextAlign.start,
  double rowHeight = 0,
  Color color = Colors.black,
}) => MaterialApp(
  home: MediaQuery.withNoTextScaling(
    child: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: Directionality(
          textDirection: direction,
          child: Material(
            child: Center(
              child: SizedBox(
                width: width,
                child: Align(
                  heightFactor: 1,
                  child: OverflowName(
                    name,
                    style: TextStyle(fontSize: 13, color: color),
                    rowHeight: rowHeight,
                    align: align,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

RenderOverflowName _box(WidgetTester t) =>
    t.renderObject(find.byType(OverflowName));

void main() {
  setUpAll(loadNameFonts);

  testWidgets('a name that fits is a plain text of the same size', (t) async {
    await t.pumpWidget(_host('localdisk', 400, rowHeight: 0));
    expect(_box(t).lines, ['localdisk']);
    final size = _box(t).size;
    await t.pumpWidget(
      const MaterialApp(
        home: Material(
          child: Center(
            child: Text('localdisk', style: TextStyle(fontSize: 13)),
          ),
        ),
      ),
    );
    expect(t.getSize(find.text('localdisk')), size);
  });

  testWidgets('a name that just fits is not broken', (t) async {
    await t.pumpWidget(_host(_long, 1000));
    final width = _box(t).size.width;
    await t.pumpWidget(_host(_long, width));
    expect(_box(t).isBroken, isFalse);
    // Slightly smaller type first, and only then a second line.
    await t.pumpWidget(_host(_long, width - 2));
    expect(_box(t).isBroken, isFalse);
    expect(_box(t).inked.right, lessThanOrEqualTo(width - 1));
    await t.pumpWidget(_host(_long, width * .7));
    expect(_box(t).lines, hasLength(2));
  });

  testWidgets('whole at every width and text size, without a limit of lines', (
    t,
  ) async {
    for (final scale in [1.0, 1.3, 2.0]) {
      for (var width = 40.0; width < 420; width += 7) {
        await t.pumpWidget(_host(_long, width, scale: scale));
        expectWholeNames(t, names: [_long], where: '$width at $scale');
      }
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(_host(_long * 6, 90));
    expect(_box(t).lines.length, greaterThan(9));
    expect(_box(t).lines.join(), _long * 6);
  });

  testWidgets('the first line is full, and the others are smaller', (t) async {
    await t.pumpWidget(_host(_long, 120));
    final box = _box(t);
    final first = box.lines.first;
    final next = box.lines[1].characters.first;
    double wide(String s) {
      final p = TextPainter(
        text: TextSpan(
          text: s,
          style: DefaultTextStyle.of(
            t.element(find.byType(OverflowName)),
          ).style.copyWith(fontSize: 13),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final width = p.computeLineMetrics().single.width;
      p.dispose();
      return width;
    }

    expect(wide(first), lessThanOrEqualTo(120.01));
    expect(wide('$first$next'), greaterThan(120));
    expect(box.smallSize, inInclusiveRange(11, 12.99));
    expect(OverflowName.smallerSize(11), 11);
    expect(OverflowName.smallerSize(16), closeTo(13.6, .01));
  });

  testWidgets('names from right to left, emoji and joined characters', (
    t,
  ) async {
    const family = '\u{1f468}\u200d\u{1f469}\u200d\u{1f467}';
    const names = [
      '\u05d2\u05d9\u05d1\u05d5\u05d9 \u05e9\u05dc \u05d4\u05de\u05e9\u05e8\u05d3 \u05d4\u05e8\u05d0\u05e9\u05d9 c1',
      '\u0627\u0644\u0646\u0633\u062e\u0629\u0627\u0644\u0627\u062d\u062a\u064a\u0627\u0637\u064a\u0629\u0644\u0644\u0645\u0643\u062a\u0628 m1',
      '$family$family$family$family$family$family',
      'e\u0301e\u0301e\u0301e\u0301e\u0301e\u0301e\u0301e\u0301e\u0301e\u0301e\u0301e\u0301',
    ];
    for (final direction in TextDirection.values) {
      for (final name in names) {
        for (var width = 41.0; width < 200; width += 13) {
          await t.pumpWidget(_host(name, width, direction: direction));
          final lines = _box(t).lines;
          // The mark that keeps Arabic letters joined over a break is not text.
          String bare(String s) => s.replaceAll('\u200d', '');
          expect(bare(lines.join()), bare(name));
          if (!name.contains('\u200d')) continue;
          for (final line in lines) {
            expect(line.length % family.length, 0, reason: '$lines');
          }
        }
      }
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('one name for a screen reader', (t) async {
    final handle = t.ensureSemantics();
    for (final width in [100.0, 900.0]) {
      await t.pumpWidget(_host(_long, width));
      expect(find.bySemanticsLabel(_long), findsOneWidget);
    }
    handle.dispose();
  });

  testWidgets('no room at all is no error', (t) async {
    for (final width in [0.0, 1.0, 4.0]) {
      await t.pumpWidget(_host(_long, width));
      expect(t.takeException(), isNull);
      expect(_box(t).isBroken, isFalse);
    }
  });

  testWidgets('two lines are as high as one, in the middle of a row', (
    t,
  ) async {
    await t.pumpWidget(_host(_long, 2000));
    final width = _box(t).size.width;
    await t.pumpWidget(_host(_long, width * .7, rowHeight: 30));
    expect(_box(t).lines, hasLength(2));
    expect(_box(t).size.height, 30);
    final inked = _box(t).inked;
    expect(inked.top, closeTo(30 - inked.bottom, .01));
    // Broken where people would, and not in the middle of a word.
    expect(_box(t).lines.first, matches(RegExp(r'[-_ .]$')));
  });

  testWidgets('goes into an IntrinsicWidth and an IntrinsicHeight', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: Material(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: IntrinsicWidth(
                child: IntrinsicHeight(child: OverflowName(_long)),
              ),
            ),
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expectWholeNames(t, names: [_long]);
  });

  testWidgets('another color paints it again, in every line', (t) async {
    await t.pumpWidget(_host(_long, 100));
    await t.pumpWidget(_host(_long, 100, color: Colors.white));
    expect(_box(t).color, Colors.white);
    expect(_box(t).isBroken, isTrue);
  });

  testWidgets('the sizer says the height the widget gets', (t) async {
    var told = 0;
    final sizer = OverflowNameSizer(onFonts: () => told++);
    addTearDown(sizer.dispose);
    for (var width = 60.0; width < 300; width += 11) {
      for (final scale in [1.0, 2.0]) {
        await t.pumpWidget(_host(_long, width, rowHeight: 60, scale: scale));
        final extra = sizer.extra(
          t.element(find.byType(OverflowName)),
          _long,
          width,
          rowHeight: 60,
          style: const TextStyle(fontSize: 13, color: Colors.black),
        );
        sizer.sweep();
        expect(_box(t).size.height, 60 + extra);
      }
    }
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/system',
      const JSONMessageCodec().encodeMessage({'type': 'fontsChange'}),
      (_) {},
    );
    await t.pump();
    expect(told, 1);
  });
}

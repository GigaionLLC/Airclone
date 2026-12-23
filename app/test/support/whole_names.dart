/// The rule for every layout: the name of a remote is never cut. See "Names of
/// remotes" in DESIGN.md, and `whole_names_test.dart`, which asks every layout.
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/ui/overflow_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// They differ only in the end, which is what gets cut.
const kLongNames = [
  'S3-EXAMPLENAS1_archive-disk-c1',
  'S3-EXAMPLENAS1_archive-disk-m1',
  'S3-EXAMPLENAS1_archive-disk-o1',
];

final kLongRemotes = [
  for (final n in kLongNames) Remote(name: n, type: 's3', fs: '$n:'),
];

/// The font that comes with Flutter, for every family of the skins: the one of
/// flutter_test is about twice as wide as any real one.
Future<void> loadNameFonts() async {
  final fonts = File(
    Platform.resolvedExecutable,
  ).parent.parent.parent.uri.resolve('material_fonts/');
  final file = Directory.fromUri(fonts).listSync().whereType<File>().firstWhere(
    (f) => f.path.toLowerCase().endsWith('roboto-regular.ttf'),
  );
  final bytes = ByteData.sublistView(file.readAsBytesSync());
  for (final family in [
    'Segoe UI',
    'Segoe UI Variable Text',
    'SF Pro Text',
    'Inter',
    'Cantarell',
    'Roboto',
  ]) {
    await (FontLoader(family)..addFont(Future.value(bytes))).load();
  }
}

/// Where [name] is shown by an [OverflowName].
List<RenderOverflowName> shownNames(String name) => [
  for (final e in find.byType(OverflowName).evaluate())
    if ((e.widget as OverflowName).text == name)
      e.renderObject! as RenderOverflowName,
];

/// Every one of [names] is shown at least once, and whole wherever it is. A list
/// builds only what is in sight, so give it a high window.
void expectWholeNames(
  WidgetTester t, {
  List<String> names = kLongNames,
  String? where,
}) {
  final window = Offset.zero & t.view.physicalSize / t.view.devicePixelRatio;
  for (final name in names) {
    final shown = shownNames(name);
    expect(shown, isNotEmpty, reason: '$name is not shown, $where');
    for (final box in shown) {
      final why = '$name is cut, $where: ${box.lines}';
      expect(box.lines.join(), name, reason: why);
      expect(
        box.inked.right,
        lessThanOrEqualTo(box.size.width + 1),
        reason: why,
      );
      expect(
        box.inked.bottom,
        lessThanOrEqualTo(box.size.height + 1),
        reason: why,
      );
      final at = box.localToGlobal(Offset.zero) & box.size;
      expect(at.left, greaterThanOrEqualTo(window.left - 1), reason: why);
      expect(at.right, lessThanOrEqualTo(window.right + 1), reason: why);
      expect(box.smallSize, greaterThanOrEqualTo(11), reason: why);
    }
  }
  // Nothing else on screen shows a part of one of them.
  final starts = {for (final n in names) n.substring(0, 6)};
  for (final e in find.byType(RichText).evaluate()) {
    final said = (e.renderObject! as RenderParagraph).text.toPlainText();
    if (!starts.any(said.startsWith)) continue;
    var whole = false;
    e.visitAncestorElements((a) => !(whole = a.widget is OverflowName));
    expect(whole, isTrue, reason: '"$said" is not in an OverflowName, $where');
  }
}

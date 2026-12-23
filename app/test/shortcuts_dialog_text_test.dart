/// The list of keys (F1) at large text.
library;

import 'package:airclone/src/ui/shortcuts_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_command_rig.dart';

void main() {
  testWidgets('at text size 2 the words stay whole', (t) async {
    final r = await pumpCommands(
      t,
      size: const Size(1400, 900),
      textScale: 2,
    );
    final home = t.element(find.byType(Scaffold).first);
    showShortcutsDialog(home);
    await r.settle();
    expect(t.takeException(), isNull);
    // The test font is about twice as wide as a real one.
    for (final words in ['Next tab', 'Rename', 'Paste']) {
      final width = t.getSize(find.text(words).first).width;
      expect(width, greaterThan(150), reason: words);
    }
    await t.pumpWidget(const SizedBox());
  }, variant: shellPlatformForKeys);
}

final shellPlatformForKeys = TargetPlatformVariant.only(TargetPlatform.windows);

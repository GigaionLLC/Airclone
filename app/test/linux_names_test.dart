/// Every part of Linux Style that can be pressed has a name for a screen
/// reader, and nothing breaks with text at 200%.
library;

import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// What can be pressed, typed in or moved and says nothing.
List<String> _nameless(WidgetTester t) {
  final out = <String>[];
  void look(SemanticsNode n) {
    final d = n.getSemanticsData();
    final acts =
        d.hasAction(SemanticsAction.tap) ||
        d.hasAction(SemanticsAction.increase);
    if (acts &&
        !d.flagsCollection.isHidden &&
        '${d.label}${d.tooltip}${d.value}${d.hint}'.trim().isEmpty) {
      out.add(
        '${n.rect.shift(MatrixUtils.getAsTranslation(n.transform ?? Matrix4.identity()) ?? Offset.zero)} ${d.flagsCollection}',
      );
    }
    n.visitChildren((c) {
      look(c);
      return true;
    });
  }

  look(
    t.binding.rootPipelineOwner.semanticsOwner?.rootSemanticsNode ??
        t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return out;
}

void main() {
  for (final (size, scale) in const [
    (Size(1280, 800), .5),
    (Size(1000, 700), 1.0),
    (Size(683, 520), 1.0),
  ]) {
    testWidgets('$size, text $scale', (t) async {
      final handle = t.ensureSemantics();
      final shell = await pumpLinux(
        t,
        client: linuxFiles(),
        size: const Size(1280, 800),
        textScale: scale,
      );
      await shell.resize(size);
      final wrong = <String>[];
      void check(String state) {
        final broken = t.takeException();
        if (broken != null) wrong.add('$state: $broken');
        for (final n in _nameless(t)) {
          wrong.add('$state: $n');
        }
      }

      check('list');
      await shell.grid();
      check('grid');
      await shell.click('apple.txt');
      check('selected');
      await shell.press(_K.f2);
      check('rename');
      await shell.press(_K.escape);
      await shell.press(_K.f10);
      check('folder menu');
      await shell.press(_K.escape);
      await shell.click('apple.txt', buttons: kSecondaryButton);
      check('file menu');
      await shell.press(_K.escape);
      for (final (name, label) in const [
        ('main menu', 'Main menu'),
        ('view menu', 'View menu'),
      ]) {
        final at = find.bySemanticsLabel(label);
        if (at.evaluate().isEmpty) {
          wrong.add('no $name');
          continue;
        }
        await t.tap(at.first);
        await t.pumpAndSettle();
        check(name);
        await shell.press(_K.escape);
      }
      await shell.click('apple.txt');
      await shell.press(_K.enter, alt: true);
      check('properties');
      await shell.press(_K.escape);
      await shell.press(_K.keyS, ctrl: true);
      check('pattern');
      await shell.press(_K.escape);
      await shell.press(_K.keyF, ctrl: true);
      check('search');
      await shell.type(_K.keyA, 'a');
      check('searching');
      await shell.press(_K.escape);
      await shell.press(_K.keyT, ctrl: true);
      await shell.press(_K.keyT, ctrl: true);
      check('tabs');
      await shell.click('apple.txt');
      await shell.press(_K.delete);
      check('question');
      await shell.press(_K.escape);
      AppCommands.splitView.call(shell.scope());
      await t.pumpAndSettle();
      check('split');
      AppCommands.splitView.call(shell.scope());
      AppCommands.details.call(shell.scope());
      await t.pumpAndSettle();
      check('details');
      shell.pane(0).clear();
      await t.pumpAndSettle();
      check('all locations');
      handle.dispose();
      expect(wrong, isEmpty);
    }, variant: shellPlatform);
  }
}

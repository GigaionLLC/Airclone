/// The toolbar of the macOS Style layout: what leaves it when it gets narrow,
/// what its buttons say, and the search in it.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/title_bar.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/mac/mac_button.dart';
import 'package:airclone/src/ui/mac/mac_region.dart';
import 'package:airclone/src/ui/mac/mac_search_field.dart';
import 'package:airclone/src/ui/mac/mac_sidebar.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/mac/mac_toolbar.dart';
import 'package:airclone/src/ui/window_buttons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

/// Lists and searches only when told to.
class _Slow extends ShellClient {
  Completer<void>? gate;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/list') await gate?.future;
    return super.rpc(method, params);
  }
}

class _OwnBar extends TitleBar {
  @override
  TitleBarState build() => const TitleBarState(enabled: true);
  @override
  void hold(Object holder) {}
  @override
  void release(Object holder) {}
  @override
  void setRegions({required List<Rect> drag, required Rect maximize}) {}
}

void main() {
  Finder button(String label) => find.byWidgetPredicate(
    (w) => w is MacToolbarButton && w.label == label,
    description: 'button $label',
  );
  Finder inBar(Finder f) =>
      find.descendant(of: find.byType(MacToolbar), matching: f);

  test('what does not fit leaves from the end', () {
    final seen = <Set<MacToolbarPart>>[];
    for (var room = 1400.0; room >= 280; room -= 1) {
      final fit = macToolbarFit(room, title: 80, round: 36, searching: false);
      if (seen.isEmpty || seen.last.length != fit.parts.length) {
        seen.add(fit.parts);
      }
      expect(fit.search, inInclusiveRange(36, MacSizes.searchWidth));
    }
    expect(seen, [
      {...MacToolbarPart.values},
      {...MacToolbarPart.values}..remove(MacToolbarPart.share),
      {MacToolbarPart.views, MacToolbarPart.transfers},
      {MacToolbarPart.transfers},
      <MacToolbarPart>{},
    ]);
    // A search that is used gets room before the buttons do.
    final used = macToolbarFit(520, title: 80, round: 36, searching: true);
    expect(used.search, greaterThanOrEqualTo(180));
    expect(used.parts, isNot(contains(MacToolbarPart.share)));
  });

  testWidgets('Back, the title and the search stay at every width', (t) async {
    final shell = await pumpMac(t);
    for (final width in [1600.0, 1280.0, 960.0, 800.0, 700.0, 600.0]) {
      await shell.resize(Size(width, 600));
      expect(t.takeException(), isNull, reason: '$width');
      expect(inBar(button('Back')), findsOneWidget);
      expect(inBar(find.text('work')), findsOneWidget);
      expect(find.byType(MacSearchField), findsOneWidget);
      expect(inBar(button('More')), findsOneWidget);
      // What is not on it is in the menu.
      final views = inBar(button('Columns')).evaluate().isNotEmpty;
      final share = inBar(button('Share')).evaluate().isNotEmpty;
      final transfers = inBar(button('Transfers')).evaluate().isNotEmpty;
      await t.tap(inBar(button('More')));
      await t.pumpAndSettle();
      if (!views) expect(find.text('View'), findsOneWidget);
      if (!share) expect(find.textContaining('Share'), findsOneWidget);
      if (!transfers) expect(find.textContaining('ransfers'), findsWidgets);
      await shell.press(LogicalKeyboardKey.escape);
    }
  }, variant: shellPlatform);

  testWidgets('a button that cannot work is grey and says why', (t) async {
    final shell = await pumpMac(t);
    MacToolbarButton at(String label) =>
        t.widget<MacToolbarButton>(inBar(button(label)));
    expect(at('Forward').onPressed, isNull);
    expect(at('Forward').tooltip, 'There is nothing to go forward to');
    expect(at('Share').tooltip, 'Select one item to share');
    await shell.pane(0).goTo(kDrive, 'Photos');
    await t.pumpAndSettle();
    expect(at('Back').onPressed, isNotNull);
    expect(at('Back').tooltip, 'Back (Ctrl+[)');
  }, variant: shellPlatform);

  testWidgets('a right-click on Back lists the places', (t) async {
    final shell = await pumpMac(t);
    await shell.pane(0).goTo(kDrive, 'Photos');
    await shell.pane(0).goTo(kBox, '');
    await t.pumpAndSettle();
    await t.tap(inBar(button('Back')), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.text('box'), findsWidgets);
    // Two steps at once.
    await t.tap(find.text('work').last);
    await t.pumpAndSettle();
    expect((shell.state(0).remote, shell.state(0).path), (kDrive, ''));
    expect(shell.pane(0).canForward, isTrue);
  }, variant: shellPlatform);

  testWidgets('a listing that takes long can be stopped', (t) async {
    final client = _Slow();
    final shell = await pumpMac(t, client: client);
    client.gate = Completer();
    unawaited(shell.pane(0).goTo(kDrive, 'Photos'));
    await t.pump();
    expect(button('Stop'), findsNothing);
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(button('Stop'));
    await t.pump();
    expect(shell.state(0).isListing, isFalse);
    expect(button('Stop'), findsNothing);
    client.gate!.complete();
    await t.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('search: opens when narrow, Esc in two steps, closes empty', (
    t,
  ) async {
    final shell = await pumpMac(t, size: const Size(700, 600));
    await shell.resize(const Size(720, 600));
    MacSearchField field() => t.widget(find.byType(MacSearchField));
    double wide() => t.getSize(find.byType(MacSearchField)).width;
    final node = shell.container.read(paneFilterFocusProvider(0));
    // The title gives way before the search turns into a button.
    await shell.press(LogicalKeyboardKey.keyF, ctrl: true);
    expect(node.hasFocus, isTrue);
    expect(field().round, isFalse);
    expect(wide(), greaterThan(100));

    await t.enterText(find.byType(EditableText).first, 'alp');
    await t.pumpAndSettle();
    expect(shell.state(0).filter, 'alp');
    shell.pane(0).setSearchScope(SearchScope.subfolders);
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.escape);
    expect(shell.state(0).filter, '');
    expect(shell.state(0).search.inSubfolders, isFalse);
    expect(node.hasFocus, isTrue, reason: 'the folder came back first');
    await shell.press(LogicalKeyboardKey.escape);
    expect(node.hasFocus, isFalse);

    // Opened for the subfolders, and left without a word.
    AppCommands.searchSubfolders.call(shell.scope());
    await t.pumpAndSettle();
    expect(shell.state(0).search.inSubfolders, isTrue);
    macFocusFiles(t.element(find.byType(MacToolbar)) as dynamic);
    await t.pumpAndSettle();
    expect(shell.state(0).search.inSubfolders, isFalse);
  }, variant: shellPlatform);

  testWidgets('in our title bar the mouse decides what moves the window', (
    t,
  ) async {
    final shell = await pumpMac(
      t,
      overrides: [titleBarProvider.overrideWith(_OwnBar.new)],
    );
    Rect drag() {
      final key = shell.container.read(titleBarProvider.notifier).dragArea;
      final box = key.currentContext!.findRenderObject()! as RenderBox;
      return box.localToGlobal(Offset.zero) & box.size;
    }

    final side = t.getRect(find.byType(MacSidebar));
    expect(drag().left, greaterThan(side.right));
    expect(drag().height, greaterThan(40));
    // The buttons of the window have their room.
    expect(
      t.getRect(find.byType(MacSearchField)).right,
      lessThanOrEqualTo(1280 - WindowButtons.width),
    );
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(600, 400));
    await mouse.moveTo(const Offset(80, 20));
    await t.pumpAndSettle();
    expect(drag(), Rect.fromLTWH(0, 0, side.width, 52));
    await mouse.moveTo(Offset(side.right + 180, 20));
    await t.pumpAndSettle();
    expect(drag().left, greaterThan(side.right));
    // With the buttons of the window in it there is the least room.
    await mouse.moveTo(const Offset(400, 300));
    await shell.resize(const Size(600, 600));
    expect(inBar(button('Share')), findsNothing);
    expect(inBar(button('Columns')), findsNothing);
    expect(inBar(button('Transfers')), findsOneWidget);
    expect(inBar(button('More')), findsOneWidget);
    await shell.press(LogicalKeyboardKey.keyF, ctrl: true);
    expect(t.takeException(), isNull);
    await shell.press(LogicalKeyboardKey.escape);
    // Hiding the side bar must not leave the window without one.
    await shell.resize(const Size(1000, 600));
    await mouse.moveTo(const Offset(80, 20));
    await t.pumpAndSettle();
    AppCommands.navPane.call(shell.scope());
    await t.pumpAndSettle();
    // The title, which always has some empty room beside it.
    expect(drag().width, greaterThan(80));
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);
}

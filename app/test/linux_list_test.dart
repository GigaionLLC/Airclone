/// The list of Linux Style: its measures, columns, order and open folders.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/linux_options.dart';
import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:airclone/src/ui/linux/linux_list_header.dart';
import 'package:airclone/src/ui/linux/linux_list_row.dart';
import 'package:airclone/src/ui/linux/linux_message.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// Answers for a folder when it is told to, or says that it cannot.
class _Gate extends LinuxFilesClient {
  final gates = <String, Completer<void>>{};
  final broken = <String>{};

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/list') {
      final at = params!['remote'] as String;
      await gates[at]?.future;
      if (broken.contains(at)) throw Exception('the remote went away');
    }
    return super.rpc(method, params);
  }
}

void main() {
  Finder title(String text) => find.descendant(
    of: find.byType(LinuxListHeader),
    matching: find.text(text),
  );

  testWidgets('rows of 44 every 52, 24 from both sides', (t) async {
    final shell = await pumpLinux(t, client: linuxFiles());
    final area = t.getRect(find.byType(LinuxFileArea));
    final first = t.getRect(shell.item('apple.txt'));
    expect((first.top - area.top, first.height), (46, 44));
    expect((first.left - area.left, area.right - first.right), (24, 24));
    expect(t.getRect(shell.item('Beach')).top - first.top, 52);
    expect(
      t.getTopLeft(find.text('apple.txt')).dx - first.left,
      moreOrLessEquals(44),
    );
    expect(t.getCenter(title('Name')).dy - area.top, moreOrLessEquals(14));
    expect(area.right - t.getRect(title('Size')).left, moreOrLessEquals(296));
    expect(
      area.right - t.getRect(title('Modified')).left,
      moreOrLessEquals(212),
    );
    for (final (icon, row, every) in [(64, 76, 84), (32, 44, 52)]) {
      if (icon == 64) await shell.press(_K.equal, ctrl: true);
      if (icon == 32) await shell.press(_K.digit0, ctrl: true);
      final a = t.getRect(shell.item('apple.txt'));
      expect(
        (a.height, t.getRect(shell.item('Beach')).top - a.top),
        (row, every),
      );
    }
    await shell.press(_K.minus, ctrl: true);
    final a = t.getRect(shell.item('apple.txt'));
    expect((a.height, t.getRect(shell.item('Beach')).top - a.top), (24, 28));
  }, variant: shellPlatform);

  testWidgets('a title sorts, and turns the order round', (t) async {
    final shell = await pumpLinux(t, client: linuxFiles());
    expect(shell.names, [
      'apple.txt', 'Beach', 'coast.jpg', 'dune.txt', 'Trip', 'zebra.pdf',
      '.profile', //
    ]);
    await t.tap(title('Name'));
    await t.pumpAndSettle();
    expect(shell.names.first, 'zebra.pdf');
    expect(shell.names.last, '.profile');
    await t.tap(title('Size'));
    await t.pumpAndSettle();
    expect(shell.names.take(3), ['dune.txt', 'coast.jpg', 'apple.txt']);
    // Unknown stays last the other way round.
    await t.tap(title('Size'));
    await t.pumpAndSettle();
    expect(shell.names.take(3), ['apple.txt', 'coast.jpg', 'dune.txt']);
    // No menu on a title.
    await shell.clickAt(t.getCenter(title('Size')), buttons: 2);
    expect(find.text('New'), findsNothing);
  }, variant: shellPlatform);

  testWidgets('columns: chosen ones, and under the name where it is narrow', (
    t,
  ) async {
    final shell = await pumpLinux(t, client: linuxFiles());
    expect(title('Type'), findsNothing);
    await shell.options((o) => o.copyWith(columns: {...LinuxColumn.values}));
    expect(title('Type'), findsOneWidget);
    await shell.resize(const Size(720, 700));
    expect(title('Size'), findsNothing);
    expect(
      find.descendant(
        of: shell.item('coast.jpg'),
        matching: find.textContaining('2.0 KB, '),
      ),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  group('folders open in place', () {
    Future<Shell> open(WidgetTester t, [ShellClient? client]) async {
      final shell = await pumpLinux(t, client: client ?? linuxFiles());
      await shell.options((o) => o.copyWith(foldersOpen: true));
      return shell;
    }

    testWidgets('by the arrow, which selects nothing', (t) async {
      final shell = await open(t);
      await t.tapAt(
        t.getTopLeft(shell.item('Beach')) + const Offset(14, 20),
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      expect(shell.names.sublist(1, 5), [
        'Beach', 'Beach/apple.txt', 'Beach/Deep', 'Beach/sand.txt', //
      ]);
      expect(shell.selected, isEmpty);
      expect(shell.state(0).path, '');
      double at(String path) => t
          .getTopLeft(
            find
                .descendant(of: shell.item(path), matching: find.byType(Text))
                .first,
          )
          .dx;
      // The arrow takes 16, and every level 20.
      expect(at('apple.txt') - t.getTopLeft(shell.item('apple.txt')).dx, 60);
      expect(at('Beach/sand.txt') - at('apple.txt'), 20);
    }, variant: shellPlatform);

    testWidgets('by Right and Left, which then go in and out', (t) async {
      final shell = await open(t);
      await shell.click('Beach');
      await shell.press(_K.arrowRight);
      expect(shell.names, contains('Beach/sand.txt'));
      expect(shell.selected, {'Beach'});
      await shell.press(_K.arrowRight);
      expect(shell.selected, {'Beach/apple.txt'});
      await shell.press(_K.arrowLeft);
      expect(shell.selected, {'Beach'});
      await shell.press(_K.arrowLeft);
      expect(shell.names, isNot(contains('Beach/sand.txt')));
    }, variant: shellPlatform);

    testWidgets('a range over two folders deletes what is in it, there', (
      t,
    ) async {
      final shell = await open(t);
      await shell.pane(0).expandNode('Beach');
      await t.pumpAndSettle();
      await shell.click('Beach/sand.txt');
      await shell.click('coast.jpg', hold: _K.shiftLeft);
      expect(shell.selected, {'Beach/sand.txt', 'coast.jpg'});
      await shell.press(_K.delete);
      await shell.sayYes();
      expect(shell.deleted, [
        'deletefile Beach/sand.txt',
        'deletefile coast.jpg',
      ]);
    }, variant: shellPlatform);

    testWidgets('a note says that there is nothing, and is no row', (t) async {
      final shell = await open(t);
      await shell.pane(0).expandNode('Trip');
      await t.pumpAndSettle();
      expect(find.byType(LinuxNoteRow), findsOneWidget);
      await shell.click('Trip');
      await shell.press(_K.arrowDown);
      expect(shell.selected, {'zebra.pdf'});
      await shell.press(_K.arrowUp, shift: true);
      expect(shell.selected, {'zebra.pdf', 'Trip'});
      await t.tap(find.byType(LinuxNoteRow), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(shell.selected, isEmpty);
    }, variant: shellPlatform);
  });

  group('loading', () {
    testWidgets('the folder before stays, but nothing in it can be hit', (
      t,
    ) async {
      final client = _Gate()..folders = linuxFiles().folders;
      final shell = await pumpLinux(t, client: client);
      final beach = shell.at('Beach');
      client.gates['Beach'] = Completer();
      final going = shell.pane(0).navigateTo('Beach');
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(shell.names, contains('coast.jpg'));
      await t.tapAt(beach, kind: PointerDeviceKind.mouse);
      await t.pump();
      await t.sendKeyEvent(_K.delete);
      await t.pump();
      expect(shell.state(0).hasSelection, isFalse);
      expect(find.text('Delete'), findsNothing);
      await t.pump(LinuxFileArea.quiet);
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      client.gates['Beach']!.complete();
      await going;
      await t.pumpAndSettle();
      expect(shell.names.first, 'Beach/apple.txt');
      expect(shell.names, isNot(contains('coast.jpg')));
    }, variant: shellPlatform);

    testWidgets('a folder that fails says so, and a refresh that fails keeps '
        'the files', (t) async {
      final client = _Gate()..folders = linuxFiles().folders;
      final shell = await pumpLinux(t, client: client);
      client.broken.addAll(['', 'Beach']);
      await shell.click('coast.jpg');
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      expect(shell.names, contains('coast.jpg'));
      expect(shell.selected, {'coast.jpg'});
      expect(shell.state(0).isStale, isTrue);
      await shell.pane(0).navigateTo('Beach');
      await t.pumpAndSettle();
      expect(shell.names, isEmpty);
      expect(find.text('Cannot show Beach'), findsOneWidget);
      client.broken.clear();
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(shell.names, contains('Beach/sand.txt'));
      expect(find.byType(LinuxMessage), findsNothing);
    }, variant: shellPlatform);
  });

  testWidgets('100,000 files: only those on screen are built', (t) async {
    final shell = await pumpLinux(t, client: linuxManyFiles(100000));
    expect(find.byType(LinuxListRow).evaluate().length, lessThan(40));
    final clock = Stopwatch()..start();
    await shell.press(_K.end);
    await shell.press(_K.home);
    await shell.grid();
    await shell.press(_K.pageDown);
    // Ten times what it takes, for a machine with much to do.
    expect(clock.elapsed, lessThan(const Duration(seconds: 20)));
    expect(shell.selected, hasLength(1));
    expect(shell.state(0).viewMode, ViewMode.grid);
  }, variant: shellPlatform);

  testWidgets('back to a folder: where it was scrolled, and what was open', (
    t,
  ) async {
    final client = linuxManyFiles(200);
    client.folders![''] = [
      ...client.folders!['']!,
      linuxEntry('zoo', dir: true),
    ];
    client.folders!['zoo'] = [linuxEntry('zoo/x.txt')];
    final shell = await pumpLinux(t, client: client);
    await shell.press(_K.end);
    expect(shell.selected, {'zoo'});
    await shell.press(_K.enter);
    expect(shell.state(0).path, 'zoo');
    await shell.press(_K.arrowUp, alt: true);
    expect(shell.selected, {'zoo'});
    expect(shell.names, contains('zoo'));
  }, variant: shellPlatform);
}

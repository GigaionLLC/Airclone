/// Files that are selected in several folders at once: what is sent, what is
/// left, and what a selection takes along. A remote in memory does what it is
/// told, so the tests read what is left and not only what was asked.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/leftovers.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/commands/file_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// The real one writes to this computer.
class _NoNotes implements LeftoverStore {
  @override
  Future<void> begin(
    String id, {
    required LeftoverKind kind,
    required String fs,
    required String path,
    String? old,
    String? unpacked,
  }) async {}
  @override
  Future<void> end(String id) async {}
  @override
  Future<List<Leftover>> cutOff() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One remote: what is in each file, by path.
class _Disk extends LinuxFilesClient {
  _Disk(this.files, {this.dirs = const {}}) {
    features = const {'Move': true};
  }
  final Map<String, String> files;
  final Set<String> dirs;
  final _errors = <int, String>{};

  Map<String, dynamic>? _entry(String path) {
    if (files[path] case final text?) {
      return linuxEntry(path, size: text.length);
    }
    return dirs.contains(path) || files.keys.any((f) => f.startsWith('$path/'))
        ? linuxEntry(path, dir: true)
        : null;
  }

  List<Map<String, dynamic>> _list(String folder) {
    final at = folder.isEmpty ? '' : '$folder/';
    final names = {
      for (final p in [...files.keys, ...dirs])
        if (p.startsWith(at) && p != folder)
          p.substring(at.length).split('/').first,
    };
    return [for (final n in names.toList()..sort()) _entry('$at$n')!];
  }

  String? _send(String from, String to, Map config, {required bool move}) {
    final text = files[from];
    if (text == null) return 'object not found';
    if (files.containsKey(to)) {
      if (config['IgnoreExisting'] == true) return null;
      if (config['Suffix'] case final String s) files['$to$s'] = files[to]!;
    }
    files[to] = text;
    if (move) files.remove(from);
    return null;
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    final config = p['_config'] as Map? ?? const {};
    String path(String fs, String remote) {
      final base = fs.substring(fs.lastIndexOf(':') + 1);
      final all = [base, remote].where((s) => s.isNotEmpty).join('/');
      return all.endsWith('/') ? all.substring(0, all.length - 1) : all;
    }

    switch (method) {
      case 'operations/list':
        calls.add((method, p));
        return {'list': _list('${p['remote']}')};
      case 'operations/stat':
        calls.add((method, p));
        return {'item': _entry('${p['remote']}')};
      case 'operations/deletefile':
        files.remove(p['remote']);
      case 'job/status':
        final error = _errors[p['jobid']];
        return {
          'finished': true,
          'success': error == null,
          'error': error ?? '',
        };
    }
    final answer = await super.rpc(method, params);
    final move = method.endsWith('move') || method.endsWith('movefile');
    String? error;
    if (method == 'operations/copyfile' || method == 'operations/movefile') {
      error = _send(
        path('${p['srcFs']}', '${p['srcRemote']}'),
        path('${p['dstFs']}', '${p['dstRemote']}'),
        config,
        move: move,
      );
    } else if (method == 'sync/copy' || method == 'sync/move') {
      final from = path('${p['srcFs']}', '');
      final to = path('${p['dstFs']}', '');
      for (final f in files.keys.toList()) {
        if (f.startsWith('$from/')) {
          _send(f, '$to${f.substring(from.length)}', config, move: move);
        }
      }
    }
    if (error != null && answer['jobid'] is int) {
      _errors[answer['jobid'] as int] = error;
    }
    return answer;
  }

  /// Every transfer, as `from > to`.
  List<String> get transfers => [
    for (final (m, p) in calls)
      if (m.startsWith('sync/') ||
          m == 'operations/copyfile' ||
          m == 'operations/movefile')
        '${p['srcFs']}${p['srcRemote'] ?? ''} > '
            '${p['dstFs']}${p['dstRemote'] ?? ''}',
  ];
}

void main() {
  Future<Shell> pump(WidgetTester t, _Disk disk, List<String> open) async {
    final shell = await pumpLinux(
      t,
      client: disk,
      overrides: [leftoverStoreProvider.overrideWithValue(_NoNotes())],
    );
    await shell.options((o) => o.copyWith(foldersOpen: true));
    for (final folder in open) {
      await shell.pane(0).expandNode(folder);
    }
    await t.pumpAndSettle();
    return shell;
  }

  /// While a transfer waits something turns, so nothing settles.
  Future<void> some(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Until every transfer has ended.
  Future<void> finish(WidgetTester t, Shell shell) async {
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    await t.pumpAndSettle();
    expect(
      [
        for (final j in shell.container.read(jobsControllerProvider))
          if (j.status == JobStatus.queued || j.status == JobStatus.running)
            j.source,
      ],
      isEmpty,
      reason: 'the rig: all transfers have ended',
    );
  }

  Future<void> cutBothInto(
    WidgetTester t,
    Shell shell,
    String a,
    String b,
  ) async {
    await shell.click(a);
    await shell.click(b, hold: _K.controlLeft);
    expect(shell.selected, {a, b});
    await shell.press(_K.keyX, ctrl: true);
    await shell.pane(0).navigateTo('D');
    await t.pumpAndSettle();
    await shell.press(_K.keyV, ctrl: true);
  }

  Finder button(String text) => find.widgetWithText(TextButton, text);

  testWidgets('cut from two folders, and D has the name: Replace keeps '
      'both files that were cut', (t) async {
    final disk = _Disk({
      'D/report.txt': 'old',
      'a/report.txt': 'from a',
      'b/report.txt': 'from b!',
    });
    final shell = await pump(t, disk, ['a', 'b']);
    await cutBothInto(t, shell, 'a/report.txt', 'b/report.txt');
    var asked = 0;
    while (button('Replace').evaluate().isNotEmpty) {
      asked++;
      await t.tap(button('Replace'));
      await some(t);
    }
    expect(asked, 1);
    await finish(t, shell);
    expect(disk.files.values, containsAll(['from a', 'from b!']));
  }, variant: shellPlatform);

  testWidgets('cut from two folders, D is empty: Replace keeps both files '
      'that were cut', (t) async {
    final disk = _Disk(
      {'a/report.txt': 'from a', 'b/report.txt': 'from b!'},
      dirs: {'D'},
    );
    final shell = await pump(t, disk, ['a', 'b']);
    await cutBothInto(t, shell, 'a/report.txt', 'b/report.txt');
    var asked = 0;
    while (button('Replace').evaluate().isNotEmpty) {
      asked++;
      await t.tap(button('Replace'));
      await some(t);
    }
    expect(asked, 0);
    await finish(t, shell);
    expect(disk.files.values, containsAll(['from a', 'from b!']));
  }, variant: shellPlatform);

  testWidgets('Cancel in the question moves nothing', (t) async {
    final disk = _Disk({
      'D/x.txt': 'old',
      'a/x.txt': 'x of a',
      'b/y.txt': 'y of b',
    });
    final shell = await pump(t, disk, ['a', 'b']);
    await cutBothInto(t, shell, 'a/x.txt', 'b/y.txt');
    expect(button('Cancel'), findsOneWidget);
    await t.tap(button('Cancel'));
    await t.pumpAndSettle();
    await finish(t, shell);
    expect(disk.transfers, isEmpty);
  }, variant: shellPlatform);

  for (final move in [false, true]) {
    testWidgets('${move ? 'Move' : 'Copy'} to: what is in a selected open '
        'folder goes along with it only', (t) async {
      final disk = _Disk({'A/x.txt': 'x', 'A/y.txt': 'yy'}, dirs: {'D'});
      final shell = await pump(t, disk, ['A']);
      await shell.click('A');
      await shell.click('A/y.txt', hold: _K.shiftLeft);
      expect(shell.selected, {'A', 'A/x.txt', 'A/y.txt'});
      // What "Choose a folder..." runs once the folder is chosen.
      final s = shell.scope();
      unawaited(
        sendGroupsTo(
          s.context,
          s.ref,
          0,
          srcRemote: kDrive,
          groups: s.groups,
          destRemote: kDrive,
          destPath: 'D',
          move: move,
        ),
      );
      await t.pumpAndSettle();
      await finish(t, shell);
      expect(
        outermostGroups(s.groups),
        hasLength(1),
        reason: 'as a cut has it',
      );
      expect(disk.transfers, ['work:A/ > work:D/A/']);
    }, variant: shellPlatform);
  }

  group('what a selection takes with it', () {
    final files = {
      '2023/invoice1.pdf': 'a',
      '2024/invoice2.pdf': 'b',
      '2024/other.pdf': 'c',
      'top.txt': 'd',
    };
    Future<Shell> open(WidgetTester t) =>
        pump(t, _Disk({...files}), ['2023', '2024']);

    testWidgets('all of what a search found is not the folders around it', (
      t,
    ) async {
      final shell = await open(t);
      final pane = shell.pane(0)..setFilter('invoice');
      await t.pumpAndSettle();
      const found = {'2023/invoice1.pdf', '2024/invoice2.pdf'};
      pane.selectAll();
      expect(shell.state(0).tree.selected, found);
      // A range, as with Shift or a box.
      pane
        ..clearSelection()
        ..setTreeSelection({'2023/invoice1.pdf', '2024', '2024/invoice2.pdf'});
      expect(shell.state(0).tree.selected, found);
      // One row at a time, as with Shift and an arrow.
      pane
        ..selectTreeOnly('2023/invoice1.pdf')
        ..setTreeSelection({'2023/invoice1.pdf', '2024'})
        ..setTreeSelection({'2023/invoice1.pdf', '2024', '2024/invoice2.pdf'});
      expect(shell.state(0).tree.selected, found);
      // Picked by itself it is meant.
      pane.setTreeSelection({'2023/invoice1.pdf', '2024'}, toggled: '2024');
      expect(shell.state(0).tree.selected, {'2023/invoice1.pdf', '2024'});
      await t.pumpAndSettle();
    }, variant: shellPlatform);

    testWidgets('a folder that was selected whole is not, once a search hides '
        'a part of it', (t) async {
      final shell = await open(t);
      final pane = shell.pane(0)..selectAll();
      expect(shell.state(0).tree.selected, contains('2024'));
      pane.setFilter('invoice');
      expect(shell.state(0).tree.selected, {
        '2023/invoice1.pdf',
        '2024/invoice2.pdf',
      });
      await t.pumpAndSettle();
    }, variant: shellPlatform);

    testWidgets(
      'what is taken out stays out, and so does the folder it is in',
      (t) async {
        final shell = await open(t);
        final pane = shell.pane(0)
          ..selectAll()
          ..toggleTreeSelect('2024/other.pdf');
        const rest = {
          '2023',
          '2023/invoice1.pdf',
          '2024/invoice2.pdf',
          'top.txt',
        };
        expect(shell.state(0).tree.selected, rest);
        pane
          ..selectTreeOnly('2024/other.pdf')
          ..invertSelection();
        expect(shell.state(0).tree.selected, rest);
        // And of a folder that is kept, what is in it.
        pane
          ..selectTreeOnly('2024')
          ..invertSelection();
        expect(shell.state(0).tree.selected, {
          '2023',
          '2023/invoice1.pdf',
          'top.txt',
        });
        // Going down to a folder alone is no taking out.
        pane
          ..setTreeSelection({'2024', '2024/other.pdf'})
          ..setTreeSelection({'2024'});
        expect(shell.state(0).tree.selected, {'2024'});
        await t.pumpAndSettle();
      },
      variant: shellPlatform,
    );
  });
}

/// A paste from several folders: of what comes along nothing is replaced. A remote
/// in memory does what it is told, so the tests read what is left.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/leftovers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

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

/// What is in each file, by path. With [folds] `A.txt` and `a.txt` are one file.
class _Disk extends LinuxFilesClient {
  _Disk(this.files, {this.folds = false}) {
    features = {'Move': true, 'CaseInsensitive': folds};
  }
  final Map<String, String> files;
  final bool folds;
  final _errors = <int, String>{};

  /// [path] as the disk has it.
  String _real(String path) => !folds || files.containsKey(path)
      ? path
      : files.keys.firstWhere(
          (f) => f.toLowerCase() == path.toLowerCase(),
          orElse: () => path,
        );

  Map<String, dynamic>? _entry(String asked) {
    final path = _real(asked);
    if (files[path] case final text?) {
      return linuxEntry(path, size: text.length);
    }
    return files.keys.any((f) => f.startsWith('$path/'))
        ? linuxEntry(path, dir: true)
        : null;
  }

  List<Map<String, dynamic>> _list(String folder) {
    final at = folder.isEmpty ? '' : '$folder/';
    final names = {
      for (final p in files.keys)
        if (p.startsWith(at)) p.substring(at.length).split('/').first,
    };
    return [for (final n in names.toList()..sort()) _entry('$at$n')!];
  }

  String? _send(String from, String to, Map config, {required bool move}) {
    final text = files[_real(from)];
    if (text == null) return 'object not found';
    final old = _real(to);
    if (files.containsKey(old)) {
      if (config['IgnoreExisting'] == true) return null;
      final was = files.remove(old)!;
      if (config['Suffix'] case final String s) files['$old$s'] = was;
    }
    files[to] = text;
    if (move) files.remove(_real(from));
    return null;
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    switch (method) {
      case 'operations/list':
        calls.add((method, p));
        return {'list': _list('${p['remote']}')};
      case 'operations/stat':
        calls.add((method, p));
        return {'item': _entry('${p['remote']}')};
      case 'operations/deletefile':
        files.remove(_real('${p['remote']}'));
      case 'job/status':
        final error = _errors[p['jobid']];
        return {
          'finished': true,
          'success': error == null,
          'error': error ?? '',
        };
    }
    final answer = await super.rpc(method, params);
    if (method == 'operations/copyfile' || method == 'operations/movefile') {
      final error = _send(
        '${p['srcRemote']}',
        '${p['dstRemote']}',
        p['_config'] as Map? ?? const {},
        move: method.endsWith('movefile'),
      );
      if (error != null && answer['jobid'] is int) {
        _errors[answer['jobid'] as int] = error;
      }
    }
    return answer;
  }

  List<String> get transfers => [
    for (final (m, p) in calls)
      if (m == 'operations/copyfile' || m == 'operations/movefile')
        '${p['srcRemote']} > ${p['dstRemote']}',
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

  Finder button(String text) => find.widgetWithText(TextButton, text);

  /// Says Replace to every question. Returns what each was about.
  Future<int> replaceAll(WidgetTester t) async {
    var asked = 0;
    while (button('Replace').evaluate().isNotEmpty) {
      asked++;
      await t.tap(button('Replace'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    return asked;
  }

  Future<void> finish(WidgetTester t, Shell shell) async {
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    await t.pumpAndSettle();
    expect(
      [
        for (final j in shell.container.read(jobsControllerProvider))
          if (j.status != JobStatus.success) '${j.source}: ${j.error}',
      ],
      isEmpty,
      reason: 'the rig: all transfers have worked',
    );
  }

  for (final (name, move) in [
    ('A.txt', true),
    ('A.txt', false),
    ('a.txt', true),
  ]) {
    testWidgets('${move ? 'cut' : 'copied'} $name and a.txt, the disk ignores '
        'case and has a.txt: both are there afterwards', (t) async {
      final disk = _Disk({
        'D/a.txt': 'old',
        'x/$name': 'from x',
        'y/a.txt': 'from y!',
      }, folds: true);
      final shell = await pump(t, disk, ['x', 'y']);
      await shell.click('x/$name');
      await shell.click('y/a.txt', hold: _K.controlLeft);
      expect(shell.selected, {'x/$name', 'y/a.txt'});
      await shell.press(move ? _K.keyX : _K.keyC, ctrl: true);
      await shell.pane(0).navigateTo('D');
      await t.pumpAndSettle();
      await shell.press(_K.keyV, ctrl: true);
      final asked = await replaceAll(t);
      await finish(t, shell);
      final inD = {
        for (final f in disk.files.entries)
          if (f.key.startsWith('D/')) f.key: f.value,
      };
      expect(
        inD.values,
        unorderedEquals(['from x', 'from y!']),
        reason:
            'asked $asked times, sent ${disk.transfers}, left ${disk.files}',
      );
    }, variant: shellPlatform);
  }

  for (final (limit, move) in [(1, false), (0, false), (1, true)]) {
    testWidgets('${move ? 'cut' : 'copied'} sub/a.txt and a.txt, pasted beside '
        'the second, $limit at a time: what was in a.txt is still there', (
      t,
    ) async {
      final disk = _Disk({'a.txt': 'original', 'sub/a.txt': 'from sub'});
      final shell = await pump(t, disk, ['sub']);
      await shell.container
          .read(transferConcurrencyProvider.notifier)
          .set(limit);
      await shell.click('sub/a.txt');
      await shell.click('a.txt', hold: _K.controlLeft);
      expect(shell.selected, {'sub/a.txt', 'a.txt'});
      await shell.press(move ? _K.keyX : _K.keyC, ctrl: true);
      await shell.press(_K.keyV, ctrl: true);
      final asked = await replaceAll(t);
      await finish(t, shell);
      expect(asked, 0, reason: 'nothing here may be replaced');
      expect(
        disk.files,
        move
            ? {'a.txt': 'original', 'a (2).txt': 'from sub'}
            : allOf(
                containsPair('a.txt', 'original'),
                containsPair('sub/a.txt', 'from sub'),
                predicate<Map<String, String>>((files) {
                  final made = [
                    for (final f in files.entries)
                      if (f.key.startsWith('a (')) f.value,
                  ]..sort();
                  return made.join(', ') == 'from sub, original';
                }, 'a copy of each'),
              ),
        reason: 'sent ${disk.transfers}, left ${disk.files}',
      );
    }, variant: shellPlatform);
  }
}

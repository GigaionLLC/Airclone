/// A folder that macOS keeps closed looks empty to rclone. That it is told from
/// one that is empty: in the listings, in the Web UI's server, and for downloads.
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/closed_folder.dart';
import 'package:airclone/src/state/download_settings.dart';
import 'package:airclone/src/state/mac_bookmarks.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _work = Remote(
  name: 'Work',
  type: 'local',
  fs: '/Users/me/Work/',
  isLocal: true,
);
const _cloud = Remote(name: 'work', type: 'drive', fs: 'work:');
const _file = RcloneFile(name: 'a.txt', path: 'a.txt', isDir: false, size: 1);

void main() {
  group('a listing', () {
    late List<String> probed;
    String? refusal;
    final closed = ClosedFolderCheck(
      on: true,
      probe: (folder) async {
        probed.add(folder);
        return refusal;
      },
    );
    setUp(() {
      probed = [];
      refusal = 'open x: operation not permitted';
    });

    test('that is empty because macOS refuses the folder', () async {
      await expectLater(
        closed.listing(_work, '2026/May', Future.value(const [])),
        throwsA(
          isA<ClosedFolder>().having((e) => '$e', 'text', contains('not perm')),
        ),
      );
      expect(probed, ['/Users/me/Work/2026/May']);
    });

    test('that says "not found" because even asking is refused', () async {
      Future<List<RcloneFile>> missing() =>
          Future.error(RcloneException('x', 'directory not found'));
      await expectLater(
        closed.listing(_work, '', missing()),
        throwsA(isA<ClosedFolder>()),
      );
      refusal = null;
      await expectLater(
        closed.listing(_work, '', missing()),
        throwsA(isA<RcloneException>()),
      );
    });

    test('that is really empty, or has files', () async {
      expect(
        await closed.listing(_work, '', Future.value(const [_file])),
        const [_file],
      );
      expect(probed, isEmpty, reason: 'files are proof enough');
      refusal = null;
      expect(await closed.listing(_work, '', Future.value(const [])), isEmpty);
    });

    test('of a remote, and in every other version, is left alone', () {
      final empty = Future.value(const <RcloneFile>[]);
      expect(closed.listing(_cloud, '', empty), same(empty));
      final off = ClosedFolderCheck(on: false, probe: closed.probe);
      expect(off.listing(_work, '', empty), same(empty));
      expect(probed, isEmpty);
    });
  });

  test('what the system says about a folder', () async {
    FileSystemException says(int errno) =>
        FileSystemException('x', '/p', OSError('no', errno));
    expect(looksNotPermitted(refusalOf('/p', says(1))!), isTrue);
    expect(refusalOf('/p', says(13)), 'open /p: permission denied');
    expect(looksNotPermitted(refusalOf('/p', says(13))!), isFalse);
    expect(refusalOf('/p', says(2)), isNull);

    final dir = Directory.systemTemp.createTempSync('acl_closed');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(await probeFolder(dir.path), isNull);
    expect(await probeFolder('${dir.path}/none'), isNull);
    // As rclone sees it: no rights to a folder of one's own.
    final shut = Directory('${dir.path}/shut')..createSync();
    if (Platform.isWindows) return;
    Process.runSync('chmod', ['000', shut.path]);
    addTearDown(() => Process.runSync('chmod', ['700', shut.path]));
    final root = '${Process.runSync('id', ['-u']).stdout}'.trim() == '0';
    if (!root) {
      expect(await probeFolder(shut.path), endsWith('permission denied'));
    }
  });

  test('which listings are of this computer', () {
    expect(localPathOf('/Users/me/'), '/Users/me/');
    expect(localPathOf(_work.listFs), '/Users/me/Work/');
    expect(localPathOf('work:'), isNull);
    expect(localPathOf('sftp:/Users'), isNull);
  });

  testWidgets('the download folder is opened again after a restart', (t) async {
    const channel = MethodChannel('airclone/native');
    final asked = <String>[];
    var works = true;
    debugBookmarksRequired = true;
    addTearDown(() => debugBookmarksRequired = null);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      asked.add(call.method);
      return switch (call.method) {
        'grantFolder' => {'path': '/Users/me/New', 'bookmark': 'new'},
        'resolveBookmark' => {'path': '/Users/me/Down', 'isStale': false},
        'startAccess' => works,
        _ => null,
      };
    });
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    /// A run of the app that already has [stored], and two downloads in it.
    Future<List<String?>> run(Map<String, Object> stored) async {
      SharedPreferences.setMockInitialValues(stored);
      asked.clear();
      late WidgetRef ref;
      await t.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          child: Consumer(
            builder: (_, r, _) {
              r.watch(downloadDirProvider);
              r.watch(downloadAlwaysPromptProvider);
              ref = r;
              return const SizedBox();
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      return [await resolveDownloadDir(ref), await resolveDownloadDir(ref)];
    }

    const kept = {
      'download_dir': '/Users/me/Down',
      'download_dir_bookmark': 'old',
    };
    expect(await run(kept), ['/Users/me/Down', '/Users/me/Down']);
    expect(asked, ['resolveBookmark', 'startAccess'], reason: 'once a run');

    // Kept by a version that stored only the path.
    works = true;
    await run(const {'download_dir': '/Users/me/Down'});
    expect(asked.first, 'grantFolder');
    final p = await SharedPreferences.getInstance();
    expect(p.getString('download_dir_bookmark'), 'new');

    // macOS does not open it any more: the user is asked.
    works = false;
    await run(kept);
    expect(asked.take(3), ['resolveBookmark', 'startAccess', 'grantFolder']);
  });
}

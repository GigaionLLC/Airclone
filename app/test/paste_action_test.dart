import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/paste_action.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

/// Returns a canned recursive-free listing for the destination folder and
/// records any transfer RPCs (so we can assert none run on cancel).
///
/// Set [listThrows] to simulate a destination we cannot read — an offline
/// backend, an expired token, a folder we lack permission on.
class _FakeClient implements RcloneClient {
  _FakeClient({this.listThrows = false, this.listAnswersNothing = false});

  final bool listThrows;

  /// A 200 with no `list` key in it — what an engine can answer instead of
  /// throwing, and what must NOT read as "the folder is empty" here.
  final bool listAnswersNothing;
  final transfers = <String>[];

  Map<String, dynamic>? target = {
    'Name': 'dup.txt',
    'Path': 'sub/dup.txt',
    'IsDir': false,
    'Size': 1,
    'ModTime': '2026-01-01T00:00:00Z',
    'ID': 'previous',
  };

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/stat') {
      return {'item': params?['remote'] == 'sub/dup.txt' ? target : null};
    }
    if (method == 'operations/list') {
      if (listThrows) throw StateError('destination unreadable');
      if (listAnswersNothing) return const {};
      return {
        'list': [?target],
      };
    }
    if (method == 'operations/copyfile' || method == 'operations/movefile') {
      transfers.add((params?['dstRemote'] ?? '').toString());
    }
    return {'jobid': 1};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

const _remote = Remote(name: 'gdrive', type: 'drive', fs: 'gdrive:');

void main() {
  for (final changed in ['changed', 'vanished', 'exchanged', 'same']) {
    testWidgets('Replace checks whether the approved file $changed', (t) async {
      final client = _FakeClient();
      final container = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        ],
      );
      addTearDown(container.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Consumer(
              builder: (ctx, ref, _) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => transferNamesIntoFolder(
                    ctx,
                    ref,
                    srcRemote: _remote,
                    srcParentPath: 'from',
                    names: const ['dup.txt'],
                    destRemote: _remote,
                    destPath: 'sub',
                    type: JobType.copy,
                  ),
                  child: const Text('copy'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('copy'));
      await t.pumpAndSettle();
      expect(find.text('Replace'), findsOneWidget);
      switch (changed) {
        case 'changed':
          client.target!['ModTime'] = '2026-01-02T00:00:00Z';
        case 'vanished':
          client.target = null;
        case 'exchanged':
          client.target!['ID'] = 'another';
      }
      await t.tap(find.text('Replace'));
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 500));
      if (changed == 'same') {
        expect(client.transfers, ['sub/dup.txt']);
      } else {
        expect(client.transfers, isEmpty);
        expect(
          container.read(jobsControllerProvider).last.error,
          contains('The destination changed'),
        );
      }
      await t.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });
  }

  testWidgets('pasting into a subfolder lists it, detects the collision, and '
      'prompts', (tester) async {
    final client = _FakeClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (ctx, ref, _) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    // Stage a file named dup.txt on the clipboard.
                    ref.read(clipboardControllerProvider.notifier).copy(
                      _remote,
                      '',
                      const [
                        RcloneFile(
                          name: 'dup.txt',
                          path: 'dup.txt',
                          isDir: false,
                          size: 1,
                        ),
                      ],
                    );
                    // Paste into a subfolder whose listing isn't held locally →
                    // the helper must list it (knownNames: null) to find dup.txt.
                    pasteClipboardIntoFolder(
                      ctx,
                      ref,
                      destRemote: _remote,
                      destPath: 'sub',
                      refreshPaneIndex: 0,
                      knownNames: null,
                    );
                  },
                  child: const Text('paste'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('paste'));
    await tester.pumpAndSettle();

    // The conflict prompt appeared because the pre-list surfaced the collision.
    expect(find.text('It already exists in the destination'), findsOneWidget);

    // Cancelling must run no transfer.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(client.transfers, isEmpty);
  });

  testWidgets('drag-drop core prompts on a collision (known listing, no '
      're-list)', (tester) async {
    final client = _FakeClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (ctx, ref, _) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  // Simulates dropping "dup.txt" onto a folder that already
                  // holds it — knownNames supplied, so no operations/list.
                  onPressed: () => transferNamesIntoFolder(
                    ctx,
                    ref,
                    srcRemote: _remote,
                    srcParentPath: 'from',
                    names: const ['dup.txt'],
                    destRemote: _remote,
                    destPath: 'sub',
                    type: JobType.copy,
                    refreshPaneIndex: null,
                    knownNames: const {'dup.txt'},
                  ),
                  child: const Text('drop'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('drop'));
    await tester.pumpAndSettle();
    expect(find.text('It already exists in the destination'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(client.transfers, isEmpty);
  });

  testWidgets('a skip-everything CUT keeps the clipboard (nothing moved)', (
    tester,
  ) async {
    final client = _FakeClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (ctx, ref, _) {
              final n = ref.watch(clipboardControllerProvider).files.length;
              return Scaffold(
                body: Column(
                  children: [
                    Text('clip:$n'),
                    ElevatedButton(
                      onPressed: () async {
                        ref
                            .read(clipboardControllerProvider.notifier)
                            .cut(_remote, '', const [
                              RcloneFile(
                                name: 'dup.txt',
                                path: 'dup.txt',
                                isDir: false,
                                size: 1,
                              ),
                            ]);
                        await pasteClipboardIntoFolder(
                          ctx,
                          ref,
                          destRemote: _remote,
                          destPath: 'sub',
                          refreshPaneIndex: 0,
                          knownNames: const {'dup.txt'},
                        );
                      },
                      child: const Text('cutpaste'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('cutpaste'));
    await tester.pumpAndSettle();
    expect(find.text('It already exists in the destination'), findsOneWidget);

    await tester.tap(find.text('Skip these'));
    await tester.pumpAndSettle();
    // Nothing moved → the cut selection must survive (not be cleared).
    expect(find.text('clip:1'), findsOneWidget);
    expect(client.transfers, isEmpty);
  });

  testWidgets('an unreadable destination FAILS CLOSED — no silent overwrite', (
    tester,
  ) async {
    // The destination listing throws, so we cannot know what is in there. This
    // used to collapse to an empty name set, which reads as "no collisions"
    // and dispatched a plain overwrite: the one path here that could destroy a
    // file without asking. Nothing may be transferred, and the user must be
    // told why.
    final client = _FakeClient(listThrows: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (ctx, ref, _) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => transferNamesIntoFolder(
                    ctx,
                    ref,
                    srcRemote: _remote,
                    srcParentPath: 'from',
                    names: const ['dup.txt'],
                    destRemote: _remote,
                    destPath: 'sub',
                    type: JobType.copy,
                    // No knownNames → the probe runs, and it throws.
                    knownNames: null,
                  ),
                  child: const Text('drop'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('drop'));
    await tester.pumpAndSettle();

    expect(client.transfers, isEmpty);
    expect(
      find.textContaining("Couldn't check the destination"),
      findsOneWidget,
    );
  });

  testWidgets('a listing-less answer FAILS CLOSED too, not just a throw', (
    tester,
  ) async {
    // The engine answers 200 with no listing in it. That is not an empty
    // folder - it is an answer we cannot read - and it used to be
    // indistinguishable from one, because `res['list'] as List? ?? const []`
    // flattens both. operations.listOrNull is what keeps them apart, and this
    // path must refuse exactly as the throwing one does.
    final client = _FakeClient(listAnswersNothing: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (ctx, ref, _) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => transferNamesIntoFolder(
                    ctx,
                    ref,
                    srcRemote: _remote,
                    srcParentPath: 'from',
                    names: const ['dup.txt'],
                    destRemote: _remote,
                    destPath: 'sub',
                    type: JobType.copy,
                    // No knownNames → the probe runs, and it throws.
                    knownNames: null,
                  ),
                  child: const Text('drop'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('drop'));
    await tester.pumpAndSettle();

    expect(client.transfers, isEmpty);
    expect(
      find.textContaining("Couldn't check the destination"),
      findsOneWidget,
    );
  });

  testWidgets('a readable destination with no collision still transfers', (
    tester,
  ) async {
    // The guard above must not turn every paste into a refusal: a destination
    // that lists cleanly and holds no matching name proceeds without a prompt.
    final client = _FakeClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (ctx, ref, _) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => transferNamesIntoFolder(
                    ctx,
                    ref,
                    srcRemote: _remote,
                    srcParentPath: 'from',
                    // The canned listing holds only dup.txt.
                    names: const ['fresh.txt'],
                    destRemote: _remote,
                    destPath: 'sub',
                    type: JobType.copy,
                    knownNames: null,
                  ),
                  child: const Text('drop'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('drop'));
    await tester.pumpAndSettle();

    expect(find.textContaining("Couldn't check"), findsNothing);
    expect(client.transfers, hasLength(1));
  });
}

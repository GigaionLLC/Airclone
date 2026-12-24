import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/destination_picker.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

const _box = Remote(name: 'box', type: 'dropbox', fs: 'box:');

class _Client implements RcloneClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => {
    'list': [
      for (final name in const ['Season 10', 'season 2', 'Season 1'])
        {'Name': name, 'Path': name, 'IsDir': true, 'Size': -1},
    ],
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _Client());
}

class _NoLocations extends UserLocations {
  @override
  List<LocalLocation> build() => const [];
}

/// A pane that has searched `Show`, which holds [files].
class _Searched extends BrowserController {
  _Searched(this.files);
  final List<RcloneFile> files;

  @override
  BrowserState build() => const BrowserState(remote: _box);

  @override
  List<RcloneFile> searchSiblingsOf(String folder) => files;
}

RcloneFile _file(String name) =>
    RcloneFile(name: name, path: 'Show/$name', isDir: false, size: 4);

void main() {
  testWidgets('a folder picker counts the numbers in names', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(_Engine.new),
          drivesProvider.overrideWithValue(const []),
          userLocationsProvider.overrideWith(_NoLocations.new),
          remotesProvider.overrideWith((_) => const [_box]),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDestinationPicker(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('box'));
    await tester.pumpAndSettle();
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('Season 1'), lessThan(top('season 2')));
    expect(top('season 2'), lessThan(top('Season 10')));
  });

  testWidgets('the preview of a search result walks its folder in that order', (
    tester,
  ) async {
    final files = [
      for (final n in const [10, 2, 1]) _file('Part $n.jpg'),
    ];
    late EntryLoc loc;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [browserAProvider.overrideWith(() => _Searched(files))],
        child: Consumer(
          builder: (context, ref, _) {
            loc = searchHitLoc(
              ref,
              0,
              SearchHit(entry: files[1], parentPath: 'Show', relParent: 'Show'),
            );
            return const SizedBox();
          },
        ),
      ),
    );
    expect(
      [for (final f in loc.visibleSiblings) f.name],
      ['Part 1.jpg', 'Part 2.jpg', 'Part 10.jpg'],
    );
    expect(loc.file.name, 'Part 2.jpg');
  });
}

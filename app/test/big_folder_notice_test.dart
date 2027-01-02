import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/big_folder_paging.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/big_folder_notice.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _s3 = Remote(name: 'F', type: 's3', fs: 'F:');

List<RcloneFile> _rows(int n) => [
  for (var i = 0; i < n; i++)
    RcloneFile(
      name: 'f${i.toString().padLeft(4, '0')}.txt',
      path: 'b/f${i.toString().padLeft(4, '0')}.txt',
      isDir: false,
      size: i % 7,
    ),
];

class _NoticeBrowser extends BrowserController {
  _NoticeBrowser(this.initial);
  final BrowserState initial;
  final calls = <String>[];

  @override
  BrowserState build() => initial;

  @override
  void stopBigFolder() => calls.add('stopBig');

  @override
  Future<void> loadMoreBigFolder() async => calls.add('more');

  @override
  Future<void> setBigFolderStartsWith(String raw) async =>
      calls.add('starts:$raw');

  @override
  Future<void> refresh({Object? tab}) async => calls.add('refresh');
}

Widget _app(BrowserState state, {Key? key}) => ProviderScope(
  key: key,
  overrides: [browserAProvider.overrideWith(() => _NoticeBrowser(state))],
  child: MaterialApp(
    theme: AppTheme.light(),
    home: const Scaffold(body: BigFolderNotice(pane: 0)),
  ),
);

void main() {
  testWidgets(
    'partial notice line, controls, selection text and sort wording',
    (tester) async {
      final rows = _rows(5000);
      final initial = BrowserState(
        remote: _s3,
        path: 'b',
        entries: rows,
        bigFolder: const BigFolderState(more: true),
      );
      await tester.pumpWidget(_app(initial, key: const ValueKey('initial')));
      expect(
        find.text(
          'Very large folder. Showing the first 5,000 files; '
          'more load as you scroll.',
        ),
        findsOneWidget,
      );
      expect(find.text('Stop'), findsOneWidget);
      expect(find.text('Load more'), findsOneWidget);
      final field = find.byKey(const ValueKey('big-folder-starts-with'));
      expect(field, findsOneWidget);
      await tester.tap(find.text('Load more'));
      await tester.pump();
      final first = tester
          .element(find.byType(BigFolderNotice))
          .findAncestorWidgetOfExactType<ProviderScope>();
      expect(first, isNotNull);

      final selected = BrowserState(
        remote: _s3,
        path: 'b',
        entries: rows,
        selected: {for (final r in rows) r.name},
        sortKey: SortKey.size,
        bigFolder: const BigFolderState(more: true),
      );
      await tester.pumpWidget(_app(selected, key: const ValueKey('selected')));
      expect(
        find.text('5,000 loaded files selected, not the whole folder'),
        findsOneWidget,
      );
      expect(find.textContaining('Sorted by size'), findsOneWidget);
      expect(
        find.textContaining('only the loaded files are sorted'),
        findsOneWidget,
      );
    },
  );

  testWidgets('the partial notice controls call the pane actions', (
    tester,
  ) async {
    final ctrl = _NoticeBrowser(
      BrowserState(
        remote: _s3,
        path: 'b',
        entries: _rows(12),
        bigFolder: const BigFolderState(more: true),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [browserAProvider.overrideWith(() => ctrl)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: BigFolderNotice(pane: 0)),
        ),
      ),
    );
    await tester.tap(find.text('Load more'));
    await tester.pump();
    expect(ctrl.calls, contains('more'));
    final field = find.byKey(const ValueKey('big-folder-starts-with'));
    await tester.enterText(field, 'f01');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(ctrl.calls, contains('starts:f01'));
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(ctrl.calls, contains('stopBig'));
  });

  testWidgets(
    'a capped or stopped listing says so and keeps the filter field',
    (tester) async {
      final capped = BrowserState(
        remote: _s3,
        path: 'b',
        entries: _rows(100000),
        bigFolder: const BigFolderState(capped: true),
      );
      await tester.pumpWidget(_app(capped, key: const ValueKey('capped')));
      expect(
        find.textContaining('Showing the first 100,000 files'),
        findsOneWidget,
      );
      expect(find.text('Load more'), findsNothing);
      expect(find.text('Stop'), findsNothing);
      expect(
        find.byKey(const ValueKey('big-folder-starts-with')),
        findsOneWidget,
      );
      final stopped = BrowserState(
        remote: _s3,
        path: 'b',
        entries: _rows(12),
        bigFolder: const BigFolderState(more: true, stopped: true),
      );
      await tester.pumpWidget(_app(stopped, key: const ValueKey('stopped')));
      expect(find.textContaining('Loading stopped'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
      expect(find.text('Stop'), findsNothing);
    },
  );

  testWidgets('complete listing says all items are loaded, with formatted '
      'number and upload dates', (tester) async {
    final state = BrowserState(remote: _s3, path: 'b', entries: _rows(1001));
    await tester.pumpWidget(_app(state));
    expect(
      find.text(
        'All 1,001 items are loaded. Showing upload dates: exact file dates '
        'are not loaded in folders with more than 1,000 items.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the example number is formatted like everywhere else', (
    tester,
  ) async {
    final state = BrowserState(remote: _s3, path: 'b', entries: _rows(100445));
    await tester.pumpWidget(_app(state));
    expect(
      find.text(
        'All 100,445 items are loaded. Showing upload dates: exact file dates '
        'are not loaded in folders with more than 1,000 items.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the complete notice waits for a complete, fresh listing', (
    tester,
  ) async {
    for (final (name, state) in [
      (
        'loading with count',
        BrowserState(
          remote: _s3,
          path: 'b',
          entries: _rows(1001),
          loading: true,
          listingCount: 1001,
        ),
      ),
      (
        'loading without count',
        BrowserState(
          remote: _s3,
          path: 'b',
          entries: _rows(1001),
          loading: true,
        ),
      ),
      (
        'still counting',
        BrowserState(
          remote: _s3,
          path: 'b',
          entries: _rows(1001),
          listingCount: 1001,
        ),
      ),
      (
        'failed refresh',
        BrowserState(
          remote: _s3,
          path: 'b',
          entries: _rows(1001),
          error: 'Could not refresh.',
        ),
      ),
      (
        'partial listing',
        BrowserState(
          remote: _s3,
          path: 'b',
          entries: _rows(1001),
          bigFolder: const BigFolderState(stopped: true),
        ),
      ),
      (
        'at the limit',
        BrowserState(remote: _s3, path: 'b', entries: _rows(1000)),
      ),
      (
        'server dates not used',
        BrowserState(
          remote: const Remote(name: 'F', type: 'drive', fs: 'F:'),
          path: 'b',
          entries: _rows(1001),
        ),
      ),
    ]) {
      await tester.pumpWidget(_app(state, key: ValueKey(name)));
      expect(
        find.textContaining('items are loaded'),
        findsNothing,
        reason: name,
      );
      expect(
        find.textContaining('Showing upload dates'),
        findsNothing,
        reason: name,
      );
    }
  });

  testWidgets('a load-more error and a refused name say so', (tester) async {
    final ctrl = _NoticeBrowser(
      BrowserState(
        remote: _s3,
        path: 'b',
        entries: _rows(12),
        bigFolder: const BigFolderState(
          more: true,
          loadError: true,
          nameError: 'That name cannot be used to filter here.',
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [browserAProvider.overrideWith(() => ctrl)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: BigFolderNotice(pane: 0)),
        ),
      ),
    );
    expect(find.text('Could not load more files.'), findsOneWidget);
    expect(
      find.text('That name cannot be used to filter here.'),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(ctrl.calls, contains('more'));
  });

  testWidgets('refresh and filter failures keep the text and offer Try again', (
    tester,
  ) async {
    final refresh = _NoticeBrowser(
      BrowserState(
        remote: _s3,
        path: 'b',
        entries: _rows(5000),
        bigFolder: const BigFolderState(more: true, refreshError: true),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [browserAProvider.overrideWith(() => refresh)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: BigFolderNotice(pane: 0)),
        ),
      ),
    );
    expect(find.text('Could not refresh.'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
    final field = find.byKey(const ValueKey('big-folder-starts-with'));
    expect(field, findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(refresh.calls, contains('refresh'));

    final filter = _NoticeBrowser(
      BrowserState(
        remote: _s3,
        path: 'b',
        entries: _rows(5000),
        bigFolder: const BigFolderState(
          more: true,
          filterError: true,
          filterText: 'f06',
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('filter'),
        overrides: [browserAProvider.overrideWith(() => filter)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: BigFolderNotice(pane: 0)),
        ),
      ),
    );
    expect(find.text('Could not load files for that name.'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('big-folder-starts-with')),
          )
          .controller
          ?.text,
      'f06',
    );
    expect(find.text('Load more'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(filter.calls, contains('starts:f06'));
  });

  testWidgets('an unsupported later name stops without Try again', (
    tester,
  ) async {
    final ctrl = _NoticeBrowser(
      BrowserState(
        remote: _s3,
        path: 'b',
        entries: _rows(6000),
        bigFolder: const BigFolderState(unsupportedName: true),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [browserAProvider.overrideWith(() => ctrl)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: BigFolderNotice(pane: 0)),
        ),
      ),
    );
    expect(
      find.text(
        'Airclone cannot show more of this folder here, because a file name '
        'in it needs special handling.',
      ),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Load more'), findsNothing);
    expect(find.text('Stop'), findsNothing);
    expect(find.textContaining('Showing 6,000 files'), findsOneWidget);
  });
}

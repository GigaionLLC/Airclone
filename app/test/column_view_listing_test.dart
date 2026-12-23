// How the column view asks a slow remote for folders: how many at once, which
// first, and what happens to the ones nobody waits for any more.
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart'
    show kListingStopped;
import 'package:airclone/src/state/column_lister.dart';
import 'package:airclone/src/state/column_view.dart';
import 'package:airclone/src/state/list_navigation.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/column_engine.dart';

const _work = Remote(name: 'work', type: 'drive', fs: 'work:');
const _vault = Remote(name: 'vault', type: 'crypt', fs: 'vault:');
const _disk = Remote(name: 'Disk', type: 'local', fs: 'X:/', isLocal: true);

const _s = Duration(seconds: 1);

void main() {
  late ColumnEngine engine;
  late ColumnLister lister;
  late List<ColumnView> views;

  ColumnView on(Remote remote, {bool inFront = true}) {
    final view = ColumnView(lister, remote: remote, inFront: inFront);
    views.add(view);
    return view;
  }

  void lists(
    String name,
    Future<void> Function(WidgetTester) body, {
    int maxRows = 50000,
  }) {
    testWidgets(name, (tester) async {
      engine = ColumnEngine()
        ..folders.addAll({
          '': ['A/', 'B/', 'C/', 'D/', 'E/', 'z.txt'],
          'A': ['A1/', 'a.txt'],
          'A/A1': ['A2/'],
          'A/A1/A2': ['deep.txt'],
          'B': ['b.txt'],
          'C': ['c.txt'],
          'D': [],
          'E': ['e.txt'],
        });
      lister = ColumnLister(client: () => engine, maxRows: maxRows);
      views = [];
      await body(tester);
      for (final view in views) {
        view.dispose();
      }
      lister.dispose();
      await tester.pump(_s);
    });
  }

  /// A view on [remote] that has listed its top folder.
  Future<ColumnView> opened(
    WidgetTester tester, [
    Remote remote = _work,
  ]) async {
    final view = on(remote)..openAt('');
    await tester.pump(_s);
    engine.reset();
    return view;
  }

  lists('a click lists at once, as a job in the shared group', (tester) async {
    final view = await opened(tester);
    engine.takes = (_) => _s * 3;
    view.click('A');
    expect(view.state.folders, ['', 'A']);
    expect(view.state.loading, {'A'});
    expect(view.state.rowsIn('A'), isNull);
    await tester.pump();
    final (method, params) = engine.calls.single;
    expect(method, 'operations/list');
    expect(params['_async'], isTrue);
    expect(params['_group'], kColumnListingGroup);
    await tester.pump(_s * 4);
    expect(view.state.loading, isEmpty);
    expect(view.state.rowsIn('A')!.map((f) => f.name), ['A1', 'a.txt']);
  });

  lists('a disk of this computer is asked with the plain call', (tester) async {
    final view = await opened(tester, _disk);
    view.click('A');
    await tester.pump(_s);
    expect(engine.calls, hasLength(1));
    expect(engine.calls.single.$2, isNot(contains('_async')));
    expect(engine.calls.single.$2['fs'], _disk.listFs);
    expect(view.state.rowsIn('A'), hasLength(2));
  });

  lists('holding Down lists only the folder it stops on', (tester) async {
    final view = await opened(tester);
    for (var i = 0; i < 5; i++) {
      view.move(ListMove.down);
      // The new column is there at once, and says that it is loading.
      expect(view.state.folders.last, 'ABCDE'[i]);
      expect(view.state.loading, {'ABCDE'[i]});
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(engine.listed, isEmpty);
    await tester.pump(kKeyboardListWait);
    expect(engine.listed, ['E']);
  });

  lists('a column that is dropped stops its job', (tester) async {
    final view = await opened(tester);
    engine.takes = (_) => null;
    view.click('A');
    await tester.pump(_s);
    engine.takes = (_) => Duration.zero;
    view.click('B');
    await tester.pump(_s);
    expect(engine.stopped, ['A']);
    expect(engine.now, 0);
    expect(view.state.loading, isEmpty);
    expect(view.state.rowsIn('B'), hasLength(1));
    expect(view.state.listings, isNot(contains('A')));
  });

  lists('dropped before the engine named the job, it is still stopped', (
    tester,
  ) async {
    final view = await opened(tester);
    engine.takes = (_) => null;
    view.click('A');
    // Lets the request go out, and no answer in.
    await Future<void>.microtask(() {});
    view.click('z.txt');
    await tester.pump(_s);
    expect(engine.now, 0);
    expect(engine.listed.length, engine.stopped.length);
  });

  lists('two at once in the whole window, and a new click goes first', (
    tester,
  ) async {
    engine.takes = (_) => _s * 10;
    final left = on(_work)
      ..openAt('A/A1/A2')
      ..setInView({'', 'A', 'A/A1', 'A/A1/A2'});
    await tester.pump(_s);
    // The deepest, then upwards.
    expect(engine.listed, ['A/A1/A2', 'A/A1']);

    engine.takes = (_) => _s;
    on(_work).openAt('B');
    await tester.pump(_s * 2);
    // The parent made room, and is listed again later.
    expect(engine.stopped, ['A/A1']);
    expect(engine.listed[2], 'B');
    expect(engine.peak, 2);
    await tester.pump(_s * 20);
    expect(left.state.loading, isEmpty);
    expect(left.state.listings.keys, containsAll(['', 'A', 'A/A1', 'A/A1/A2']));
    expect(engine.peak, 2);
  });

  lists('a provider that does not stop holds nothing up', (tester) async {
    final view = await opened(tester);
    engine
      ..takes = ((f) => f == 'C' ? Duration.zero : null)
      ..deaf.addAll(['A', 'B']);
    view.click('A');
    await tester.pump(const Duration(milliseconds: 20));
    view.click('B');
    await tester.pump(const Duration(milliseconds: 20));
    view.click('C');
    await tester.pump(const Duration(milliseconds: 20));
    expect(engine.listed, ['A', 'B']);
    await tester.pump(kStopGrace);
    await tester.pump(_s);
    expect(view.state.rowsIn('C'), hasLength(1));
    // It is not asked about for ever.
    await tester.pump(const Duration(minutes: 2));
    engine.calls.clear();
    await tester.pump(const Duration(minutes: 2));
    expect(engine.calls, isEmpty);
  });

  lists('a tab behind another one waits', (tester) async {
    engine.takes = (_) => null;
    final hidden = on(_work)..openAt('A');
    final other = on(_work)..openAt('B');
    await tester.pump(_s);
    hidden.inFront = false;
    other.inFront = false;
    engine.takes = (_) => _s;
    final front = on(_work)..openAt('C');
    await tester.pump(_s * 2);
    expect(front.state.rowsIn('C'), hasLength(1));
    // The one that was put back gets its turn.
    await tester.pump(_s * 2);
    expect(other.state.rowsIn('B'), hasLength(1));
  });

  lists('a deep folder shows all columns and lists parents in view only', (
    tester,
  ) async {
    final view = on(_work)..openAt('A/A1/A2');
    expect(view.state.folders, ['', 'A', 'A/A1', 'A/A1/A2']);
    await tester.pump(_s);
    expect(engine.listed, ['A/A1/A2']);
    view.setInView({'A/A1', 'A/A1/A2'});
    await tester.pump(_s);
    expect(engine.listed, ['A/A1/A2', 'A/A1']);

    // Scrolled past while it was still waiting: never asked for.
    engine.takes = (_) => null;
    on(_work).openAt('B');
    on(_work).openAt('C');
    await tester.pump(_s);
    view
      ..setInView({'', 'A'})
      ..setInView({'A/A1'});
    expect(view.state.loading, isEmpty);
  });

  lists('a parent that may not be read blocks nothing', (tester) async {
    engine.errors['A'] = 'googleapi: Error 403: Access denied';
    final view = on(_work)
      ..openAt('A/A1')
      ..setInView({'', 'A', 'A/A1'});
    await tester.pump(_s);
    expect(looksLikeNoAccess(view.state.listings['A']!.error!), isTrue);
    expect(view.state.openFolder, 'A/A1');
    expect(view.state.rowsIn('A/A1'), hasLength(1));
    expect(engine.listed.where((f) => f == 'A'), hasLength(1));

    // Nor does one that does not show the way down.
    engine.errors.clear();
    engine.folders['A'] = ['a.txt'];
    view.retry('A');
    await tester.pump(_s);
    expect(view.state.openFolder, 'A/A1');
    view.refresh();
    await tester.pump(_s);
    expect(view.state.openFolder, 'A/A1');
    // Left has no row to go to there, so it goes to the folder itself.
    view.leave();
    expect(view.state.openFolder, 'A');
    expect(view.state.selection.isEmpty, isTrue);
  });

  lists('an error stays in its column and can be tried again', (tester) async {
    final view = await opened(tester);
    engine.errors['A'] = 'dial tcp: timed out';
    view.click('A');
    await tester.pump(_s);
    expect(view.state.listings['A']!.error, contains('timed out'));
    expect(view.state.rowsIn('A'), isNull);
    expect(view.state.rowsIn(''), hasLength(6));
    engine.errors.clear();
    view.retry('A');
    expect(view.state.listings['A'], isNull);
    expect(view.state.loading, {'A'});
    await tester.pump(_s);
    expect(view.state.rowsIn('A'), hasLength(2));

    // A failed refresh keeps the rows, a folder that is gone does not.
    engine.errors['A'] = 'timed out';
    view.refresh();
    await tester.pump(_s);
    expect(view.state.listings['A']!.isStale, isTrue);
    engine.errors['A'] = 'directory not found';
    view.refresh();
    await tester.pump(_s);
    expect(view.state.rowsIn('A'), isNull);
  });

  lists('an answer without a list is an error, not an empty folder', (
    tester,
  ) async {
    final view = await opened(tester);
    engine.noList = true;
    view.click('A');
    await tester.pump(_s);
    expect(view.state.listings['A']!.error, isNotNull);
    expect(view.state.rowsIn('A'), isNull);
    engine.noList = false;
    view.click('D');
    await tester.pump(_s);
    expect(view.state.listings['D']!.error, isNull);
    expect(view.state.rowsIn('D'), isEmpty);
  });

  lists('without an engine a column says so, and lists once there is one', (
    tester,
  ) async {
    var up = false;
    final late = ColumnLister(client: () => up ? engine : null);
    final view = ColumnView(late, remote: _work)..openAt('A');
    await tester.pump(_s);
    expect(view.state.listings['A']!.error, 'Engine not ready');
    up = true;
    view.engineChanged();
    await tester.pump(_s);
    expect(view.state.rowsIn('A'), hasLength(2));
    view.dispose();
    late.dispose();
  });

  lists('Right on a loading column is remembered', (tester) async {
    final view = await opened(tester);
    engine.takes = (_) => _s;
    view.click('A');
    view.move(ListMove.right);
    expect(view.state.entering, 'A');
    expect(view.state.selection.selected, {'A'});
    await tester.pump(_s * 2);
    expect(view.state.entering, isNull);
    expect(view.state.selection.selected, {'A/A1'});
    expect(view.state.folders, ['', 'A', 'A/A1']);
  });

  lists('Left, Esc or any other action forgets a remembered Right', (
    tester,
  ) async {
    final view = await opened(tester);
    engine.takes = (_) => _s;
    view
      ..click('A')
      ..enter()
      ..leave();
    expect(view.state.entering, isNull);
    await tester.pump(_s * 2);
    expect(view.state.selection.selected, {'A'});

    view
      ..click('B')
      ..enter();
    expect(view.cancelEntering(), isTrue);
    expect(view.cancelEntering(), isFalse);
    view.enter();
    view.click('C');
    await tester.pump(_s * 2);
    expect(view.state.selection.selected, {'C'});
  });

  lists('Right into an empty or failed folder stays where it is', (
    tester,
  ) async {
    final view = await opened(tester);
    engine.errors['A'] = 'timed out';
    for (final folder in ['D', 'A']) {
      view
        ..click(folder)
        ..enter();
      await tester.pump(_s);
      view.enter();
      expect(view.state.entering, isNull);
      expect(view.state.selection.selected, {folder});
    }
  });

  lists('a known folder shows at once and is listed behind it', (tester) async {
    final view = await opened(tester);
    view.click('A');
    await tester.pump(_s);
    view.click('B');
    await tester.pump(_s);
    engine
      ..reset()
      ..takes = ((_) => _s)
      ..folders['A'] = ['A0/', 'A1/', 'a.txt'];
    view.click('A');
    expect(view.state.rowsIn('A'), hasLength(2));
    view.enter();
    expect(view.state.selection.selected, {'A/A1'});
    await tester.pump(_s * 4);
    expect(engine.listed, ['A', 'A/A1']);
    expect(view.state.rowsIn('A'), hasLength(3));
    // By path: the row moved down, and is still the selected one.
    expect(view.state.selection.selected, {'A/A1'});
    view.move(ListMove.up);
    expect(view.state.selection.selected, {'A/A0'});
  });

  lists('the oldest folders are forgotten, never one on screen', (
    tester,
  ) async {
    engine.folders.addAll({
      for (final f in ['A', 'B', 'C']) f: [for (var i = 0; i < 40; i++) '$f$i'],
      'E': [for (var i = 0; i < 500; i++) 'e$i'],
    });
    final view = await opened(tester);
    for (final folder in ['A', 'B', 'C']) {
      view.click(folder);
      await tester.pump(_s);
    }
    expect(view.state.listings.keys, {'', 'B', 'C'});
    // Another tab counts too.
    final other = on(_work)..openAt('B');
    await tester.pump(_s);
    expect(view.state.listings.keys, {'', 'C'});
    expect(other.state.rowsIn('B'), hasLength(40));
    view.click('E');
    await tester.pump(_s);
    expect(view.state.listings.keys, {'', 'E'});
    expect(view.state.rowsIn('E'), hasLength(500));
  }, maxRows: 100);

  lists('crypt folders are listed one at a time, each with its own count', (
    tester,
  ) async {
    engine
      ..takes = ((_) => _s)
      ..unreadable.addAll({'A': 3, 'A/A1': 2});
    final view = on(_vault)
      ..openAt('A/A1')
      ..setInView({'', 'A', 'A/A1'});
    await tester.pump(_s * 6);
    expect(engine.listed, ['A/A1', 'A', '']);
    expect(engine.peak, 1);
    expect(view.state.listings['A/A1']!.hiddenNames, 2);
    expect(view.state.listings['A']!.hiddenNames, 3);
    expect(view.state.listings['']!.hiddenNames, 0);
  });

  lists('names of a stopped crypt folder are not counted for the next one', (
    tester,
  ) async {
    final view = await opened(tester, _vault);
    engine
      ..deaf.add('A')
      ..unreadable['A'] = 3
      ..takes = ((f) => f == 'A' ? _s : _s * 2);
    view.click('A');
    await tester.pump(const Duration(milliseconds: 100));
    view.click('B');
    await tester.pump(_s * 5);
    expect(view.state.listings['B']!.hiddenNames, 0);
  });

  lists('a change while a folder is being listed lists it once more', (
    tester,
  ) async {
    final view = await opened(tester);
    engine.takes = (_) => _s;
    view.click('A');
    await tester.pump(const Duration(milliseconds: 500));
    view.reload(['A']);
    await tester.pump(_s);
    expect(view.state.rowsIn('A'), hasLength(2));
    expect(view.state.knownNamesIn('A'), isNull);
    await tester.pump(_s * 2);
    expect(engine.listed, ['A', 'A']);
    expect(view.state.knownNamesIn('A'), hasLength(2));
  });

  lists('changes that keep coming do not keep a folder from landing', (
    tester,
  ) async {
    final view = await opened(tester);
    view.click('A');
    await tester.pump(_s);
    engine
      ..reset()
      ..takes = (_) => _s;
    for (var i = 0; i < 20; i++) {
      view.reload(['A']);
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(engine.stopped, isEmpty);
    expect(engine.listed.length, inInclusiveRange(3, 7));
    engine.folders['A'] = ['last.txt'];
    view.reload(['A']);
    await tester.pump(_s * 5);
    expect(view.state.rowsIn('A')!.single.name, 'last.txt');
    expect(view.state.knownNamesIn('A'), ['last.txt']);
  });

  lists('Stop ends every listing and says so in the empty columns', (
    tester,
  ) async {
    final view = await opened(tester);
    engine.takes = (_) => null;
    view
      ..click('A')
      ..reload(['']);
    await tester.pump(_s);
    expect(engine.now, 2);
    view.stop();
    await tester.pump(_s);
    expect(engine.now, 0);
    expect(view.state.loading, isEmpty);
    expect(view.state.listings['A']!.error, kListingStopped);
    expect(view.state.listings['']!.error, isNull);
  });

  lists('a closed tab stops its listings', (tester) async {
    engine.takes = (_) => null;
    on(_work)
      ..openAt('A/A1')
      ..setInView({'A'})
      ..dispose();
    final view = on(_work)..openAt('A');
    await tester.pump(_s);
    view.dispose();
    await tester.pump(_s);
    expect(engine.now, 0);
  });

  lists('two files with one name do not trap the arrow keys', (tester) async {
    engine.folders[''] = ['same.txt', 'same.txt', 'z.txt'];
    final view = await opened(tester);
    for (var i = 0; i < 3; i++) {
      view.move(ListMove.down);
    }
    expect(view.state.selection.selected, {'z.txt'});
  });

  lists('a folder of 100,000 files opens and answers keys quickly', (
    tester,
  ) async {
    engine.folders['C'] = [for (var i = 0; i < 100000; i++) 'photo $i.jpg'];
    final view = await opened(tester);
    view.click('C');
    await tester.pump(_s);
    expect(view.state.rowsIn('C'), hasLength(100000));
    view.enter();
    final watch = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      view.move(ListMove.down);
    }
    view.selectAll();
    expect(view.state.selectedRows, hasLength(100000));
    // Generous: other work runs on the same computer.
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  lists('every column is sorted anew', (tester) async {
    final view = await opened(tester);
    view.click('A');
    await tester.pump(_s);
    List<RcloneFile> byNameOnly(List<RcloneFile> files) =>
        [...files]..sort((a, b) => b.name.compareTo(a.name));
    view.setOrder(byNameOnly);
    expect(view.state.rowsIn('')!.first.name, 'z.txt');
    expect(view.state.rowsIn('A')!.first.name, 'a.txt');
    expect(view.state.selectedRows.single.path, 'A');
  });
}

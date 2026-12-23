/// Where the parts of the Explorer layout meet: hidden items and the folders
/// beside the files, name ends and the menus, groups and the preview, and what
/// is asked before something is replaced.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/hidden_files.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/state/os_integration.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_row.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_tree.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/layout_kit/known_folders.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/layouts/layout_spec.dart';
import 'package:airclone/src/ui/linux/linux_menus.dart';
import 'package:airclone/src/ui/mac/mac_menus.dart';
import 'package:airclone/src/ui/media_gallery.dart';
import 'package:airclone/src/ui/paste_action.dart';
import 'package:airclone/src/ui/preview_dialog.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';
import 'support/tv_remote.dart';

const _on = <String, Object>{
  'show_experimental_layouts': true,
  'layout_desktop': 'explorer',
};

const _disk = Remote(
  name: 'Disk (X:)',
  type: 'local',
  fs: 'X:/',
  isLocal: true,
);

Map<String, dynamic> _entry(String path, {bool dir = false, DateTime? time}) =>
    {
      'Name': path.split('/').last,
      'Path': path,
      'IsDir': dir,
      'Size': dir ? -1 : 2048,
      'ModTime': (time ?? DateTime(2001, 2, 3)).toUtc().toIso8601String(),
    };

class _Os extends OsIntegration {
  final opened = <String>[];
  bool works = true;

  @override
  Future<bool> openWithDefaultApp(String path) async {
    opened.add(path);
    return works;
  }
}

/// Can refuse to change anything.
class _Client extends ShellClient {
  String? refuses;

  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/$remote', const {});

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final answer = await super.rpc(method, params);
    if (refuses != null && method == 'operations/movefile') {
      throw RcloneException(method, refuses!);
    }
    return answer;
  }
}

_Client _client() => _Client()
  ..folders = {
    '': [
      _entry('.git', dir: true),
      _entry('AppData', dir: true),
      _entry('Docs', dir: true),
      _entry('a.txt', time: DateTime.now()),
      _entry('b.jpg'),
      _entry('c.jpg'),
    ],
    'Docs': [_entry('Docs/.old', dir: true), _entry('Docs/a.txt')],
  };

class _Phone extends DeviceFormController {
  @override
  DeviceForm build() => DeviceForm.phone;
}

/// Windows says that "AppData" is hidden, and nothing else.
Future<Map<String, Set<String>>> _flags(List<String> folders) async => {
  for (final f in folders) f: f == 'X:/' ? {'AppData'} : {},
};

extension on Shell {
  Future<void> settle() async {
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> options(LayoutOptions Function(LayoutOptions o) how) async {
    container.read(layoutOptionsProvider.notifier).change(how);
    await settle();
  }

  Future<void> show(ExplorerView view, [ExplorerGroupBy? by]) async {
    final views = container.read(explorerViewProvider.notifier);
    views.choose(0, view);
    if (by != null) views.groupBy(0, by);
    await settle();
  }

  /// What the navigation pane says is in the folder of row [label].
  Future<List<String>> unfold(Remote remote) async {
    final tree = container.read(explorerNavTreeProvider.notifier);
    final place = KitPlace(
      kind: KitPlaceKind.remote,
      remote: remote,
      path: '',
      label: remote.name,
    );
    tree.expand('x|${place.address}', place);
    await settle();
    return container.read(explorerNavTreeProvider).shownIn(place.address)!;
  }

  Future<void> rightClick(String name) async {
    await tester.tapAt(
      tester.getCenter(find.text(name).last),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await settle();
  }

  Future<void> doubleClick(Offset at) async {
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await settle();
  }

  CommandScope get scope {
    late CommandScope s;
    final at = tester.element(find.byType(ExplorerFileArea).first);
    s = CommandScope(at, at as WidgetRef, pane: 0);
    return s;
  }
}

Future<Shell> _pump(
  WidgetTester t, {
  Remote open = kDrive,
  _Client? client,
  _Os? os,
  Map<String, Object> prefs = _on,
}) => pumpShell(
  t,
  prefs: prefs,
  skin: Skin.windows,
  size: const Size(1400, 900),
  client: client ?? _client(),
  open: open,
  overrides: [
    osIntegrationProvider.overrideWithValue(os ?? _Os()),
    hiddenFlagsProvider.overrideWithValue(_flags),
  ],
);

void main() {
  test('a layout has one switch for hidden items if it leaves them out', () {
    final switches = [AppCommands.hiddenItems, MoreCommands.hiddenItems];
    List<String> of(LayoutSpec layout) => [
      for (final c in switches)
        if (c.isIn(layout)) c.id,
    ];
    expect({
      for (final MapEntry(:key, :value) in layoutSpecs.entries)
        if (of(value).isNotEmpty) key,
    }, kLayoutsThatHide.where((l) => l.isInBuild).toSet());
    for (final MapEntry(:key, :value) in layoutSpecs.entries) {
      expect(of(value).length, lessThan(2), reason: key.name);
    }
  });

  // Naming a command is not enough: it has to be in a menu.
  for (final layout in kLayoutsThatHide.where((l) => l.isInBuild)) {
    testWidgets('${layout.name}: the switch is reached and works', (t) async {
      final shell = await pumpShell(
        t,
        prefs: {'layout_desktop': layout.name},
        size: const Size(1400, 900),
      );
      await t.pumpAndSettle();
      final home = t.element(find.byType(HomeScreen));
      final s = CommandScope(home, home as WidgetRef, background: true);
      final menus = switch (layout) {
        AppLayout.mac => macMenuGroups(MacMenu.view),
        AppLayout.linux => linuxMenuGroups(LinuxMenu.view),
        _ => [
          [AppCommands.show],
        ],
      };
      Iterable<AppCommand> all(List<List<AppCommand>> groups) sync* {
        for (final c in menuGroups(s, groups).expand((g) => g)) {
          yield c;
          if (c.children case final below?) yield* all(below(s));
        }
      }

      final found = [
        for (final c in all(menus))
          if (c == AppCommands.hiddenItems || c == MoreCommands.hiddenItems) c,
      ];
      expect(found, hasLength(1));
      expect(shell.container.read(hiddenModeProvider), HiddenMode.show);
      found.single.call(s);
      expect(shell.container.read(hiddenModeProvider), HiddenMode.leaveOut);
      await t.pumpAndSettle();
    }, variant: shellPlatform);
  }

  group('hidden folders', () {
    testWidgets('are left out of the navigation pane', (t) async {
      final s = await _pump(t);
      expect(await s.unfold(kDrive), ['.git', 'AppData', 'Docs']);
      expect(await s.unfold(_disk), ['.git', 'AppData', 'Docs']);
      final asked = s.client.sent('operations/list').length;

      await s.options((o) => o.copyWith(hiddenItems: false));
      // A remote goes by the dot, a Windows disk by what Windows says.
      expect(await s.unfold(kDrive), ['AppData', 'Docs']);
      expect(await s.unfold(_disk), ['.git', 'Docs']);
      // And back, all without asking again.
      await s.options((o) => o.copyWith(hiddenItems: true));
      expect(await s.unfold(_disk), ['.git', 'AppData', 'Docs']);
      expect(s.client.sent('operations/list').length, asked);
    }, variant: shellPlatform);

    testWidgets('have no row beside the files', (t) async {
      final s = await _pump(t);
      Finder row(String name) =>
          find.widgetWithText(ExplorerNavPaneRow, name, skipOffstage: false);
      final work = find.descendant(
        of: row('work'),
        matching: find.byTooltip('Expand'),
      );
      await t.tap(work);
      await s.settle();
      expect(row('.git'), findsOneWidget);
      await s.options((o) => o.copyWith(hiddenItems: false));
      expect(row('.git'), findsNothing);
      expect(row('Docs'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('are left out of the menus of the address', (t) async {
      final s = await _pump(t);
      final folders = s.container.read(knownFoldersProvider);
      await s.options((o) => o.copyWith(hiddenItems: false));
      expect(folders.known(s.state(0), kDrive, ''), ['AppData', 'Docs']);
      expect(await folders.list(kBox, 'Docs'), isEmpty);
      expect(await folders.list(_disk, ''), ['.git', 'Docs']);
      await s.options((o) => o.copyWith(hiddenItems: true));
      // What it knows stays known.
      expect(folders.known(s.state(0), kBox, 'Docs'), ['.old']);
      expect(folders.known(s.state(0), _disk, ''), ['.git', 'AppData', 'Docs']);
    }, variant: shellPlatform);
  });

  testWidgets('a phone counts hidden items, keeps name ends and folds groups', (
    t,
  ) async {
    final s = await pumpShell(
      t,
      prefs: const {
        'show_experimental_layouts': true,
        'layout_phone': 'explorer',
      },
      skin: Skin.windows,
      size: const Size(400, 800),
      client: _client(),
      overrides: [
        deviceFormProvider.overrideWith(_Phone.new),
        hiddenFlagsProvider.overrideWithValue(null),
      ],
    );
    expect(find.text('.git'), findsOneWidget);
    Future<void> toOption(String label) async {
      if (find.text('Large icons').evaluate().isEmpty) {
        await t.tap(find.text('View'));
        await s.settle();
      }
      await t.scrollUntilVisible(
        find.text(label),
        80,
        scrollable: find.byType(Scrollable).last,
      );
      await s.settle();
    }

    await toOption('Hidden items');
    await t.tap(find.text('Hidden items'));
    await s.settle();
    await t.binding.handlePopRoute();
    await s.settle();
    expect(find.text('.git'), findsNothing);
    expect(find.text('Docs'), findsOneWidget);
    s.pane(0).selectAll();
    await s.settle();
    expect(s.state(0).selected, isNot(contains('.git')));
    s.pane(0).clearSelection();
    await s.settle();
    await toOption('Hidden items (1 not shown)');
    expect(find.text('Hidden items (1 not shown)'), findsOneWidget);
    await t.binding.handlePopRoute();
    await s.settle();

    // A rename there keeps the end that is not shown.
    await s.options((o) => o.copyWith(extensions: false));
    s.pane(0).setSelection({'a.txt'});
    await s.settle();
    AppCommands.rename.call(s.scope);
    await s.settle();
    final box = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(t.widget<TextField>(box).controller!.text, 'a');
    await t.enterText(box, 'z');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await s.settle();
    expect(s.client.sent('operations/movefile').single['dstRemote'], 'z.txt');

    // Groups, and what is folded away is not selected.
    await s.show(ExplorerView.details, ExplorerGroupBy.modified);
    s.pane(0).setSelection({'b.jpg', 'a.txt'});
    await s.settle();
    final today = find.widgetWithText(ExplorerGroupHeading, 'Today');
    expect(today, findsOneWidget);
    await t.tapAt(t.getBottomLeft(today) + const Offset(12, -12));
    await s.settle();
    expect(s.state(0).selected, {'b.jpg'});
  }, variant: shellPlatform);

  testWidgets('and so does a television', (t) async {
    final tv = await TvRemote.start(t);
    tv.client.folders = _client().folders;
    await tv.container.read(browserAProvider.notifier).open(kDrive);
    await tv.settle();
    expect(find.text('.git'), findsOneWidget);
    tv.container
        .read(layoutOptionsProvider.notifier)
        .change((o) => o.copyWith(hiddenItems: false));
    await tv.settle();
    expect(find.text('.git'), findsNothing);
    expect(find.textContaining('1 hidden'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  group('the end of a name is not shown', () {
    testWidgets('a rename from the menu of the tree keeps it', (t) async {
      final s = await _pump(t);
      await s.options((o) => o.copyWith(extensions: false));
      await s.show(ExplorerView.tree);
      s.pane(0).selectTreeOnly('a.txt');
      await s.settle();
      AppCommands.rename.call(s.scope);
      await s.settle();
      final box = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(t.widget<TextField>(box).controller!.text, 'a');
      await t.enterText(box, 'z');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await s.settle();
      expect(s.client.sent('operations/movefile').single['dstRemote'], 'z.txt');
    }, variant: shellPlatform);

    testWidgets('nor is it in the details pane', (t) async {
      final s = await _pump(t);
      s.pane(0).setSelection({'a.txt'});
      if (find.byType(ExplorerDetailsPane).evaluate().isEmpty) {
        AppCommands.details.call(s.scope);
      }
      await s.settle();
      Finder said(String name) => find.descendant(
        of: find.byType(ExplorerDetailsPane),
        matching: find.text(name),
      );
      expect(said('a.txt'), findsOneWidget);
      await s.options((o) => o.copyWith(extensions: false));
      expect(said('a.txt'), findsNothing);
      expect(said('a'), findsOneWidget);
    }, variant: shellPlatform);
  });

  testWidgets('a name column fits what it shows, with room for the boxes', (
    t,
  ) async {
    final client = _client();
    client.folders = {
      '': [_entry('A name that is fairly long.something')],
    };
    final s = await _pump(t, client: client);
    await s.show(ExplorerView.details);
    final edge = find.byKey(const ValueKey('explorer column edge name'));
    Future<double> fitted(LayoutOptions options) async {
      await s.options((_) => options);
      await t.tap(edge);
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(edge);
      await t.pump(const Duration(milliseconds: 500));
      await s.settle();
      return t.getCenter(edge).dx;
    }

    final normal = await fitted(const LayoutOptions());
    final boxes = await fitted(const LayoutOptions(checkBoxes: true));
    final ends = await fitted(const LayoutOptions(extensions: false));
    expect(boxes, closeTo(normal + ExplorerFileItem.boxRoom, 1));
    expect(ends, lessThan(normal - 5));
  }, variant: shellPlatform);

  group('opening a file on this computer', () {
    testWidgets('is the same from the menu and by double-click', (t) async {
      final os = _Os();
      final s = await _pump(t, open: _disk, os: os);
      await s.doubleClick(t.getCenter(find.text('a.txt').last));
      await s.rightClick('a.txt');
      await t.tap(find.text('Open'));
      await s.settle();
      expect(os.opened, hasLength(2));
      expect(os.opened.toSet(), hasLength(1));
      expect(find.byType(PreviewContent), findsNothing);
    }, variant: shellPlatform);

    testWidgets('holds in the media gallery too', (t) async {
      final os = _Os();
      final s = await _pump(t, open: _disk, os: os);
      await s.show(ExplorerView.gallery);
      s.pane(0).setSelection({'b.jpg'});
      await s.settle();
      t
          .widget<MediaGallery>(find.byType(MediaGallery))
          .onPreview(s.state(0).entries.firstWhere((f) => f.name == 'b.jpg'));
      await s.settle();
      expect(os.opened.single, endsWith('b.jpg'));
    }, variant: shellPlatform);
  });

  testWidgets('a preview that ends on a file in a folded group unfolds it', (
    t,
  ) async {
    final s = await _pump(t);
    await s.show(ExplorerView.details, ExplorerGroupBy.type);
    List<String> rows() => [
      for (final w in t.widgetList<ExplorerFileItem>(
        find.byType(ExplorerFileItem),
      ))
        w.file.name,
    ];
    final heading = find.byType(ExplorerGroupHeading);
    // The group of the pictures.
    for (var i = 0; i < heading.evaluate().length; i++) {
      final title = t.widget<ExplorerGroupHeading>(heading.at(i)).title;
      if (!title.toUpperCase().contains('JP')) continue;
      await t.tapAt(
        t.getBottomLeft(heading.at(i)) + const Offset(12, -12),
        kind: PointerDeviceKind.mouse,
      );
      await s.settle();
      break;
    }
    expect(rows(), isNot(contains('b.jpg')));
    expect(rows(), contains('a.txt'));
    // As Quick Look does when it closes on another file.
    s.pane(0).setSelection({'b.jpg'});
    await s.settle();
    final picked = s.state(0).selected;
    expect(rows(), containsAll(picked));
  }, variant: shellPlatform);

  group('before something is replaced', () {
    Future<Shell> ask(
      WidgetTester t, {
      required JobType type,
      Map<String, Object> prefs = _on,
    }) async {
      final s = await _pump(t, prefs: prefs);
      final page = t.element(find.byType(Scaffold).first);
      late WidgetRef ref;
      late BuildContext at;
      void look(Element e) {
        if (e is WidgetRef) {
          ref = e as WidgetRef;
          at = e;
          return;
        }
        e.visitChildren(look);
      }

      page.visitChildren(look);
      transferNamesIntoFolder(
        at,
        ref,
        srcRemote: kDrive,
        srcParentPath: '',
        names: ['a.txt'],
        destRemote: kBox,
        destPath: 'Docs',
        type: type,
      );
      await s.settle();
      expect(find.text('Replace'), findsOneWidget);
      return s;
    }

    testWidgets('it says that it is a copy, and where to', (t) async {
      final s = await ask(t, type: JobType.copy);
      expect(find.text('Copying to box:Docs'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await s.settle();
      expect(s.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('it says that it is a move, and where to', (t) async {
      await ask(t, type: JobType.move);
      expect(find.text('Moving to box:Docs'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('the Airclone layout asks as before', (t) async {
      await ask(t, type: JobType.copy, prefs: const {});
      expect(find.textContaining('box:Docs'), findsNothing);
    }, variant: shellPlatform);
  });

  testWidgets('a rename in the dialog says in plain words why it failed', (
    t,
  ) async {
    final client = _client()..refuses = '405 Method Not Allowed';
    final s = await _pump(t, client: client);
    await s.show(ExplorerView.tree);
    s.pane(0).selectTreeOnly('a.txt');
    await s.settle();
    AppCommands.rename.call(s.scope);
    await s.settle();
    await t.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'z.txt',
    );
    await t.testTextInput.receiveAction(TextInputAction.done);
    await s.settle();
    expect(find.textContaining('work can only be read'), findsOneWidget);
    expect(find.textContaining('405'), findsNothing);
  }, variant: shellPlatform);
}

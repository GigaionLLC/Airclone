/// Pumps the REAL [HomeScreen] - the desktop shell and, below 700 px, the phone
/// shell - with everything that would leave the test process replaced.
///
/// Use this rather than pumping `HomeScreen` by hand. Its first frame arms the
/// app's launch work, and on Windows that includes reconciling Task Scheduler
/// with the saved tasks. A test has no saved tasks, so an unguarded pump on a
/// developer's machine would ask Windows to delete the entries their real
/// Airclone registered. The runner here never starts a process.
library;

import 'dart:io' show ProcessResult;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_info.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_mode.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/mount_policy.dart';
import 'package:airclone/src/state/open_terminal.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/serve_policy.dart';
import 'package:airclone/src/state/windows_task_scheduler.dart';
import 'package:airclone/src/ui/app.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'side_open.dart';
import 'explorer_shot.dart' show leaveDropTargetsUnanswered;
import 'fake_terminal.dart';

/// The two cloud remotes every shell test can open.
const kDrive = Remote(name: 'work', type: 'drive', fs: 'work:');
const kBox = Remote(name: 'box', type: 'dropbox', fs: 'box:');

/// The sidebar's local rows. Fixed, because the real ones come from whatever
/// folders and drive letters the machine running the test happens to have.
const kLocation = LocalLocation(
  remote: Remote(name: 'Projects', type: 'local', fs: '/p/', isLocal: true),
  kind: LocalKind.folder,
);
const kDisk = LocalLocation(
  remote: Remote(name: 'Disk (X:)', type: 'local', fs: 'X:/', isLocal: true),
  kind: LocalKind.drive,
);

/// Widgets size their tap targets from the platform, and flutter_test pretends
/// to be Android by default. The desktop shell is measured as a desktop.
final shellPlatform = TargetPlatformVariant.only(TargetPlatform.windows);

/// An engine that answers from memory and records what it was asked.
class ShellClient implements RcloneClient {
  final calls = <(String, Map<String, dynamic>)>[];

  /// What every remote says it can do, by rclone's names. Empty: not known.
  Map<String, bool> features = const {};

  /// Another tree to serve, by path.
  Map<String, List<Map<String, dynamic>>>? folders;

  /// Folder listings, by path. The same tree is served for every remote.
  static final Map<String, List<Map<String, dynamic>>> _tree = {
    '': [
      _entry('Photos', dir: true),
      _entry('alpha.txt'),
      _entry('beta.txt'),
      _entry('gamma.txt'),
    ],
    // No subfolder in here: a folder tile in the grid would list it.
    'Photos': [_entry('Photos/one.txt'), _entry('Photos/two.txt')],
  };

  static Map<String, dynamic> _entry(String path, {bool dir = false}) => {
    'Name': path.split('/').last,
    'Path': path,
    'IsDir': dir,
    'Size': dir ? -1 : 2048,
  };

  /// Names a place for the bytes of a file, where nothing answers.
  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/x', const {});

  /// Every call of [method], as its parameters.
  List<Map<String, dynamic>> sent(String method) => [
    for (final (m, p) in calls)
      if (m == method) p,
  ];

  /// Everything asked of the engine that would change a remote.
  List<String> get writes => [
    for (final (m, _) in calls)
      if (const {
            'operations/deletefile',
            'operations/purge',
            'operations/copyfile',
            'operations/movefile',
            'operations/mkdir',
          }.contains(m) ||
          m.startsWith('sync/'))
        m,
  ];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    calls.add((method, p));
    return switch (method) {
      'operations/list' => {
        'list': (folders ?? _tree)[p['remote']] ?? const [],
      },
      'operations/about' => {'total': 4096, 'used': 1024, 'free': 3072},
      'operations/fsinfo' => {'Features': features},
      'job/status' => {'finished': true, 'success': true},
      _ => p['_async'] == true ? {'jobid': calls.length} : {},
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this._ui);
  final EngineUi _ui;

  @override
  EngineUi build() => _ui;

  int bootstraps = 0;

  /// The real one looks for a binary on disk and spawns it.
  @override
  Future<void> bootstrap() async => bootstraps++;
}

class _Locations extends UserLocations {
  @override
  List<LocalLocation> build() => const [kLocation];
}

/// A pumped shell: the live providers behind it and the engine it talks to.
class Shell {
  Shell._(this.tester, this.client);
  final WidgetTester tester;
  final ShellClient client;

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));

  BrowserController pane(int i) => container.read(paneProvider(i).notifier);
  BrowserState state(int i) => container.read(paneProvider(i));

  /// How often the shell asked for the engine to be started.
  int get engineStarts =>
      (container.read(engineControllerProvider.notifier) as _Engine).bootstraps;

  void set<T>(StateProvider<T> provider, T value) =>
      container.read(provider.notifier).state = value;

  /// Resize the window, in logical pixels.
  Future<void> resize(Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }
}

/// An engine that stays in [phase].
Override engineIn(EnginePhase phase, {ShellClient? client, EngineMode? mode}) =>
    engineControllerProvider.overrideWith(
      () => _Engine(
        EngineUi(
          phase: phase,
          version: phase == EnginePhase.ready ? 'v1.2.3' : null,
          client: phase == EnginePhase.ready ? client : null,
          mode: mode,
        ),
      ),
    );

/// Everything that would leave the test process, replaced.
List<Override> _overrides(
  ShellClient client,
  EnginePhase phase, [
  EngineMode? mode,
]) {
  return [
    engineIn(phase, client: client, mode: mode),
    remotesProvider.overrideWith((_) => const [kBox, kDrive]),
    userLocationsProvider.overrideWith(_Locations.new),
    drivesProvider.overrideWithValue(const [kDisk]),
    appVersionProvider.overrideWith((_) => '9.9.9'),
    // Both depend on how the app was packaged, not on the shell.
    serveEnabledProvider.overrideWithValue(true),
    mountEnabledProvider.overrideWithValue(true),
    // Opens no window, whatever a test chooses.
    terminalSystemProvider.overrideWithValue(FakeTerminalSystem()),
    windowsTaskSchedulerProvider.overrideWithValue(
      // A failed query is "cannot see what is there", which deletes nothing.
      WindowsTaskScheduler(runner: (_, _) async => ProcessResult(0, 1, '', '')),
    ),
  ];
}

/// Pumps ONE frame of the whole app over [HomeScreen], started as `main()`
/// starts it: the layout's preferences are read before that frame.
Future<void> pumpApp(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  Size size = const Size(1280, 800),
  double textScale = 0.5,
  EnginePhase phase = EnginePhase.ready,
  ShellClient? client,
  List<Override> overrides = const [],
  bool likeRunApp = false,
}) async {
  leaveDropTargetsUnanswered();
  SharedPreferences.setMockInitialValues({...kSideOpen, ...prefs});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  // As the MediaQuery in [pumpShell], which the app has no room for.
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final loaded = await loadLayoutPreferences();
  final app = ProviderScope(
    overrides: [
      ..._overrides(client ?? ShellClient(), phase),
      layoutPreferencesProvider.overrideWithValue(loaded),
      ...overrides,
    ],
    child: const AircloneApp(),
  );
  if (!likeRunApp) return tester.pumpWidget(app);
  final binding = tester.binding
    ..attachRootWidget(tester.binding.wrapWithDefaultView(app));
  binding.buildOwner!.buildScope(binding.rootElement!);
  await tester.pump();
}

/// Pumps the shell at [size] with [open] open in the left (or only) pane and,
/// when [dual], [kBox] in the right one.
///
/// Riverpod's scope is part of the pumped tree on purpose: the app's pollers
/// are cancelled when it is disposed, and flutter_test disposes the tree BEFORE
/// it checks for timers left running.
Future<Shell> pumpShell(
  WidgetTester tester, {
  Skin skin = Skin.airclone,
  Brightness brightness = Brightness.light,
  Size size = const Size(1280, 800),
  bool dual = false,
  Remote? open = kDrive,
  EnginePhase phase = EnginePhase.ready,
  EngineMode? engineMode,
  Map<String, Object> prefs = const {},
  ShellClient? client,
  List<Override> overrides = const [],
  // The test font draws every glyph a full em wide, about twice a real UI font.
  // Half-size text takes the room real text does; without it rows that fit on a
  // user's screen overflow here.
  double textScale = 0.5,
  TextDirection direction = TextDirection.ltr,
}) async {
  leaveDropTargetsUnanswered();
  SharedPreferences.setMockInitialValues({...kSideOpen, ...prefs});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  client ??= ShellClient();
  final ready = phase == EnginePhase.ready;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [..._overrides(client, phase, engineMode), ...overrides],
      child: MaterialApp(
        theme: AppTheme.build(skin, brightness),
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(textDirection: direction, child: child!),
        ),
        home: const HomeScreen(),
      ),
    ),
  );
  final shell = Shell._(tester, client);
  if (dual) shell.set(singlePaneProvider, false);
  if (ready && open != null) {
    await shell.pane(0).open(open);
    if (dual) await shell.pane(1).open(kBox);
  }
  await tester.pumpAndSettle();
  return shell;
}

// -- Finding regions ----------------------------------------------------------
//
// Most regions of the shell are private widgets that are going to move to other
// files and change names. They are found by what is IN them and how far they
// reach, so a pure move keeps these tests green.

/// The smallest box around [anchor] that is exactly [width] wide.
Rect bandAround(WidgetTester tester, Finder anchor, double width) {
  Rect? found;
  tester.element(anchor).visitAncestorElements((e) {
    final box = e.renderObject;
    if (box is RenderBox && (box.size.width - width).abs() < 0.01) {
      found = box.localToGlobal(Offset.zero) & box.size;
      return false;
    }
    return true;
  });
  if (found == null) fail('nothing $width px wide around $anchor');
  return found!;
}

/// The named controls and labels inside [region], one list per visual row, top
/// to bottom and left to right: a tooltip's message where there is one, else
/// the text itself.
///
/// Read off the screen, so it says which commands are present AND in what
/// order without naming the widgets that hold them.
List<List<String>> controlRows(WidgetTester tester, Rect region) {
  final found = <(Offset, String)>[];
  for (final e
      in find.byWidgetPredicate((w) => w is Tooltip || w is Text).evaluate()) {
    final center = _center(e);
    if (center == null || !region.contains(center)) continue;
    final w = e.widget;
    if (w is Tooltip) {
      found.add((center, w.message ?? ''));
    } else if (e.findAncestorWidgetOfExactType<Tooltip>() == null) {
      // Text under a tooltip is already named by it.
      found.add((center, (w as Text).data ?? ''));
    }
  }
  found.sort((a, b) => a.$1.dy.compareTo(b.$1.dy));
  final rows = <List<(Offset, String)>>[];
  for (final f in found) {
    // One row is centred on one line, give or take a pixel. The two lines of a
    // sidebar tile are the closest any two rows come, about 6 px.
    if (rows.isEmpty || f.$1.dy - rows.last.first.$1.dy > 4) rows.add([]);
    rows.last.add(f);
  }
  return [
    for (final row in rows)
      [
        for (final (_, name) in row..sort((a, b) => a.$1.dx.compareTo(b.$1.dx)))
          name,
      ],
  ];
}

/// [controlRows] of a region that is a single row.
List<String> controlRow(WidgetTester tester, Rect region) =>
    controlRows(tester, region).single;

/// The text [data] where it appears inside [region]. A remote's name is in the
/// sidebar, the address row and a tab at once.
Finder textIn(Rect region, String data) => find.byElementPredicate((e) {
  final w = e.widget;
  if (w is! Text || w.data != data) return false;
  final center = _center(e);
  return center != null && region.contains(center);
}, description: 'text "$data" in $region');

Offset? _center(Element e) {
  final box = e.renderObject;
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// The fill painted by the nearest box around [anchor] that has one.
Color? fillBehind(WidgetTester tester, Finder anchor) {
  Color? found;
  tester.element(anchor).visitAncestorElements((e) {
    final w = e.widget;
    if (w is ColoredBox) found = w.color;
    if (w is DecoratedBox && w.decoration is BoxDecoration) {
      found = (w.decoration as BoxDecoration).color;
    }
    return found == null;
  });
  return found;
}

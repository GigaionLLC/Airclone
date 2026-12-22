/// The command bar of the Explorer layout over an empty page, on the real state
/// of a window and an engine that answers from memory.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/arranged_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/mount_policy.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/remote_features.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/serve_policy.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_command_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_style.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_harness.dart' show ShellClient, kBox, kDisk, kDrive, kLocation;

class _Engine extends EngineController {
  _Engine(this._client);
  final ShellClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

class _Locations extends UserLocations {
  @override
  List<LocalLocation> build() => const [kLocation];
}

/// Stands in for the shell: its context and ref are what the menus get.
class _Page extends ConsumerWidget {
  const _Page(this.focus);
  final FocusNode focus;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    backgroundColor: ExplorerStyle.of(context).content,
    body: Column(
      children: [
        const ExplorerCommandBar(),
        Expanded(
          child: Focus(
            focusNode: focus,
            autofocus: true,
            child: const SizedBox.expand(),
          ),
        ),
      ],
    ),
  );
}

class CommandRig {
  CommandRig(this.t, this.client, this.container, this.files);
  final WidgetTester t;
  final ShellClient client;
  final ProviderContainer container;

  /// Where the keyboard is before a menu opens.
  final FocusNode files;

  Element get page => t.element(find.byType(_Page));
  WidgetRef get ref => page as WidgetRef;
  BrowserController pane(int i) => container.read(paneProvider(i).notifier);
  BrowserState state(int i) => container.read(paneProvider(i));
  CommandScope scope({bool background = false}) =>
      CommandScope(page, ref, background: background);

  static final bar = find.byType(ExplorerCommandBar);
  Finder button(String id) =>
      find.descendant(of: bar, matching: find.byKey(ValueKey(id)));

  /// Text in a menu, which is drawn after the page.
  Finder row(String label) => find.text(label).last;

  Future<void> settle() async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
  }

  Future<void> press(String id) async {
    await t.tap(button(id));
    await settle();
  }

  Future<void> choose(String label) async {
    await t.ensureVisible(row(label));
    await t.tap(row(label));
    await settle();
  }

  Future<void> key(LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await settle();
  }

  Future<void> resize(double width) async {
    t.view.physicalSize = Size(width, 700);
    await settle();
  }

  Future<void> canDo(Remote remote, Map<String, bool> features) async {
    client.features = features;
    container.invalidate(remoteFeaturesProvider);
    await container.read(remoteFeaturesProvider(remote.fs).future);
    await settle();
  }

  String? tip(String id) => t
      .widget<Tooltip>(
        find.descendant(of: button(id), matching: find.byType(Tooltip)),
      )
      .message;

  /// Whether the menu row [label] is highlighted.
  bool lit(String label) {
    final box = t.widget<AnimatedContainer>(
      find
          .ancestor(of: row(label), matching: find.byType(AnimatedContainer))
          .first,
    );
    return (box.decoration! as BoxDecoration).color!.a > 0;
  }

  /// Everything written in the menu that holds [label], in order.
  List<String> menuWith(String label) => [
    for (final w in t.widgetList<Text>(
      find.descendant(
        of: find
            .ancestor(of: row(label), matching: find.byType(IntrinsicWidth))
            .first,
        matching: find.byType(Text),
      ),
    ))
      w.data!,
  ];
}

/// [kDrive] is open on the left and, when [split], [kBox] on the right.
Future<CommandRig> pumpCommands(
  WidgetTester t, {
  Size size = const Size(1280, 800),
  Brightness brightness = Brightness.light,
  bool split = false,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final client = ShellClient();
  final files = FocusNode(debugLabel: 'files');
  addTearDown(files.dispose);
  await t.pumpWidget(
    RepaintBoundary(
      child: ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(() => _Engine(client)),
          remotesProvider.overrideWith((_) => const [kBox, kDrive]),
          userLocationsProvider.overrideWith(_Locations.new),
          drivesProvider.overrideWithValue(const [kDisk]),
          serveEnabledProvider.overrideWithValue(true),
          mountEnabledProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(Skin.windows, brightness),
          home: _Page(files),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(t.element(find.byType(_Page)));
  final rig = CommandRig(t, client, container, files);
  container.read(arrangedLayoutProvider.notifier).state = AppLayout.explorer;
  container.read(windowTabsProvider.notifier).enter();
  await rig.pane(0).open(kDrive);
  if (split) {
    container.read(singlePaneProvider.notifier).state = false;
    await t.pump();
    await rig.pane(1).open(kBox);
    container.read(activePaneProvider.notifier).state = 0;
  }
  await t.pumpAndSettle();
  return rig;
}

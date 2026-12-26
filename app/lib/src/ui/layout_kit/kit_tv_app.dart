import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/host_platform.dart';
import '../commands/app_commands.dart';
import '../commands/side_panes.dart';
import '../console_pane.dart';
import '../engine_gate.dart';
import 'back.dart';
import 'kit_tv_look.dart';
import 'kit_tv_shell.dart';

/// The whole of a layout on a television, for a layout that has no shell of its
/// own around all its forms: [KitTvShell] with the system's Back, the keys of a
/// keyboard, and what waits for the engine.
class KitTvApp extends ConsumerStatefulWidget {
  const KitTvApp({super.key, required this.style, required this.ready});
  final KitTvStyle style;

  /// `ref.watch(layoutSessionProvider(...))` of the layout.
  final bool ready;

  /// Keys of commands that a layout answers with something that floats over the
  /// files, or that go to a part of its window there is not.
  static final noKeys = {
    AppCommands.getInfo,
    AppCommands.preview,
    AppCommands.openItem,
    AppCommands.goToFolder,
    AppCommands.editAddress,
    AppCommands.nextRegion,
    AppCommands.previousRegion,
    AppCommands.previewPane,
    ...AppCommands.views,
  };

  @override
  ConsumerState<KitTvApp> createState() => _KitTvAppState();
}

class _KitTvAppState extends ConsumerState<KitTvApp> {
  final _window = FocusScopeNode(debugLabel: 'tv window');

  @override
  void initState() {
    super.initState();
    _arrange();
  }

  @override
  void didUpdateWidget(KitTvApp old) {
    super.didUpdateWidget(old);
    // The layout before this one put the panes back when it went.
    if (widget.ready && !old.ready) _arrange();
  }

  /// What a command shows beside the files elsewhere comes over them here.
  void _arrange() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    ref
        .read(sidePanesProvider.notifier)
        .arrange(
          floating: const {SidePane.navigation, SidePane.details},
          previews: false,
        );
  });

  @override
  void dispose() {
    _window.dispose();
    super.dispose();
  }

  KeyEventResult _key(KeyEvent e) => runCommandKey(
    e,
    () => CommandScope(context, ref),
    except: KitTvApp.noKeys,
  );

  @override
  Widget build(BuildContext context) => KitBack(
    child: FocusScope(
      node: _window,
      autofocus: true,
      onKeyEvent: (_, e) => _key(e),
      child: Material(
        color: widget.style.look(context).page,
        child: KitTvShell(
          style: widget.style,
          ready: widget.ready,
          content: _Waiting(ready: widget.ready),
        ),
      ),
    ),
  );
}

/// What the engine needs before there are files, or a console.
class _Waiting extends ConsumerWidget {
  const _Waiting({required this.ready});
  final bool ready;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(engineControllerProvider);
    final console = ref.watch(
      paneProvider(
        ref.watch(activePaneProvider),
      ).select((s) => s.activeIsConsole ? s.tabs[s.activeTab].consoleId : null),
    );
    return KitTvLarger(
      by: KitTvLook.of(context).otherText,
      child: HostPlatform.isWeb && engine.phase != EnginePhase.ready
          ? EngineGate(engine: engine)
          : !ready || console == null
          ? const SizedBox.expand()
          : ConsolePane(key: ValueKey(console), consoleId: console),
    );
  }
}

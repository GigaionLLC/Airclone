import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browser_controller.dart';
import '../state/pane_layout.dart';
import 'commands/app_commands.dart';
import 'commands/console_commands.dart';
import 'console_pane.dart';
import 'explorer/explorer_regions.dart';
import 'pane_split.dart';
import 'touch.dart' show OwnKeys;

/// [files], which is what pane [pane] shows, with the console below it while the
/// tab in front has one open. For every look.
class WithConsole extends ConsumerWidget {
  const WithConsole({super.key, required this.pane, required this.files});
  final int pane;
  final Widget files;

  static const double _leastFiles = 48;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(paneProvider(pane).select((s) => s.consolePanel));
    // The files stay at the same place of the tree with and without a console,
    // or they would lose their scroll position and the keyboard.
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        double fit(double height) =>
            clampConsoleHeight(height, box.maxHeight, scale: scale);
        final console = id == null
            ? 0.0
            : fit(ref.watch(consoleHeightProvider));
        // In a window that has no room for both, the names of the columns end
        // under the console.
        final above = max(box.maxHeight - console, _leastFiles);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              key: const ValueKey('files'),
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: above,
                maxHeight: above,
                child: files,
              ),
            ),
            if (id != null)
              SizedBox(
                key: const ValueKey('console'),
                height: console,
                child: _panel(context, ref, id, fit),
              ),
          ],
        );
      },
    );
  }

  Widget _panel(
    BuildContext context,
    WidgetRef ref,
    String id,
    double Function(double) fit,
  ) {
    final height = ref.read(consoleHeightProvider.notifier);
    double now() => fit(ref.read(consoleHeightProvider));
    void toggleTall() {
      final tallest = fit(double.maxFinite);
      height.set(now() >= tallest - .5 ? kDefaultConsoleHeight : tallest);
    }

    void activate() {
      final active = ref.read(activePaneProvider.notifier);
      if (active.state != pane) active.state = pane;
    }

    final keys = CommandScope(
      context,
      ref,
      pane: pane,
    ).shortcutOf(AppCommands.console);
    // Dragging the edge is no click outside the input, which would take the
    // keyboard from it.
    return TextFieldTapRegion(
      child: Column(
        children: [
          ResizeHandle(
            axis: Axis.vertical,
            tooltip: 'Drag to resize · double-click to expand',
            onDoubleTap: toggleTall,
            onDelta: (dy) => height.set(fit(now() - dy)),
          ),
          Expanded(
            child: OwnKeys(
              child: ExplorerRegion(
                onFocusChange: (has) => has ? activate() : null,
                child: ConsolePane(
                  key: ValueKey(id),
                  consoleId: id,
                  pane: pane,
                  closeTip: keys == null
                      ? 'Close the console'
                      : 'Close the console ($keys)',
                  onClose: () =>
                      toggleConsole(CommandScope(context, ref, pane: pane)),
                  onOwnTab: ref.read(paneProvider(pane).notifier).consoleToTab,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

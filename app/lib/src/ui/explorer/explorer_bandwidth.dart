import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/bandwidth_controller.dart';
import '../../state/bw_schedule_controller.dart';
import '../bandwidth_control.dart';
import '../commands/command.dart' show CommandMark;
import '../commands/window_scope.dart';
import '../format.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/menu_panel.dart';
import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_menu.dart';
import 'explorer_style.dart';
import 'explorer_transfers_parts.dart';

/// The bandwidth limit in the status bar, with this layout's own menu: it opens
/// beside the button and leaves the status bar in sight.
class ExplorerBandwidthButton extends ConsumerWidget {
  const ExplorerBandwidthButton({super.key});

  void _open(BuildContext context, WidgetRef ref) {
    final box = context.findRenderObject()! as RenderBox;
    final rate = ref.read(bandwidthControllerProvider).rate;
    final scheduled = ref.read(bwScheduleControllerProvider).enabled;
    // The bar can be replaced while the menu is open; the window stays.
    final w = windowOf(context, ref);
    showExplorerMenuBelow(context, box.localToGlobal(Offset.zero) & box.size, [
      for (final to in kBandwidthChoices)
        KitMenuItem(
          label: to == 'off' ? 'Unlimited' : rateLabel(to),
          mark: CommandMark.radio,
          on: rate == to,
          onSelected: () =>
              w.ref.read(bandwidthControllerProvider.notifier).setLimit(to),
        ),
      const KitMenuSeparator(),
      KitMenuItem(
        label: scheduled ? 'Schedule (on)...' : 'Schedule...',
        icon: FluentIcons.clock_20_regular,
        onSelected: () => showBwScheduleDialog(w.context),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final sizing = ExplorerSizing.of(context);
    final limit = ref.watch(bandwidthControllerProvider);
    // Kept loaded for the menu.
    ref.watch(bwScheduleControllerProvider.select((it) => it.enabled));
    final text = limit.isLimited ? rateLabel(limit.rate) : '∞';
    return Tooltip(
      message: 'Bandwidth limit',
      excludeFromSemantics: true,
      child: MergeSemantics(
        child: Semantics(
          label: 'Bandwidth limit',
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: sizing.touch ? ExplorerSizing.touching : 0,
            ),
            child: SizedBox(
              height: scaledHeight(context, sizing.statusButton),
              child: TextButton(
                onPressed: () => _open(context, ref),
                style: statusButtonStyle(
                  context,
                  s,
                  padding: const EdgeInsets.symmetric(horizontal: Space.x2),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      FluentIcons.top_speed_20_regular,
                      size: 16,
                      color: limit.isLimited ? s.c.warning : s.c.textMuted,
                    ),
                    const SizedBox(width: Space.x1),
                    Text(
                      text,
                      maxLines: 1,
                      softWrap: false,
                      semanticsLabel: limit.isLimited ? text : 'Unlimited',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

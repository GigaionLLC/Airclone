import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/shell_layout.dart';
import '../jobs_dock.dart' show TransfersTabBody;
import '../layout_kit/back.dart';
import '../recent_activity_panel.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_style.dart';

/// [child] with the whole list of jobs over it while that is open, for a narrow
/// window: under the files it would leave them no room. The system's Back closes
/// it.
class LinuxJobsOver extends ConsumerStatefulWidget {
  const LinuxJobsOver({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<LinuxJobsOver> createState() => _LinuxJobsOverState();
}

class _LinuxJobsOverState extends ConsumerState<LinuxJobsOver> {
  late final _dock = ref.read(jobsDockExpandedProvider.notifier);
  bool _floats = false;
  bool _recent = false;

  void _close() => _dock.state = false;

  void _float(bool on) {
    if (on == _floats) return;
    _floats = on;
    on ? KitFloats.instance.add(_close) : KitFloats.instance.remove(_close);
  }

  @override
  void dispose() {
    _float(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final open = ref.watch(jobsDockExpandedProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _float(open);
    });
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: open,
          child: ExcludeSemantics(excluding: open, child: widget.child),
        ),
        if (open) _page(LinuxStyle.of(context)),
      ],
    );
  }

  Widget _page(LinuxStyle s) => Material(
    color: s.color.content,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(LinuxSizes.stripInset),
          child: Row(
            children: [
              _word(s, 'Jobs', recent: false),
              const SizedBox(width: LinuxSizes.stripInset),
              _word(s, 'Recent', recent: true),
              const Spacer(),
              LinuxButton(
                glyph: Glyph.close,
                label: 'Close the list of jobs',
                iconSize: 14,
                onPressed: _close,
              ),
            ],
          ),
        ),
        Expanded(
          child: _recent
              ? const RecentActivityPanel()
              : const TransfersTabBody(),
        ),
      ],
    ),
  );

  Widget _word(LinuxStyle s, String word, {required bool recent}) {
    final on = _recent == recent;
    return Flexible(
      child: Semantics(
        button: true,
        selected: on,
        inMutuallyExclusiveGroup: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(LinuxSizes.radius),
          splashFactory: NoSplash.splashFactory,
          hoverColor: s.color.menuHover,
          focusColor: s.color.menuHover,
          onTap: () => setState(() => _recent = recent),
          child: Container(
            height: s.size.button,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: on ? s.field : null,
              borderRadius: BorderRadius.circular(LinuxSizes.radius),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                word,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: on ? s.title : s.second,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

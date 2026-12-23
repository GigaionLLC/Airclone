import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import 'linux_item.dart';
import 'linux_rows.dart';
import 'linux_style.dart';

/// What is selected in [pane], at the bottom of its files. Nothing without a
/// selection. It lets every press through.
///
/// A screen reader hears it once the selection has stayed for a moment, and not
/// at every step of the arrow keys.
class LinuxPill extends ConsumerStatefulWidget {
  const LinuxPill({super.key, required this.pane});
  final int pane;

  static const pause = Duration(seconds: 1);

  @override
  ConsumerState<LinuxPill> createState() => _LinuxPillState();
}

class _LinuxPillState extends ConsumerState<LinuxPill> {
  Timer? _wait;
  String _text = '';
  String _said = '';

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _sayLater(String text) {
    if (text == _text) return;
    _text = text;
    _wait?.cancel();
    _wait = text.isEmpty
        ? null
        : Timer(LinuxPill.pause, () => setState(() => _said = text));
  }

  @override
  Widget build(BuildContext context) {
    final text = ref.watch(
      paneProvider(
        widget.pane,
      ).select((s) => linuxSelectionText(linuxPicked(s))),
    );
    _sayLater(text);
    if (text.isEmpty) return const SizedBox.shrink();
    final s = LinuxStyle.of(context);
    return IgnorePointer(
      child: Semantics(
        container: true,
        liveRegion: true,
        label: _said == text ? text : '',
        excludeSemantics: true,
        child: Container(
          constraints: BoxConstraints(minHeight: s.size.pill, maxWidth: 360),
          padding: const EdgeInsets.symmetric(
            horizontal: LinuxSizes.pillPadding,
            vertical: 4,
          ),
          decoration: BoxDecoration(
            color: s.color.field,
            borderRadius: BorderRadius.circular(LinuxSizes.cardRadius),
            border: s.lines ? Border.all(color: s.color.text) : null,
          ),
          // A long name loses its middle, and never the size behind it.
          child: LinuxName(text, style: s.body),
        ),
      ),
    );
  }
}

/// Keeps the pill of [pane] in the corner at the end of the files, and in the one
/// at their start while the [pointer] is where it would be.
class LinuxPillCorner extends StatefulWidget {
  const LinuxPillCorner({super.key, required this.pane, required this.pointer});
  final int pane;

  /// Where the pointer is in the files, or null when it is elsewhere.
  final ValueListenable<Offset?> pointer;

  @override
  State<LinuxPillCorner> createState() => _LinuxPillCornerState();
}

class _LinuxPillCornerState extends State<LinuxPillCorner> {
  final _pill = GlobalKey();
  bool _aside = false;

  @override
  void initState() {
    super.initState();
    widget.pointer.addListener(_moved);
  }

  @override
  void didUpdateWidget(LinuxPillCorner old) {
    super.didUpdateWidget(old);
    if (old.pointer == widget.pointer) return;
    old.pointer.removeListener(_moved);
    widget.pointer.addListener(_moved);
  }

  @override
  void dispose() {
    widget.pointer.removeListener(_moved);
    super.dispose();
  }

  void _moved() {
    final at = widget.pointer.value;
    final area = context.findRenderObject() as RenderBox?;
    final pill = _pill.currentContext?.findRenderObject() as RenderBox?;
    if (area == null || !area.hasSize || pill == null || !pill.hasSize) return;
    const near = LinuxSizes.listInset;
    final wide = pill.size.width + near;
    final aside =
        at != null &&
        !pill.size.isEmpty &&
        at.dy > area.size.height - pill.size.height - near &&
        (Directionality.of(context) == TextDirection.ltr
            ? at.dx > area.size.width - wide
            : at.dx < wide);
    if (aside != _aside) setState(() => _aside = aside);
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      PositionedDirectional(
        start: _aside ? LinuxSizes.pillInset : null,
        end: _aside ? null : LinuxSizes.pillInset,
        bottom: LinuxSizes.pillInset,
        child: LinuxPill(key: _pill, pane: widget.pane),
      ),
    ],
  );
}

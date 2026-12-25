import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/local_locations.dart';
import '../layout_kit/service_logo.dart';
import '../overflow_name.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_home.dart';
import 'explorer_icons.dart';
import 'explorer_style.dart';

/// The icon of a place: This PC, a remote or disk, or a folder in one.
Widget explorerPlaceIcon(ExplorerStyle s, Remote? remote, String path) =>
    remote == null
    ? const ExplorerHomeIcon()
    : path.isNotEmpty
    ? Icon(FluentIcons.folder_20_filled, size: 16, color: s.folder)
    : remote.isLocal
    ? ExplorerLocalIcon(remote.fs)
    : ServiceLogo(
        remote,
        child: Icon(FluentIcons.cloud_20_filled, size: 16, color: s.c.info),
      );

/// The icon of the place on this computer at [fs]: a disk, or what the
/// navigation pane shows for one of the user's folders, such as Music.
class ExplorerLocalIcon extends ConsumerWidget {
  const ExplorerLocalIcon(this.fs, {super.key});
  final String fs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref
        .watch(userLocationsProvider)
        .followedBy(ref.watch(drivesProvider))
        .where((l) => l.remote.fs == fs)
        .firstOrNull;
    return switch (place?.kind) {
      null || LocalKind.drive || LocalKind.root => Icon(
        FluentIcons.hard_drive_20_regular,
        size: 16,
        color: ExplorerStyle.of(context).c.textMuted,
      ),
      final kind => ExplorerPlaceIcon(
        remote: place!.remote,
        kind: kind,
        size: 16,
      ),
    };
  }
}

class ExplorerJump<T> {
  const ExplorerJump(this.value, this.label, this.icon, {this.current = false});
  final T value;
  final String label;
  final Widget icon;

  /// On the path being shown; drawn heavier.
  final bool current;
}

/// Longer menus are cut here; nobody finds a folder in a list of thousands, and
/// a menu builds all its rows at once.
const int kExplorerMenuLimit = 200;

/// A menu of places to go, just below the widget that owns [context].
///
/// [later] is for places that still have to be looked up: the menu opens at
/// once, says so, and fills in when they arrive.
Future<T?> showExplorerJumpMenu<T>(
  BuildContext context, {
  List<ExplorerJump<T>> jumps = const [],
  Future<List<ExplorerJump<T>>> Function()? later,
  String empty = 'There are no folders in here.',
}) {
  final s = ExplorerStyle.of(context);
  final box = context.findRenderObject()! as RenderBox;
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final at = box.localToGlobal(
    Offset(0, box.size.height + 4),
    ancestor: overlay,
  );
  return showMenu<T>(
    context: context,
    position: RelativeRect.fromRect(at & Size.zero, Offset.zero & overlay.size),
    color: s.flyout,
    surfaceTintColor: Colors.transparent,
    elevation: 8,
    menuPadding: const EdgeInsets.symmetric(vertical: Space.x1),
    constraints: const BoxConstraints(minWidth: 160, maxWidth: 320),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.md),
      side: BorderSide(color: s.c.border),
    ),
    popUpAnimationStyle: AnimationStyle(
      duration: motionDuration(context, const Duration(milliseconds: 120)),
    ),
    items: [
      _JumpList<T>(
        jumps: jumps,
        later: later,
        empty: empty,
        rowHeight: ExplorerSizing.of(context).touch
            ? ExplorerSizing.touching
            : 32,
      ),
    ],
  );
}

class _JumpList<T> extends PopupMenuEntry<T> {
  const _JumpList({
    required this.jumps,
    required this.later,
    required this.empty,
    required this.rowHeight,
  });
  final double rowHeight;
  final List<ExplorerJump<T>> jumps;
  final Future<List<ExplorerJump<T>>> Function()? later;
  final String empty;

  /// Only used to line a menu up with its initial value, and there is none.
  @override
  double get height => 32;

  @override
  bool represents(T? value) => false;

  @override
  State<_JumpList<T>> createState() => _JumpListState<T>();
}

class _JumpListState<T> extends State<_JumpList<T>> {
  late final Future<List<ExplorerJump<T>>>? _later = widget.later?.call();

  Widget _line(Widget? icon, String text) {
    final s = ExplorerStyle.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x3,
        vertical: Space.x2,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[icon, const SizedBox(width: Space.x3)],
          Flexible(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, color: s.c.textMuted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rows(List<ExplorerJump<T>> jumps) {
    if (jumps.isEmpty) return _line(null, widget.empty);
    final s = ExplorerStyle.of(context);
    final more = jumps.length - kExplorerMenuLimit;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final j in jumps.take(kExplorerMenuLimit))
          PopupMenuItem<T>(
            value: j.value,
            height: widget.rowHeight,
            padding: const EdgeInsets.symmetric(horizontal: Space.x3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                j.icon,
                const SizedBox(width: Space.x3),
                Flexible(
                  child: OverflowName(
                    j.label,
                    style: TextStyle(
                      fontSize: 12,
                      color: s.c.text,
                      fontWeight: j.current ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (more > 0)
          _line(null, 'And $more more. Open the folder to see all.'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_later == null) return _rows(widget.jumps);
    return FutureBuilder(
      future: _later,
      builder: (context, answer) {
        if (answer.hasData) return _rows(answer.data!);
        if (!answer.hasError) {
          return _line(
            const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            'Looking for folders...',
          );
        }
        // Not the reason itself, which may quote a remote's settings. The pane
        // explains it when the folder is opened.
        return _line(
          Icon(
            FluentIcons.error_circle_20_regular,
            size: 16,
            color: ExplorerStyle.of(context).c.error,
          ),
          'This folder could not be listed.',
        );
      },
    );
  }
}

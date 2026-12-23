import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../layout_kit/address.dart';
import '../path_bar.dart';
import 'linux_header.dart';
import 'linux_style.dart';

/// Where [pane] is, part by part. It becomes a field to type in when
/// `pathEditRequestProvider(pane)` changes.
///
/// Stand-in: the path bar of the other layouts, on the ground of this one.
class LinuxPathField extends ConsumerWidget {
  const LinuxPathField({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final (remote, folder) = ref.watch(
      paneProvider(pane).select((p) => (p.remote, p.openFolder)),
    );
    final parts = [
      for (final p in folder.split('/'))
        if (p.isNotEmpty) p,
    ];
    final to = ref.read(paneProvider(pane).notifier);
    return Container(
      height: s.size.button,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: s.field,
        borderRadius: BorderRadius.circular(LinuxSizes.radius),
        border: s.lines ? Border.all(color: s.color.text) : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: PathBar(
              remote: remote,
              path: folder,
              editRequestTick: ref.watch(pathEditRequestProvider(pane)),
              onSegment: (i) => remote == null
                  ? null
                  : to.goTo(remote, pathAtCrumb(parts, i)),
              onNavigate: (path) =>
                  remote == null ? null : to.goTo(remote, path),
            ),
          ),
          if (remote != null) const LinuxFolderMenuButton(),
        ],
      ),
    );
  }
}

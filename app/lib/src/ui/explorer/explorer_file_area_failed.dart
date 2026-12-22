import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/widgets.dart';

import '../layout_kit/folder_failed.dart';
import 'explorer_style.dart';

/// The card for a folder that could not be listed, as the Explorer layout draws
/// it.
class ExplorerFolderFailed extends StatelessWidget {
  const ExplorerFolderFailed({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return KitFolderFailed(
      pane: pane,
      look: KitFailedLook(
        card: s.flyout,
        border: s.c.border,
        text: s.c.text,
        quietText: s.c.textMuted,
        accent: s.c.primary,
        onAccent: s.c.onPrimary,
        button: s.field,
        buttonBorder: s.c.borderStrong,
        stoppedIcon: FluentIcons.dismiss_circle_20_regular,
        diskIcon: FluentIcons.folder_prohibited_20_regular,
        remoteIcon: FluentIcons.cloud_dismiss_20_regular,
      ),
    );
  }
}

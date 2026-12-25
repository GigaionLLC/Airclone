import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/device_form.dart';
import 'explorer_style.dart';

/// The picture of the start page: the device it is on, as its name says.
IconData explorerHomeIcon(DeviceForm form) => switch (form) {
  DeviceForm.phone => FluentIcons.phone_20_regular,
  DeviceForm.tablet => FluentIcons.tablet_20_regular,
  DeviceForm.tv => FluentIcons.tv_20_regular,
  DeviceForm.desktop || DeviceForm.web => FluentIcons.desktop_20_regular,
};

class ExplorerHomeIcon extends ConsumerWidget {
  const ExplorerHomeIcon({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = ref.watch(deviceFormProvider);
    return Icon(
      // Drawn with finer lines where it is large.
      size < 32
          ? explorerHomeIcon(form)
          : switch (form) {
              DeviceForm.phone => FluentIcons.phone_32_regular,
              DeviceForm.tablet => FluentIcons.tablet_32_regular,
              DeviceForm.tv => FluentIcons.tv_28_regular,
              DeviceForm.desktop ||
              DeviceForm.web => FluentIcons.desktop_32_regular,
            },
      size: size,
      color: ExplorerStyle.of(context).c.primary,
    );
  }
}

/// What the start page is called, which is a tab without a folder.
String explorerHomeName(WidgetRef ref) =>
    ref.watch(deviceFormProvider).thisOneTitle;

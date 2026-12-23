/// Which form of the Linux Style layout a window has room for. Pure: the shell
/// asks it on every change of size.
library;

import 'dart:math';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';

import '../../state/device_form.dart';
import 'linux_style.dart' show LinuxInput, LinuxSizes;

enum LinuxForm {
  /// The side bar beside the files.
  wide,

  /// The side bar slides over the files, and there is a strip at the bottom.
  narrow,
  tv,
}

@immutable
class LinuxFit {
  const LinuxFit._({
    required this.form,
    required this.input,
    required this.low,
    required this.width,
  });

  /// [was] is the fit before this size: near the limit the window keeps the form
  /// it has, so that it does not flicker while it is dragged.
  factory LinuxFit.of(Size window, DeviceForm device, {LinuxFit? was}) {
    final width = window.width;
    final limit = was?.form == LinuxForm.narrow
        ? lastNarrow + margin
        : lastNarrow;
    return LinuxFit._(
      form: switch (device) {
        DeviceForm.tv => LinuxForm.tv,
        // Turned on its side it is wide, and still a phone in a hand.
        DeviceForm.phone => LinuxForm.narrow,
        _ => width <= limit ? LinuxForm.narrow : LinuxForm.wide,
      },
      input: switch (device) {
        DeviceForm.tv => LinuxInput.tv,
        DeviceForm.phone || DeviceForm.tablet => LinuxInput.touch,
        DeviceForm.desktop || DeviceForm.web => LinuxInput.mouse,
      },
      low: window.height < lowest,
      width: width,
    );
  }

  /// The widest window that is still narrow.
  static const double lastNarrow = 682;
  static const double margin = 24;

  /// Below this height the strips on top and at the bottom are one.
  static const double lowest = 480;

  /// Two folders beside each other need this much.
  static const double splitFrom = 960;

  static const double sidebarLeast = 180;
  static const double sidebarMost = 280;

  /// The widest it opens for the names in it, and the widest it can be dragged.
  static const double sidebarForNames = 300;
  static const double sidebarDragged = 420;

  /// What it leaves for the files when it is wider for the names.
  static const double besideNames = 440;

  final LinuxForm form;
  final LinuxInput input;
  final bool low;
  final double width;

  bool get isNarrow => form == LinuxForm.narrow;

  /// Menus and small windows are sheets at the bottom, near the thumb. With a
  /// mouse they stay at what they are about, and on a tablet there is room.
  bool get sheets => isNarrow && input == LinuxInput.touch;
  bool get splits => form == LinuxForm.wide && width >= splitFrom;

  /// A fifth of the window, or wider where the longest name needs [names], until
  /// the user dragged it to a width of their own: [chosen], which is 0 before
  /// that.
  double sidebar(double chosen, {double names = 0}) {
    if (chosen > 0) {
      return chosen
          .clamp(sidebarLeast, min(sidebarDragged, max(sidebarMost, width / 2)))
          .toDouble();
    }
    final own = (width / 5).clamp(sidebarLeast, sidebarMost).toDouble();
    return max(own, min(names, min(sidebarForNames, width - besideNames)));
  }

  /// Over the files.
  double sidebarOver({double names = 0}) => min(
    max(sidebarMost, min(names, sidebarForNames)),
    width - LinuxSizes.besideSidebar,
  );

  @override
  bool operator ==(Object other) =>
      other is LinuxFit &&
      other.form == form &&
      other.input == input &&
      other.low == low &&
      other.width == width;

  @override
  int get hashCode => Object.hash(form, input, low, width);
}

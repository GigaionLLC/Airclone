import 'package:flutter/widgets.dart';

/// The large title and the search of the narrow form, which stand above the files
/// and scroll away with them. The files leave [height] free above the first item
/// and tell in [scrolled] how far they have gone.
class MacHead extends InheritedWidget {
  const MacHead({
    super.key,
    required this.height,
    required this.scrolled,
    this.onTap,
    required super.child,
  });

  final double height;
  final ValueNotifier<double> scrolled;

  /// A tap in that room, which the title leaves to the files so that it can be
  /// scrolled from.
  final VoidCallback? onTap;

  static MacHead? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MacHead>();

  /// Without following it.
  static MacHead? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MacHead>();

  @override
  bool updateShouldNotify(MacHead old) => old.height != height;
}

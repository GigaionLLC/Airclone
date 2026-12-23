/// Which arrangement a layout takes, by the device, the room and the input, and
/// how it notices a mouse that comes and goes.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/device_form.dart';

/// The arrangements a layout can have.
enum KitForm {
  /// Everything side by side, for a mouse.
  wide,

  /// One main area; the side panes come over it. Smaller windows and tablets.
  medium,

  /// One column with a bar at the bottom. Phones, and any very narrow window.
  compact,

  /// A television with a remote control.
  tv,
}

/// The room and the input there are, and what follows from them.
///
/// Everything a shell or a region asks about size comes from here; none of them
/// compares the window's width itself.
@immutable
class KitFit {
  const KitFit({
    required this.form,
    required this.touch,
    required this.short,
    required this.docksNav,
    required this.splits,
    this.roomy = true,
    this.broad = true,
  });

  final KitForm form;

  /// Fingers are what it is used with now. A tablet stops being touch while a
  /// mouse is attached.
  final bool touch;

  /// So low that everything above the files has to share one row, and there is
  /// no status bar.
  final bool short;

  /// The navigation pane stands beside the files instead of coming over them.
  final bool docksNav;

  /// There is room for two panes. A tab that is split stays so without it, and
  /// shows one side at a time.
  final bool splits;

  /// What [fit] remembers of the width, for the next time.
  final bool roomy;
  final bool broad;

  static const double roomyWidth = 600;
  static const double splitWidth = 840;
  static const double broadWidth = 960;
  static const double tallHeight = 480;

  /// A window that went under a limit has to grow this much past it, so that an
  /// edge dragged around the limit does not flicker between two arrangements.
  static const double margin = 24;

  /// Pure. [window] is in logical pixels, after the interface zoom. [last] is
  /// the answer before this one, and counts only for resizing: another device or
  /// another input starts afresh.
  static KitFit of({
    required DeviceForm device,
    required Size window,
    required bool touch,
    KitFit? last,
  }) {
    // Minimised, or not laid out yet: not a measurement.
    if (window.isEmpty && last != null) return last;
    final same =
        last != null &&
        last.touch == touch &&
        (last.form == KitForm.tv) == (device == DeviceForm.tv);
    bool reaches(double size, double limit, bool Function(KitFit) was) =>
        size >= limit + (same && !was(last) ? margin : 0);

    final roomy = reaches(window.width, roomyWidth, (l) => l.roomy);
    final broad = reaches(window.width, broadWidth, (l) => l.broad);
    final wideOrMedium = touch || !broad ? KitForm.medium : KitForm.wide;
    final form = switch (device) {
      DeviceForm.tv => KitForm.tv,
      // Turned on its side a phone is wide, but not high enough for more.
      DeviceForm.phone => KitForm.compact,
      _ => roomy ? wideOrMedium : KitForm.compact,
    };
    final large = form == KitForm.wide || form == KitForm.medium;
    return KitFit(
      form: form,
      touch: touch && form != KitForm.tv,
      short:
          form != KitForm.tv &&
          !reaches(window.height, tallHeight, (l) => !l.short),
      docksNav: large && broad,
      splits: large && reaches(window.width, splitWidth, (l) => l.splits),
      roomy: roomy,
      broad: broad,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KitFit &&
      other.form == form &&
      other.touch == touch &&
      other.short == short &&
      other.docksNav == docksNav &&
      other.splits == splits &&
      other.roomy == roomy &&
      other.broad == broad;

  @override
  int get hashCode =>
      Object.hash(form, touch, short, docksNav, splits, roomy, broad);

  @override
  String toString() =>
      'KitFit(${form.name}${touch ? ', touch' : ''}'
      '${short ? ', short' : ''}${docksNav ? ', docks' : ''}'
      '${splits ? ', splits' : ''})';
}

/// For the shell of a layout: call [fitTo] in build.
mixin KitFitWatch<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final _tracker = RendererBinding.instance.mouseTracker;

  /// The mice there are, by device. The tracker does not tell them from a pen
  /// that is held over the screen, which must not rearrange the window.
  final _mice = <int>{};

  /// Something was there before this and has not moved yet.
  late bool _early = _tracker.mouseIsConnected;
  DeviceForm? _device;
  KitFit? _fit;

  /// The answer of the last [fitTo].
  KitFit? get fit => _fit;

  /// The window has another arrangement now. After the frame, because providers
  /// cannot change during a build.
  void fitChanged(KitFit fit) {}

  @override
  void initState() {
    super.initState();
    _tracker.addListener(_trackerChanged);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
  }

  @override
  void dispose() {
    _tracker.removeListener(_trackerChanged);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    super.dispose();
  }

  bool get _mouse => _early || _mice.isNotEmpty;

  void _trackerChanged() {
    if (!_tracker.mouseIsConnected) _miceAre(() => _mice.clear());
  }

  void _pointer(PointerEvent e) {
    final lifted = e is PointerUpEvent || e is PointerCancelEvent;
    if (e.kind == PointerDeviceKind.touch && lifted) {
      // Android does not always tell that a mouse was taken away. One that is
      // still there says so as soon as it moves.
      _miceAre(() => _mice.clear());
    } else if (e.kind == PointerDeviceKind.stylus) {
      if (_early) _miceAre(() {});
    } else if (e.kind != PointerDeviceKind.mouse) {
      return;
    } else if (e is PointerRemovedEvent) {
      _miceAre(() => _mice.remove(e.device));
    } else if (!_mice.contains(e.device)) {
      _miceAre(() => _mice.add(e.device));
    }
  }

  /// A mouse was attached or taken away.
  void _miceAre(VoidCallback change) {
    final was = _mouse;
    _early = false;
    change();
    if (mounted && _mouse != was) setState(() {});
  }

  /// A desktop is used with a mouse, also when its screen can be touched: sizes
  /// that changed with every tap would move things away under the finger.
  bool _touch(DeviceForm device) => switch (device) {
    DeviceForm.phone || DeviceForm.tablet => !_mouse,
    DeviceForm.web =>
      (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS) &&
          !_mouse,
    DeviceForm.desktop || DeviceForm.tv => false,
  };

  KitFit fitTo(DeviceForm device, Size window) {
    final fit = KitFit.of(
      device: device,
      window: window,
      touch: _touch(device),
      last: device == _device ? _fit : null,
    );
    _device = device;
    if (fit == _fit) return _fit!;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _fit == fit) fitChanged(fit);
    });
    return _fit = fit;
  }
}

/// Which form of the macOS Style layout is on screen: `MacScope` for widgets,
/// and this for what acts without a context of its own, such as a command.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../layout_kit/fit.dart';

/// Null until the layout has been on screen. Written by `MacShell`.
final macFitProvider = StateProvider<KitFit?>((_) => null);

/// One column, as on a phone: no panels, and one folder at a time.
bool macIsCompact(WidgetRef ref) =>
    ref.read(macFitProvider)?.form == KitForm.compact;

/// Fingers are what the window is used with.
bool macIsTouch(WidgetRef ref) => ref.read(macFitProvider)?.touch ?? false;

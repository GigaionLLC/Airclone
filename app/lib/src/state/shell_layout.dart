/// How the desktop shell is arranged right now, for the regions of a shell to
/// share. Session state: it outlives a switch to the phone shell or to another
/// layout, and starts fresh with the app.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the left locations sidebar is visible.
final sidebarVisibleProvider = StateProvider<bool>((ref) => true);

/// Current width of the left sidebar (drag the divider to resize).
final sidebarWidthProvider = StateProvider<double>((ref) => 240);

/// Whether the preview pane is shown, in the layouts that have one.
final previewPaneVisibleProvider = StateProvider<bool>((ref) => false);

/// Current width of the details pane, in layouts that let one drag it.
final detailsWidthProvider = StateProvider<double>((ref) => 300);

/// Whether these are shown, in the layouts that have them.
final pathBarVisibleProvider = StateProvider<bool>((ref) => true);
final statusBarVisibleProvider = StateProvider<bool>((ref) => true);

/// Whether the transfers dock is open under the panes.
final jobsDockExpandedProvider = StateProvider<bool>((ref) => true);

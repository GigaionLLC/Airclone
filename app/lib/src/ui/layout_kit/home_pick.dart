import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import 'places.dart';

/// The place selected on the start page of a pane, for the details, the status
/// bar and the commands.
///
/// Each tab has its own: a new one starts without, and Back finds the place that
/// was opened from it.
final homeSelectedProvider =
    NotifierProvider.family<KitHomeSelected, KitPlace?, int>(
      KitHomeSelected.new,
    );

class KitHomeSelected extends FamilyNotifier<KitPlace?, int> {
  final _byTab = Expando<KitPlace>();
  late Object _tab;

  @override
  KitPlace? build(int arg) {
    final pane = paneProvider(arg);
    final ctrl = ref.watch(pane.notifier);
    _tab = ref.watch(pane.select((_) => ctrl.currentTab));
    return _byTab[_tab];
  }

  void select(KitPlace? place) => state = _byTab[_tab] = place;
}

/// The same while it means something: the pane is on its start page, and the place is
/// still there.
final homePickedProvider = Provider.family<KitPlace?, int>((ref, pane) {
  final picked = ref.watch(homeSelectedProvider(pane));
  if (picked == null) return null;
  final home = ref.watch(
    paneProvider(pane).select((s) => s.remote == null && !s.activeIsConsole),
  );
  if (!home) return null;
  final there =
      ref.watch(pinnedPlacesProvider).contains(picked) ||
      ref.watch(drivePlacesProvider).contains(picked) ||
      (ref.watch(remotePlacesProvider).valueOrNull?.contains(picked) ?? false);
  return there ? picked : null;
});

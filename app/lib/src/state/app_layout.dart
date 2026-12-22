/// The Layout setting: where the controls are and how they behave.
///
/// Three separate choices make up the look of the app:
///   * Layout (this file): which controls exist, where, and what they do;
///   * Skin (`skin.dart`): how they are painted;
///   * Theme: light or dark.
///
/// A skin belongs to a layout: each layout lists the skins that suit it, and
/// the chosen skin is remembered per layout. The chosen layout is remembered
/// per [DeviceForm], so a foldable can keep one choice folded and another open.
library;

import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'device_form.dart';
import 'skin.dart';

/// How far a layout has been proven on one [DeviceForm].
enum LayoutStatus {
  /// Checked on that form; offered to everyone.
  confirmed,

  /// Expected to work but not checked; offered only when experimental layouts
  /// are shown.
  experimental,

  /// Never offered.
  unsupported,
}

/// The layouts, and everything that decides where each one is available, as
/// data. Add a rule here rather than an `if` in a widget.
///
/// Stored by [name], so renaming a value loses the choice saved under it.
enum AppLayout {
  /// Today's arrangement, whatever skin it wears. The default, and what every
  /// other layout falls back to, so it has to work on every form at any size.
  airclone(
    label: 'Airclone',
    skins: Skin.values,
    status: {
      DeviceForm.desktop: LayoutStatus.confirmed,
      DeviceForm.tablet: LayoutStatus.confirmed,
      DeviceForm.phone: LayoutStatus.confirmed,
      DeviceForm.tv: LayoutStatus.confirmed,
      DeviceForm.web: LayoutStatus.confirmed,
    },
  ),

  /// Arranged like Windows Explorer. Nothing is confirmed until it has been
  /// checked on that form.
  explorer(
    label: 'Explorer',
    skins: [Skin.windows],
    fixedDefaultSkin: Skin.windows,
    status: {
      DeviceForm.desktop: LayoutStatus.experimental,
      DeviceForm.tablet: LayoutStatus.experimental,
      DeviceForm.phone: LayoutStatus.unsupported,
      DeviceForm.tv: LayoutStatus.unsupported,
      DeviceForm.web: LayoutStatus.experimental,
    },
    // 700 is where the phone shell takes over today, so this layout never has
    // to share a window with it.
    minWindow: Size(700, 470),
  );

  const AppLayout({
    required this.label,
    required this.skins,
    required this.status,
    this._fixedDefaultSkin,
    this.minWindow,
  });

  final String label;

  /// The skins that suit this layout, in the order a picker shows them.
  final List<Skin> skins;

  /// Every [DeviceForm] is listed, even the unsupported ones, so that a new
  /// form is a decision and not an oversight (a test enforces it).
  final Map<DeviceForm, LayoutStatus> status;

  /// The smallest window, in logical pixels, this layout works in. Null means
  /// any size.
  final Size? minWindow;

  /// Null means the host's own skin, which is not known at compile time.
  final Skin? _fixedDefaultSkin;

  /// The skin this layout wears until the user picks another.
  Skin get defaultSkin => _fixedDefaultSkin ?? Skin.forHost();

  LayoutStatus statusOn(DeviceForm form) =>
      status[form] ?? LayoutStatus.unsupported;

  /// Whether this layout may be used on [form] at all, window size aside.
  bool isAvailableOn(DeviceForm form, {required bool showExperimental}) =>
      switch (statusOn(form)) {
        LayoutStatus.confirmed => true,
        LayoutStatus.experimental => showExperimental,
        LayoutStatus.unsupported => false,
      };

  /// The layout stored as [name], or null when there is none by that name.
  static AppLayout? fromName(String? name) {
    for (final layout in values) {
      if (layout.name == name) return layout;
    }
    return null;
  }
}

/// The layouts a picker may offer on [form]. Window size is left out on
/// purpose: a layout that needs a wider window is still a valid choice, it just
/// waits for one.
List<AppLayout> availableLayouts(
  DeviceForm form, {
  required bool showExperimental,
}) => [
  for (final layout in AppLayout.values)
    if (layout.isAvailableOn(form, showExperimental: showExperimental)) layout,
];

/// The skins a picker may offer while [layout] is chosen.
List<Skin> skinsFor(AppLayout layout) => layout.skins;

/// Why [resolveLayout] answered what it did.
enum LayoutReason {
  /// The saved layout is in use.
  chosen,

  /// Nothing is saved for this form.
  nothingSaved,

  /// The saved name is not a layout this version has.
  unknownName,

  /// The saved layout is not offered on this form.
  unsupportedOnForm,

  /// The saved layout is experimental here and those are not shown.
  experimentalHidden,

  /// The saved layout needs a larger window. Temporary: it comes back when
  /// there is room.
  windowTooSmall,
}

/// The answer of [resolveLayout].
///
/// `skinLayout` is the layout whose skin to wear. It differs from `layout` only
/// for [LayoutReason.windowTooSmall]: dragging a window edge must not repaint
/// the app in other colours. It never depends on the window size, so the theme
/// can be built above the point where that size is known.
typedef ResolvedLayout = ({
  AppLayout layout,
  AppLayout skinLayout,
  LayoutReason reason,
});

/// A layout that gave way to a small window returns only once the window is
/// this much larger than its minimum, so an edge dragged around the limit does
/// not flicker between two layouts.
const double kLayoutReturnMargin = 24;

/// Which layout to show. Pure - unit-tested.
///
/// [savedName] is the stored string, untouched. A fallback is only this
/// function's answer: nothing here, and no caller, writes it back, so the
/// saved layout returns when the reason goes away.
///
/// [window] is the logical size after interface zoom, the one `MediaQuery`
/// reports. [current] is the layout on screen now, for the margin above. It is
/// for resizes only. Pass null when there is none to flicker against: until a
/// frame has had an area, and whenever [savedName], [form] or [showExperimental]
/// is not what it was last time (a pick, an unfolded phone). The layout then
/// applies wherever it fits, instead of waiting for a margin it never lost.
ResolvedLayout resolveLayout({
  required String? savedName,
  required DeviceForm form,
  required Size window,
  required bool showExperimental,
  AppLayout? current,
}) {
  ResolvedLayout fallback(LayoutReason reason, {AppLayout? skinLayout}) => (
    layout: AppLayout.airclone,
    skinLayout: skinLayout ?? AppLayout.airclone,
    reason: reason,
  );

  if (savedName == null) return fallback(LayoutReason.nothingSaved);
  final saved = AppLayout.fromName(savedName);
  if (saved == null) return fallback(LayoutReason.unknownName);
  if (!saved.isAvailableOn(form, showExperimental: showExperimental)) {
    return fallback(
      saved.statusOn(form) == LayoutStatus.experimental
          ? LayoutReason.experimentalHidden
          : LayoutReason.unsupportedOnForm,
    );
  }
  if (!_fits(saved, window, current)) {
    return fallback(LayoutReason.windowTooSmall, skinLayout: saved);
  }
  return (layout: saved, skinLayout: saved, reason: LayoutReason.chosen);
}

bool _fits(AppLayout layout, Size window, AppLayout? current) {
  final min = layout.minWindow;
  if (min == null) return true;
  // A window with no area is minimised or not laid out yet, which is not a
  // measurement. Keep what is on screen.
  if (window.isEmpty) return current == layout;
  final margin = current == null || current == layout
      ? 0.0
      : kLayoutReturnMargin;
  return window.width >= min.width + margin &&
      window.height >= min.height + margin;
}

/// The stored preferences, when they were read before the first frame.
///
/// `main()` does that and overrides this, so the settings below have their
/// stored values from the first build and the window never shows one layout and
/// then another. Null (a test, a failed read) means they load just after.
final layoutPreferencesProvider = Provider<SharedPreferences?>((_) => null);

/// The preferences for [layoutPreferencesProvider], or null when they cannot be
/// read: the app then starts as it would without them.
Future<SharedPreferences?> loadLayoutPreferences() async {
  try {
    return await SharedPreferences.getInstance();
  } catch (_) {
    return null;
  }
}

/// Whether layouts that are not confirmed on this device are offered and used.
/// Off by default.
class ShowExperimentalLayouts extends Notifier<bool> {
  static const _key = 'show_experimental_layouts';

  /// As [SavedLayouts._chosen]: a choice made during the load wins.
  bool _chosen = false;

  @override
  bool build() {
    _chosen = false;
    final loaded = ref.watch(layoutPreferencesProvider);
    if (loaded != null) return loaded.get(_key) == true;
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!_chosen) state = p.get(_key) == true;
    } catch (_) {
      // keep the default
    }
  }

  Future<void> set(bool value) async {
    _chosen = true;
    state = value;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_key, value);
    } catch (_) {
      // best-effort
    }
  }
}

final showExperimentalLayoutsProvider =
    NotifierProvider<ShowExperimentalLayouts, bool>(
      ShowExperimentalLayouts.new,
    );

/// The saved layout per [DeviceForm], as the stored NAMES. Names and not
/// [AppLayout]s, so a layout only a newer version knows is carried along rather
/// than mistaken for "nothing saved". Feed them to [resolveLayout].
///
/// A form is absent until the user picks a layout on it, which means Airclone.
class SavedLayouts extends Notifier<Map<DeviceForm, String>> {
  static String _key(DeviceForm form) => 'layout_${form.name}';

  /// Forms chosen since [build]. The load is asynchronous, and without this a
  /// choice made before it finished would be replaced by the older stored one.
  final _chosen = <DeviceForm>{};

  @override
  Map<DeviceForm, String> build() {
    _chosen.clear();
    final loaded = ref.watch(layoutPreferencesProvider);
    if (loaded != null) return _stored(loaded);
    _load();
    return const {};
  }

  Map<DeviceForm, String> _stored(SharedPreferences p) => {
    for (final form in DeviceForm.values)
      // get + type test, not getString: that throws on a value of another
      // type, and one bad key must not lose the other forms.
      if (p.get(_key(form)) case final String name when !_chosen.contains(form))
        form: name,
  };

  Future<void> _load() async {
    try {
      final stored = _stored(await SharedPreferences.getInstance());
      if (stored.isNotEmpty) state = {...state, ...stored};
    } catch (_) {
      // keep the default
    }
  }

  /// Saves [layout] as the choice for [form]. The only thing that writes one.
  Future<void> set(DeviceForm form, AppLayout layout) async {
    _chosen.add(form);
    state = {...state, form: layout.name};
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key(form), layout.name);
    } catch (_) {
      // best-effort
    }
  }
}

final savedLayoutsProvider =
    NotifierProvider<SavedLayouts, Map<DeviceForm, String>>(SavedLayouts.new);

/// The skin remembered for each layout, so switching layout and back restores
/// it. Read one with [layoutSkinProvider].
///
/// Airclone's is not in here: it stays with [skinProvider] and its `skin` key,
/// which every existing install already has. One owner per key, so the two can
/// never disagree about it.
class LayoutSkins extends Notifier<Map<AppLayout, Skin>> {
  static String _key(AppLayout layout) => 'skin_${layout.name}';

  /// As [SavedLayouts._chosen]: a choice made during the load wins.
  final _chosen = <AppLayout>{};

  @override
  Map<AppLayout, Skin> build() {
    _chosen.clear();
    final loaded = ref.watch(layoutPreferencesProvider);
    if (loaded != null) return _stored(loaded);
    _load();
    return const {};
  }

  Map<AppLayout, Skin> _stored(SharedPreferences p) {
    final stored = <AppLayout, Skin>{};
    for (final layout in AppLayout.values) {
      if (layout == AppLayout.airclone || _chosen.contains(layout)) continue;
      final name = p.get(_key(layout));
      // Only a skin the layout still offers; anything else is left stored
      // and the layout wears its default.
      for (final skin in layout.skins) {
        if (skin.name == name) stored[layout] = skin;
      }
    }
    return stored;
  }

  Future<void> _load() async {
    try {
      final stored = _stored(await SharedPreferences.getInstance());
      if (stored.isNotEmpty) state = {...state, ...stored};
    } catch (_) {
      // keep the defaults
    }
  }

  /// Remembers [skin] for [layout]. A skin the layout does not offer is
  /// ignored.
  Future<void> set(AppLayout layout, Skin skin) async {
    if (!layout.skins.contains(skin)) return;
    if (layout == AppLayout.airclone) {
      return ref.read(skinProvider.notifier).set(skin);
    }
    _chosen.add(layout);
    state = {...state, layout: skin};
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key(layout), skin.name);
    } catch (_) {
      // best-effort
    }
  }
}

final layoutSkinsProvider = NotifierProvider<LayoutSkins, Map<AppLayout, Skin>>(
  LayoutSkins.new,
);

/// The skin a layout wears: the remembered one, else its default. Ask for
/// [ResolvedLayout]'s `skinLayout`.
final layoutSkinProvider = Provider.family<Skin, AppLayout>(
  (ref, layout) => layout == AppLayout.airclone
      ? ref.watch(skinProvider)
      : ref.watch(layoutSkinsProvider)[layout] ?? layout.defaultSkin,
);

/// The layout chosen on this device, or what stands in for a choice that cannot
/// be used here. The window's size has no say in it: this one is in use as soon
/// as there is room.
final chosenLayoutProvider = Provider<AppLayout>((ref) {
  final form = ref.watch(deviceFormProvider);
  return resolveLayout(
    savedName: ref.watch(savedLayoutsProvider)[form],
    form: form,
    window: Size.infinite,
    showExperimental: ref.watch(showExperimentalLayoutsProvider),
  ).skinLayout;
});

/// The skin the app wears now: the one of the chosen layout. Not depending on
/// the window's size (see [ResolvedLayout]), the theme can be built above the
/// point where that is known.
final shownSkinProvider = Provider<Skin>(
  (ref) => ref.watch(layoutSkinProvider(ref.watch(chosenLayoutProvider))),
);

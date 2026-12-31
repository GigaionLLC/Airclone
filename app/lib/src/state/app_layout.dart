/// The Layout setting: where the controls are and how they behave.
///
/// Three things make up the look of the app:
///   * Layout (this file): which controls exist, where, and what they do;
///   * Skin (`skin.dart`): how they are painted;
///   * Theme: light or dark.
///
/// Users choose the first two as one: a row of `kLookRows` (`look_intro.dart`).
/// They are stored apart. The skin is remembered per layout, and the layout per
/// [DeviceForm], so a foldable can keep one choice folded and another open.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'build_flavor.dart';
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
  /// Arranged like Windows Explorer.
  explorer(
    label: 'Windows Style',
    skins: [Skin.windows],
    fixedDefaultSkin: Skin.windows,
    status: {
      DeviceForm.desktop: LayoutStatus.confirmed,
      DeviceForm.tablet: LayoutStatus.confirmed,
      DeviceForm.phone: LayoutStatus.confirmed,
      DeviceForm.tv: LayoutStatus.confirmed,
      DeviceForm.web: LayoutStatus.confirmed,
    },
  ),

  /// Modelled on the Finder of macOS. Never offered by a build that does not
  /// contain it, whatever its status says.
  mac(
    label: 'macOS Style',
    skins: [Skin.macos],
    fixedDefaultSkin: Skin.macos,
    isInBuild: kMacLayoutInBuild,
    status: {
      DeviceForm.desktop: LayoutStatus.confirmed,
      DeviceForm.tablet: LayoutStatus.confirmed,
      DeviceForm.phone: LayoutStatus.confirmed,
      DeviceForm.tv: LayoutStatus.confirmed,
      DeviceForm.web: LayoutStatus.confirmed,
    },
  ),

  /// Modelled on Nautilus, the file manager of GNOME.
  linux(
    label: 'Linux Style',
    skins: [Skin.gnome],
    fixedDefaultSkin: Skin.gnome,
    status: {
      DeviceForm.desktop: LayoutStatus.confirmed,
      DeviceForm.tablet: LayoutStatus.confirmed,
      DeviceForm.phone: LayoutStatus.confirmed,
      DeviceForm.tv: LayoutStatus.confirmed,
      DeviceForm.web: LayoutStatus.confirmed,
    },
  );

  const AppLayout({
    required this.label,
    required this.skins,
    required this.status,
    this._fixedDefaultSkin,
    this.isInBuild = true,
  });

  final String label;

  /// The skins that suit this layout. Another one stored for it is ignored.
  final List<Skin> skins;

  /// Every [DeviceForm] is listed, even the unsupported ones, so that a new
  /// form is a decision and not an oversight (a test enforces it). One that turns
  /// out not to work somewhere is set back to [LayoutStatus.experimental] on that
  /// one line, and nothing else. Read it with [statusOn].
  final Map<DeviceForm, LayoutStatus> status;

  /// False where this binary does not contain the code of the layout.
  final bool isInBuild;

  /// Null means the host's own skin, which is not known at compile time.
  final Skin? _fixedDefaultSkin;

  /// The skin this layout wears until the user picks another.
  Skin get defaultSkin => _fixedDefaultSkin ?? Skin.forHost();

  LayoutStatus statusOn(DeviceForm form) => isInBuild
      ? status[form] ?? LayoutStatus.unsupported
      : LayoutStatus.unsupported;

  /// The layout stored as [name], or null when there is none by that name.
  static AppLayout? fromName(String? name) {
    for (final layout in values) {
      if (layout.name == name) return layout;
    }
    return null;
  }
}

/// How far a layout is proven on a form: [AppLayout.statusOn].
typedef LayoutStatusOn =
    LayoutStatus Function(AppLayout layout, DeviceForm form);

LayoutStatus layoutStatusOn(AppLayout layout, DeviceForm form) =>
    layout.statusOn(form);

/// Replaced only by tests, to stand in for layouts that are not confirmed.
final layoutStatusProvider = Provider<LayoutStatusOn>((_) => layoutStatusOn);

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
}

/// The answer of [resolveLayout].
typedef ResolvedLayout = ({AppLayout layout, LayoutReason reason});

/// Which layout to show. Pure - unit-tested.
///
/// [savedName] is the stored string, untouched. A fallback is only this
/// function's answer: nothing here, and no caller, writes it back, so the
/// saved layout returns when the reason goes away.
///
/// The size of the window has no say in it: a layout handles every size itself.
ResolvedLayout resolveLayout({
  required String? savedName,
  required DeviceForm form,
  required bool showExperimental,
  LayoutStatusOn statusOn = layoutStatusOn,
}) {
  ResolvedLayout fallback(LayoutReason reason) =>
      (layout: AppLayout.explorer, reason: reason);

  if (savedName == null) return fallback(LayoutReason.nothingSaved);
  // 1.4.x could store the retired Airclone look. It is no layout now; the
  // migration rewrites it, and this is still the fallback if it is seen first.
  if (savedName == 'airclone') {
    return fallback(LayoutReason.unknownName);
  }
  final saved = AppLayout.fromName(savedName);
  if (saved == null) return fallback(LayoutReason.unknownName);
  return switch (statusOn(saved, form)) {
    LayoutStatus.unsupported => fallback(LayoutReason.unsupportedOnForm),
    LayoutStatus.experimental when !showExperimental => fallback(
      LayoutReason.experimentalHidden,
    ),
    _ => (layout: saved, reason: LayoutReason.chosen),
  };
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
/// A form is absent until the user picks a layout on it, which means Airclone, or
/// on a foldable what they picked the other way ([savedLayoutFor]).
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

  /// [layout] has just been chosen for [form]. Another tab of the browser may
  /// have stored a different one since this one read it: the last choice counts.
  /// [keep] is a stored name that stays all the same. Nothing is written where
  /// nothing is stored.
  Future<void> replaceOther(
    DeviceForm form,
    AppLayout layout, {
    String? keep,
  }) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final stored = p.get(_key(form));
      if (stored != null && stored != layout.name && stored != keep) {
        await set(form, layout);
      }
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
      if (_chosen.contains(layout)) continue;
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

/// The skin a layout wears: the remembered one, else its default.
final layoutSkinProvider = Provider.family<Skin, AppLayout>(
  (ref, layout) =>
      ref.watch(layoutSkinsProvider)[layout] ?? layout.defaultSkin,
);

/// Moves what the retired Airclone look stored to Explorer once, at start.
///
/// The layout choice is rewritten so a 1.4.x launch afterwards still knows it
/// (1.4.x knows `explorer`). The session keys (`airclone_*`) are copied to
/// Explorer's session keys only where Explorer has none, and the old keys stay
/// so that going back to 1.4.x keeps its session.
Future<void> migrateOldLookPreferences(SharedPreferences prefs) async {
  for (final form in DeviceForm.values) {
    final key = 'layout_${form.name}';
    if (prefs.get(key) == 'airclone') {
      await prefs.setString(key, AppLayout.explorer.name);
      await prefs.setBool('look_intro_old_gone_${form.name}', true);
    }
  }
  // The old session used `sidebar`, Explorer's uses `nav`; the rest keep their
  // names (details, preview, widths, dock). A key we do not know is copied as
  // `explorer_<suffix>` too, so no old session value is lost.
  const renamed = {'sidebar': 'nav'};
  for (final key in [...prefs.getKeys()]) {
    if (!key.startsWith('airclone_')) continue;
    final value = prefs.get(key);
    final suffix = key.substring('airclone_'.length);
    Future<void> copy(String to) async {
      if (prefs.containsKey(to)) return;
      switch (value) {
        case final bool v:
          await prefs.setBool(to, v);
        case final double v:
          await prefs.setDouble(to, v);
        case final int v:
          await prefs.setInt(to, v);
        case final String v:
          await prefs.setString(to, v);
        case final List<String> v:
          await prefs.setStringList(to, v);
      }
    }

    await copy('explorer_$suffix');
    if (renamed[suffix] case final mapped?) {
      await copy('explorer_$mapped');
    }
  }
}

/// The name saved for [form]. A foldable is a phone folded and a tablet open, and
/// whoever chose on one of them has not been asked on the other: until they are,
/// the choice holds for both. Pure - unit-tested.
String? savedLayoutFor(DeviceForm form, Map<DeviceForm, String> saved) =>
    saved[form] ??
    switch (form) {
      DeviceForm.phone => saved[DeviceForm.tablet],
      DeviceForm.tablet => saved[DeviceForm.phone],
      _ => null,
    };

/// The layout in use on this device: the chosen one, or what stands in for a
/// choice that cannot be used here.
final chosenLayoutProvider = Provider<AppLayout>((ref) {
  final form = ref.watch(deviceFormProvider);
  return resolveLayout(
    savedName: savedLayoutFor(form, ref.watch(savedLayoutsProvider)),
    form: form,
    showExperimental: ref.watch(showExperimentalLayoutsProvider),
    statusOn: ref.watch(layoutStatusProvider),
  ).layout;
});

/// The skin the app wears now: the one of the layout in use.
final shownSkinProvider = Provider<Skin>(
  (ref) => ref.watch(layoutSkinProvider(ref.watch(chosenLayoutProvider))),
);

/// A layout and the skin it wears.
typedef Look = ({AppLayout layout, Skin skin});

/// The look the app has, whatever is being tried on.
final currentLookProvider = Provider<Look>(
  (ref) => (
    layout: ref.watch(chosenLayoutProvider),
    skin: ref.watch(shownSkinProvider),
  ),
);

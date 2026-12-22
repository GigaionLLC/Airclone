/// The looks one can choose from ([kLookRows]), and "Choose how Airclone looks":
/// who is asked, when, and what is suggested.
///
/// Asked once on a new install and once of everybody who already had Airclone,
/// and again only when there is something new to choose. The page itself is
/// `ui/look_intro.dart`, trying a look on is `look_preview.dart`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:math' show max;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/look_intro_preview.dart';
import 'app_layout.dart';
import 'build_flavor.dart';
import 'device_form.dart';
import 'host_platform.dart';
import 'skin.dart';

/// The operating system, as far as it says which file manager someone knows. In
/// a browser it is the one the browser runs on.
enum LookSystem {
  windows('Windows'),
  macos('macOS'),
  ios('iPhone and iPad'),
  linux('Linux'),
  android('Android');

  const LookSystem(this.label);
  final String label;
}

final lookSystemProvider = Provider<LookSystem>(
  (_) => switch (defaultTargetPlatform) {
    TargetPlatform.windows => LookSystem.windows,
    TargetPlatform.macOS => LookSystem.macos,
    TargetPlatform.iOS => LookSystem.ios,
    TargetPlatform.linux => LookSystem.linux,
    TargetPlatform.android || TargetPlatform.fuchsia => LookSystem.android,
  },
);

/// Something worth asking about again: a revision number, and for whom.
@immutable
class LookNews {
  const LookNews(this.revision, {this.systems, this.forms});

  /// Higher than every one before it, in any row.
  final int revision;

  /// Null means all of them.
  final Set<LookSystem>? systems;
  final Set<DeviceForm>? forms;

  bool isFor(LookSystem system, DeviceForm form) =>
      (systems?.contains(system) ?? true) && (forms?.contains(form) ?? true);
}

/// One look: a layout and a skin, chosen together under one name.
@immutable
class LookRow {
  const LookRow({
    required this.layout,
    required this.skin,
    required this.name,
    this.modelledOn,
    required this.sentence,
    required this.drawing,
    this.suggestedOn = const {},
    this.news = const [],
  });

  final AppLayout layout;
  final Skin skin;
  Look get look => (layout: layout, skin: skin);

  final String name;

  /// The file manager it is modelled on: its second name.
  final String? modelledOn;
  String get fullName => modelledOn == null ? name : '$name ($modelledOn)';

  /// One plain sentence under the name. It promises nothing the layout does not
  /// have yet.
  final String sentence;
  final LookDrawing drawing;

  /// Suggested on these systems, where the layout is confirmed.
  final Set<LookSystem> suggestedOn;

  /// When to ask people about it who have answered before. It counts only where
  /// the layout is confirmed.
  final List<LookNews> news;
}

/// The looks, in the order they are always shown, and the only list of them.
///
/// macOS and Linux get layouts of their own later. That changes [LookRow.layout]
/// here, with its sentence and drawing, and adds a [LookNews] with the next
/// number. So does a layout that becomes confirmed on another kind of device
/// after this page has shipped, or nobody who has answered will hear of it.
const List<LookRow> kLookRows = [
  LookRow(
    layout: AppLayout.explorer,
    skin: Skin.windows,
    name: 'Windows',
    modelledOn: 'Windows Explorer',
    sentence: 'Arranged like Windows Explorer.',
    drawing: drawExplorerLayout,
    suggestedOn: {LookSystem.windows, LookSystem.android},
  ),
  LookRow(
    layout: AppLayout.airclone,
    skin: Skin.macos,
    name: 'macOS',
    modelledOn: 'Finder',
    sentence: 'The Airclone arrangement in the colors and shapes of macOS.',
    drawing: drawAircloneLayout,
    suggestedOn: {LookSystem.macos, LookSystem.ios},
  ),
  LookRow(
    layout: AppLayout.airclone,
    skin: Skin.gnome,
    name: 'Linux',
    modelledOn: 'Nautilus',
    sentence: 'The Airclone arrangement in the colors and shapes of GNOME.',
    drawing: drawAircloneLayout,
    suggestedOn: {LookSystem.linux},
  ),
  kAircloneLook,
];

/// Suggested where no other look is.
const kAircloneLook = LookRow(
  layout: AppLayout.airclone,
  skin: Skin.airclone,
  name: 'Airclone',
  sentence: 'The Airclone design. Works the same on every device.',
  drawing: drawAircloneLayout,
  // The page itself: everybody, once.
  news: [LookNews(1)],
);

/// How far a layout is proven on a form: [AppLayout.statusOn].
typedef LookStatus = LayoutStatus Function(AppLayout layout, DeviceForm form);

LayoutStatus _statusOn(AppLayout layout, DeviceForm form) =>
    layout.statusOn(form);

/// Replaced only by tests, to stand in for layouts that do not exist yet and
/// for ones that are not confirmed yet.
final lookRowsProvider = Provider<List<LookRow>>((_) => kLookRows);
final lookStatusProvider = Provider<LookStatus>((_) => _statusOn);

/// The looks to choose from on this device: those whose layout is confirmed, and
/// unfinished ones for someone who asked to see those.
final offeredLooksProvider = Provider<List<LookRow>>((ref) {
  final form = ref.watch(deviceFormProvider);
  final statusOn = ref.watch(lookStatusProvider);
  final experimental = ref.watch(showExperimentalLayoutsProvider);
  return [
    for (final row in ref.watch(lookRowsProvider))
      if (switch (statusOn(row.layout, form)) {
        LayoutStatus.confirmed => true,
        LayoutStatus.experimental => experimental,
        LayoutStatus.unsupported => false,
      })
        row,
  ];
});

/// The look meant for this device, finished or not. A television has none: the
/// Airclone design for it is made for a remote control.
LookRow lookMeantFor(
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
}) => rows.firstWhere(
  (row) => form != DeviceForm.tv && row.suggestedOn.contains(system),
  orElse: () => kAircloneLook,
);

/// The look to suggest on this device. Pure - unit-tested.
LookRow suggestLook(
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) {
  final row = lookMeantFor(system, form, rows: rows);
  return statusOn(row.layout, form) == LayoutStatus.confirmed
      ? row
      : kAircloneLook;
}

/// The look someone picked before, or null. Pure - unit-tested.
///
/// [savedLayout] (for this device) and [savedSkin] are what is stored, [now] is
/// what the app makes of them. With a layout stored that has to be a row as it
/// is. A skin alone was picked when it was the whole choice, so it means the row
/// that looks like it.
LookRow? pickedLook(
  DeviceForm form, {
  required String? savedLayout,
  required Skin? savedSkin,
  required Look now,
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) => rows
    .where(
      (row) => savedLayout != null
          ? row.look == now
          : row.skin == savedSkin &&
                statusOn(row.layout, form) == LayoutStatus.confirmed,
    )
    .firstOrNull;

/// A name for any look, also one that is no row, such as the Airclone layout
/// with the Windows skin that Airclone had on Windows before.
String lookName(Look look, {List<LookRow> rows = kLookRows}) {
  for (final row in rows) {
    if (row.look == look) return row.fullName;
  }
  final skin = rows.where((row) => row.skin == look.skin).firstOrNull;
  return skin == null
      ? look.layout.label
      : '${look.layout.label} with ${skin.name} colors';
}

/// Whether there is anything here that someone who answered revision [seen] has
/// not been asked about. Pure - unit-tested.
bool lookHasNews(
  int seen,
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) => rows.any(
  (row) =>
      statusOn(row.layout, form) == LayoutStatus.confirmed &&
      row.news.any((n) => n.revision > seen && n.isFor(system, form)),
);

/// The newest revision someone here has been asked about by an answer now. News
/// of a layout that is not confirmed here yet, or for other devices, was not on
/// the page and must still be able to come. Pure - unit-tested.
int lookNewest(
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) => rows
    .where((row) => statusOn(row.layout, form) == LayoutStatus.confirmed)
    .expand((row) => row.news)
    .where((n) => n.isFor(system, form))
    .fold(0, (newest, n) => max(newest, n.revision));

// -- Who this is, and what they answered --------------------------------------

/// The revision answered last. Absent until the page is answered or closed, so
/// a crash before that asks again.
const kLookSeenKey = 'look_intro_seen';

/// Set on the very first start and removed with the answer. Without it, a new
/// user whose first run ended early would come back as an existing one, because
/// by then other settings have been stored. A look that was chosen since counts
/// for more: see [readLookStart].
const kLookNewKey = 'look_intro_new';

/// What was known when the app started.
@immutable
class LookStart {
  const LookStart({required this.isNew, required this.seen});

  /// A first install. When in doubt it is not: an existing user is never shown
  /// anything other than what they have.
  final bool isNew;
  final int seen;
}

/// Whether [key] holds a layout, a skin or the theme. Those are only ever stored
/// because someone chose one.
bool _isLookKey(String key) =>
    key == 'skin' ||
    key == 'themeMode' ||
    key.startsWith('skin_') ||
    key.startsWith('layout_');

/// Reads [LookStart]. Call it before anything stores a preference.
///
/// Anyone who has chosen a look is not new, even with [kLookNewKey] still there:
/// they may have used an older version since, or the app may have ended while it
/// stored the answer.
///
/// Null when the preferences cannot be read. Then nobody is asked: it is not
/// known whether they were before, and the answer could not be kept, so it
/// would come back at every start.
LookStart? readLookStart(
  SharedPreferences? prefs, {
  bool Function() remoteExists = rcloneConfigExists,
}) {
  if (prefs == null) return null;
  try {
    final seen = prefs.get(kLookSeenKey);
    final others = prefs.getKeys().difference({kLookSeenKey, kLookNewKey});
    final isNew =
        seen == null &&
        !others.any(_isLookKey) &&
        (prefs.get(kLookNewKey) == true || (others.isEmpty && !remoteExists()));
    return LookStart(isNew: isNew, seen: seen is int ? seen : 0);
  } catch (_) {
    return null;
  }
}

/// [readLookStart] for `main()`, which also marks a new install.
Future<LookStart?> startLookIntro(SharedPreferences? prefs) async {
  final remoteExists = configMustBeAppPrivateHere
      ? await _ownConfigHasRemotes()
      : rcloneConfigExists();
  final start = readLookStart(prefs, remoteExists: () => remoteExists);
  if (start != null && start.isNew) {
    prefs!.setBool(kLookNewKey, true).ignore();
  }
  return start;
}

/// As [rcloneConfigExists] where Airclone keeps the config among its own files
/// (phones, the App Store). Older versions could have remotes there and not one
/// preference.
Future<bool> _ownConfigHasRemotes() async {
  try {
    final dir = await getApplicationSupportDirectory();
    return rcloneConfigHasRemotes(['${dir.path}/rclone.conf']);
  } catch (_) {
    return true;
  }
}

/// Whether rclone already has remotes set up on this computer, from its config
/// file, because the engine is not running yet.
bool rcloneConfigExists() {
  if (!HostPlatform.isDesktop) return false;
  final env = HostPlatform.environment;
  final home = env[HostPlatform.isWindows ? 'USERPROFILE' : 'HOME'];
  return rcloneConfigHasRemotes([
    ?env['RCLONE_CONFIG'],
    if (env['APPDATA'] case final dir?) '$dir/rclone/rclone.conf',
    if (env['XDG_CONFIG_HOME'] case final dir?) '$dir/rclone/rclone.conf',
    if (home != null) ...[
      '$home/.config/rclone/rclone.conf',
      '$home/.rclone.conf',
    ],
  ]);
}

/// Whether any of [paths] is a config with something in it. One that cannot be
/// read counts, as does an encrypted one.
@visibleForTesting
bool rcloneConfigHasRemotes(List<String> paths) => paths.any((path) {
  if (path.isEmpty) return false;
  final file = File(path);
  try {
    if (!file.existsSync()) return false;
    final text = latin1.decode(file.readAsBytesSync());
    return text.contains('RCLONE_ENCRYPT_V') ||
        const LineSplitter().convert(text).any((l) => l.trim().startsWith('['));
  } catch (_) {
    return true;
  }
});

/// [startLookIntro]'s answer. `main()` provides it; null, as in most tests,
/// means nobody is asked anything.
final lookStartProvider = Provider<LookStart?>((_) => null);

/// True from the start of the app until the page has been answered or closed,
/// when this run has to show it.
class LookIntro extends Notifier<bool> {
  final _answered = Completer<void>();

  @override
  bool build() {
    final start = ref.watch(lookStartProvider);
    final due =
        start != null &&
        lookHasNews(
          start.seen,
          ref.read(lookSystemProvider),
          ref.read(deviceFormProvider),
          rows: ref.read(lookRowsProvider),
          statusOn: ref.read(lookStatusProvider),
        );
    if (!due && !_answered.isCompleted) _answered.complete();
    return due;
  }

  /// Completes when the page is out of the way, at once if there is none. For
  /// other questions that come up by themselves.
  Future<void> get done => _answered.future;

  /// Another window of this app, or another tab of this browser, may have been
  /// answered while this one was waiting.
  Future<bool> stillDue() async {
    if (!state) return false;
    try {
      final p = ref.read(layoutPreferencesProvider);
      if (p == null) return true;
      await p.reload();
      final seen = p.get(kLookSeenKey);
      if (seen is int && seen >= _newestHere()) _close();
    } catch (_) {
      // Then what was read at the start stands.
    }
    return state;
  }

  int _newestHere() => lookNewest(
    ref.read(lookSystemProvider),
    ref.read(deviceFormProvider),
    rows: ref.read(lookRowsProvider),
    statusOn: ref.read(lookStatusProvider),
  );

  void _close() {
    state = false;
    if (!_answered.isCompleted) _answered.complete();
  }

  /// The page was answered or closed: do not ask again until there is news.
  Future<void> answered() async {
    _close();
    try {
      final p = await SharedPreferences.getInstance();
      final before = p.get(kLookSeenKey);
      final newest = _newestHere();
      // A newer version may have asked about more already.
      if (before is! int || before < newest) {
        await p.setInt(kLookSeenKey, newest);
      }
      await p.remove(kLookNewKey);
    } catch (_) {
      // Then it asks once more at the next start.
    }
  }
}

final lookIntroProvider = NotifierProvider<LookIntro, bool>(LookIntro.new);

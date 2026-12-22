/// "Choose how Airclone looks": who is asked, when, and what is suggested.
///
/// Asked once on a new install and once of everybody who already had Airclone,
/// and again only when there is something new to choose. The page itself is
/// `ui/look_intro.dart`, trying a look on is `look_preview.dart`.
///
/// **Adding a layout** takes its [AppLayout] and one row in [kLookRows].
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
  windows('Windows', Skin.windows),
  macos('macOS', Skin.macos),
  linux('Linux', Skin.gnome),
  other('', Skin.airclone);

  const LookSystem(this.label, this.skin);
  final String label;

  /// The skin that looks like its file manager. As [Skin.forHost].
  final Skin skin;
}

final lookSystemProvider = Provider<LookSystem>(
  (_) => switch (defaultTargetPlatform) {
    TargetPlatform.windows => LookSystem.windows,
    TargetPlatform.macOS => LookSystem.macos,
    TargetPlatform.linux => LookSystem.linux,
    _ => LookSystem.other,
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

/// What the page knows about one layout.
@immutable
class LookRow {
  const LookRow({
    required this.layout,
    required this.sentence,
    required this.drawing,
    this.suggestedOn = const {},
    this.suggestedForms = const {DeviceForm.desktop},
    this.preselectedForAll = false,
    this.news = const [],
  });

  final AppLayout layout;

  /// One plain sentence under the name.
  final String sentence;
  final LookDrawing drawing;

  /// Suggested on these systems, on [suggestedForms], and only where the layout
  /// is confirmed. Airclone is suggested everywhere else.
  final Set<LookSystem> suggestedOn;
  final Set<DeviceForm> suggestedForms;

  /// Where it is suggested it is also what the page opens on for people who
  /// already had Airclone, unless they have picked a layout before. Without it
  /// the page opens on what they have. Closing the page changes nothing either
  /// way.
  final bool preselectedForAll;

  /// When to ask people about it who have answered before. It counts only where
  /// the layout is confirmed.
  final List<LookNews> news;
}

/// The layouts on the page, in order, and the only list to edit for a new one.
///
/// When a layout becomes confirmed on another kind of device after this page
/// has shipped, add a [LookNews] with the next number for those forms, or
/// nobody who has answered will hear of it.
const List<LookRow> kLookRows = [
  LookRow(
    layout: AppLayout.airclone,
    sentence: 'The Airclone design. Works the same on every device.',
    drawing: drawAircloneLayout,
    // The page itself: everybody, once.
    news: [LookNews(1)],
  ),
  LookRow(
    layout: AppLayout.explorer,
    sentence: 'Arranged like Windows Explorer.',
    drawing: drawExplorerLayout,
    suggestedOn: {LookSystem.windows},
    preselectedForAll: true,
  ),
];

/// How far a layout is proven on a form: [AppLayout.statusOn].
typedef LookStatus = LayoutStatus Function(AppLayout layout, DeviceForm form);

LayoutStatus _statusOn(AppLayout layout, DeviceForm form) =>
    layout.statusOn(form);

/// Replaced only by tests, to stand in for layouts that do not exist yet and
/// for ones that are not confirmed yet.
final lookRowsProvider = Provider<List<LookRow>>((_) => kLookRows);
final lookStatusProvider = Provider<LookStatus>((_) => _statusOn);

/// A layout and the skin it wears.
typedef LookSuggestion = ({AppLayout layout, Skin skin});

/// What to suggest on this device. Pure - unit-tested.
LookSuggestion suggestLook(
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) {
  for (final row in rows) {
    if (row.suggestedOn.contains(system) &&
        row.suggestedForms.contains(form) &&
        statusOn(row.layout, form) == LayoutStatus.confirmed) {
      return (layout: row.layout, skin: row.layout.defaultSkin);
    }
  }
  return (
    layout: AppLayout.airclone,
    // The phone and TV shells and the Web UI have a grammar of their own.
    skin: form == DeviceForm.desktop ? system.skin : Skin.airclone,
  );
}

/// The layout the page opens on for someone who already had Airclone, or null
/// for what they have. [picked] is the layout stored for this device: a choice
/// they made is never replaced, not even one this version does not know. Pure -
/// unit-tested.
AppLayout? preselectedForExisting(
  LookSystem system,
  DeviceForm form, {
  required String? picked,
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) {
  if (picked != null) return null;
  final layout = suggestLook(
    system,
    form,
    rows: rows,
    statusOn: statusOn,
  ).layout;
  return rows.any((r) => r.layout == layout && r.preselectedForAll)
      ? layout
      : null;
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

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

  /// As [label], naming the kind of device where that says which one it is.
  String labelOn(DeviceForm form) => switch ((this, form)) {
    (_, DeviceForm.tv) => 'TV',
    (ios, DeviceForm.phone) => 'iPhone',
    (ios, DeviceForm.tablet) => 'iPad',
    _ => label,
  };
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
    this.tvSentence,
    required this.drawing,
    this.suggestedOn = const {},
    this.news = const [],
    this.isRetired = false,
  });

  final AppLayout layout;
  final Skin skin;
  Look get look => (layout: layout, skin: skin);

  final String name;

  /// The file manager it is modelled on: its second name, on a line of its own
  /// on the page.
  final String? modelledOn;
  String get fullName => modelledOn == null ? name : '$name (like $modelledOn)';

  /// One plain sentence under the names. It promises nothing the layout does not
  /// have yet.
  final String sentence;

  /// Instead of [sentence] on a television.
  final String? tvSentence;
  String sentenceOn(DeviceForm form) =>
      form == DeviceForm.tv ? tvSentence ?? sentence : sentence;

  final LookDrawing drawing;

  /// Suggested on these systems, where the layout is confirmed.
  final Set<LookSystem> suggestedOn;

  /// When to ask people about it who have answered before. It counts only where
  /// the layout is confirmed.
  final List<LookNews> news;

  /// Deprecated: once [defaultLook] is another one, only on offer to whoever has
  /// it, who keeps it until they choose another. Its code stays for now, and other
  /// layouts still stand on it where they are not finished.
  final bool isRetired;
}

/// The looks, in the order they are always shown, and the only list of them.
///
/// macOS and Linux get layouts of their own later. That changes [LookRow.layout]
/// here, with its sentence and drawing, and adds a [LookNews] with the next
/// number. So does a layout that becomes confirmed where people have already
/// answered, or they will not hear of it. Where it is the look meant for the
/// device it needs none: nobody has been asked there ([lookIsReady]).
const List<LookRow> kLookRows = [
  LookRow(
    layout: AppLayout.explorer,
    skin: Skin.windows,
    name: 'Windows Style',
    modelledOn: 'Windows Explorer',
    sentence: 'Arranged like it, in the colors and shapes of Windows.',
    drawing: drawExplorerLayout,
    suggestedOn: {LookSystem.windows, LookSystem.android},
  ),
  LookRow(
    layout: AppLayout.airclone,
    skin: Skin.macos,
    name: 'macOS Style',
    modelledOn: 'Finder',
    sentence:
        'macOS colors and shapes. Buttons and panels are where Airclone puts '
        'them.',
    drawing: drawAircloneLayout,
    suggestedOn: {LookSystem.macos, LookSystem.ios},
  ),
  LookRow(
    layout: AppLayout.airclone,
    skin: Skin.gnome,
    name: 'Linux Style',
    modelledOn: 'Nautilus',
    sentence:
        'Linux colors and shapes. Buttons and panels are where Airclone puts '
        'them.',
    drawing: drawAircloneLayout,
    suggestedOn: {LookSystem.linux},
  ),
  kAircloneLook,
];

/// Airclone's own design, which came before the others. Only the default while no
/// other look with a layout of its own is finished on the device.
const kAircloneLook = LookRow(
  layout: AppLayout.airclone,
  skin: Skin.airclone,
  name: 'Airclone',
  sentence: "Airclone's own arrangement, colors and shapes.",
  tvSentence: "Airclone's own colors and shapes, made for a remote control.",
  drawing: drawAircloneLayout,
  // The page itself: everybody, once.
  news: [LookNews(1)],
  isRetired: true,
);

/// How far a layout is proven on a form: [AppLayout.statusOn].
typedef LookStatus = LayoutStatus Function(AppLayout layout, DeviceForm form);

LayoutStatus _statusOn(AppLayout layout, DeviceForm form) =>
    layout.statusOn(form);

/// Replaced only by tests, to stand in for layouts that do not exist yet and
/// for ones that are not confirmed yet.
final lookRowsProvider = Provider<List<LookRow>>((_) => kLookRows);
final lookStatusProvider = Provider<LookStatus>((_) => _statusOn);

/// The look for everybody no other one is meant for: Windows Style, or Airclone's
/// where that is not finished. Pure - unit-tested.
LookRow defaultLook(
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) => rows.firstWhere(
  (row) =>
      row.layout == AppLayout.explorer &&
      statusOn(row.layout, form) == LayoutStatus.confirmed,
  orElse: () => kAircloneLook,
);

/// The looks to choose from on this device: those whose layout is confirmed, and
/// unfinished ones for someone who asked to see those. A retired one only while
/// it is the default here, or for who has it: they would not find it again, and
/// the page would open on another look, and show it, before they touched it.
final offeredLooksProvider = Provider<List<LookRow>>((ref) {
  final form = ref.watch(deviceFormProvider);
  final statusOn = ref.watch(lookStatusProvider);
  final experimental = ref.watch(showExperimentalLayoutsProvider);
  final rows = ref.watch(lookRowsProvider);
  final retires = !defaultLook(form, rows: rows, statusOn: statusOn).isRetired;
  // A new user wears it only until they have answered.
  final has = ref.watch(lookStartProvider)?.isNew ?? false
      ? null
      : ref.watch(currentLookProvider);
  return [
    for (final row in rows)
      if ((!row.isRetired || !retires || row.look == has) &&
          switch (statusOn(row.layout, form)) {
            LayoutStatus.confirmed => true,
            LayoutStatus.experimental => experimental,
            LayoutStatus.unsupported => false,
          })
        row,
  ];
});

/// What a new user has who closes the page without choosing, or null for what the
/// app wears without a choice, which is the Airclone design.
final newUserLookProvider = Provider<Look?>((ref) {
  final form = ref.watch(deviceFormProvider);
  final rows = ref.watch(lookRowsProvider);
  final statusOn = ref.watch(lookStatusProvider);
  if (defaultLook(form, rows: rows, statusOn: statusOn).isRetired) return null;
  return suggestLook(
    ref.watch(lookSystemProvider),
    form,
    rows: rows,
    statusOn: statusOn,
  ).look;
});

/// The look meant for this device, finished or not. A television has none of its
/// own and gets the default.
LookRow lookMeantFor(
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) => rows.firstWhere(
  (row) => form != DeviceForm.tv && row.suggestedOn.contains(system),
  orElse: () => defaultLook(form, rows: rows, statusOn: statusOn),
);

/// Whether the look meant for this device is finished on it.
///
/// Until it is, nobody is asked: the question comes only once, and agreeing with
/// what stands in for that look would count as having picked it for good. Pure -
/// unit-tested.
bool lookIsReady(
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) =>
    statusOn(
      lookMeantFor(system, form, rows: rows, statusOn: statusOn).layout,
      form,
    ) ==
    LayoutStatus.confirmed;

/// The look to suggest on this device. Pure - unit-tested.
LookRow suggestLook(
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) => lookIsReady(system, form, rows: rows, statusOn: statusOn)
    ? lookMeantFor(system, form, rows: rows, statusOn: statusOn)
    : defaultLook(form, rows: rows, statusOn: statusOn);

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
      : '${look.layout.label} with ${skin.name.replaceFirst(' Style', '')} colors';
}

/// Whether there is anything here that someone who answered revision [seen] has
/// not been asked about. Pure - unit-tested.
bool lookHasNews(
  int seen,
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) => lookNewest(system, form, rows: rows, statusOn: statusOn) > seen;

/// The newest revision someone here has been asked about by an answer now, 0
/// before [lookIsReady]. News of a layout that is not confirmed here yet, or for
/// other devices, was not on the page and must still be able to come. Pure -
/// unit-tested.
int lookNewest(
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LookStatus statusOn = _statusOn,
}) => !lookIsReady(system, form, rows: rows, statusOn: statusOn)
    ? 0
    : rows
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
    if (!due && (start?.isNew ?? false)) {
      // When there is something to ask, they will have had Airclone for a while.
      ref.read(layoutPreferencesProvider)?.remove(kLookNewKey).ignore();
    }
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
      // A newer version may have asked about more already, and before the look
      // for this device is ready nothing was asked.
      if (newest > (before is int ? before : 0)) {
        await p.setInt(kLookSeenKey, newest);
      }
      await p.remove(kLookNewKey);
    } catch (_) {
      // Then it asks once more at the next start.
    }
  }
}

final lookIntroProvider = NotifierProvider<LookIntro, bool>(LookIntro.new);

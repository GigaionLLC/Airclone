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
enum LookSystem { windows, macos, ios, linux, android }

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
    this.phoneSentence,
    this.tvSentence,
    required this.drawing,
    this.suggestedOn = const {},
    this.news = const [],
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

  /// Instead of [sentence] where the arrangement is another one.
  final String? phoneSentence;
  final String? tvSentence;
  String sentenceOn(DeviceForm form) => switch (form) {
    DeviceForm.phone => phoneSentence ?? sentence,
    DeviceForm.tv => tvSentence ?? sentence,
    _ => sentence,
  };

  final LookDrawing drawing;

  /// Suggested on these systems, where the layout is confirmed.
  final Set<LookSystem> suggestedOn;

  /// When to ask people about it who have answered before. It counts only where
  /// the layout is confirmed.
  final List<LookNews> news;
}

/// The looks, in the order they are always shown, and the only list of them.
///
/// No version that people have showed the page before all of these were on it, so
/// one question is enough. A layout that comes later, or becomes confirmed where
/// people have already answered, adds a [LookNews] with the next number, or they
/// will not hear of it. Where it is the look meant for the
/// device it needs none: nobody has been asked there ([lookIsReady]).
const List<LookRow> kLookRows = [
  LookRow(
    layout: AppLayout.explorer,
    skin: Skin.windows,
    name: 'Windows Style',
    modelledOn: 'Windows Explorer',
    sentence: 'Arranged like it, in the colors and shapes of Windows.',
    drawing: drawExplorerLayout,
    // Selected first on every system. The page asks everybody, so somebody on a
    // Mac who wants what they know picks it there.
    suggestedOn: {...LookSystem.values},
    // New users are asked once; the old-look removal is revision 2, decided by
    // [lookIntroAsk].
    news: [LookNews(1)],
  ),
  // Not offered in a build without the layout ([kMacLayoutInBuild]). In the Mac
  // App Store nothing compares it with a program of Apple.
  LookRow(
    layout: AppLayout.mac,
    skin: Skin.macos,
    name: 'macOS Style',
    modelledOn: kInMacAppStore ? null : 'Finder',
    sentence: kInMacAppStore
        ? 'Round buttons, and folders side by side in columns.'
        : 'Arranged like it, with folders side by side in columns.',
    phoneSentence: 'One page at a time, with large titles and a bar below.',
    tvSentence: 'The colors and shapes of macOS, made for a remote control.',
    drawing: drawMacLayout,
  ),
  LookRow(
    layout: AppLayout.linux,
    skin: Skin.gnome,
    name: 'Linux Style',
    modelledOn: 'Nautilus',
    sentence: 'Arranged like it, with one simple bar and large icons.',
    phoneSentence: 'Arranged like it, with one simple bar and a plain list.',
    tvSentence: 'The colors and shapes of GNOME, made for a remote control.',
    drawing: drawLinuxLayout,
  ),
];

/// Replaced only by tests, to stand in for looks that do not exist yet.
final lookRowsProvider = Provider<List<LookRow>>((_) => kLookRows);

/// The look for everybody no other one is meant for: Windows Style. Pure -
/// unit-tested. It is the fallback on every form, at every size.
LookRow defaultLook(
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LayoutStatusOn statusOn = layoutStatusOn,
}) => rows.firstWhere(
  (row) => row.layout == AppLayout.explorer,
  orElse: () => rows.first,
);

/// The looks to choose from on this device: those whose layout is confirmed, and
/// unfinished ones for someone who asked to see those.
final offeredLooksProvider = Provider<List<LookRow>>((ref) {
  final form = ref.watch(deviceFormProvider);
  final statusOn = ref.watch(layoutStatusProvider);
  final experimental = ref.watch(showExperimentalLayoutsProvider);
  final rows = ref.watch(lookRowsProvider);
  return [
    for (final row in rows)
      if (switch (statusOn(row.layout, form)) {
        LayoutStatus.confirmed => true,
        LayoutStatus.experimental => experimental,
        LayoutStatus.unsupported => false,
      })
        row,
  ];
});

/// What a new user has who closes the page without choosing, or null when the app
/// wears its default look, Windows Style.
final newUserLookProvider = Provider<Look?>((ref) {
  final form = ref.watch(deviceFormProvider);
  final rows = ref.watch(lookRowsProvider);
  final statusOn = ref.watch(layoutStatusProvider);
  return suggestLook(
    ref.watch(lookSystemProvider),
    form,
    rows: rows,
    statusOn: statusOn,
  ).look;
});

/// The look meant for this device, finished or not.
LookRow lookMeantFor(
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LayoutStatusOn statusOn = layoutStatusOn,
}) => rows.firstWhere(
  (row) => row.suggestedOn.contains(system),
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
  LayoutStatusOn statusOn = layoutStatusOn,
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
  LayoutStatusOn statusOn = layoutStatusOn,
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
  LayoutStatusOn statusOn = layoutStatusOn,
}) => rows
    .where(
      (row) => savedLayout != null
          ? row.look == now
          : row.skin == savedSkin &&
                statusOn(row.layout, form) == LayoutStatus.confirmed,
    )
    .firstOrNull;

/// A name for any look, also one that is no row, such as a style worn with
/// another style's colors.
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
  LayoutStatusOn statusOn = layoutStatusOn,
}) => lookNewest(system, form, rows: rows, statusOn: statusOn) > seen;

/// The newest revision someone here has been asked about by an answer now, 0
/// before [lookIsReady]. News of a layout that is not confirmed here yet, or for
/// other devices, was not on the page and must still be able to come. Pure -
/// unit-tested.
int lookNewest(
  LookSystem system,
  DeviceForm form, {
  List<LookRow> rows = kLookRows,
  LayoutStatusOn statusOn = layoutStatusOn,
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
  const LookStart({
    required this.isNew,
    required this.seen,
    this.layouts = const {},
    this.oldGoneForms = const {},
  });

  /// A first install. When in doubt it is not: an existing user is never shown
  /// anything other than what they have.
  final bool isNew;
  final int seen;

  /// What was stored under `layout_<form>` before the start migration rewrote
  /// old Airclone values. The question who is asked needs the old value.
  final Map<DeviceForm, String> layouts;

  /// Forms whose `airclone` was rewritten but whose old-look page has not been
  /// answered or closed yet.
  final Set<DeviceForm> oldGoneForms;

  String? layoutFor(DeviceForm form) => savedLayoutFor(form, layouts);
}

/// Whether [key] holds a layout, a skin or the theme. Those are only ever stored
/// because someone chose one.
bool _isLookKey(String key) =>
    key == 'skin' ||
    key == 'themeMode' ||
    key.startsWith('skin_') ||
    key.startsWith('layout_') ||
    key.startsWith('look_intro_old_gone_');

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
    final layouts = <DeviceForm, String>{
      for (final form in DeviceForm.values)
        if (prefs.get('layout_${form.name}') case final String name) form: name,
    };
    final oldGoneForms = <DeviceForm>{
      for (final form in DeviceForm.values)
        if (prefs.getBool(kLookOldGoneKey(form)) == true) form,
    };
    return LookStart(
      isNew: isNew,
      seen: seen is int ? seen : 0,
      layouts: layouts,
      oldGoneForms: oldGoneForms,
    );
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
  // The snapshot in [start] still says airclone. Rewriting the stored choice
  // here sets a marker that keeps the question open until the page is answered
  // or closed (a crash or a hidden start before that asks again on the next
  // start); answering removes it. Called from main() only after the headless,
  // CLI and Web UI-host branches have returned, so they neither rewrite nor
  // use up the question.
  if (prefs != null) await migrateOldLookPreferences(prefs);
  return start;
}

/// The revision stored when the normal page is answered (a new install, or the
/// chosen look in Settings).
const int kLookSeenRevision = 1;

/// The revision stored for the old look's removal page. 1.4.x already used 1,
/// so old-look users need 2 to be asked once more.
const int kOldLookGoneRevision = 2;

/// Who the "Choose how Airclone looks" page is due for in this start. Pure -
/// unit-tested. [savedLayout] is the layout stored for this form before the
/// start migration rewrote `airclone`.
enum LookIntroAsk { none, newInstall, oldLookGone }

LookIntroAsk lookIntroAsk({
  required String? savedLayout,
  required bool isNew,
  required int seen,
  bool oldLookGone = false,
}) {
  // A rewritten `airclone` (`layout_<form>` is already explorer) keeps a marker
  // until the page is answered or closed, so a crash or a hidden start before
  // that still asks on the next start.
  if (oldLookGone || savedLayout == 'airclone') {
    return seen < kOldLookGoneRevision
        ? LookIntroAsk.oldLookGone
        : LookIntroAsk.none;
  }
  if (savedLayout != null) return LookIntroAsk.none;
  if (isNew) {
    return seen < kLookSeenRevision
        ? LookIntroAsk.newInstall
        : LookIntroAsk.none;
  }
  return seen < kOldLookGoneRevision
      ? LookIntroAsk.oldLookGone
      : LookIntroAsk.none;
}

/// The marker saying the stored `airclone` layout of [form] was rewritten to
/// explorer, but the old-look page has not been answered or closed yet.
String kLookOldGoneKey(DeviceForm form) => 'look_intro_old_gone_${form.name}';

/// Whether [form] has the marker, with phone and tablet following each other
/// as the stored layout choice does.
bool oldLookGoneFor(DeviceForm form, Set<DeviceForm> marked) =>
    marked.contains(form) ||
    switch (form) {
      DeviceForm.phone => marked.contains(DeviceForm.tablet),
      DeviceForm.tablet => marked.contains(DeviceForm.phone),
      _ => false,
    };

/// What the question is for in this start. Pure decision above, with the
/// stored layout taken from [LookStart] before migration.
final lookIntroAskProvider = Provider<LookIntroAsk>((ref) {
  final start = ref.watch(lookStartProvider);
  if (start == null) return LookIntroAsk.none;
  final form = ref.watch(deviceFormProvider);
  final saved = start.layouts.isNotEmpty
      ? start.layoutFor(form)
      : savedLayoutFor(form, ref.watch(savedLayoutsProvider));
  return lookIntroAsk(
    savedLayout: saved,
    isNew: start.isNew,
    seen: start.seen,
    oldLookGone: oldLookGoneFor(form, start.oldGoneForms),
  );
});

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
  LookIntroAsk _dueAsk = LookIntroAsk.none;

  @override
  bool build() {
    final start = ref.watch(lookStartProvider);
    final ask = ref.watch(lookIntroAskProvider);
    final due =
        start != null &&
        ask != LookIntroAsk.none &&
        lookIsReady(
          ref.read(lookSystemProvider),
          ref.read(deviceFormProvider),
          rows: ref.read(lookRowsProvider),
          statusOn: ref.read(layoutStatusProvider),
        );
    if (due) _dueAsk = ask;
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
      if (seen is int && seen >= _neededRevision()) _close();
    } catch (_) {
      // Then what was read at the start stands.
    }
    return state;
  }

  int _newestHere() => lookNewest(
    ref.read(lookSystemProvider),
    ref.read(deviceFormProvider),
    rows: ref.read(lookRowsProvider),
    statusOn: ref.read(layoutStatusProvider),
  );

  int _askRevision() => switch (_dueAsk) {
    LookIntroAsk.oldLookGone => kOldLookGoneRevision,
    LookIntroAsk.newInstall => kLookSeenRevision,
    LookIntroAsk.none => 0,
  };

  int _neededRevision() => max(_newestHere(), _askRevision());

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
      final newest = max(_newestHere(), _askRevision());
      // A newer version may have asked about more already, and before the look
      // for this device is ready nothing was asked.
      if (newest > (before is int ? before : 0)) {
        await p.setInt(kLookSeenKey, newest);
      }
      for (final form in DeviceForm.values) {
        await p.remove(kLookOldGoneKey(form));
      }
      await p.remove(kLookNewKey);
    } catch (_) {
      // Then it asks once more at the next start.
    }
  }
}

final lookIntroProvider = NotifierProvider<LookIntro, bool>(LookIntro.new);

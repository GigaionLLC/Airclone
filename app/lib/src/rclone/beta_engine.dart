/// A beta of rclone that the user chose to run instead of the stable engine.
///
/// Everything about it is in the folder `engine-beta`, beside the one of the
/// stable engine, which is never touched: one folder for each version with the
/// program and its date, and `choice.json`, which says which one is used. That
/// file is the only place that knows, so that the app, a scheduled run and
/// `airclone --version` always agree.
///
/// rclone publishes no checksums for betas. What protects the user instead: the
/// file comes from [_host] over HTTPS and from nowhere else, its name is built
/// from a version that was checked strictly, and the program has to report
/// exactly that version before it is used.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../state/build_flavor.dart';
import '../state/host_platform.dart';
import 'rclone_engine.dart';
import 'engine_versions.dart';
import 'program_hash.dart';
import 'engine_version_source.dart';
import 'rclone_version.dart';
import 'startup_probe_memory.dart';

/// Where betas can be offered at all: only where Airclone may bring a program
/// of its own. A store or a Flatpak delivers the engine with the app, a phone
/// and the Mac App Store may not run one, and a browser has none.
bool betaEngineAllowedFor({
  required bool desktop,
  required bool storeManaged,
  required bool mayRunPrograms,
  required Map<String, String> environment,
}) =>
    desktop &&
    !storeManaged &&
    mayRunPrograms &&
    !runningInFlatpak(environment) &&
    (environment['SNAP'] ?? '').isEmpty;

/// The file beside a beta that says which one it is and when it was built. A
/// test release of Airclone has it beside the engine that it brings.
const kBetaNoteFile = 'rclone-beta.json';

/// Pinned independently in the app, never accepted from the download server.
bool pinnedArchiveMatches(
  PinnedEngineVersion pin,
  String triple,
  List<int> bytes,
) {
  final expected = pin.checksumFor(triple);
  return expected != null && sha256.convert(bytes).toString() == expected;
}

/// Why a beta is not used, in words for the user.
class BetaEngineError implements Exception {
  const BetaEngineError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The stable series 1.5.0 offered that this build no longer carries. Kept so
/// a saved choice can still be named in its one-time fallback notice.
const retiredEngineVersions = <String, String>{
  'v1.74': 'v1.74.4',
  'v1.73': 'v1.73.5',
};

/// What a saved series is called in a notice: its pinned version, the retired
/// version 1.5.0 shipped for it, or the series itself when it is unknown.
String engineVersionForSeries(String series) =>
    pinnedEngineForSeries(series)?.version ??
    retiredEngineVersions[series] ??
    series;

/// What `choice.json` says.
@immutable
class BetaChoice {
  const BetaChoice({
    this.version,
    this.series,
    this.left,
    this.why,
    this.told = false,
    this.agreed = false,
    this.hash,
  });

  factory BetaChoice._read(Object? data) {
    if (data is! Map) return const BetaChoice();
    String? name(Object? v) => v is String ? betaVersionName(v) : null;
    String? series(Object? v) =>
        v is String &&
            RegExp(r'^v\d+\.\d+$').hasMatch(v) &&
            v != currentEngineVersion.series
        ? v
        : null;
    return BetaChoice(
      version: name(data['version']),
      series: series(data['series']),
      left: switch (data['left']) {
        final String s when name(s) != null => name(s),
        final String s when RegExp(r'^v\d+\.\d+(?:\.\d+)?$').hasMatch(s) => s,
        _ => null,
      },
      why: switch (data['why']) {
        final String s => s,
        _ => null,
      },
      hash: switch (data['sha256']) {
        final String s => s,
        _ => null,
      },
      told: data['told'] == true,
      agreed: data['agreed'] == true,
    );
  }

  /// The beta to use, as [betaVersionName] writes it. Null for stable.
  final String? version;

  /// Requested stable series, such as `v1.75`; null means current/recommended.
  final String? series;

  /// The beta that Airclone stopped using by itself, and the reason.
  final String? left;
  final String? why;

  /// The SHA256 of the chosen beta's program as it was when it was downloaded.
  final String? hash;

  /// Whether the user has seen that.
  final bool told;

  /// Whether the user has read what a beta is and wanted one.
  final bool agreed;

  Map<String, Object> _json() => {
    'version': ?version,
    'series': ?series,
    'left': ?left,
    'why': ?why,
    'sha256': ?hash,
    if (told) 'told': true,
    if (agreed) 'agreed': true,
  };
}

/// The choice of the engine, and the engines it can be. Betas and the download
/// of an older one are done here; an older one can instead come from another
/// [EngineVersionSource], and then nothing is downloaded.
class BetaEngines {
  BetaEngines(this.root, {String? triple, EngineVersionSource? source})
    : _triple = triple ?? RcloneEngine.targetTriple(),
      _delivered = source;

  final Directory root;

  final EngineVersionSource? _delivered;

  /// Where an older engine comes from here.
  EngineDelivery get delivery =>
      _delivered?.delivery ?? EngineDelivery.download;

  /// The program of [pin], if this installation has it.
  Future<String?> installedProgram(PinnedEngineVersion pin) async {
    if (_delivered case final source?) return source.installedProgram(pin);
    final path = stableProgramPath(pin);
    return await File(path).exists() && await intact(path) ? path : null;
  }

  /// The librclone of [pin] for the engine inside the app. Null where this
  /// installation has none: nothing downloads a library.
  Future<String?> installedLibrary(PinnedEngineVersion pin) async {
    if (_delivered case final CheckedEngineSource source) {
      return source.installedLibrary(pin);
    }
    return null;
  }

  /// `windows-amd64` and so on, as in the names of the downloads.
  final String _triple;

  static bool get allowedHere => betaEngineAllowedFor(
    desktop: HostPlatform.isDesktop,
    storeManaged: HostPlatform.isDesktop && RcloneEngine.isStoreManaged(),
    mayRunPrograms: subprocessAllowedHere,
    environment: HostPlatform.environment,
  );

  /// Where an older engine comes from when it is not downloaded.
  static EngineVersionSource? Function() platformSource = deliveredEngineSource;

  /// Whether a version may be chosen here. [allowedHere] is about betas only.
  static bool get canChooseHere =>
      allowedHere || (platformSource()?.canChoose ?? false);

  /// Null where nothing can be chosen.
  static Future<BetaEngines?> here() async {
    if (!canChooseHere) return null;
    try {
      final support = await getApplicationSupportDirectory();
      return BetaEngines(
        Directory(_in(support.path, 'engine-beta')),
        source: platformSource(),
      );
    } catch (_) {
      return null;
    }
  }

  static const _host = 'beta.rclone.org';
  static const _maxText = 4 * 1024;
  static const _maxZip = 150 * 1024 * 1024;
  static const _maxProgram = 400 * 1024 * 1024;
  static const _patience = Duration(seconds: 30);

  @visibleForTesting
  static http.Client Function() newClient = http.Client.new;

  /// Asks a program which rclone it is.
  @visibleForTesting
  static Future<String?> Function(String path, {Duration timeout}) askVersion =
      RcloneEngine.binaryVersion;

  static String _in(String folder, String name) =>
      '$folder${HostPlatform.pathSeparator}$name';

  static String get _program =>
      HostPlatform.isWindows ? 'rclone.exe' : 'rclone';

  /// [version] is always one that [betaVersionName] gave.
  String programPath(String version) => _in(_in(root.path, version), _program);

  String stableProgramPath(PinnedEngineVersion pin) =>
      _in(_in(root.path, 'stable-${pin.version}'), _program);

  // --- The choice ------------------------------------------------------------

  File get _choice => File(_in(root.path, 'choice.json'));

  /// Stable when there is none, or it cannot be read.
  Future<BetaChoice> choice() async {
    try {
      return BetaChoice._read(jsonDecode(await _choice.readAsString()));
    } catch (_) {
      return const BetaChoice();
    }
  }

  Future<void> _write(BetaChoice choice) async {
    await root.create(recursive: true);
    final next = File('${_choice.path}.new');
    await next.writeAsString(jsonEncode(choice._json()), flush: true);
    await next.rename(_choice.path);
  }

  Future<void> choose(String version) async => _write(
    BetaChoice(version: version, agreed: true, hash: await _noted(version)),
  );

  File _note(String version) =>
      File(_in(_in(root.path, version), 'program.sha256'));

  /// The hash of the beta [version] as it was when it was downloaded.
  Future<String?> _noted(String version) async {
    try {
      return (await _note(version).readAsString()).trim();
    } catch (_) {
      return null;
    }
  }

  /// Whether the program at [path] still has the bytes that it is known by. It
  /// is asked before every start of a program that was downloaded here.
  ///
  /// For an older series the hash is in the app. For a beta nothing is pinned:
  /// it is the one noted at the download, which finds a damaged or swapped file
  /// but not somebody who can write the note as well. A beta without a note,
  /// from before there was one, is not checked. A [CheckedEngineSource] checks
  /// its own. Nor is any program from elsewhere: the current one that came with
  /// Airclone, or one of the user's own.
  Future<bool> intact(String path) async {
    if (_delivered case final CheckedEngineSource source
        when !await source.intact(path)) {
      return false;
    }
    for (final pin in pinnedEngineVersions) {
      if (path != stableProgramPath(pin)) continue;
      final expected = pin.programSha256[_triple];
      return expected != null && await hashOf(path) == expected;
    }
    final chosen = await choice();
    final beta = File(
      path,
    ).parent.uri.pathSegments.lastWhere((s) => s.isNotEmpty, orElse: () => '');
    if (betaVersionName(beta) != beta || path != programPath(beta)) return true;
    final expected =
        (chosen.version == beta ? chosen.hash : null) ?? await _noted(beta);
    return expected == null || await hashOf(path) == expected;
  }

  /// [intact], also where nothing can be chosen.
  static Future<bool> mayStart(String path) async {
    // Also with the list of the included engines gone, when there is no choice.
    if (platformSource() case final CheckedEngineSource source
        when !await source.intact(path)) {
      return false;
    }
    return await (await here())?.intact(path) ?? true;
  }

  /// The SHA256 of a file, not on the thread that draws. Null when it cannot be
  /// read. A file is read once in each process of the app, see [ProgramHashes].
  @visibleForTesting
  static Future<String?> Function(String path) hashOf = ProgramHashes.of;

  Future<void> chooseSeries(String series) async {
    if (pinnedEngineForSeries(series) == null ||
        series == currentEngineVersion.series) {
      throw const BetaEngineError('This rclone series is not offered.');
    }
    await _write(BetaChoice(series: series));
  }

  /// Back to stable. With [because] it was Airclone that decided it, which the
  /// user has to be told. The program stays, for the next time.
  Future<void> leave({String? because}) async {
    final now = await choice();
    if (now.version == null &&
        now.series == null &&
        because == null &&
        now.left == null) {
      return;
    }
    final series = now.series;
    await _write(
      BetaChoice(
        left: because == null
            ? null
            : now.version ??
                  (series == null ? null : engineVersionForSeries(series)),
        why: because,
        agreed: now.agreed,
      ),
    );
  }

  /// The user was told. Settings goes on showing it until [leave].
  Future<void> markTold() async {
    final now = await choice();
    if (now.left == null || now.told) return;
    await _write(
      BetaChoice(left: now.left, why: now.why, told: true, agreed: now.agreed),
    );
  }

  /// The program of the chosen beta, if there is one and it is still there.
  Future<String?> chosenProgram() async {
    final selected = await choice();
    final pin = pinnedEngineForSeries(selected.series ?? '');
    if (pin != null) {
      return installedProgram(pin);
    }
    final version = selected.version;
    if (version == null) return null;
    final path = programPath(version);
    return await File(path).exists() && await intact(path) ? path : null;
  }

  /// Whether the program is there, runs, and is [version].
  Future<bool> works(
    String version, {
    StartupProbeMemory? startupMemory,
  }) async {
    final path = programPath(version);
    if (await File(path).exists() && !await intact(path)) return false;
    Future<String?> probe() => askVersion(path, timeout: _patience);
    final reported = await (startupMemory?.version(path, probe) ?? probe());
    return reported == 'rclone $version';
  }

  Future<bool> worksStable(
    PinnedEngineVersion pin, {
    StartupProbeMemory? startupMemory,
  }) async {
    final path = await installedProgram(pin);
    if (path == null) return false;
    Future<String?> probe() => askVersion(path, timeout: _patience);
    return await (startupMemory?.version(path, probe) ?? probe()) ==
        'rclone ${pin.version}';
  }

  /// The library of [pin] is here and has the bytes our build wrote down for
  /// it. It is not opened here: the engine start does that, after
  /// [BetaEngines.mayStart].
  Future<bool> worksLibrary(PinnedEngineVersion pin) async {
    final path = await installedLibrary(pin);
    return path != null && await mayStart(path);
  }

  /// Makes [pin] something that [installedProgram] finds.
  Future<void> installStable(
    PinnedEngineVersion pin, {
    void Function(String message)? onStatus,
  }) async {
    if (pin.version == currentEngineVersion.version ||
        pinnedEngineForSeries(pin.series) != pin) {
      throw const BetaEngineError('This rclone version is not offered.');
    }
    if (await worksStable(pin)) return;
    if (_delivered case final source?) {
      await source.makeAvailable(pin, onStatus: onStatus);
      if (await worksStable(pin)) return;
      throw BetaEngineError('rclone ${pin.version} did not start.');
    }
    await _download(pin, onStatus: onStatus);
  }

  /// The same staging and version probe as a beta, with a pinned hash from our
  /// release list. The server's own checksum file cannot authorize its bytes.
  Future<void> _download(
    PinnedEngineVersion pin, {
    void Function(String message)? onStatus,
  }) async {
    final expected = pin.checksumFor(_triple);
    if (expected == null) {
      throw const BetaEngineError(
        'This computer has no pinned rclone download.',
      );
    }
    final folder = 'rclone-${pin.version}-$_triple';
    onStatus?.call('Downloading rclone ${pin.version}…');
    final (zip, _) = await _get(
      '/${pin.version}/$folder.zip',
      _maxZip,
      host: 'downloads.rclone.org',
    );
    if (!pinnedArchiveMatches(pin, _triple, zip)) {
      throw const BetaEngineError(
        'The rclone download failed the pinned SHA256 check. Nothing changed.',
      );
    }
    final program = await Isolate.run(() => _unpack(zip, '$folder/$_program'));
    if (program == null) {
      throw const BetaEngineError(
        'The verified download has no rclone program.',
      );
    }
    if (sha256.convert(program).toString() != pin.programSha256[_triple]) {
      throw const BetaEngineError(
        'The rclone program failed the pinned SHA256 check. Nothing changed.',
      );
    }
    final part = Directory(_in(root.path, 'stable-${pin.version}.part'));
    await _delete(part);
    try {
      await part.create(recursive: true);
      final path = _in(part.path, _program);
      await File(path).writeAsBytes(program, flush: true);
      if (!HostPlatform.isWindows) await Process.run('chmod', ['+x', path]);
      final says = await askVersion(path, timeout: _patience);
      if (says != 'rclone ${pin.version}') {
        throw BetaEngineError(
          'The download reports ${says ?? 'no version'}, not '
          '${pin.version}. Nothing changed.',
        );
      }
      final done = Directory(_in(root.path, 'stable-${pin.version}'));
      await _delete(done);
      await _rename(part, done.path);
    } on FileSystemException catch (e) {
      throw BetaEngineError(
        'The rclone download could not be saved: ${e.message}',
      );
    } finally {
      await _delete(part);
    }
  }

  // --- The download ----------------------------------------------------------

  /// The newest beta there is.
  static Future<String> newest() async {
    final (body, _) = await _get('/version.txt', _maxText);
    final version = betaVersionName(utf8.decode(body, allowMalformed: true));
    if (version == null) {
      throw const BetaEngineError(
        "rclone's server did not say which beta is the newest. Try again "
        'later.',
      );
    }
    return version;
  }

  /// Downloads [version] and checks it. Afterwards it is in a folder of its own
  /// and nothing uses it yet.
  Future<void> install(
    String version, {
    void Function(String message)? onStatus,
  }) async {
    if (betaVersionName(version) != version) {
      throw const BetaEngineError(kBetaVersionHint);
    }
    final label = engineLabel(version);
    if (!RcloneEngine.meetsMinRclone(version)) {
      throw BetaEngineError(
        '$label is too old. Airclone needs rclone '
        '${RcloneEngine.minRcloneVersion} or newer.',
      );
    }
    if (await works(version)) return;

    onStatus?.call('Downloading $label…');
    final folder = 'rclone-$version-$_triple';
    final (zip, built) = await _get(
      '/$version/$folder.zip',
      _maxZip,
      missing:
          '$label was not found for this computer. rclone removes old betas '
          'after a while, so try the newest one.',
    );
    onStatus?.call('Checking $label…');
    final inZip = '$folder/$_program';
    final Uint8List? program;
    try {
      program = await Isolate.run(() => _unpack(zip, inZip));
    } catch (_) {
      throw const BetaEngineError('The download is damaged. Try again.');
    }
    if (program == null) {
      throw const BetaEngineError(
        'There is no rclone in the download, so it is not used.',
      );
    }

    // Under another name until it has shown that it is the right one.
    final part = Directory(_in(root.path, '$version.part'));
    await _delete(part);
    try {
      await part.create(recursive: true);
      final path = _in(part.path, _program);
      await File(path).writeAsBytes(program, flush: true);
      if (!HostPlatform.isWindows) {
        await Process.run('chmod', ['+x', path]);
      }
      final says = await askVersion(path, timeout: _patience);
      if (says == null) {
        throw BetaEngineError('$label does not run on this computer.');
      }
      if (says != 'rclone $version') {
        throw BetaEngineError(
          'The download says that it is "$says" and not $version, so it is '
          'not used.',
        );
      }
      await File(
        _in(part.path, 'program.sha256'),
      ).writeAsString(sha256.convert(program).toString());
      await File(_in(part.path, kBetaNoteFile)).writeAsString(
        jsonEncode({
          'version': version,
          if (built != null) 'built': built.toIso8601String().substring(0, 10),
        }),
      );
      final done = Directory(_in(root.path, version));
      await _delete(done);
      await _rename(part, done.path);
    } on FileSystemException catch (e) {
      throw BetaEngineError(
        '$label could not be saved: ${e.osError?.message ?? e.message}',
      );
    } finally {
      await _delete(part);
    }
  }

  static Uint8List? _unpack(Uint8List zip, String name) {
    final entry = ZipDecoder().decodeBytes(zip).findFile(name);
    if (entry == null || !entry.isFile || entry.size > _maxProgram) return null;
    return entry.content;
  }

  /// Removes every beta but [version], as far as none of them is running.
  Future<void> removeOthers(String version) async {
    try {
      await for (final entry in root.list(followLinks: false)) {
        final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        // Nothing that Airclone did not put there.
        if (entry is Directory &&
            name != version &&
            betaVersionName(name) == name) {
          await _delete(entry);
        }
      }
    } catch (_) {
      // They only take up space.
    }
  }

  static Future<void> _delete(Directory folder) async {
    try {
      if (await folder.exists()) await folder.delete(recursive: true);
    } catch (_) {}
  }

  /// Windows holds on to a program for a moment after it has ended.
  static Future<void> _rename(Directory from, String to) async {
    for (var left = 10; ; left--) {
      try {
        await from.rename(to);
        return;
      } on FileSystemException {
        if (left == 0) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }

  /// What is at [path] on rclone's server for betas, and when it was put there.
  static Future<(Uint8List, DateTime?)> _get(
    String path,
    int max, {
    String? missing,
    String host = _host,
  }) async {
    const tooBig = BetaEngineError(
      'The download is far bigger than rclone is, so it was stopped.',
    );
    final client = newClient();
    try {
      var url = Uri.https(host, path);
      for (var hops = 0; hops < 4; hops++) {
        final reply = await client
            .send(http.Request('GET', url)..followRedirects = false)
            .timeout(_patience);
        if (reply.statusCode >= 300 && reply.statusCode < 400) {
          final next = url.resolve(reply.headers['location'] ?? '');
          if (next.scheme != 'https' ||
              next.host != host ||
              next.port != 443 ||
              next.userInfo.isNotEmpty) {
            throw const BetaEngineError(
              "rclone's server pointed to another address, so the download was "
              'stopped.',
            );
          }
          url = next;
          continue;
        }
        if (reply.statusCode == 404 && missing != null) {
          throw BetaEngineError(missing);
        }
        if (reply.statusCode != 200) {
          throw BetaEngineError(
            "rclone's server for betas answered with an error "
            '(${reply.statusCode}). Try again later.',
          );
        }
        if ((reply.contentLength ?? 0) > max) throw tooBig;
        final bytes = BytesBuilder(copy: false);
        await for (final part in reply.stream.timeout(_patience)) {
          bytes.add(part);
          if (bytes.length > max) throw tooBig;
        }
        return (bytes.takeBytes(), _date(reply.headers['last-modified']));
      }
      throw const BetaEngineError(
        "rclone's server for betas sent Airclone in circles. Try again later.",
      );
    } on BetaEngineError {
      rethrow;
    } catch (_) {
      throw const BetaEngineError(
        "rclone's server for betas could not be reached. Check your internet "
        'connection and try again.',
      );
    } finally {
      client.close();
    }
  }

  static DateTime? _date(String? header) {
    if (header == null) return null;
    try {
      return HttpDate.parse(header);
    } catch (_) {
      return null;
    }
  }

  // --- The date --------------------------------------------------------------

  /// When the beta that reports [version] was built. Null for a stable engine
  /// and when nothing says so.
  static Future<DateTime?> builtOn(String? version) async {
    final name = version == null ? null : betaVersionName(version);
    if (name == null) return null;
    final betas = await here();
    for (final folder in [
      if (betas != null) _in(betas.root.path, name),
      ?_appFolder,
    ]) {
      final note = await betaNoteIn(folder);
      if (note?.version == name) return note?.built;
    }
    return null;
  }

  /// Where a test release has its engine.
  static String? get _appFolder => HostPlatform.isDesktop
      ? File(Platform.resolvedExecutable).parent.path
      : null;

  /// The beta that Airclone runs, for `airclone --version`: the version and its
  /// date. Null for a stable engine. Starts no engine, and asks a program for
  /// its version only in a test release, where the note can be one that an
  /// older installation left behind. [ownPath] is the program named in Settings.
  static Future<String?> inUse({String? ownPath}) async {
    final betas = await here();
    final choice = await betas?.choice();
    final pin = pinnedEngineForSeries(choice?.series ?? '');
    if (betas != null && pin != null) {
      final here =
          await betas.worksStable(pin) || await betas.worksLibrary(pin);
      return here
          ? '${pin.version} (chosen older series, released ${pin.released})'
          : '${currentEngineVersion.version} (chosen ${pin.version} is missing; '
                'using current stable)';
    }
    if (betas != null && choice?.series != null) {
      final version = engineVersionForSeries(choice!.series!);
      return '${currentEngineVersion.version} (chosen $version is not '
          'included; using current stable)';
    }
    if (betas != null && await betas.chosenProgram() != null) {
      final version = choice?.version;
      return engineLabelInFull(version, built: await builtOn(version));
    }
    final app = _appFolder;
    if (app == null || await betaNoteIn(app) == null) return null;
    final path = await RcloneEngine.findStable(overridePath: ownPath);
    final says = path == null ? null : await askVersion(path);
    if (says == null || !RcloneVersion.parse(says)!.isBeta) return null;
    final version = says.replaceFirst('rclone ', '');
    return engineLabelInFull(version, built: await builtOn(version));
  }
}

/// What [kBetaNoteFile] in [folder] says. Null without one.
Future<({String version, DateTime? built})?> betaNoteIn(String folder) async {
  try {
    final data = jsonDecode(
      await File(BetaEngines._in(folder, kBetaNoteFile)).readAsString(),
    );
    if (data is! Map) return null;
    final version = betaVersionName('${data['version']}');
    if (version == null) return null;
    return (version: version, built: DateTime.tryParse('${data['built']}'));
  } catch (_) {
    return null;
  }
}

/// What to type.
const kBetaVersionHint =
    'Type the whole version, for example 1.77.0-beta.10947.8c7410122.';

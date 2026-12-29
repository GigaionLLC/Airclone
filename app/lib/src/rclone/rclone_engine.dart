import 'dart:async';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart' show WindowsChildJob;
import 'package:airclone_rc/startup_trace.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../native/native_probes.dart';
import '../state/build_flavor.dart';
import '../state/host_platform.dart';
import 'beta_engine.dart';
import 'rclone_version.dart';
import 'startup_probe_memory.dart';

/// Locates — and, on first run, downloads + verifies — the `rclone` binary used by
/// the desktop [HttpRcloneClient]. Mirrors the provisioning design in
/// `wiki/core/08-core-architecture.md` (download → SHA256-verify → extract).
class RcloneEngine {
  /// The engine to run: the beta that was chosen in Settings, or [findStable].
  /// The beta comes before [overridePath], because it is the later choice.
  static Future<String?> findExisting({String? overridePath}) async =>
      await (await BetaEngines.here())?.chosenProgram() ??
      await findStable(overridePath: overridePath);

  /// Resolution order for an existing binary:
  ///   1. explicit override (settings) — passed in by the caller,
  ///   2. Android: the engine bundled in the APK (nothing else can exist),
  ///   3. the app-managed engine dir (where an in-app engine update lands),
  ///   4. a binary bundled beside the app (every desktop build now ships one —
  ///      see [bundledDesktopBinary]),
  ///   5. `rclone` on the system PATH.
  ///
  /// Between the managed and the bundled engine, the NEWER one wins. The
  /// managed dir used to win outright, so that a user-initiated "update engine"
  /// took precedence over the engine the app shipped with. But the bundled
  /// engine moves forward with every app update and the managed one does not:
  /// a user who once pressed "update" to get 1.74.x kept running it forever,
  /// past every later release that bundled a security fix (1.75.1's archive
  /// zip-slip among them). Now both are asked for their version when both
  /// exist; a tie, or a bundled engine that cannot say, keeps the managed one,
  /// which is the old behaviour. See [pickNewerEngine]. Whether an update is
  /// even *offered* is a separate question — see [isStoreManaged].
  static Future<String?> findStable({
    String? overridePath,
    StartupProbeMemory? startupMemory,
  }) async {
    if (overridePath != null && overridePath.isNotEmpty) {
      if (await File(overridePath).exists()) return overridePath;
    }
    if (HostPlatform.isAndroid) return bundledAndroidBinary();
    // A build that may not spawn - Mac App Store, iOS - has no use for a binary
    // it could never execute: resolveEngineMode forces the in-process library
    // for it regardless of what is found. Searching anyway is not merely
    // wasted work. Step 5 below is `Process.run('which', ...)`, and a build
    // whose review notes say it spawns no processes should not be reaching for
    // posix_spawn at startup, sandbox-denied or not.
    if (!subprocessAllowedHere) return null;
    final managedPath = await _managedBinaryPath();
    final managed = await File(managedPath).exists() ? managedPath : null;
    final bundled = await bundledDesktopBinary();
    if (managed != null && bundled != null) {
      Future<String?> version(String path) =>
          startupMemory?.version(path, () => binaryVersion(path)) ??
          binaryVersion(path);
      final versions = await Future.wait([version(managed), version(bundled)]);
      final chosen = pickNewerEngine(
        managedVersion: versions[0],
        bundledVersion: versions[1],
      );
      return chosen == EngineSource.bundled ? bundled : managed;
    }
    if (managed != null) return managed;
    if (bundled != null) return bundled;

    final onPath = await _whichRclone();
    return onPath;
  }

  /// A desktop rclone binary that ships *inside* the app package, placed beside
  /// the app executable. Every desktop build now bundles one (CI drops a
  /// SHA256-verified `rclone.exe` into the Release dir before packaging; see
  /// release.yml), so first run never has to download the engine. This reports
  /// only *whether such a binary is present to use* — it says nothing about
  /// whether an in-app engine update is allowed; that is [isStoreManaged] (the
  /// Store/MSIX build must not download executable code at runtime).
  /// Desktop-only; returns null when absent or on any error.
  static Future<String?> bundledDesktopBinary() async {
    if (HostPlatform.isAndroid || HostPlatform.isIOS) return null;
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final name = HostPlatform.isWindows ? 'rclone.exe' : 'rclone';
      final path = '$exeDir${HostPlatform.pathSeparator}$name';
      return await File(path).exists() ? path : null;
    } catch (_) {
      return null;
    }
  }

  /// Whether the engine actually running is the one that came with Airclone.
  ///
  /// "Bundled with the app" in Settings only says a Store/Flathub build cannot
  /// update its engine; the About line must be true of the running engine too.
  /// True for the in-process library (phones, Mac App Store, or chosen on a
  /// computer) and Android's APK engine; on a computer true only when the
  /// running binary is the bundled one, not a beta, a downloaded/updated
  /// engine, or a program named in Settings. Never true in the Web UI, where
  /// the engine runs on the host.
  static bool engineIsBuiltIn({
    required bool isWeb,
    required bool inProcess,
    required bool isAndroid,
    required bool isBeta,
    required String? runningPath,
    required String? bundledPath,
    required String? overridePath,
  }) {
    if (isWeb) return false;
    if (inProcess) return true;
    if (isAndroid) return true;
    if (isBeta) return false;
    if (runningPath == null || bundledPath == null) return false;
    if (!_sameProgramPath(runningPath, bundledPath)) return false;
    final named = _cleanProgramPath(overridePath ?? '');
    if (named.isNotEmpty && _sameProgramPath(named, runningPath)) return false;
    return true;
  }

  static String _cleanProgramPath(String path) {
    final text = path.trim();
    return text.length > 1 && text.startsWith('"') && text.endsWith('"')
        ? text.substring(1, text.length - 1).trim()
        : text;
  }

  static bool _sameProgramPath(String a, String b) {
    try {
      final pa = File(_cleanProgramPath(a)).absolute.path;
      final pb = File(_cleanProgramPath(b)).absolute.path;
      return HostPlatform.isWindows
          ? pa.toLowerCase() == pb.toLowerCase()
          : pa == pb;
    } catch (_) {
      return false;
    }
  }

  /// Whether this is the packaged Microsoft Store (MSIX) build, which must never
  /// download or update the engine at runtime — the Store forbids downloading
  /// executable code, and it refreshes the bundled engine when the app itself
  /// updates. The Inno installer and portable zip share the *identical* compiled
  /// executable with the MSIX (the MSIX just repackages the desktop build via
  /// `msix:create --build-windows false`), so nothing at compile time tells them
  /// apart — but the Windows `GetCurrentPackageFullName` API can: it returns
  /// `APPMODEL_ERROR_NO_PACKAGE` for the unpackaged builds and success for the
  /// MSIX. Non-Windows is never Store-packaged today; a future macOS App Store
  /// (sandboxed) build would need its OWN check added here before it may ship,
  /// since a sandbox likewise forbids downloading + exec'ing an engine. Cached —
  /// packaging state cannot change within a run.
  static bool isStoreManaged() => _storeManaged ??= _detectStoreManaged();

  static bool? _storeManaged;

  // A marked Flathub build joins the MSIX. It must not fetch and execute rclone
  // from downloads.rclone.org: Flathub builds from source and delivers updates
  // itself, and a downloaded engine outranks the bundled one, so a single
  // download would silently replace what Flathub reviewed.
  //
  // An UNMARKED Flatpak - the GitHub-release bundle - is deliberately not here.
  // It is a direct download and may update its engine like any other.
  static bool _detectStoreManaged() =>
      isWindowsPackagedApp() || kFlathubChannel;

  /// The rclone executable that ships inside the APK as a per-ABI jniLib named
  /// `librclone.so` (see dev/android/build-rclone.ps1). The installer extracts
  /// it to `nativeLibraryDir` — the one location Android permits exec() from —
  /// whose path only the platform side knows.
  static Future<String?> bundledAndroidBinary() async {
    try {
      const channel = MethodChannel('airclone/native');
      final dir = await channel.invokeMethod<String>('nativeLibraryDir');
      if (dir == null || dir.isEmpty) return null;
      final path = '$dir/librclone.so';
      return await File(path).exists() ? path : null;
    } catch (_) {
      return null;
    }
  }

  /// Detects whether the rclone config is encrypted **out-of-band** — by reading the
  /// config file header, never by an RC call (a locked config hangs `config/get` and
  /// `--ask-password=false` crashes rclone). See `wiki/core/15-security.md`.
  ///
  /// When the app manages the config location itself (Android passes `--config`
  /// explicitly), [configPath] skips the `rclone config file` probe and reads
  /// that file directly.
  static Future<bool> isConfigEncrypted(
    String rclonePath, {
    String? configPath,
    StartupProbeMemory? startupMemory,
    bool standardUnixSearch = false,
  }) async {
    if (configPath != null) {
      return await readConfigEncryption(configPath) ?? false;
    }
    Future<String?> resolve() => _probeConfigPath(rclonePath);
    if (startupMemory != null) {
      return await startupMemory.configEncryption(
            rclonePath,
            HostPlatform.environment,
            resolve,
            standardUnixSearch: standardUnixSearch,
          ) ??
          false;
    }
    return await readConfigEncryption(await resolve()) ?? false;
  }

  static Future<String?> _probeConfigPath(String rclonePath) async {
    try {
      startupMark('rclone config file');
      final res = await Process.run(rclonePath, ['config', 'file']);
      if (res.exitCode != 0) return null;
      final lines = (res.stdout as String)
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty);
      return lines.lastOrNull;
    } catch (_) {
      return null;
    }
  }

  /// We know the default search policy for the binaries Airclone supplies.
  static Future<bool> usesStandardUnixConfigSearch(String program) async =>
      (HostPlatform.isLinux || HostPlatform.isMacOS) &&
      (program == await _managedBinaryPath() ||
          program == await bundledDesktopBinary());

  /// Returns a usable rclone path, downloading the verified latest release into the
  /// app-managed engine dir if none is found. [onStatus] receives human-readable steps.
  static Future<String> ensureInstalled({
    String? overridePath,
    void Function(String message)? onStatus,
  }) async {
    final existing = await findExisting(overridePath: overridePath);
    if (existing != null) return existing;
    return downloadLatest(onStatus: onStatus);
  }

  /// Downloads + verifies the latest rclone and installs it as the managed
  /// engine in one step. Safe only when no engine is running from that path —
  /// use it for the FIRST install ([ensureInstalled]). To update a running
  /// engine, stage first, stop it, then [installStaged]; see
  /// `EngineController.updateEngine`.
  static Future<String> downloadLatest({
    void Function(String)? onStatus,
  }) async {
    final staged = await downloadLatestToStaging(onStatus: onStatus);
    final path = await installStaged(staged, onStatus: onStatus);
    onStatus?.call('Engine ready.');
    return path;
  }

  /// Downloads the latest official rclone, verifies its SHA-256 (fail-closed —
  /// throws a [StateError] if the checksum can't be fetched, parsed, or matched
  /// rather than installing an unverified engine), and extracts the binary to a
  /// STAGING path beside the managed engine. Returns that staging path.
  ///
  /// Deliberately does not touch the managed binary: on Windows the running
  /// engine holds its own executable open, so writing it in place fails with
  /// "used by another process" — which is exactly what made the in-app engine
  /// update always fail once an engine had been downloaded.
  static Future<String> downloadLatestToStaging({
    void Function(String)? onStatus,
  }) async {
    if (HostPlatform.isAndroid) {
      // No downloadable engine exists for Android (and exec from app storage is
      // forbidden anyway) — the binary must come bundled in the APK.
      throw StateError('The bundled rclone engine is missing from this build.');
    }
    // The packaged Microsoft Store (MSIX) build must never download + exec rclone
    // at runtime — the Store forbids downloading executable code and refreshes the
    // bundled engine when the app updates. Every desktop build now bundles the
    // engine, so *presence of a bundled binary* is no longer the signal (that
    // would wrongly block the zip/installer from updating too); the signal is "am
    // I the packaged Store build?" ([isStoreManaged], via GetCurrentPackageFullName
    // — the MSIX shares the compiled exe with the installer, so nothing at compile
    // time distinguishes them). Unpackaged builds fall through and may update.
    if (isStoreManaged()) {
      // Store-agnostic now that Flathub can land here: naming the Microsoft
      // Store to a Linux user would be the same kind of false statement the
      // Flatpak fix exists to remove.
      throw StateError(
        'This build is managed by its store — the bundled rclone engine '
        'updates when the app itself updates.',
      );
    }
    final triple = targetTriple();
    onStatus?.call('Resolving latest rclone version…');
    final version = await _latestVersion();

    final base = 'https://downloads.rclone.org/$version';
    final zipName = 'rclone-$version-$triple.zip';
    final binInZip = HostPlatform.isWindows ? 'rclone.exe' : 'rclone';

    onStatus?.call('Downloading $zipName…');
    final zipBytes = await _getBytes('$base/$zipName');

    onStatus?.call('Verifying checksum…');
    // Fail-closed: an engine we cannot verify is never installed. Any failure
    // to fetch OR parse the official SHA256SUMS aborts the install with an
    // actionable error rather than silently trusting the bytes we just pulled.
    final String sumsBody;
    try {
      sumsBody = await _getString('$base/SHA256SUMS');
    } catch (e) {
      throw StateError(
        'could not verify the download — refusing to install an unverified '
        'engine (fetching the checksum list failed: $e)',
      );
    }
    final expected = parseSha256Sums(sumsBody, zipName);
    if (expected == null) {
      throw StateError(
        'could not verify the download — refusing to install an unverified '
        'engine (no checksum for $zipName in the release SHA256SUMS)',
      );
    }
    final actual = sha256.convert(zipBytes).toString();
    if (expected.toLowerCase() != actual.toLowerCase()) {
      throw StateError(
        'rclone checksum mismatch (expected $expected, got $actual)',
      );
    }

    onStatus?.call('Extracting engine…');
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final entry = archive.files.firstWhere(
      (f) => f.isFile && _basename(f.name) == binInZip,
      orElse: () => throw StateError('rclone binary not found in archive'),
    );

    final destDir = Directory(await _engineDir());
    await destDir.create(recursive: true);
    // Written to a STAGING file, never straight to the managed binary: on
    // Windows a running executable is locked, so overwriting the engine while
    // it is serving would fail with "used by another process". The caller stops
    // the engine and then calls [installStaged].
    final stagedPath = await _stagedBinaryPath();
    final out = File(stagedPath);
    await out.writeAsBytes(entry.content as List<int>, flush: true);
    if (!HostPlatform.isWindows) {
      await Process.run('chmod', ['+x', stagedPath]);
    }
    onStatus?.call('Downloaded rclone $version.');
    return stagedPath;
  }

  /// Swaps a [downloadLatestToStaging] result into place as the managed engine.
  ///
  /// MUST be called with the engine stopped — Windows will not let a running
  /// executable be replaced. The previous binary is kept as `.old` so
  /// [rollbackEngine] can put it back if the new one fails to start; call
  /// [discardPreviousEngine] once the new engine is up.
  ///
  /// Returns the managed binary path.
  static Future<String> installStaged(
    String stagedPath, {
    void Function(String)? onStatus,
  }) async {
    onStatus?.call('Installing engine…');
    final managed = await _managedBinaryPath();
    await swapEngineBinary(staged: stagedPath, managed: managed);
    if (!HostPlatform.isWindows) {
      await Process.run('chmod', ['+x', managed]);
    }
    return managed;
  }

  /// Restores the binary saved by [installStaged]. Used when the freshly
  /// installed engine fails to start. No-op when there is no backup.
  static Future<void> rollbackEngine() async =>
      restoreEngineBackup(await _managedBinaryPath());

  /// Deletes the [installStaged] backup after the new engine has started.
  static Future<void> discardPreviousEngine() async =>
      discardEngineBackup(await _managedBinaryPath());

  // ── the binary swap, parameterised so it is testable ──────────────────────
  //
  // Split out from the three methods above because those need path_provider to
  // resolve the managed path, which a plain unit test has no plugin for. These
  // take both paths explicitly and so run against real temp files — which
  // matters most for the rollback path, which otherwise only ever executes
  // when a release of rclone is broken.

  /// Moves [staged] into place as [managed], keeping the previous binary as
  /// `<managed>.old` so [restoreEngineBackup] can undo it. If the move fails
  /// the previous binary is put straight back, so a failed swap never leaves
  /// the app with no engine at all.
  @visibleForTesting
  static Future<void> swapEngineBinary({
    required String staged,
    required String managed,
  }) async {
    final backup = File('$managed.old');
    final current = File(managed);

    if (await backup.exists()) await _quietDelete(backup);
    if (await current.exists()) {
      // Rename rather than delete: recoverable if the new engine won't run.
      await _renameWithRetry(current, '$managed.old');
    }
    try {
      await _renameWithRetry(File(staged), managed);
    } catch (_) {
      if (await backup.exists()) {
        try {
          await backup.rename(managed);
        } catch (_) {
          /* nothing more we can do */
        }
      }
      rethrow;
    }
  }

  /// Puts `<managed>.old` back as [managed]. No-op without a backup.
  @visibleForTesting
  static Future<void> restoreEngineBackup(String managed) async {
    final backup = File('$managed.old');
    if (!await backup.exists()) return;
    await _quietDelete(File(managed));
    try {
      await _renameWithRetry(backup, managed);
    } catch (_) {
      // Leave the backup in place; better a stale .old on disk than throwing
      // from a recovery path.
    }
  }

  /// Drops `<managed>.old`.
  @visibleForTesting
  static Future<void> discardEngineBackup(String managed) async =>
      _quietDelete(File('$managed.old'));

  /// Windows can hold a handle on a just-exited process's image for a moment,
  /// so a rename immediately after `quit()` can still fail. Retry briefly
  /// rather than reporting a failure the user can only fix by waiting.
  static Future<void> _renameWithRetry(File from, String to) async {
    Object? last;
    for (var attempt = 0; attempt < 10; attempt++) {
      try {
        await from.rename(to);
        return;
      } catch (e) {
        last = e;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
    throw StateError('could not replace the engine binary: $last');
  }

  static Future<void> _quietDelete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {
      // Locked or already gone — callers treat this as best-effort.
    }
  }

  static Future<String> _stagedBinaryPath() async {
    final dir = await _engineDir();
    final name = HostPlatform.isWindows ? 'rclone.exe.new' : 'rclone.new';
    return '$dir${HostPlatform.pathSeparator}$name';
  }

  // ── internals ──────────────────────────────────────────────────────────────

  static Future<String> _engineDir() async {
    final support = await getApplicationSupportDirectory();
    return '${support.path}${HostPlatform.pathSeparator}engine';
  }

  static Future<String> _managedBinaryPath() async {
    final dir = await _engineDir();
    final name = HostPlatform.isWindows ? 'rclone.exe' : 'rclone';
    return '$dir${HostPlatform.pathSeparator}$name';
  }

  /// rclone's release triple, e.g. `windows-amd64`, `osx-arm64`, `linux-amd64`.
  static String targetTriple() {
    final os = HostPlatform.isWindows
        ? 'windows'
        : HostPlatform.isMacOS
        ? 'osx'
        : 'linux';
    final abi = nativeAbiName(); // e.g. windows_x64, macos_arm64
    final arch = abi.endsWith('arm64')
        ? 'arm64'
        : abi.endsWith('x64')
        ? 'amd64'
        : 'amd64';
    return '$os-$arch';
  }

  static Future<String> _latestVersion() async {
    final body = await _getString('https://downloads.rclone.org/version.txt');
    final m = RegExp(r'v\d+\.\d+\.\d+').firstMatch(body);
    if (m == null) throw StateError('could not parse rclone version: "$body"');
    return m.group(0)!;
  }

  /// The latest official rclone version available for download (e.g. `v1.74.4`).
  /// Wraps the internal `version.txt` probe so callers (the settings "check for
  /// updates" affordance) can query the newest release without downloading it.
  static Future<String> latestAvailableVersion() => _latestVersion();

  /// Extracts the SHA-256 hex digest for [zipName] from an rclone `SHA256SUMS`
  /// file body (lines of `<64-hex>  <filename>`). Pure + network-free so it is
  /// unit-testable. Returns null when the body has no entry for [zipName] or the
  /// matching line is malformed (non-64-hex digest) — [downloadLatest] treats a
  /// null as "unverifiable" and refuses to install (fail-closed).
  static String? parseSha256Sums(String sumsBody, String zipName) {
    for (final line in sumsBody.split('\n')) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length < 2) continue;
      // Second field is the filename; a leading `*` marks binary mode in some
      // sha256sum outputs (rclone's are plain, but tolerate it). Match exactly
      // so a shorter name can't accidentally hit a longer entry.
      final name = parts[1].replaceFirst(RegExp(r'^[*./]+'), '');
      if (name != zipName) continue;
      final hash = parts.first.toLowerCase();
      if (RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) return hash;
    }
    return null;
  }

  /// Which of two present engines [findStable] should run.
  ///
  /// The bundled one only when it is STRICTLY newer. A managed engine that
  /// cannot report a version (a broken download) loses to a bundled one that
  /// can; if neither can, nothing is known and the managed one keeps its old
  /// precedence.
  @visibleForTesting
  static EngineSource pickNewerEngine({
    required String? managedVersion,
    required String? bundledVersion,
  }) {
    final m = managedVersion == null
        ? null
        : RcloneVersion.parse(managedVersion);
    final b = bundledVersion == null
        ? null
        : RcloneVersion.parse(bundledVersion);
    if (b == null) return EngineSource.managed;
    if (m == null) return EngineSource.bundled;
    return compareRcloneVersions(bundledVersion!, managedVersion!) > 0
        ? EngineSource.bundled
        : EngineSource.managed;
  }

  /// The version [path] reports (`rclone version`'s first line, e.g.
  /// `rclone v1.75.1`), or null when it cannot be run or says nothing usable.
  ///
  /// Bounded: a binary that hangs is killed after [timeout] rather than
  /// holding up engine start.
  static Future<String?> binaryVersion(
    String path, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      startupMark('rclone version');
      final proc = await Process.start(path, const [
        'version',
      ], runInShell: false);
      WindowsChildJob.adopt(proc.pid);
      unawaited(proc.stderr.drain<void>());
      final out = proc.stdout
          .transform(systemEncoding.decoder)
          .join()
          .timeout(timeout);
      final String text;
      try {
        text = await out;
      } on TimeoutException {
        proc.kill();
        return null;
      }
      await proc.exitCode.timeout(timeout, onTimeout: () => -1);
      // Not always the first line: a script around rclone may say something
      // before it.
      for (final line in text.split('\n').map((l) => l.trim())) {
        if (line.startsWith('rclone v') && RcloneVersion.parse(line) != null) {
          return line;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// The first release with both the archive escape fix and correct transfer
  /// byte accounting. Older releases fail an extraction with the hard size
  /// limit, even for a valid archive; they also lack later link fixes.
  ///
  /// NOT the hard floor: [minRcloneVersion] is still what the engine refuses
  /// to start below. Raising that would strand anyone whose engine comes from
  /// PATH or an older managed download - on a Store or Flatpak build there is
  /// no in-app download to get them out. Instead the one feature the advisory
  /// cannot safely complete, extracting an archive, is refused below this version,
  /// and Settings says why.
  // Older releases double-count bytes during archive extraction and do not
  // include the local-link fixes in 1.76.1. A hard transfer limit then aborts
  // even a small valid archive, so do not offer extraction on those engines.
  static const secureRcloneVersion = '1.76.1';

  /// True when [reported] is at least [secureRcloneVersion]. Unparseable or
  /// unknown counts as NOT secure, the same fail-closed stance as
  /// [meetsMinRclone].
  static bool meetsSecureRclone(String? reported) {
    if (reported == null || RcloneVersion.parse(reported) == null) return false;
    return compareRcloneVersions(reported, secureRcloneVersion) >= 0;
  }

  /// The minimum rclone version Airclone supports. Older engines miss RC methods
  /// we rely on and carry the published rclone RC CVEs called out in
  /// `dev/backlog/feature-backlog.md`. The min-version gate refuses to run below
  /// this; keep it in sync with `.github/workflows/release.yml`'s RCLONE_VERSION.
  static const minRcloneVersion = '1.73.5';

  /// Compares two rclone versions, tolerant of the `v`/`rclone ` prefixes. A
  /// beta is older than the release it leads to, and betas of one release go by
  /// their number. Returns `<0` if `a < b`, `0` if equal, `>0` if `a > b`.
  /// Unparseable input on either side yields 0 (callers that must not proceed
  /// on garbage should check parseability first, e.g. via [meetsMinRclone]).
  static int compareRcloneVersions(String a, String b) {
    final pa = RcloneVersion.parse(a);
    final pb = RcloneVersion.parse(b);
    return pa == null || pb == null ? 0 : pa.compareTo(pb);
  }

  /// True when [reported] is at least [minRcloneVersion]. An unparseable version
  /// is treated as NOT meeting the minimum (fail-closed — we would rather prompt
  /// an engine update than run a build we cannot vet).
  static bool meetsMinRclone(String reported) {
    if (RcloneVersion.parse(reported) == null) return false;
    return compareRcloneVersions(reported, minRcloneVersion) >= 0;
  }

  static Future<String?> _whichRclone() async {
    try {
      final cmd = HostPlatform.isWindows ? 'where' : 'which';
      final res = await Process.run(cmd, ['rclone']);
      if (res.exitCode == 0) {
        final out = (res.stdout as String).trim();
        if (out.isNotEmpty) return out.split('\n').first.trim();
      }
    } catch (_) {
      /* not on PATH */
    }
    return null;
  }

  static Future<List<int>> _getBytes(String url) async {
    final res = await http.get(Uri.parse(url));
    if (res.statusCode != 200) {
      throw StateError('GET $url failed (${res.statusCode})');
    }
    return res.bodyBytes;
  }

  static Future<String> _getString(String url) async {
    final res = await http.get(Uri.parse(url));
    if (res.statusCode != 200) {
      throw StateError('GET $url failed (${res.statusCode})');
    }
    return res.body;
  }

  static String _basename(String path) =>
      path.replaceAll('\\', '/').split('/').last;
}

/// Where [RcloneEngine.findStable] found the engine, when it had a choice.
enum EngineSource { managed, bundled }

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:meta/meta.dart' show visibleForTesting;

import '../startup_trace.dart';
import 'engine_exit.dart';
import 'job_expiry_sweep.dart';
import 'oauth_flow.dart';
import 'platform.dart';
import 'rclone_client.dart';
import 'rclone_command.dart';
import 'log_redaction.dart';
import 'rclone_log.dart';
import 'windows_child_job.dart';

/// RC methods Airclone calls on its OWN initiative to find out what a backend
/// can do — never because the user asked for anything.
///
/// Both callers already swallow a failure and degrade honestly
/// (`remote_about.dart` shows no storage totals, `remote_features.dart` hides
/// capability-gated actions), so an error from one is a NORMAL outcome for a
/// backend that lacks the feature, not a fault.
const Set<String> _capabilityProbeMethods = {
  'operations/about',
  'operations/fsinfo',
};

/// Whether a line the `rcd` child wrote is worth RETAINING on a release build.
///
/// Every line is drained regardless — see [HttpRcloneClient._drainChildOutput],
/// where draining is a deadlock fix, not a logging feature. This only decides
/// what is kept: rclone's own severity prefix, because at high user verbosity
/// (-vv / --dump) it echoes request headers carrying the rc credentials, and a
/// bug report must never carry those.
///
/// Capability probes are then filtered back OUT. A real report from the field
/// opened with:
///
///     ERROR : rc: "operations/about": error: Encrypted drive 'X:' doesn't
///     support about
///
/// which is simply what crypt-over-S3 says when asked for a quota it has no
/// concept of — working as designed, already handled, and the first thing the
/// reader of that report had to dismiss. A problem report exists to make a real
/// problem findable, so an expected outcome must not sit at the top of it
/// wearing the word ERROR.
///
/// Matched on the METHOD NAME rather than on the message ("doesn't support"),
/// deliberately, on both sides: it survives rclone rewording the sentence, and
/// it cannot swallow the same wording when it describes something the USER
/// asked for and did not get. Kept a pure top-level function so it is
/// unit-testable in isolation.
///
/// A request the CLIENT cancelled is filtered out the same way (#39). Playing a
/// video streams it with range requests, and every seek, and closing the
/// player, cancels the one in flight. rclone logs each at ERROR:
///
///     ERROR : Films/a.mpg: Didn't finish writing GET request (wrote
///     18284544/3404988416 bytes): context canceled
///
/// A 3 GB file seeked a few times filled a field report with these, and none
/// was a failure. Matched on the error itself, `context canceled`, which Go
/// reports only for a cancellation; a timeout is `context deadline exceeded`
/// and a broken read is an I/O error, and both are still kept.
bool isEngineFailureLine(String line) {
  if (!line.contains('ERROR') && !line.contains('CRITICAL')) return false;
  for (final probe in _capabilityProbeMethods) {
    if (line.contains('rc: "$probe"')) return false;
  }
  if (line.trimRight().endsWith('context canceled')) return false;
  return true;
}

/// Whether a line that rclone words as an error is only something to know:
/// the storage keeps no extra file attributes, so rclone stops asking for them.
/// Nothing fails; Android says it at the first picture that is shown.
bool isEngineNoticeLine(String line) => _noXattrs.hasMatch(line);

final RegExp _noXattrs = RegExp(r'xattrs not supported - disabling: [^:]*$');

/// Whether a drained line is rclone's crypt "I could not decrypt this name"
/// notice, e.g.
///
///     NOTICE: 5etumoc8orqj4ia13cu8c9tu58: Skipping undecryptable file name: …
///
/// It is the ONLY signal that a listing was silently shortened, which is what
/// [HttpRcloneClient.onUndecryptableName] exists to hand to a host: a user
/// looking at a folder that reports itself empty deserves to be told why.
///
/// Matched on rclone's fixed phrase rather than on severity, deliberately: the
/// line is a NOTICE, so both the debug early-return and the release
/// ERROR/CRITICAL filter in [HttpRcloneClient._onEngineLine] would drop it. It
/// is counted BEFORE either of them, never after.
bool isUndecryptableNameLine(String line) => _undecryptableName.hasMatch(line);

/// `file` for objects, `dir` for directories — rclone words the two separately
/// and a folder of undecryptable directories is the case that renders as a
/// completely empty pane.
final RegExp _undecryptableName = RegExp(
  r'Skipping undecryptable (file|dir) name',
);

/// RC methods that are safe to send a SECOND time.
///
/// A dropped keep-alive socket fails before any response byte arrives, so the
/// request most likely never ran — but "most likely" is not a good enough
/// reason to repeat a call that moves data. This is therefore an allowlist of
/// methods that only READ: repeating one can, at worst, waste a round trip.
///
/// Everything that copies, deletes, mounts, writes config or starts a job is
/// deliberately absent. A doubled `operations/copyfile` is a far worse outcome
/// than an error the caller can see and retry deliberately.
bool isRetryableRcMethod(String method) => _readOnlyRcMethods.contains(method);

/// A tag that is safe as a file-name prefix and as a Basic-auth username — no
/// separator, no colon, nothing a path or a header would have to escape.
final RegExp _tagShape = RegExp(r'^[A-Za-z0-9_-]{1,32}$');

const Set<String> _readOnlyRcMethods = {
  'core/version',
  'core/stats',
  'core/transferred',
  'core/memstats',
  'core/group-list',
  'config/listremotes',
  'config/get',
  'config/dump',
  'config/paths',
  'config/providers',
  'operations/list',
  'operations/about',
  'operations/fsinfo',
  'operations/stat',
  'mount/listmounts',
  'mount/types',
  'vfs/stats',
  'job/status',
  'job/list',
  'options/get',
  'rc/list',
};

/// Runs [send], and on a CONNECTION-level failure retries it exactly once when
/// [method] is safe to repeat.
///
/// The failure this exists for was reported from the field as a single line:
///
///     ClientException: Connection closed before full header was received
///
/// — a keep-alive socket that died before the response started. It self-healed
/// on the next 1 Hz stats poll, which is precisely why it is worth handling:
/// the same race on a call the USER made surfaces as a failed listing or a
/// failed copy, with no poller to quietly try again a second later.
///
/// A [TimeoutException] is NOT retried. A timeout means the engine took the
/// request and did not answer in 30s; sending a second copy piles work onto an
/// engine already struggling, which is the opposite of help.
///
/// [onTransportFailure] is told what happened either way — `recovered: true`
/// when the retry rescued it — so a self-healing blip and a real outage are
/// distinguishable in a bug report instead of looking identical.
Future<T> sendWithConnectionRetry<T>(
  String method,
  Future<T> Function() send, {
  void Function(Object error, {required bool recovered})? onTransportFailure,
}) async {
  try {
    return await send();
  } on TimeoutException catch (e) {
    onTransportFailure?.call(e, recovered: false);
    rethrow;
  } on Object catch (e) {
    if (!isRetryableRcMethod(method)) {
      onTransportFailure?.call(e, recovered: false);
      rethrow;
    }
    try {
      final out = await send();
      onTransportFailure?.call(e, recovered: true);
      return out;
    } on Object catch (e2) {
      onTransportFailure?.call(e2, recovered: false);
      rethrow;
    }
  }
}

/// Desktop [RcloneClient]: spawns `rclone rcd` bound to loopback with per-session
/// credentials, and drives it over HTTP. See `wiki/core/08-core-architecture.md` §3.
class HttpRcloneClient
    implements
        RcloneClient,
        RcloneCommandHost,
        ObjectUploader,
        AuthUrlObserver {
  HttpRcloneClient({
    required this.instanceTag,
    required this.rclonePath,
    this.configPath,
    this.configPassword,
    this.extraArgs = const <String>[],
    this.extraEnv = const <String, String>{},
    this.logSink = discardRcloneLog,
    this.onUndecryptableName,
    this.echoEngineLines = false,
    this.requestTimeout = const Duration(seconds: 30),
    this.sweepsBlocked,
    this.parentEnvironment,
    @visibleForTesting this.jobSweepFactory,
  }) : assert(
         _tagShape.hasMatch(instanceTag),
         'instanceTag must be a short filename-safe token: $instanceTag',
       );

  /// Whether the finished-job sweep must wait now (the Web UI is on: its pages
  /// follow their own jobs).
  final bool Function()? sweepsBlocked;

  /// Test seam for the parent environment of a command child.
  final Map<String, String>? parentEnvironment;

  /// Test seam for a sweep with a fake clock or other thresholds. Null builds
  /// the normal one: 32 MiB, 30 s for 45 s, normal value 24h.
  final RcJobExpirySweep Function(
    RcJobSweepSend send,
    bool Function()? sweepsBlocked,
  )?
  jobSweepFactory;

  /// Names this host's `rcd` children apart from every other host's.
  ///
  /// **Required, with no default, on purpose.** It is the prefix of the PID
  /// markers and the lock in the system temp dir, and the reaper kills the PID
  /// in every marker it matches once it holds that lock. Two different apps
  /// sharing a tag therefore means one of them SIGKILLs the other's live
  /// engine. Airclone passes `'airclone'`, which is what its markers have
  /// always been called, so an orphan left by an older version is still reaped.
  ///
  /// Also used for the rc username and the upload multipart boundary, neither
  /// of which leaves this process's loopback socket.
  final String instanceTag;

  /// Path to the rclone binary. Finding, downloading and updating one is the
  /// host's job — this package ships none and looks for none.
  final String rclonePath;

  /// How long a single rc call may take before it is abandoned.
  ///
  /// This is a TRANSPORT timeout, not a patience setting: rclone answers most
  /// rc calls immediately because anything long-running belongs in a job. If
  /// you are raising this to wait out a copy or a `check` over a big tree, the
  /// call wants `_async` and `job/status` instead ([RcOptions.async]) — raise
  /// it for a backend that is genuinely slow to answer, not to hold a socket
  /// open across work. `core/command` streaming has no timeout at all, by
  /// design; see [commandStream].
  final Duration requestTimeout;

  /// Optional explicit `--config` path; null uses rclone's default.
  final String? configPath;

  /// Config-encryption password, passed via `RCLONE_CONFIG_PASS` (never persisted,
  /// never on the command line). Null for unencrypted configs.
  final String? configPassword;

  /// User-supplied global flags appended to the `rcd` command line (advanced).
  /// Already tokenized argv-style. The rc binding/auth flags above always win.
  final List<String> extraArgs;

  /// Additional environment for the `rcd` child (e.g. Android's TMPDIR /
  /// RCLONE_LOCAL_NO_SET_MODTIME). RCLONE_CONFIG_PASS always wins over this.
  final Map<String, String> extraEnv;

  /// Where engine events go. Defaults to discarding them.
  ///
  /// Only what [_onEngineLine] and [_noteTransportFailure] have already decided
  /// to keep is sent here — never the raw child output, which can carry the rc
  /// credentials at high verbosity.
  final RcloneLogSink logSink;

  /// Called when the engine reports a name it could not decrypt, once per such
  /// line. A crypt remote with the wrong password lists as an EMPTY folder, and
  /// this is the only signal that a listing was silently shortened — the host
  /// decides what to tell the user. See [isUndecryptableNameLine].
  final void Function()? onUndecryptableName;

  /// Print every drained engine line to stdout. **Development only.**
  ///
  /// Off by default, and it must stay that way for anything shipped: at high
  /// verbosity (`-vv`, `--dump`) rclone echoes request headers carrying this
  /// session's rc credentials, and this path prints lines unfiltered.
  /// Airclone passes `kDebugMode`.
  final bool echoEngineLines;

  Process? _process;
  int? _port;
  String? _authHeader;

  /// This session's rc password, kept so engine output can be checked for it
  /// before anyone sees the line. It is already in memory inside [_authHeader];
  /// holding it separately is what makes redaction possible.
  String? _rcPass;
  String? _version;
  bool _quitting = false;
  RcJobExpirySweep? _jobSweep;
  // Created on demand and CLOSED when the engine stops, rather than living as
  // long as the object. One client per process is fine for an app that starts
  // one engine and keeps it; a host that creates and quits clients — a test
  // suite, a CLI doing a few operations, a server handling a request — leaked
  // a connection pool every time, because nothing ever closed this.
  http.Client? _http;

  http.Client get _client => _http ??= http.Client();

  /// Sign-in URLs seen in the engine's own output, for the engines that cannot
  /// simply be asked (see [AuthUrlObserver]).
  ///
  /// Never closed. [restart] is quit-then-start on the SAME client, so closing
  /// it on quit would leave a restarted engine with a dead stream and a sign-in
  /// that silently never produces a link. A broadcast controller with no
  /// listeners drops what it is given, which is the behaviour wanted anyway.
  final _authUrls = StreamController<Uri>.broadcast();

  @override
  Stream<Uri> get authUrls => _authUrls.stream;

  /// Fires if the rcd child exits without [quit] being called (crash, OOM
  /// kill). The owner surfaces it and offers a restart; [lastExit] says why.
  void Function()? onDied;

  /// The most recent exit Airclone did not ask for, classified, or null since
  /// the last [start]. Set before [onDied] fires, so the owner can tell "the OS
  /// closed it in the background" from a crash.
  EngineExit? get lastExit => _lastExit;
  EngineExit? _lastExit;

  Uri _uri(String method) => Uri.parse('http://127.0.0.1:$_port/$method');

  /// The literal strings that must never reach a sink: this session's rc
  /// password, the base64 `user:pass` blob it travels in (what `--dump headers`
  /// actually prints), and the config password if one was supplied.
  List<String> get _sessionSecrets => [
    ?_rcPass,
    ?_authHeader?.replaceFirst('Basic ', ''),
    if (configPassword != null && configPassword!.isNotEmpty) configPassword!,
  ];

  /// Marker recording the PID of the `rcd` child WE spawned, so a fresh launch
  /// can reap a leftover from a force-killed prior run.
  ///
  /// Named for OUR OWN process id. It used to be one shared file, which made
  /// running two copies of Airclone actively destructive: the second one read
  /// the marker the first had written and killed the first one's live engine,
  /// then overwrote the marker so the first one's clean exit deleted a record
  /// that now pointed at the second one's child. One file per owner means two
  /// instances cannot confuse each other's children.
  File get _markerFile =>
      File('${_markerDir.path}/${instanceTag}_rcd_$pid.pid');

  /// Where the markers and the lock live: [reapMarkerDir].
  Directory get _markerDir => reapMarkerDir();

  /// Held for this process's lifetime while we are the only Airclone running.
  ///
  /// Reaping is only ever safe when nothing else owns a live engine, and
  /// "is another copy of this app running?" is exactly what an advisory file
  /// lock answers — without enumerating processes, and correctly on all three
  /// desktops.
  RandomAccessFile? _reapLock;

  File get _reapLockFile => File('${_markerDir.path}/${instanceTag}_rcd.lock');

  /// Best-effort kill of `rcd` children orphaned by a hard exit.
  ///
  /// Runs ONLY when we can take the exclusive lock, i.e. when no other Airclone
  /// is running. If another instance holds it, every marker on disk belongs to
  /// a live sibling and killing any of them would break a window the user is
  /// looking at. When we do hold it, any marker present is an orphan by
  /// definition — nobody else is alive to own one — so all of them are reaped,
  /// not just the most recent.
  ///
  /// Skipped on Android: systemTemp resolves to /data/local/tmp (not
  /// app-writable), and Android kills the app's process group anyway.
  ///
  /// A marker only says "this PID was our engine once". PIDs are recycled, and
  /// on Linux the markers used to sit in the shared /tmp where any account
  /// could plant one, so every PID is checked with [looksLikeOurRcd] - is it
  /// still an `rclone rcd` of ours? - before anything is killed.
  Future<void> _reapPreviousRcd() async {
    if (EnginePlatform.isAndroid) return;
    Future<void> killIfOurs(int p) async {
      if (await looksLikeOurRcd(p, tag: instanceTag)) {
        Process.killPid(p, ProcessSignal.sigkill);
      }
    }

    _reapLock = await reapOrphanedRcd(
      tag: instanceTag,
      tempDir: _markerDir,
      lockFile: _reapLockFile,
      ownPid: pid,
      kill: killIfOurs,
    );
    // Linux moved its markers out of /tmp. Markers an earlier version left
    // there are still reaped - under THAT location's lock, so an older copy of
    // Airclone that is still running (and holding it) keeps its engine.
    final legacy = Directory(Directory.systemTemp.path);
    if (_reapLock != null && legacy.path != _markerDir.path) {
      final legacyLock = await reapOrphanedRcd(
        tag: instanceTag,
        tempDir: legacy,
        lockFile: File('${legacy.path}/${instanceTag}_rcd.lock'),
        ownPid: pid,
        kill: killIfOurs,
      );
      try {
        legacyLock
          ?..unlockSync()
          ..closeSync();
      } catch (_) {
        /* best-effort */
      }
    }
  }

  /// Release the single-instance lock, if we took it.
  void _releaseReapLock() {
    final lock = _reapLock;
    _reapLock = null;
    if (lock == null) return;
    try {
      lock.unlockSync();
    } catch (_) {
      /* ignore */
    }
    try {
      lock.closeSync();
    } catch (_) {
      /* ignore */
    }
  }

  /// Asked before anything is done that goes to the files, and throws to refuse
  /// it: with the rc method and its parameters, a command as `core/command`.
  Future<void> Function(String method, Map<String, dynamic> params)? before;

  /// Asked before the program is started, or starts itself again for a command,
  /// and throws when it may not be.
  Future<void> Function()? beforeProcess;

  /// Streams straight through to `operations/uploadfile`. No temp file: the
  /// bytes go from the browser's socket to the engine's socket, so a 40GB upload
  /// needs 40GB of destination and nothing else.
  ///
  /// The multipart envelope is built by hand because `dart:io`'s HttpClient has
  /// no multipart support and the alternative is buffering the whole body to
  /// hand to a helper — which is the one thing this method exists to avoid.
  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    await before?.call('operations/uploadfile', {'fs': fs, 'remote': remote});
    final port = _port;
    final auth = _authHeader;
    if (port == null || auth == null) {
      throw StateError('The rclone engine is not running.');
    }
    // The last path segment is the file name; everything before it is the
    // destination directory, which is what rclone wants in `remote`.
    final slash = remote.lastIndexOf('/');
    final dir = slash < 0 ? '' : remote.substring(0, slash);
    final name = slash < 0 ? remote : remote.substring(slash + 1);
    if (name.isEmpty) throw ArgumentError('remote has no file name: $remote');

    final boundary =
        '----$instanceTag'
        '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
    // A quote or CRLF in a file name would break out of the part header, the
    // same way it would break a Content-Disposition response header.
    final safeName = name.replaceAll(RegExp('[\\"\\r\\n]'), '_');
    final head = utf8.encode(
      '--$boundary\r\n'
      'Content-Disposition: form-data; name="file"; filename="$safeName"\r\n'
      'Content-Type: application/octet-stream\r\n\r\n',
    );
    final tail = utf8.encode('\r\n--$boundary--\r\n');
    final uri = Uri.parse(
      'http://127.0.0.1:$port/operations/uploadfile'
      '?fs=${Uri.encodeQueryComponent(fs)}'
      '&remote=${Uri.encodeQueryComponent(dir)}',
    );
    final client = HttpClient();
    try {
      final req = await client.postUrl(uri);
      req.headers.set(HttpHeaders.authorizationHeader, auth);
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );
      if (length != null) {
        req.contentLength = head.length + length + tail.length;
      }
      req.add(head);
      await req.addStream(bytes);
      req.add(tail);
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw RcloneException(
          'operations/uploadfile',
          'upload failed: $body',
          statusCode: res.statusCode,
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  @override
  ObjectRef objectRef(String fs, String remote) {
    // rcd `--rc-serve` exposes objects at /[<fs>]/<remote-path> with Basic auth.
    final encoded = remote.split('/').map(Uri.encodeComponent).join('/');
    final headers = <String, String>{};
    final auth = _authHeader;
    if (auth != null) headers['Authorization'] = auth;
    return ObjectRef('http://127.0.0.1:$_port/[$fs]/$encoded', headers);
  }

  @override
  Future<void> start() async {
    if (_process != null) return;
    _starting = true;
    try {
      await _startEngine();
    } finally {
      _starting = false;
    }
  }

  /// True while [start] runs. The engine is not listening yet, so a refused
  /// connection is expected and is no news; [_awaitReady] reports a start that
  /// never gets there.
  bool _starting = false;

  /// How long [start] waits for the engine to answer.
  @visibleForTesting
  static Duration readyTimeout = const Duration(seconds: 15);

  Future<void> _startEngine() async {
    // Reap any rcd child orphaned by a prior hard exit before spawning a new one.
    await _reapPreviousRcd();

    final port = await _freeLoopbackPort();
    final user = instanceTag;
    final pass = _randomToken();
    _rcPass = pass;
    _port = port;
    _authHeader = 'Basic ${base64Encode(utf8.encode('$user:$pass'))}';

    final args = <String>[
      'rcd',
      // Advanced: user-supplied global flags go FIRST — rclone (pflag) lets the
      // last occurrence of a repeated flag win, so ours below always take
      // precedence.
      //
      // Ordering alone is NOT what keeps the rc listener safe, and the comment
      // that used to stand here claimed it was. Last-wins beats a REPEAT of the
      // same flag; it does nothing about a different flag that reaches the same
      // behaviour, and `--rc-no-auth` has no later flag that undoes it. The real
      // defence is kRefusedEngineFlags in state/engine_flags.dart, which removes
      // those before they ever arrive here.
      ...extraArgs,
      '--rc-addr',
      '127.0.0.1:$port',
      '--rc-user',
      user,
      // --rc-pass is NOT here on purpose. A command line is world-readable:
      // `ps -ef` on POSIX and Win32_Process on Windows show it to every other
      // account on the machine, and this password is full rclone rc access,
      // which rclone's own docs equate to shell access as this user. It travels
      // as RCLONE_RC_PASS in the environment below instead — the same route
      // RCLONE_CONFIG_PASS already used two lines further down, which is what
      // makes this an oversight rather than a considered trade-off.
      '--rc-serve',
      '--rc-job-expire-duration',
      '24h',
      if (configPath != null && configPath!.isNotEmpty) ...[
        '--config',
        configPath!,
      ],
    ];

    // RCLONE_CONFIG_PASS unlocks an encrypted config; the user's RCLONE_CONFIG
    // and other variables stay, but no RCLONE_RC_* of the parent reaches rcd.
    final env = rcdEnvironment(pass);
    startupMark('rclone rcd');
    await beforeProcess?.call();
    _process = await Process.start(
      rclonePath,
      args,
      runInShell: false,
      environment: env,
      includeParentEnvironment: false,
    );
    // Windows: bind the child to a kill-on-close job object so that even a hard
    // exit of THIS process (crash, "End task") cannot leave an orphaned rcd
    // running — an orphan keeps a handle open on rclone.exe in the install dir
    // and defeats clean uninstall. See WindowsChildJob. The PID marker below
    // stays as the belt-and-braces reap-on-next-launch path.
    WindowsChildJob.adopt(_process!.pid);
    // Record the new child's PID so a future launch can reap it if we crash.
    if (!EnginePlatform.isAndroid) {
      try {
        await _markerFile.writeAsString('${_process!.pid}');
      } catch (_) {
        /* non-fatal: reaping is best-effort */
      }
    }
    // Detect the child dying out from under us (crash/OOM); quit() exits are
    // expected and stay silent.
    _quitting = false;
    _lastExit = null;
    final watched = _process!;
    final startedAt = DateTime.now();
    unawaited(
      watched.exitCode.then((code) {
        if (!_quitting && identical(_process, watched)) {
          _process = null;
          _port = null;
          _authHeader = null;
          _jobSweep?.dispose();
          _jobSweep = null;
          _noteUnexpectedExit(code, DateTime.now().difference(startedAt));
          onDied?.call();
        }
      }),
    );
    _loggedLines = 0;
    _lastLoggedLine = null;
    _drainChildOutput(watched);

    try {
      await _awaitReady();
    } catch (_) {
      // A start that did not finish must leave nothing running and must leave
      // this object startable again. Without this, `_process` stays set, so the
      // next start() returns immediately and hands back a client that can
      // never work — while the child it spawned keeps running for the life of
      // the host. Airclone never saw it: one engine, started once, and a user
      // who restarts the app. A library gets tried again in a loop.
      await _teardown();
      rethrow;
    }
    _jobSweep =
        jobSweepFactory?.call(_rpcUnwatched, sweepsBlocked) ??
        RcJobExpirySweep(
          send: _rpcUnwatched,
          normalExpire: '24h',
          sweepsBlocked: sweepsBlocked,
        );
  }

  Map<String, String> _withConfigPassword(Map<String, String> env) => {
    ...env,
    if (configPassword != null && configPassword!.isNotEmpty)
      'RCLONE_CONFIG_PASS': configPassword!,
  };

  static bool _isRcEnv(String key) => key.toUpperCase().startsWith('RCLONE_RC');

  /// The environment of the `rcd` child: the parent's (and [extraEnv]) except
  /// every RCLONE_RC_* variable, plus the per-session password and the config
  /// password. RCLONE_CONFIG and the rest of the user's variables stay.
  @visibleForTesting
  Map<String, String> rcdEnvironment(String pass) => _withConfigPassword({
    for (final e in (parentEnvironment ?? Platform.environment).entries)
      if (!_isRcEnv(e.key)) e.key: e.value,
    for (final e in extraEnv.entries)
      if (!_isRcEnv(e.key)) e.key: e.value,
    'RCLONE_RC_PASS': pass,
  });

  /// Starts the engine's own program for one command: same binary, same config
  /// file first (before the verb), same config password by environment only, no
  /// shell, stdin closed, in [workingDirectory]. Parent RCLONE_* variables are
  /// left out (only this config's password is put back).
  @override
  Future<RcloneCommand> startCommand(
    List<String> args, {
    String? workingDirectory,
  }) async {
    if (args.isNotEmpty) {
      await before?.call('core/command', {
        'command': args.first,
        'arg': args.sublist(1),
      });
    }
    final config = await engineConfigPath();
    // Before the verb: after a user's `--` rclone would take `--config` and its
    // path as two more positional paths.
    final fullArgs = <String>[
      if (config != null && config.isNotEmpty) ...['--config', config],
      ...args,
    ];
    final env = <String, String>{
      for (final e in (parentEnvironment ?? Platform.environment).entries)
        if (!e.key.toUpperCase().startsWith('RCLONE_')) e.key: e.value,
      ...extraEnv,
    };
    final ready = _withConfigPassword(env);
    await beforeProcess?.call();
    final proc = await Process.start(
      rclonePath,
      fullArgs,
      workingDirectory: workingDirectory,
      runInShell: false,
      environment: ready,
      includeParentEnvironment: false,
    );
    WindowsChildJob.adopt(proc.pid);
    try {
      await proc.stdin.close();
    } catch (_) {
      // No stdin is what a command gets.
    }
    return RcloneCommand(proc);
  }

  /// Stops the child if there is one and returns this object to its
  /// before-start state: no process, no port, no credentials, no HTTP client,
  /// no reap marker, no reap lock. Idempotent, and safe when nothing started.
  Future<void> _teardown() async {
    _quitting = true;
    _jobSweep?.dispose();
    _jobSweep = null;
    final proc = _process;
    if (proc != null) {
      proc.kill();
      await proc.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () => -1,
      );
    }
    _process = null;
    _port = null;
    _authHeader = null;
    _rcPass = null;
    _version = null;
    _http?.close();
    _http = null;
    // Clean shutdown: drop the reap marker so no future launch targets this PID.
    try {
      await _markerFile.delete();
    } catch (_) {
      /* already gone; ignore */
    }
    _releaseReapLock();
  }

  /// Reads the `rcd` child's stdout AND stderr to end, always, on every build.
  ///
  /// This is not logging politeness, it is a deadlock fix. Dart creates a
  /// child's stdout/stderr as pipes with a **1 KiB** buffer on Windows, and a
  /// pipe nobody reads blocks its WRITER once that fills. rclone logs through
  /// Go's `log` package, which holds one global mutex across the write, so a
  /// single blocked line stalls every other goroutine that logs next —
  /// including the ones serving an OS mount. That is the shape of the freeze
  /// reported from the field: a burst of transfers, then Explorer wedged on the
  /// mounted drive, recovering only when Airclone is killed (which closes the
  /// read end, unblocks the write, and takes `rcd` down with it).
  ///
  /// Draining is free and removes the whole class of hang. What we do with the
  /// drained lines stays conservative — see [_onEngineLine].
  void _drainChildOutput(Process proc) {
    for (final stream in <Stream<List<int>>>[proc.stdout, proc.stderr]) {
      stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          // A decode/read error must never stop the drain — the moment this
          // subscription ends, the pipe starts filling again.
          .listen(_onEngineLine, onError: (Object _) {}, cancelOnError: false);
    }
  }

  /// At most this many engine lines per session reach the diagnostics ring. A
  /// remote failing every request would otherwise fill it with one repeated
  /// line and push out the context that makes a bug report readable.
  static const int _maxLoggedLines = 100;
  int _loggedLines = 0;
  String? _lastLoggedLine;

  /// Whether the undecryptable-name condition has already been recorded once
  /// (see [_onEngineLine]).
  bool _loggedUndecryptable = false;

  /// Debug builds print every line. Release builds keep only rclone's own
  /// ERROR/CRITICAL lines, de-duplicated and capped, because at high user
  /// verbosity (-vv / --dump) rclone echoes request headers carrying the rc
  /// credentials — those must never be retained. The ring redacts at ingest as
  /// a second line of defence.
  void _onEngineLine(String line) {
    // Also FIRST, and for the same reason the undecryptable check below is:
    // the auth link is a NOTICE, so the debug early-return and the release
    // ERROR/CRITICAL filter would each drop it before anyone could sign in.
    // Only the PARSED url leaves this method — the line itself is not logged,
    // not echoed onward, and not kept.
    final authUrl = parseAuthUrl(line);
    if (authUrl != null) _authUrls.add(authUrl);
    // Counted FIRST, on every build: this line is a NOTICE, so both the debug
    // early-return below and the release ERROR/CRITICAL filter would drop it
    // before a pane ever learned that its listing had been shortened.
    if (isUndecryptableNameLine(line)) {
      onUndecryptableName?.call();
      // Recorded once per session, not once per name: a single broken folder
      // emits one notice PER ENTRY, which would otherwise spend the ring's whole
      // budget on repetitions of a fact stated fully by the first one — and push
      // out the errors a report exists to carry. The count belongs to the pane;
      // the ring only needs to say the condition happened.
      if (!_loggedUndecryptable) {
        _loggedUndecryptable = true;
        logSink(
          RcloneLogLevel.warning,
          'engine',
          'crypt: a name could not be decrypted, so entries are being hidden '
              'from listings (password/salt mismatch?)',
        );
      }
    }
    if (echoEngineLines) {
      // Unfiltered means no failure-line filter, no de-duplication and no cap.
      // It does NOT mean the rc password gets printed: this is the mode a
      // developer turns on WITH `-vv`, which is exactly when rclone echoes the
      // Authorization header of every call this package makes.
      // ignore: avoid_print
      print(
        '[rclone] ${redactEngineLine(line, sessionSecrets: _sessionSecrets)}',
      );
      return;
    }
    if (_loggedLines >= _maxLoggedLines) return;
    if (!isEngineFailureLine(line)) return;
    if (line == _lastLoggedLine) return;
    _lastLoggedLine = line;
    _loggedLines++;
    logSink(
      isEngineNoticeLine(line) ? RcloneLogLevel.notice : RcloneLogLevel.error,
      'engine',
      redactEngineLine(line, sessionSecrets: _sessionSecrets),
    );
  }

  String? _resolvedConfigPath;

  /// Where THIS engine's config file actually lives — the path a `core/command`
  /// child has to be TOLD, because it will not inherit it.
  ///
  /// `core/command` re-execs a fresh rclone. That child gets the parent's
  /// environment but not its `--config` flag, so left to its own resolution it
  /// can read a different file than the engine the user is looking at. The
  /// failure is silent in the worst way: rclone treats a config it cannot open
  /// as an EMPTY one — no error, no warning — so every remote in it comes back
  /// as `didn't find section in config file ("…")` while the sidebar, served by
  /// the parent, still lists them all.
  ///
  /// Returns the spawn override when there is one, otherwise asks the running
  /// engine (`config/paths`) and caches the answer for the process's life (the
  /// engine is restarted, not re-pathed, when the config changes). Null when it
  /// cannot be determined at all — callers then leave the child to resolve its
  /// own, which is exactly what they did before this existed.
  Future<String?> engineConfigPath() async {
    final explicit = configPath;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final cached = _resolvedConfigPath;
    if (cached != null) return cached;
    try {
      final res = await rpc('config/paths');
      final path = res['config'];
      if (path is String && path.isNotEmpty) return _resolvedConfigPath = path;
    } catch (_) {
      // Unresolvable: degrade to rclone's own resolution rather than failing a
      // command the user asked for.
    }
    return null;
  }

  Future<void> _awaitReady() async {
    final elapsed = Stopwatch()..start();
    Object? last;
    while (elapsed.elapsed < readyTimeout) {
      if (_process == null) break;
      try {
        final res = await rpc('core/version');
        _version = res['version'] as String?;
        return;
      } catch (e) {
        last = e;
        final wait = switch (elapsed.elapsedMilliseconds) {
          < 250 => 25,
          < 1000 => 75,
          _ => 250,
        };
        await Future<void>.delayed(Duration(milliseconds: wait));
      }
    }
    // An engine that exited has its own entry, with the exit code.
    if (_process != null) {
      logSink(
        RcloneLogLevel.warning,
        'engine',
        'the engine did not become ready',
        detail: redactEngineLine('$last', sessionSecrets: _sessionSecrets),
      );
    }
    throw RcloneException('start', 'rclone rcd did not become ready in time');
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    await before?.call(method, p);
    final sweep = _jobSweep;
    await sweep?.beforeCall(method, p);
    final result = await _rawCall(method, p);
    sweep?.afterCall(
      method,
      p,
      body: result.body,
      error: result.error,
      bytes: result.bytes,
    );
    final error = result.error;
    if (error != null) throw error;
    return result.body!;
  }

  /// One rc call without the job sweep seeing it, for the sweep's own calls.
  Future<Map<String, dynamic>> _rpcUnwatched(
    String method,
    Map<String, dynamic> params,
  ) async {
    final result = await _rawCall(method, params);
    final error = result.error;
    if (error != null) throw error;
    return result.body!;
  }

  /// Sends one call and returns its body or error plus the answer's byte count.
  Future<({Map<String, dynamic>? body, int bytes, Object? error})> _rawCall(
    String method,
    Map<String, dynamic> params,
  ) async {
    if (_port == null) {
      return (
        body: null,
        bytes: 0,
        error: RcloneException(method, 'engine not started'),
      );
    }
    // Asked when the call is made: it may fail only after the start is over.
    final duringStart = _starting;
    http.Response res;
    try {
      res = await sendWithConnectionRetry(
        method,
        () => _client
            .post(
              _uri(method),
              headers: {
                'Authorization': _authHeader!,
                'Content-Type': 'application/json',
              },
              body: jsonEncode(params),
            )
            .timeout(requestTimeout),
        onTransportFailure: (e, {required recovered}) {
          if (duringStart) return;
          _noteTransportFailure(method, e, recovered: recovered);
        },
      );
    } on Object catch (e) {
      return (
        body: null,
        bytes: 0,
        error: RcloneException(method, 'transport error: $e'),
      );
    }
    final bytes = res.bodyBytes.length;
    try {
      final body = res.body.isEmpty
          ? const <String, dynamic>{}
          : jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode ~/ 100 != 2) {
        final msg = (body['error'] ?? res.reasonPhrase ?? 'unknown error')
            .toString();
        return (
          body: body,
          bytes: bytes,
          error: RcloneException(method, msg, statusCode: res.statusCode),
        );
      }
      return (body: body, bytes: bytes, error: null);
    } on Object catch (e) {
      return (body: null, bytes: bytes, error: e);
    }
  }

  // Rate limits kept SEPARATE by severity on purpose: a recovered blip must
  // never be able to spend the minute's budget and silence a real outage that
  // happens seconds later.
  DateTime? _lastRecoveredReport;
  DateTime? _lastFailureReport;

  /// Leaves evidence when the engine misbehaves, at most once a minute each for
  /// a recovered blip and a real failure.
  ///
  /// A wedged `rcd` answers nothing, so every poller in the app fails in turn
  /// and logging each would bury a report in identical lines. One entry a minute
  /// is enough to separate "Airclone is slow" from "the engine stopped
  /// answering" — exactly the question an OS-mount freeze raises, and the one a
  /// user cannot answer from the outside.
  ///
  /// A RECOVERED blip is recorded too, at [RcloneLogLevel.notice], and that is a
  /// deliberate choice rather than noise. The retry it describes exists BECAUSE
  /// one such blip was recorded in the field and could be reasoned about; going
  /// silent now would fix the symptom and destroy the only evidence that a
  /// device is dropping connections at all. Notice is the level for "expected,
  /// and not a bug by itself".
  ///
  /// Silent during [quit], where a refused connection is the expected outcome,
  /// not a symptom.
  ///
  /// A failure is held back briefly before it is written. When the engine has
  /// actually exited, the call that finds out first is usually an rc request
  /// meeting "Connection refused" a moment before the exit is reported. The
  /// exit entry says what happened and why ([_noteUnexpectedExit]); a WARN for
  /// the same event on top of it is what made a normal Android background
  /// kill read like a bug (#36). So if the process exits within
  /// [exitGracePeriod], the warning is dropped.
  void _noteTransportFailure(
    String method,
    Object error, {
    required bool recovered,
  }) {
    if (_quitting) return;
    final now = DateTime.now();
    final last = recovered ? _lastRecoveredReport : _lastFailureReport;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    if (recovered) {
      _lastRecoveredReport = now;
    } else {
      _lastFailureReport = now;
    }
    void write() {
      if (_quitting) return;
      logSink(
        recovered ? RcloneLogLevel.notice : RcloneLogLevel.warning,
        'engine',
        recovered
            ? 'engine dropped a connection on $method; the retry succeeded'
            : 'no answer from the engine for $method',
        detail: redactEngineLine('$error', sessionSecrets: _sessionSecrets),
      );
    }

    final watched = _process;
    if (recovered || watched == null) {
      write();
      return;
    }
    unawaited(
      watched.exitCode
          .timeout(exitGracePeriod)
          .then((_) {}, onError: (Object _) => write()),
    );
  }

  /// How long a transport failure waits to see whether the engine exited, in
  /// which case the exit entry replaces it. See [_noteTransportFailure].
  @visibleForTesting
  static Duration exitGracePeriod = const Duration(seconds: 2);

  /// Records an exit Airclone did not ask for: how it ended and after how long.
  /// See engine_exit.dart for why that is the fact that matters.
  void _noteUnexpectedExit(int exitCode, Duration uptime) {
    final exit = describeEngineExit(
      exitCode,
      android: EnginePlatform.isAndroid,
      uptime: uptime,
    );
    _lastExit = exit;
    logSink(exit.level, 'engine', exit.message, detail: exit.detail);
  }

  /// Runs an arbitrary rclone subcommand via `core/command` with returnType
  /// STREAM and returns a LIVE stream of output lines (the console's Phase-3
  /// path). Desktop/HTTP only — librclone can't stream (`core/command` needs the
  /// live response writer), so this lives on the concrete client, not the seam.
  ///
  /// It is a plain synchronous streamed request — NEVER `_async` (that returns a
  /// jobid but the response writer dies) — and has NO rpc timeout, so a long
  /// command streams for as long as it runs. Cancelling the returned stream's
  /// subscription closes the HTTP request, which cancels rclone's command context
  /// and kills the spawned child — that is the console's Stop.
  Future<Stream<String>> commandStream(
    String command,
    List<String> args,
  ) async {
    if (_port == null) {
      throw RcloneException('core/command', 'engine not started');
    }
    await before?.call('core/command', {'command': command, 'arg': args});
    await beforeProcess?.call();
    final req = http.Request('POST', _uri('core/command'))
      ..headers['Authorization'] = _authHeader!
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({
        'command': command,
        'arg': args,
        'returnType': 'STREAM',
      });
    final resp = await _client.send(req);
    if (resp.statusCode ~/ 100 != 2) {
      throw RcloneException(
        'core/command',
        'HTTP ${resp.statusCode}',
        statusCode: resp.statusCode,
      );
    }
    // The body is an unframed byte pipe (chunked, no per-line flush); split it
    // into lines ourselves. Latin-1-safe UTF-8 decode tolerates a chunk that
    // splits a multibyte sequence.
    return resp.stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter());
  }

  @override
  Future<void> quit() async {
    // NOT `if (_process == null) return`: the child may have died on its own,
    // and the marker, the lock and the HTTP client would then outlive it.
    // Asking rclone to exit is the only part that needs a live process.
    _jobSweep?.dispose();
    _jobSweep = null;
    if (_process != null) {
      _quitting = true;
      try {
        await rpc('core/quit').timeout(const Duration(seconds: 3));
      } catch (_) {
        /* fall through to kill */
      }
    }
    await _teardown();
  }

  @override
  Future<void> restart() async {
    await quit();
    await start();
  }

  @override
  Future<EngineStatus> status() async {
    if (_process == null) return EngineStatus.stopped;
    try {
      final res = await rpc('core/version');
      return EngineStatus(
        EngineState.running,
        version: res['version'] as String?,
      );
    } catch (e) {
      return EngineStatus(EngineState.error, version: _version, message: '$e');
    }
  }

  static Future<int> _freeLoopbackPort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  static String _randomToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}

/// Kills `rcd` children orphaned by a hard exit, and returns the single-instance
/// lock to hold for the process lifetime (null when it was not taken).
///
/// Runs ONLY when the exclusive lock can be taken, i.e. when no other Airclone
/// is running. If another instance holds it, every marker on disk belongs to a
/// live sibling and killing any of them would break a window the user is
/// looking at — which is exactly what the previous single-shared-marker
/// version did. When the lock IS held, any marker present is an orphan by
/// definition, because nobody else is alive to own one, so all of them are
/// reaped rather than only the most recent.
///
/// Separated from [HttpRcloneClient] and given injectable paths and a [kill]
/// callback so the sibling-safety rule can be tested without spawning a real
/// engine.
/// Takes the single-instance lock, or returns null when a sibling holds it.
///
/// Separated from the policy above so the policy can be tested on every
/// platform. It cannot be tested through the real lock, because POSIX advisory
/// locks are owned by the PROCESS: a test that opens the same file twice in one
/// process and locks both succeeds on Linux and macOS, while on Windows, where
/// locks are per-handle, it conflicts. Cross-process exclusion — the thing that
/// actually matters here — is a platform guarantee that no single-process test
/// can demonstrate either way.
RandomAccessFile? _takeSingleInstanceLock(File lockFile) {
  RandomAccessFile lock;
  try {
    lock = lockFile.openSync(mode: FileMode.write);
  } catch (_) {
    // Cannot even open the lock (read-only temp, exotic filesystem). Reaping is
    // best-effort and the Windows Job Object already covers the common case, so
    // decline rather than risk killing a sibling's engine.
    return null;
  }
  try {
    lock.lockSync(FileLock.exclusive); // non-blocking; throws when held
  } on FileSystemException {
    lock.closeSync();
    return null; // another Airclone is running
  }
  return lock;
}

@visibleForTesting
Future<RandomAccessFile?> reapOrphanedRcd({
  required String tag,
  required Directory tempDir,
  required File lockFile,
  required int ownPid,
  required FutureOr<void> Function(int pid) kill,
  RandomAccessFile? Function(File lockFile)? acquireLock,
}) async {
  final lock = (acquireLock ?? _takeSingleInstanceLock)(lockFile);
  if (lock == null) return null;

  try {
    await for (final entry in tempDir.list(followLinks: false)) {
      final name = entry.path.split(Platform.pathSeparator).last;
      if (entry is! File ||
          !name.startsWith('${tag}_rcd_') ||
          !name.endsWith('.pid')) {
        continue;
      }
      try {
        final orphan = int.tryParse((await entry.readAsString()).trim());
        if (orphan != null && orphan != ownPid) {
          try {
            await kill(orphan);
          } catch (_) {
            /* stale or already gone; ignore */
          }
        }
        await entry.delete();
      } catch (_) {
        /* unreadable or vanished; ignore */
      }
    }
  } catch (_) {
    /* temp dir unreadable; reaping is best-effort */
  }
  return lock;
}

/// The directory the reap markers and lock live in.
///
/// Linux: `$XDG_RUNTIME_DIR` (per user, mode 0700, cleared at logout) when the
/// session has one. The shared `/tmp` it used to be let any other account
/// plant a marker naming one of this user's processes, or pre-create the lock
/// so reaping never ran. Everywhere else the system temp dir is already per
/// user (`%TEMP%` on Windows, `$TMPDIR` on macOS) and stays.
@visibleForTesting
Directory reapMarkerDir({Map<String, String>? environment, bool? isLinux}) {
  final linux = isLinux ?? Platform.isLinux;
  if (linux) {
    final runtime = (environment ?? Platform.environment)['XDG_RUNTIME_DIR'];
    if (runtime != null && runtime.isNotEmpty) {
      final dir = Directory(runtime);
      if (dir.existsSync()) return dir;
    }
  }
  return Directory(Directory.systemTemp.path);
}

/// Whether [pid] is, right now, an `rclone rcd` this engine layer could have
/// started - the check between reading a marker and killing what it names.
///
/// A marker outlives its process: after a crash the PID can be recycled by
/// anything the user runs next (Windows does not clear `%TEMP%` on reboot),
/// and on Linux a marker used to sit where other accounts could write. So the
/// process must still look like ours:
///
///  * **Linux**: `/proc/<pid>/cmdline` - argv[0] is an `rclone*` binary, the
///    subcommand is `rcd`, and `--rc-user`, when present, is [tag].
///  * **macOS**: the same, from `/bin/ps -o args=`.
///  * **Windows**: the image name, from `tasklist`, starts with `rclone`.
///    (The command line needs WMI, and a Windows orphan is rare anyway: the
///    kill-on-close job object ends the child with its parent.)
///
/// Anything that cannot be confirmed is NOT killed. An orphaned engine left
/// running is a wasted port; a wrong kill is somebody's unsaved work.
Future<bool> looksLikeOurRcd(
  int pid, {
  required String tag,
  Future<ProcessResult> Function(String exe, List<String> args)? run,
  String Function(String path)? readProcFile,
}) async {
  if (pid <= 0) return false;
  final exec = run ?? (exe, args) => Process.run(exe, args, runInShell: false);
  try {
    if (Platform.isLinux) {
      final raw = (readProcFile ?? (p) => File(p).readAsStringSync())(
        '/proc/$pid/cmdline',
      );
      return argvLooksLikeOurRcd(
        raw.split('\u0000').where((a) => a.isNotEmpty).toList(),
        tag: tag,
      );
    }
    if (Platform.isMacOS) {
      final res = await exec('/bin/ps', ['-o', 'args=', '-p', '$pid']);
      if (res.exitCode != 0) return false;
      final line = '${res.stdout}'.trim();
      if (line.isEmpty) return false;
      return argvLooksLikeOurRcd(line.split(RegExp(r'\s+')), tag: tag);
    }
    if (Platform.isWindows) {
      final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      final res = await exec('$root\\System32\\tasklist.exe', [
        '/FI',
        'PID eq $pid',
        '/FO',
        'CSV',
        '/NH',
      ]);
      if (res.exitCode != 0) return false;
      return windowsTasklistLooksLikeRclone('${res.stdout}', pid);
    }
  } catch (_) {
    return false;
  }
  return false;
}

/// The argv rule behind [looksLikeOurRcd], separated so it is testable on
/// every OS.
///
/// Tolerates a binary path that contained spaces and was split on them (the
/// macOS `ps` form): the `rclone*` basename may be any token before `rcd`.
@visibleForTesting
bool argvLooksLikeOurRcd(List<String> argv, {required String tag}) {
  final rcd = argv.indexOf('rcd');
  if (rcd < 1) return false;
  final binaryOk = argv.take(rcd).any((a) {
    final base = a.split(RegExp(r'[/\\]')).last.toLowerCase();
    return base.startsWith('rclone');
  });
  if (!binaryOk) return false;
  for (var i = rcd + 1; i < argv.length; i++) {
    final a = argv[i];
    if (a == '--rc-user' && i + 1 < argv.length) return argv[i + 1] == tag;
    if (a.startsWith('--rc-user=')) return a.substring(10) == tag;
  }
  return true;
}

/// Whether `tasklist /FO CSV /NH` output names an `rclone*` image for [pid].
@visibleForTesting
bool windowsTasklistLooksLikeRclone(String output, int pid) {
  for (final line in const LineSplitter().convert(output)) {
    final fields = RegExp(
      r'"([^"]*)"',
    ).allMatches(line).map((m) => m.group(1)!).toList();
    if (fields.length < 2) continue;
    if (fields[1] != '$pid') continue;
    return fields[0].toLowerCase().startsWith('rclone');
  }
  return false;
}

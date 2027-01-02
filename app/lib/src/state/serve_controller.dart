import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';
import 'engine_controller.dart';
import 'engine_mode.dart';
import 'serve_policy.dart';

/// Protocols Airclone offers, intersected with what the engine reports via
/// `serve/types` (so we never offer a type the binary lacks, nor trust a
/// truncated docs example).
const _curatedServeTypes = ['http', 'webdav', 'ftp', 'sftp', 'dlna'];

/// The serve types the running engine supports (curated ∩ `serve/types`). None
/// while it is not running, or when it is too old to say. Asked again of the next
/// engine.
final serveTypesProvider = FutureProvider<List<String>>((ref) async {
  final client = ref.watch(engineControllerProvider.select((e) => e.client));
  final mode = ref.watch(engineControllerProvider.select((e) => e.mode));
  if (client == null || mode == EngineMode.inProcess) return const [];
  try {
    final types = (await RcApi(client).serve.types()).toSet();
    return [
      for (final t in _curatedServeTypes)
        if (types.contains(t)) t,
    ];
  } catch (_) {
    return const [];
  }
});

/// First non-loopback IPv4, for building a usable URL for a LAN bind. Null when
/// none/offline. Display-only — never used as a bind address.
final lanIpProvider = FutureProvider<String?>((ref) async {
  try {
    final ifaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    for (final i in ifaces) {
      for (final a in i.addresses) {
        if (!a.isLoopback) return a.address;
      }
    }
  } catch (_) {}
  return null;
});

/// The username the Serve panel fills in by default.
const String kDefaultServeUser = 'airclone';

/// A fresh random password for a serve, 20 characters from an alphabet with
/// nothing that is easy to misread (`0`/`O`, `1`/`l`/`I`) or to mangle in a
/// URL or a shell.
///
/// Why a loopback serve gets one by default: "this device only" keeps other
/// MACHINES out, not other programs. rclone's serve does not check the Host
/// header, so a web page can reach `127.0.0.1:8080` through DNS rebinding in a
/// browser without local-network protection, and every other account or
/// sandboxed process on this machine can connect to it directly. Without a
/// password, either could read - and unless the serve is read-only, change or
/// delete - everything on the remote.
String generateServePassword([Random? random]) {
  const alphabet = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = random ?? Random.secure();
  return List.generate(20, (_) => alphabet[r.nextInt(alphabet.length)]).join();
}

/// Drives `rclone serve` instances. `serve/list` is the source of truth (polled
/// every 2s, mirroring [StatsController]); Airclone keeps no authoritative list.
///
/// All security is enforced in [start] itself (not just the UI): the policy
/// kill-switch, loopback-default, mandatory auth for exposed auth-capable
/// protocols, and the DLNA acknowledgement.
class ServeController extends Notifier<List<ServeServer>> {
  Timer? _timer;

  /// The credentials each server was started with, by server id, so the panel
  /// can show and copy them after the form has moved on. In memory only, and
  /// only for servers started from this app session - `serve/list` is not
  /// asked for them.
  final Map<String, ({String user, String pass})> _credentials = {};

  /// The username and password [id] was started with, or null when it has
  /// none or was not started by this session.
  ({String user, String pass})? credentialsFor(String id) => _credentials[id];

  @override
  List<ServeServer> build() {
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    ref.onDispose(() => _timer?.cancel());
    return const [];
  }

  Future<void> _poll() async {
    final engine = ref.read(engineControllerProvider);
    final client = engine.client;
    if (client == null) return;
    if (engine.mode == EngineMode.inProcess) {
      _credentials.clear();
      if (state.isNotEmpty) state = const [];
      return;
    }
    try {
      final res = await client.rpc('serve/list');
      final list = res['list'];
      state = list is List
          ? [
              for (final e in list)
                if (e is Map) ServeServer.fromList(e.cast<String, dynamic>()),
            ]
          : const [];
      // Forget the credentials of servers that are gone.
      final live = {for (final s in state) s.id};
      _credentials.removeWhere((id, _) => !live.contains(id));
    } catch (_) {
      // Keep the last good snapshot on a transient error.
    }
  }

  /// Starts a server and returns its id + bound address. Security is enforced
  /// here so no caller (UI or otherwise) can bypass it. Throws [RcloneException]
  /// on a policy/validation failure or an engine error.
  Future<({String id, String addr})> start({
    required String type,
    required String fs,
    required bool lan,
    required int port,
    String user = '',
    String pass = '',
    bool readOnly = false,
    String vfsCacheMode = 'off',
    bool dlnaAcknowledged = false,
  }) async {
    if (!ref.read(serveEnabledProvider)) {
      throw RcloneException('serve/start', 'Serving is disabled by policy.');
    }
    final authCapable = serveAuthCapable.contains(type);
    // Loopback binds to 127.0.0.1 (this device only); LAN binds all interfaces.
    final addr = lan ? ':$port' : '127.0.0.1:$port';
    if (lan && authCapable && (user.isEmpty || pass.isEmpty)) {
      throw RcloneException(
        'serve/start',
        'A username and password are required to serve on your network.',
      );
    }
    if (lan && type == 'dlna' && !dlnaAcknowledged) {
      throw RcloneException(
        'serve/start',
        'DLNA has no password — confirm you want it reachable on your network.',
      );
    }
    final client = ref.read(engineControllerProvider).client;
    if (client == null) {
      throw RcloneException('serve/start', 'Engine not ready.');
    }
    // Whitelisted params only — never the rc creds, _config, or config
    // password. The typed call IS that whitelist now: there is no map here to
    // add a key to, and `extra` is deliberately not passed.
    final res = await RcApi(client).serve.start(
      type: type,
      fs: fs,
      addr: addr,
      user: authCapable && user.isNotEmpty ? user : null,
      pass: authCapable && pass.isNotEmpty ? pass : null,
      readOnly: readOnly,
      vfsCacheMode: vfsCacheMode == 'off' ? null : vfsCacheMode,
    );
    final id = (res['id'] as String?) ?? '';
    final boundAddr = (res['addr'] as String?) ?? addr;
    if (authCapable && user.isNotEmpty && pass.isNotEmpty && id.isNotEmpty) {
      _credentials[id] = (user: user, pass: pass);
    }
    await _poll();
    return (id: id, addr: boundAddr);
  }

  Future<void> stop(String id) async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    try {
      await RcApi(client).serve.stop(id);
    } catch (_) {
      // Server may already be gone — refresh below either way.
    }
    await _poll();
  }

  /// Kill-switch tear-down: stop every running server.
  Future<void> panicStopAll() async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    try {
      await RcApi(client).serve.stopAll();
    } catch (_) {}
    await _poll();
  }
}

final serveControllerProvider =
    NotifierProvider<ServeController, List<ServeServer>>(ServeController.new);

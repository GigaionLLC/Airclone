/// Quick Connect: a server is opened without being saved. Its login is in memory
/// only, and gone when Airclone closes.
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../browser_controller.dart';
import '../engine_controller.dart';
import '../host_platform.dart';
import '../jobs_controller.dart';
import '../remotes_provider.dart';
import '../service_id.dart';
import '../window_tabs.dart';
import 'quick_client.dart';
import 'quick_login.dart';
import 'server_check.dart';

/// A server that is open now.
@immutable
class QuickConnection {
  const QuickConnection({
    required this.remote,
    required this.login,
    required this.settings,
    this.folder = '',
  });

  final Remote remote;

  /// Without the password.
  final QuickLogin login;

  /// As they would stand in `rclone.conf`.
  final Map<String, String> settings;

  /// What was asked for; where it is opened.
  final String folder;

  String get name => remote.name;
}

/// Something to be answered before going on.
enum QuickQuestion {
  /// An SSH server that was not used before, since Airclone was started.
  newServer,

  /// Its key is another one than before.
  otherKey,

  /// Its key could not be read.
  noKey,

  /// What is sent can be read on the way.
  notPrivate,

  /// It encrypts, but cannot prove who it is.
  noProof,
}

typedef QuickAsk =
    Future<bool> Function(QuickQuestion question, {String fingerprint});

/// Why a server could not be opened.
@immutable
class QuickFailure implements Exception {
  const QuickFailure(
    this.title,
    this.help, {
    this.details = '',
    this.wrongLogin = false,
    this.wrongServer = false,
  });

  final String title;
  final String help;

  /// What the server or rclone said.
  final String details;
  final bool wrongLogin;
  final bool wrongServer;

  @override
  String toString() => '$title $help';
}

/// It was stopped, or a question was answered with no.
class QuickStopped implements Exception {
  const QuickStopped();
}

class QuickAttempt {
  final _stopped = Completer<void>();
  bool get stopped => _stopped.isCompleted;
  void stop() {
    if (!stopped) _stopped.complete();
  }

  /// [work], unless this is stopped before it is done.
  Future<T> _until<T>(Future<T> work) async {
    if (stopped) throw const QuickStopped();
    // What comes after that is nobody's any more.
    work.ignore();
    return Future.any([
      work,
      _stopped.future.then<T>((_) => throw const QuickStopped()),
    ]);
  }
}

/// Whether Quick Connect is there: not in a browser, whose engine is elsewhere.
final quickConnectAllowedProvider = Provider<bool>((_) => !HostPlatform.isWeb);

/// What is open now. The list of all clouds is made from it, and what opens and
/// closes servers looks at that list, so the two are apart.
final quickConnectionsProvider = StateProvider<List<QuickConnection>>(
  (_) => const [],
);

final quickActionsProvider = Provider<QuickConnections>(QuickConnections.new);

class QuickConnections {
  QuickConnections(this.ref);
  final Ref ref;

  List<QuickConnection> get state => ref.read(quickConnectionsProvider);
  set state(List<QuickConnection> now) =>
      ref.read(quickConnectionsProvider.notifier).state = now;

  static const _patience = Duration(seconds: 40);

  /// The keys that were agreed to, by server and port.
  final _keys = <String, HostKey>{};

  QuickTable get _table => ref.read(quickTableProvider);

  QuickConnection? of(Remote? remote) => remote == null || !remote.temporary
      ? null
      : state.where((c) => c.name == remote.name).firstOrNull;

  /// Opens the server. Nothing is written down.
  Future<QuickConnection> connect(
    QuickLogin login, {
    required QuickAsk ask,
    required QuickAttempt attempt,
  }) async {
    final client = ref.read(engineControllerProvider).client;
    if (client is! QuickClient) {
      throw const QuickFailure(
        'Airclone is not ready yet.',
        'Try again in a moment.',
      );
    }
    final name = _freeName(login.label);
    try {
      final settings = await _settle(client, login, ask, attempt);
      _table.put(
        name,
        login.kind.type,
        settings,
        secrets: [
          for (final k in const [
            'pass',
            'key_file_pass',
            'key_pem',
            'secret_access_key',
          ])
            ?settings[k],
        ],
      );
      final (fs, folder) = await attempt._until(
        _firstLook(client, name, login),
      );
      await _learnShortName(client, name);
      await client.openFiles();
      if (attempt.stopped) throw const QuickStopped();
      final done = QuickConnection(
        remote: Remote(
          name: name,
          type: login.kind.type,
          fs: fs,
          service: serviceIdOf(login.kind.type, settings),
          temporary: true,
        ),
        login: login.address,
        settings: settings,
        folder: folder,
      );
      state = [...state, done];
      ref.read(quickRecentProvider.notifier).add(login.address);
      return done;
    } catch (e) {
      _table.remove(name);
      if (e is QuickStopped || e is QuickFailure) rethrow;
      throw quickFailureOf(e, login);
    }
  }

  /// Checks the server as far as that goes without a login, and gives the settings
  /// for it.
  Future<Map<String, String>> _settle(
    RcloneClient client,
    QuickLogin login,
    QuickAsk ask,
    QuickAttempt attempt,
  ) async {
    Future<void> agree(QuickQuestion q, {String fingerprint = ''}) async {
      if (!await attempt._until(ask(q, fingerprint: fingerprint))) {
        throw const QuickStopped();
      }
    }

    final checks = ref.read(serverChecksProvider);
    final settings = login.settings;
    final port = int.tryParse(settings['port'] ?? '') ?? login.kind.port;
    switch (login.kind) {
      case QuickKind.sftp:
        final at = '${login.server.toLowerCase()}:$port';
        HostKey? key;
        try {
          key = await attempt._until(checks.hostKey(login.server, port));
        } on KeyUnreadable {
          await agree(QuickQuestion.noKey);
        }
        if (key != null) {
          final before = _keys[at];
          if (before?.line != key.line) {
            await agree(
              before == null ? QuickQuestion.newServer : QuickQuestion.otherKey,
              fingerprint: key.fingerprint,
            );
            _keys[at] = key;
          }
          // rclone then goes on with no other server, before the password is sent.
          settings['host_keys'] = key.line;
        }
      case QuickKind.ftp when login.privacy == FtpPrivacy.implicit:
        settings['tls'] = 'true';
      case QuickKind.ftp:
        if (await attempt._until(checks.canEncrypt(login.server, port))) {
          settings['explicit_tls'] = 'true';
        } else {
          await agree(QuickQuestion.notPrivate);
        }
      case QuickKind.webdav || QuickKind.s3:
        if (login.isOpenWeb) await agree(QuickQuestion.notPrivate);
      case QuickKind.smb:
    }
    for (final e in login.secrets.entries) {
      final answer = await attempt._until(
        client.rpc('core/obscure', {'clear': e.value}),
      );
      settings[e.key] = answer['obscured'] as String;
    }
    if (login.kind != QuickKind.ftp ||
        !settings.containsKey('tls') && !settings.containsKey('explicit_tls')) {
      return settings;
    }
    // Many a small server at home has a certificate that it made itself.
    const trial = 'quick connect check';
    _table.put(trial, 'ftp', settings);
    try {
      await attempt._until(
        client
            .rpc('operations/list', {
              'fs': '$trial:',
              'remote': '',
              'opt': Remote.namesOpt,
            })
            .timeout(_patience),
      );
    } on RcloneException catch (e) {
      if (!_isCertificate(e.message)) rethrow;
      await agree(QuickQuestion.noProof);
      settings['no_check_certificate'] = 'true';
    } finally {
      _table.remove(trial);
    }
    return settings;
  }

  /// Lists what was asked for, which shows that the login is right. Gives where the
  /// remote starts and the folder in it.
  Future<(String, String)> _firstLook(
    RcloneClient client,
    String name,
    QuickLogin login,
  ) async {
    Future<void> list(String fs, String folder) => client
        .rpc('operations/list', {
          'fs': fs,
          'remote': folder,
          'opt': Remote.namesOpt,
        })
        .timeout(_patience);

    final folder = login.folder.replaceAll(RegExp(r'^/+|/+$'), '');
    final fs = '$name:';
    if (folder.isEmpty) {
      await list(fs, '');
      return (fs, '');
    }
    // Most accounts start in their own folder, and an address starts at the top of
    // the server.
    final fromTop =
        login.kind == QuickKind.sftp && login.folder.startsWith('/');
    try {
      await list(fromTop ? '$fs/' : fs, folder);
      return (fromTop ? '$fs/' : fs, folder);
    } on RcloneException catch (e) {
      if (!e.message.contains('directory not found')) rethrow;
      // The server is right and only the folder is not.
      await list(fs, '');
      return (fs, '');
    }
  }

  Future<void> _learnShortName(RcloneClient client, String name) async {
    try {
      final info = await client.rpc('operations/fsinfo', {'fs': '$name:'});
      final short = info['Name'];
      if (short is String && short.contains('{')) _table.learn(short, name);
    } catch (_) {
      // Copies are then listed with rclone's own name for it.
    }
  }

  var _opened = 0;

  /// Only for the eye it matters whether a saved cloud looks the same: with the
  /// mark at its end this name can be nobody else's.
  String _freeName(String wanted) {
    final taken = {
      for (final r in savedOnly(ref.read(remotesProvider).valueOrNull))
        r.name.toLowerCase(),
    };
    bool free(String n) =>
        !taken.contains(n.toLowerCase()) &&
        !state.any((c) => c.name.replaceAll(kTemporaryMark, '') == n);
    var name = wanted;
    for (var i = 2; !free(name); i++) {
      name = '$wanted $i';
    }
    // One mark more every time: what belongs to a server that was closed is never
    // taken for the next one with that name.
    return '$name${kTemporaryMark * ++_opened}';
  }

  /// How many copies and the like are running with [c].
  int running(QuickConnection c) => ref
      .read(jobsControllerProvider)
      .where(
        (j) =>
            j.isActive &&
            '${j.source}\n${j.dest}'
                .split('\n')
                .any((at) => at.contains('${c.name}:')),
      )
      .length;

  /// Forgets the server. Its tabs go to the start page.
  Future<void> disconnect(QuickConnection c) async {
    if (!state.contains(c)) return;
    _leave(c, null);
    state = [
      for (final o in state)
        if (o != c) o,
    ];
    _table.remove(c.name);
    final client = ref.read(engineControllerProvider).client;
    if (client is! QuickClient) return;
    if (state.isEmpty) {
      await client.closeFiles();
    } else {
      await client.closeFilesOf(c.name);
    }
    // rclone keeps a server for a while. It can only forget all of them, which
    // would disturb what is being copied.
    if (!ref.read(jobsControllerProvider).any((j) => j.isActive)) {
      try {
        await client.rpc('fscache/clear');
      } catch (_) {
        // It forgets by itself after a few minutes.
      }
    }
  }

  /// Writes [c] into the config as [name], and goes on with that. Null when that
  /// worked, or why it did not.
  Future<String?> save(QuickConnection c, String name) async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return 'Airclone is not ready yet.';
    final taken = await existingRemoteNames(client);
    if (taken == null) return 'The list of your clouds could not be read.';
    if (taken.any((t) => t.toLowerCase() == name.toLowerCase())) {
      return 'There is already a cloud with this name.';
    }
    try {
      await RcApi(client).config.create(
        name: name,
        type: c.remote.type,
        parameters: c.settings,
        // The passwords are obscured already.
        extra: const {
          'opt': {'nonInteractive': true, 'all': true, 'noObscure': true},
        },
      );
    } catch (e) {
      return '$e';
    }
    final now = await existingRemoteNames(client);
    if (now == null || !now.contains(name)) return 'rclone did not write it.';
    ref.invalidate(remotesProvider);
    List<Remote> all;
    try {
      all = await ref.read(remotesProvider.future);
    } catch (_) {
      all = const [];
    }
    final saved = all.where((r) => r.name == name).firstOrNull;
    if (saved != null) _leave(c, saved);
    // What is still being copied goes on with the login it began with, so that
    // stays in memory until Airclone closes.
    state = [
      for (final o in state)
        if (o != c) o,
    ];
    if (state.isEmpty && client is QuickClient) await client.closeFiles();
    return null;
  }

  /// Panes that show [c] show [instead], or the start page.
  void _leave(QuickConnection c, Remote? instead) {
    for (final p in [browserAProvider, browserBProvider]) {
      final at = ref.read(p);
      if (at.remote?.name != c.name) continue;
      final pane = ref.read(p.notifier);
      if (instead == null) {
        pane.clear();
      } else {
        // The same folder, unless it was opened from the top of the server.
        unawaited(
          pane.open(
            instead,
            path: at.remote!.fs == '${c.name}:' ? at.openFolder : '',
          ),
        );
      }
    }
    if (instead == null) {
      ref.read(windowTabsProvider.notifier).closeOn(c.name);
    }
  }
}

/// The servers that were opened since Airclone was started, last first. Without
/// passwords, and never written down.
final quickRecentProvider = NotifierProvider<QuickRecent, List<QuickLogin>>(
  QuickRecent.new,
);

class QuickRecent extends Notifier<List<QuickLogin>> {
  @override
  List<QuickLogin> build() => const [];

  static String _key(QuickLogin l) =>
      '${l.kind.name}|${l.server.toLowerCase()}|${l.port}|${l.user}';

  void add(QuickLogin login) => state = [
    login.address,
    ...state.where((l) => _key(l) != _key(login)),
  ].take(10).toList();

  void clear() => state = const [];
}

bool _isCertificate(String said) =>
    said.contains('x509') || said.contains('certificate');

/// [error] in words for the user.
QuickFailure quickFailureOf(Object error, QuickLogin login) {
  final said = error is RcloneException ? error.message : '$error';
  final low = said.toLowerCase();
  final host = login.host;
  bool has(List<String> words) => words.any(low.contains);

  if (has(['host key mismatch'])) {
    return QuickFailure(
      'This is not the server from before.',
      'Another computer answered as $host. Your password was not sent.',
      details: said,
      wrongServer: true,
    );
  }
  if (has([
        'parse private key',
        'no key found',
        'failed to read private key',
      ]) ||
      low.contains('private key') && low.contains('passphrase')) {
    return QuickFailure(
      'The key file could not be used.',
      'Check that it is a private key, and its password if it has one.',
      details: said,
      wrongLogin: true,
    );
  }
  if (_isCertificate(low)) {
    return QuickFailure(
      '$host could not prove who it is.',
      'Its certificate is not valid. Your password was not sent.',
      details: said,
      wrongServer: true,
    );
  }
  if (has([
    'unable to authenticate',
    '530 ',
    '401 unauthorized',
    'logon is invalid',
    'logon failure',
    'bad username',
    'account restriction',
    'signaturedoesnotmatch',
    'invalidaccesskeyid',
    'password is incorrect',
  ])) {
    return login.kind == QuickKind.s3
        ? QuickFailure(
            'The service did not accept the key.',
            'Check both parts of it, and the region.',
            details: said,
            wrongLogin: true,
          )
        : QuickFailure(
            login.usesKey
                ? 'The server did not accept the user name or key.'
                : 'The server did not accept the user name or password.',
            'Check both and try again.',
            details: said,
            wrongLogin: true,
          );
  }
  if (error is SocketException && error.message.startsWith('The server said') ||
      has([
        'failed host lookup',
        'no such host',
        'connection refused',
        'connection reset',
        'timed out',
        'i/o timeout',
        'no route to host',
        'unreachable',
        'refused the network connection',
        'actively refused',
      ]) ||
      error is SocketException ||
      error is TimeoutException) {
    return QuickFailure(
      'No answer from $host.',
      login.kind.hasPort
          ? 'Check the name and the port, and that you are online.'
          : 'Check the address, and that you are online.',
      details: said,
      wrongServer: true,
    );
  }
  if (login.kind == QuickKind.s3 && has(['accessdenied', 'access denied'])) {
    return QuickFailure(
      'This key may not list the buckets.',
      'Type the name of your bucket below.',
      details: said,
    );
  }
  if (login.kind == QuickKind.s3 &&
      has(['permanentredirect', 'authorizationheadermalformed', 'region'])) {
    return QuickFailure(
      'The region is not right.',
      'You find it on the page of your bucket.',
      details: said,
    );
  }
  if (login.kind == QuickKind.webdav &&
      has(['404', '405', 'malformed', 'eof', 'xml'])) {
    return QuickFailure(
      'There is no WebDAV at this address.',
      'Copy the whole address from the settings of your cloud. For Nextcloud it '
          'ends with /remote.php/dav/files/ and your user name.',
      details: said,
      wrongServer: true,
    );
  }
  return QuickFailure(
    'That did not work.',
    'The server gave an answer that Airclone does not know.',
    details: said,
  );
}

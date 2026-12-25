import 'dart:convert';

import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/quick/quick_client.dart';
import 'package:airclone/src/state/quick/quick_connections.dart';
import 'package:airclone/src/state/quick/quick_login.dart';
import 'package:airclone/src/state/quick/server_check.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'shell_harness.dart';

/// The password of these tests. It must not be found anywhere in the app.
const kMarker = 'Marker!Pa55';
const kObscured = 'OBSCURED-MARKER';

/// A key blob starts with its kind.
HostKey hostKey(String kind, String rest) => HostKey(
  Uint8List.fromList([0, 0, 0, kind.length, ...ascii.encode('$kind$rest')]),
);

final kHostKey = hostKey('ssh-ed25519', 'one');

/// An engine that knows a config and says no when it is told to.
class QuickEngine extends ShellClient {
  final config = <String, Map<String, dynamic>>{
    'photos': {'type': 'drive'},
  };

  /// What rclone says to a listing, or null when it works.
  String? Function(String fs, String folder)? refuse;

  /// Holds listings back until it is completed.
  Future<void>? wait;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    switch (method) {
      case 'core/obscure':
        calls.add((method, p));
        return {'obscured': kObscured};
      case 'config/dump':
        calls.add((method, p));
        return {for (final e in config.entries) e.key: e.value};
      case 'config/create':
        calls.add((method, p));
        config['${p['name']}'] = {
          'type': p['type'],
          ...p['parameters'] as Map<String, dynamic>,
        };
        return const {};
      case 'operations/fsinfo':
        calls.add((method, p));
        return {'Name': ':sftp{1OUF8}', 'Features': features};
      case 'operations/list':
        await wait;
        final no = refuse?.call('${p['fs']}', '${p['remote']}');
        if (no != null) {
          calls.add((method, p));
          throw RcloneException(method, no, statusCode: 500);
        }
    }
    return super.rpc(method, params);
  }

  /// What was listed, as rclone was asked.
  List<String> get listed => [
    for (final p in sent('operations/list')) '${p['fs']}|${p['remote']}',
  ];
}

class QuickEngineController extends EngineController {
  QuickEngineController(this.engine);
  final RcloneClient engine;

  @override
  EngineUi build() => EngineUi(
    phase: EnginePhase.ready,
    version: 'v1.2.3',
    client: QuickClient(engine, ref.read(quickTableProvider)),
  );

  @override
  Future<void> bootstrap() async {}
}

/// Answers of a server before the login.
class FakeChecks {
  HostKey? key = kHostKey;
  bool encrypts = true;
  Object? fails;

  ServerChecks get checks => (
    hostKey: (host, port) async {
      if (fails case final e?) throw e;
      return key ?? (throw const KeyUnreadable('no'));
    },
    canEncrypt: (host, port) async {
      if (fails case final e?) throw e;
      return encrypts;
    },
  );
}

List<Override> quickOverrides(QuickEngine engine, FakeChecks checks) => [
  engineControllerProvider.overrideWith(() => QuickEngineController(engine)),
  serverChecksProvider.overrideWithValue(checks.checks),
];

const kQuickLogin = QuickLogin(
  server: 'files.example.com',
  user: 'anna',
  password: kMarker,
);

/// Says [answer] to every question, and remembers them.
class Asked {
  Asked([this.answer = true]);
  final bool answer;
  final questions = <QuickQuestion>[];
  final prints = <String>[];

  Future<bool> call(QuickQuestion q, {String fingerprint = ''}) async {
    questions.add(q);
    prints.add(fingerprint);
    return answer;
  }
}

/// Keeps what the app writes to its log while [run] goes on.
Future<String> logOf(Future<void> Function() run) async {
  final before = debugPrint;
  final log = StringBuffer();
  debugPrint = (m, {wrapWidth}) => log.writeln(m);
  try {
    await run();
  } finally {
    debugPrint = before;
  }
  return '$log';
}

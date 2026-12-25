import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../host_platform.dart';
import '../../native/other_program_lists.dart';
import '../build_flavor.dart';
import '../cloud_folders.dart';
import '../config_io.dart';
import '../engine_controller.dart';
import '../quick/server_check.dart';
import 'server_list.dart';

/// What other programs on this computer have. Read when the import is opened, and
/// not kept. The App Store versions may not look there: a file has to be chosen.
final foundProgramsProvider = FutureProvider.autoDispose<List<ServerList>>((
  ref,
) async {
  final env = HostPlatform.environment;
  if (kIsWeb ||
      kInMacAppStore ||
      !HostPlatform.isDesktop ||
      env.containsKey('FLUTTER_TEST')) {
    return const [];
  }
  return compute(otherProgramLists, env);
});

/// [list] as it stands in a config of rclone, with its passwords obscured by the
/// engine.
Future<ConfigModel> configOfServers(Ref ref, ServerList list) async {
  final client = ref.read(engineControllerProvider).client;
  if (client == null) throw StateError('Airclone is not ready yet.');
  return {
    for (final s in list.servers)
      s.name: {
        'type': s.type,
        ...s.settings,
        for (final e in s.secrets.entries)
          e.key:
              (await client.rpc('core/obscure', {'clear': e.value}))['obscured']
                  as String,
        if (s.folder.isNotEmpty) kCloudFolderKey: s.folder,
      },
  };
}

/// Asks the FTP servers among [names] whether they can encrypt, as the other
/// programs do each time. One that does not answer counts as one that can, so that
/// no password is ever sent in the open because of a bad moment.
Future<Set<String>> serversThatEncrypt(
  Ref ref,
  ServerList list,
  Iterable<String> names,
) async {
  final ask = ref.read(serverChecksProvider).canEncrypt;
  final wanted = names.toSet();
  final servers = [
    for (final s in list.servers)
      if (s.askEncryption != null && wanted.contains(s.name)) s,
  ];
  final out = <String>{};
  // Not all at once: a list can have hundreds.
  for (var i = 0; i < servers.length; i += 16) {
    await Future.wait([
      for (final s in servers.skip(i).take(16))
        () async {
          final (:host, :port) = s.askEncryption!;
          var can = true;
          try {
            can = await ask(host, port);
          } catch (_) {}
          if (can) out.add(s.name);
        }(),
    ]);
  }
  return out;
}

final otherProgramsImportProvider = Provider(
  (ref) => (
    config: (ServerList list) => configOfServers(ref, list),
    encrypting: (ServerList list, Iterable<String> names) =>
        serversThatEncrypt(ref, list, names),
  ),
);

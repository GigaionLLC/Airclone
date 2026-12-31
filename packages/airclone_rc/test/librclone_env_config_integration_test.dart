/// Live check that the in-process engine opens the same RCLONE_CONFIG file the
/// separate rclone program uses when no explicit configPath is given.
/// Opt-in: AIRCLONE_LIBRCLONE names a built librclone and RCLONE_CONFIG names a
/// writable config path.
@TestOn('vm')
library;

import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

void main() {
  final libPath = Platform.environment['AIRCLONE_LIBRCLONE'] ?? '';
  final envConfig = Platform.environment['RCLONE_CONFIG'] ?? '';
  final skip = libPath.isEmpty
      ? 'AIRCLONE_LIBRCLONE not set'
      : (envConfig.isEmpty
            ? 'RCLONE_CONFIG not set'
            : (!File(libPath).existsSync()
                  ? 'librclone not found at $libPath'
                  : false));
  group('in-process config from RCLONE_CONFIG', () {
    test(
      "uses the same file as rclone's program when configPath is null",
      () async {
        final client = FfiRcloneClient(libraryPath: libPath);
        addTearDown(client.quit);
        await client.start();
        final paths = await client.rpc('config/paths');
        expect(paths['config'], File(envConfig).absolute.path);
        final name = 'envprobe';
        await client.rpc('config/create', {
          'name': name,
          'type': 'local',
          'parameters': <String, dynamic>{},
          'opt': {'nonInteractive': true, 'obscure': true},
        });
        final list = await client.rpc('config/listremotes');
        expect(list['remotes'], contains(name));
        expect(File(envConfig).readAsStringSync(), contains('[$name]'));
      },
      skip: skip,
    );
  });
}

import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

void main() {
  group('librcloneConfigPath', () {
    test('an explicit path always wins over RCLONE_CONFIG', () {
      expect(
        librcloneConfigPath(
          configPath: '/store/app/rclone.conf',
          environment: {'RCLONE_CONFIG': '/home/user/other.conf'},
        ),
        '/store/app/rclone.conf',
      );
    });

    test('desktop with no override uses RCLONE_CONFIG like the program', () {
      expect(
        librcloneConfigPath(
          configPath: null,
          environment: {'RCLONE_CONFIG': '/tmp/desktop.conf'},
        ),
        '/tmp/desktop.conf',
      );
    });

    test(
      'an empty RCLONE_CONFIG stays an explicit empty (memory-only) path',
      () {
        expect(
          librcloneConfigPath(
            configPath: null,
            environment: {'RCLONE_CONFIG': ''},
          ),
          '',
        );
      },
    );

    test('without RCLONE_CONFIG rclone keeps its own default path', () {
      expect(
        librcloneConfigPath(configPath: null, environment: const {}),
        isNull,
      );
    });

    test('an explicit empty path is kept', () {
      expect(
        librcloneConfigPath(
          configPath: '',
          environment: {'RCLONE_CONFIG': '/tmp/ignored.conf'},
        ),
        '',
      );
    });
  });
}

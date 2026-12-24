import 'package:airclone/src/ui/layout_kit/service_name.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a cloud goes by its own name, not by the word in the config', () {
    for (final (type, name) in [
      ('drive', 'Google Drive'),
      ('dropbox', 'Dropbox'),
      ('onedrive', 'OneDrive'),
      ('pcloud', 'pCloud'),
      ('google photos', 'Google Photos'),
      ('jottacloud', 'Jottacloud'),
      ('protondrive', 'Proton Drive'),
      ('b2', 'Backblaze B2'),
      ('sftp', 'SFTP'),
      ('webdav', 'WebDAV'),
      ('storj', 'Storj'),
      ('crypt', 'Encrypted'),
    ]) {
      expect(serviceName(type), name);
    }
  });

  test('one nobody has heard of gets a capital', () {
    expect(serviceName('newcloud'), 'Newcloud');
    expect(serviceName(''), '');
  });
}

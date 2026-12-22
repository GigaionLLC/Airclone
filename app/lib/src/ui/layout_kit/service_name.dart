import '../../state/remote_setup_recipes.dart';

/// What to call a remote's service: "Google Drive" for `drive`. A type without
/// a well-known name is shown as rclone spells it.
String serviceName(String type) =>
    _serviceNames[type] ??
    kCuratedClouds
        .where((c) => c.type == type && c.id == type)
        .firstOrNull
        ?.label ??
    type;

/// Types that stand for more than one service, or are not among the choices
/// for a new remote.
const _serviceNames = {
  's3': 'S3 storage',
  'crypt': 'Encrypted',
  'union': 'Union',
  'combine': 'Combined',
  'alias': 'Alias',
  'google cloud storage': 'Google Cloud Storage',
  'azureblob': 'Azure Blob Storage',
  'smb': 'SMB',
  'ftp': 'FTP',
  'http': 'HTTP',
};

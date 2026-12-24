import '../../state/remote_setup_recipes.dart';

/// What to call a remote's service: "Google Drive" for `drive`, by the name it
/// goes by itself, and the one a new remote is offered under. A type nobody has
/// written down here gets a capital, so that it stands beside the others as a
/// name.
String serviceName(String type) =>
    _serviceNames[type] ??
    kCuratedClouds
        .where((c) => c.type == type && c.id == type)
        .firstOrNull
        ?.label ??
    (type.isEmpty ? type : '${type[0].toUpperCase()}${type.substring(1)}');

/// Types that stand for more than one service, or are not among the choices
/// for a new remote. All that rclone has.
const _serviceNames = {
  's3': 'S3 storage',
  'azureblob': 'Azure Blob Storage',
  'azurefiles': 'Azure Files',
  'box': 'Box',
  'cloudinary': 'Cloudinary',
  'doi': 'DOI',
  'drime': 'Drime',
  'fichier': '1Fichier',
  'filefabric': 'Enterprise File Fabric',
  'filelu': 'FileLu',
  'filen': 'Filen',
  'filescom': 'Files.com',
  'ftp': 'FTP',
  'gofile': 'Gofile',
  'google cloud storage': 'Google Cloud Storage',
  'google photos': 'Google Photos',
  'hdfs': 'HDFS',
  'hidrive': 'HiDrive',
  'http': 'HTTP',
  'huaweidrive': 'Huawei Drive',
  'imagekit': 'ImageKit',
  'internetarchive': 'Internet Archive',
  'internxt': 'Internxt',
  'jottacloud': 'Jottacloud',
  'koofr': 'Koofr',
  'linkbox': 'Linkbox',
  'mailru': 'Mail.ru Cloud',
  'mega': 'MEGA',
  'netstorage': 'Akamai NetStorage',
  'opendrive': 'OpenDrive',
  'oracleobjectstorage': 'Oracle Object Storage',
  'pcloud': 'pCloud',
  'pikpak': 'PikPak',
  'pixeldrain': 'Pixeldrain',
  'premiumizeme': 'premiumize.me',
  'protondrive': 'Proton Drive',
  'putio': 'Put.io',
  'qingstor': 'QingStor',
  'quatrix': 'Quatrix',
  'seafile': 'Seafile',
  'shade': 'Shade',
  'sharefile': 'ShareFile',
  'sia': 'Sia',
  'smb': 'SMB',
  'sugarsync': 'SugarSync',
  'swift': 'OpenStack Swift',
  'tardigrade': 'Storj',
  'ulozto': 'Uloz.to',
  'uptobox': 'Uptobox',
  'yandex': 'Yandex Disk',
  'zoho': 'Zoho WorkDrive',
  // Not a service, but something done to another remote.
  'alias': 'Alias',
  'archive': 'Archives',
  'cache': 'Cache',
  'chunker': 'Split files',
  'combine': 'Combined',
  'compress': 'Compressed',
  'crypt': 'Encrypted',
  'hasher': 'Checksums',
  'local': 'Local disk',
  'memory': 'Memory',
  'union': 'Union',
};

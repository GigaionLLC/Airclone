/// Which service a remote leads to, for the logo it is shown with.
library;

/// The service behind the remote with these [settings] from `rclone.conf`, by the
/// names of `kServiceLogos`. Null where there is none of its own, as with a
/// server of the user's or a remote that shows another one.
///
/// `s3` and `webdav` are languages that many services speak, so there the
/// setting `provider` or `vendor` decides, and the address where that says
/// nothing.
String? serviceIdOf(String type, [Map<Object?, Object?> settings = const {}]) {
  String of(String key) => '${settings[key] ?? ''}'.trim().toLowerCase();
  return switch (type) {
    's3' => _s3[of('provider')] ?? _byAddress(of('endpoint')),
    'webdav' =>
      _webdav[of('vendor')] ?? _byAddress(Uri.tryParse(of('url'))?.host ?? ''),
    'onedrive' =>
      of('drive_type') == 'documentlibrary' ? 'sharepoint' : 'onedrive',
    _ => _types[type],
  };
}

/// By the end of a host name, so that `s3.wasabisys.com.example.org` is nobody.
String? _byAddress(String address) {
  final host = Uri.tryParse(
    address.contains('://') ? address : 'https://$address',
  )?.host;
  if (host == null || host.isEmpty) return null;
  for (final MapEntry(key: domain, value: id) in _domains.entries) {
    if (host == domain || host.endsWith('.$domain')) return id;
  }
  return null;
}

const _types = {
  'azureblob': 'azure',
  'azurefiles': 'azure',
  'b2': 'backblaze',
  'box': 'box',
  'cloudinary': 'cloudinary',
  'drime': 'drime',
  'drive': 'googledrive',
  'dropbox': 'dropbox',
  'fichier': 'fichier',
  'filelu': 'filelu',
  'filen': 'filen',
  'filescom': 'filescom',
  'gofile': 'gofile',
  'google cloud storage': 'googlecloud',
  'google photos': 'googlephotos',
  'hdfs': 'hadoop',
  'huaweidrive': 'huawei',
  'imagekit': 'imagekit',
  'internetarchive': 'internetarchive',
  'internxt': 'internxt',
  'jottacloud': 'jottacloud',
  'koofr': 'koofr',
  'linkbox': 'linkbox',
  'mailru': 'mailru',
  'mega': 'mega',
  'netstorage': 'akamai',
  'oracleobjectstorage': 'oracle',
  'pcloud': 'pcloud',
  'pikpak': 'pikpak',
  'pixeldrain': 'pixeldrain',
  'premiumizeme': 'premiumize',
  'protondrive': 'protondrive',
  'putio': 'putio',
  'qingstor': 'qingcloud',
  'quatrix': 'quatrix',
  'seafile': 'seafile',
  'shade': 'shade',
  'sharefile': 'sharefile',
  'sia': 'sia',
  'storj': 'storj',
  'sugarsync': 'sugarsync',
  'swift': 'openstack',
  'tardigrade': 'storj',
  'ulozto': 'ulozto',
  'yandex': 'yandexdisk',
};

const _s3 = {
  'alibaba': 'alibaba',
  'aws': 'amazon',
  'ceph': 'ceph',
  'cloudflare': 'cloudflare',
  'digitalocean': 'digitalocean',
  'exaba': 'exaba',
  'filelu': 'filelu',
  'gcs': 'googlecloud',
  'hetzner': 'hetzner',
  'huaweiobs': 'huawei',
  'ibmcos': 'ibm',
  'leviia': 'leviia',
  'linode': 'linode',
  'lyvecloud': 'seagate',
  'mega': 'mega',
  'ovhcloud': 'ovhcloud',
  'scaleway': 'scaleway',
  'seaweedfs': 'seaweedfs',
  'storj': 'storj',
  'synology': 'synology',
  'wasabi': 'wasabi',
};

const _webdav = {
  'infinitescale': 'owncloud',
  'nextcloud': 'nextcloud',
  'owncloud': 'owncloud',
  'sharepoint': 'sharepoint',
  'sharepoint-ntlm': 'sharepoint',
};

const _domains = {
  'amazonaws.com': 'amazon',
  'backblazeb2.com': 'backblaze',
  'digitaloceanspaces.com': 'digitalocean',
  'googleapis.com': 'googlecloud',
  'koofr.net': 'koofr',
  'linodeobjects.com': 'linode',
  'pcloud.com': 'pcloud',
  'r2.cloudflarestorage.com': 'cloudflare',
  'scw.cloud': 'scaleway',
  'storjshare.io': 'storj',
  'wasabisys.com': 'wasabi',
  'your-objectstorage.com': 'hetzner',
  'your-storagebox.de': 'hetzner',
};

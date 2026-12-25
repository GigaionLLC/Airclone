/// The logos of the services, and where they stand in for our own icons.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vector_graphics/vector_graphics.dart';

import '../theme/tokens.dart';
import '../../rclone/models/remote.dart';
import '../../state/remotes_provider.dart';
import '../../state/service_id.dart';

/// The picture of each service of [serviceIdOf], in `assets/service_logos/`.
/// They belong to their owners: see the README there before adding one.
const kServiceLogos = {
  'akamai': 'png/akamai.png',
  'alibaba': 'png/alibaba.png',
  'amazon': 'png/amazon.png',
  'azure': 'png/azure.png',
  'backblaze': 'png/backblaze.png',
  'box': 'png/box.png',
  'ceph': 'png/ceph.png',
  'cloudflare': 'svg/cloudflare.svg',
  'cloudinary': 'png/cloudinary.png',
  'digitalocean': 'png/digitalocean.png',
  'drime': 'png/drime.png',
  'dropbox': 'png/dropbox.png',
  'exaba': 'png/exaba.png',
  'fichier': 'png/fichier.png',
  'filelu': 'png/filelu.png',
  'filen': 'png/filen.png',
  'filescom': 'svg/filescom.svg',
  'gofile': 'png/gofile.png',
  'googlecloud': 'png/googlecloud.png',
  'googledrive': 'png/googledrive.png',
  'googlephotos': 'svg/googlephotos.svg',
  'hadoop': 'png/hadoop.png',
  'hetzner': 'png/hetzner.png',
  'huawei': 'png/huawei.png',
  'ibm': 'png/ibm.png',
  'imagekit': 'png/imagekit.png',
  'internetarchive': 'png/internetarchive.png',
  'internxt': 'png/internxt.png',
  'jottacloud': 'png/jottacloud.png',
  'koofr': 'png/koofr.png',
  'leviia': 'svg/leviia.svg',
  'linkbox': 'png/linkbox.png',
  'linode': 'png/linode.png',
  'mailru': 'svg/mailru.svg',
  'mega': 'svg/mega.svg',
  'nextcloud': 'svg/nextcloud.svg',
  'onedrive': 'svg/onedrive.svg',
  'openstack': 'png/openstack.png',
  'oracle': 'png/oracle.png',
  'ovhcloud': 'png/ovhcloud.png',
  'owncloud': 'png/owncloud.png',
  'pcloud': 'png/pcloud.png',
  'pikpak': 'png/pikpak.png',
  'pixeldrain': 'png/pixeldrain.png',
  'premiumize': 'svg/premiumize.svg',
  'protondrive': 'svg/protondrive.svg',
  'putio': 'svg/putio.svg',
  'qingcloud': 'svg/qingcloud.svg',
  'quatrix': 'png/quatrix.png',
  'rackspace': 'png/rackspace.png',
  'scaleway': 'png/scaleway.png',
  'seafile': 'png/seafile.png',
  'seagate': 'svg/seagate.svg',
  'seaweedfs': 'png/seaweedfs.png',
  'shade': 'png/shade.png',
  'sharefile': 'png/sharefile.png',
  'sharepoint': 'svg/sharepoint.svg',
  'sia': 'png/sia.png',
  'storj': 'svg/storj.svg',
  'sugarsync': 'png/sugarsync.png',
  'synology': 'png/synology.png',
  'ulozto': 'png/ulozto.png',
  'wasabi': 'png/wasabi.png',
  'yandexdisk': 'png/yandexdisk.png',
};

/// Dark ones, and those whose owner wants them on white.
const _onWhite = {'digitalocean', 'googlephotos', 'huawei'};

/// The logo of the service that [remote] leads to, in the place of [child] and
/// exactly as large. [child] itself for a folder in the remote (a [path]), for a
/// disk, and for a remote without a logo.
class ServiceLogo extends ConsumerWidget {
  const ServiceLogo(
    this.remote, {
    super.key,
    this.path = '',
    required this.child,
  });

  final Remote? remote;
  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = this.remote;
    if (remote == null || path.isNotEmpty) return child;
    if (remote.temporary) return QuickBadge(child: child);
    // The folder that OneDrive and others keep on this computer has a logo too.
    if (remote.isLocal) return ServiceLogoOf(remote.service, child: child);
    // One from a pin or a saved tab knows its type only.
    final service =
        remote.service ??
        ref.watch(
          remotesProvider.select(
            (all) =>
                all.valueOrNull?.where((r) => r == remote).firstOrNull?.service,
          ),
        ) ??
        serviceIdOf(remote.type);
    return ServiceLogoOf(service, child: child);
  }
}

/// The mark of a server that is not saved, in the place of [child].
class QuickBadge extends StatelessWidget {
  const QuickBadge({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Opacity(opacity: 0, child: child),
      Positioned.fill(
        child: FittedBox(
          child: Icon(Icons.bolt, color: AircloneTheme.of(context).primary),
        ),
      ),
    ],
  );
}

/// The logo of [service], a name of [kServiceLogos], or [child] without one.
class ServiceLogoOf extends StatelessWidget {
  const ServiceLogoOf(this.service, {super.key, required this.child});

  final String? service;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final file = kServiceLogos[service];
    if (file == null) return child;
    final asset = 'assets/service_logos/$file';
    // The text beside it says the name, so a screen reader needs no other.
    Widget logo = file.endsWith('.svg')
        ? LayoutBuilder(
            // Without its size it is made as large as the file says, and blurry
            // where it is shown larger.
            builder: (_, box) => VectorGraphic(
              loader: AssetBytesLoader(asset),
              width: box.maxWidth,
              height: box.maxHeight,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => child,
            ),
          )
        : Image.asset(
            asset,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => child,
          );
    if (_onWhite.contains(service) &&
        Theme.of(context).brightness == Brightness.dark) {
      final on = logo;
      logo = LayoutBuilder(
        builder: (context, box) {
          final side = box.biggest.shortestSide;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(side * .2),
            ),
            child: Padding(padding: EdgeInsets.all(side * .1), child: on),
          );
        },
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        // Gives the size, in whatever way the icon comes by its own.
        ExcludeSemantics(
          child: Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: child,
          ),
        ),
        Positioned.fill(child: logo),
      ],
    );
  }
}

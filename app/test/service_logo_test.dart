import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/remote_setup_recipes.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/service_id.dart';
import 'package:airclone/src/ui/layout_kit/service_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_graphics/vector_graphics.dart';

const _folder = 'assets/service_logos';

void main() {
  test('the files, the list and the table of owners agree', () {
    final files = {
      for (final kind in ['png', 'svg'])
        for (final f in Directory('$_folder/$kind').listSync())
          '$kind/${f.uri.pathSegments.last}',
    };
    final table = RegExp(
      r'^\| `(.+?)` \| .+ \| .+ \| \[source\]\(https://\S+\) \| .+ \|$',
      multiLine: true,
    ).allMatches(File('$_folder/README.md').readAsStringSync());
    expect(kServiceLogos.values.toSet(), files);
    expect({for (final row in table) row[1]!}, files);
    expect(table.length, files.length);
  });

  test('no SVG runs or loads anything', () {
    for (final f in Directory('$_folder/svg').listSync().cast<File>()) {
      expect(
        f.readAsStringSync(),
        isNot(
          matches(
            RegExp(
              r'<script|<foreignObject|<image|\son\w+=|@import|href="(?!#)|'
              r'url\((?!["'
              "']?#)",
              caseSensitive: false,
            ),
          ),
        ),
        reason: f.path,
      );
    }
  });

  test('a service is known by its type, its provider or its address', () {
    const none = <String, String>{};
    for (final (type, settings, service) in [
      ('drive', none, 'googledrive'),
      ('onedrive', none, 'onedrive'),
      ('onedrive', {'drive_type': 'documentLibrary'}, 'sharepoint'),
      ('s3', {'provider': 'AWS'}, 'amazon'),
      ('s3', {'provider': 'Cloudflare'}, 'cloudflare'),
      (
        's3',
        {'provider': 'Other', 'endpoint': 's3.eu-1.backblazeb2.com'},
        'backblaze',
      ),
      ('s3', {'endpoint': 'https://S3.wasabisys.com:443/x'}, 'wasabi'),
      ('webdav', {'vendor': 'nextcloud', 'url': 'https://a.test'}, 'nextcloud'),
      (
        'webdav',
        {'vendor': 'other', 'url': 'https://app.koofr.net/dav'},
        'koofr',
      ),
      // Nobody's own, and one that only looks like somebody's.
      ('s3', none, null),
      ('s3', {'endpoint': 's3.wasabisys.com.example.org'}, null),
      ('s3', {'endpoint': 'notwasabisys.com'}, null),
      ('s3', {'endpoint': 'not an address %%'}, null),
      ('webdav', {'vendor': 'other', 'url': 'https://nas.test'}, null),
      ('sftp', none, null),
      ('crypt', none, null),
      ('iclouddrive', none, null),
    ]) {
      expect(serviceIdOf(type, settings), service, reason: '$type $settings');
    }
  });

  test('every tile of Add a cloud with a logo has its own', () {
    final seen = <String>{};
    for (final c in kPopularClouds) {
      final id = serviceIdOf(c.type, c.preset);
      if (id == null) continue;
      expect(kServiceLogos, contains(id));
      expect(seen.add(id), isTrue, reason: '${c.id} has the logo of another');
    }
  });

  const icon = Icon(Icons.cloud_outlined, size: 18);
  Future<void> show(
    WidgetTester t,
    Widget child, {
    List<Remote> remotes = const [],
  }) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [remotesProvider.overrideWith((_) => remotes)],
        child: MaterialApp(
          home: Center(child: Material(child: child)),
        ),
      ),
    );
    await t.pump();
  }

  testWidgets('a logo is as large as the icon, and only of a whole remote', (
    t,
  ) async {
    const drive = Remote(name: 'a', type: 'drive', fs: 'a:');
    await show(t, const ServiceLogo(drive, child: icon));
    expect(find.byType(Image), findsOneWidget);
    expect(t.getSize(find.byType(ServiceLogo)), const Size(18, 18));
    expect(t.getSize(find.byType(Image)), const Size(18, 18));

    for (final (remote, path) in [
      (drive, 'folder'),
      (const Remote(name: 'b', type: 'sftp', fs: 'b:'), ''),
      (null, ''),
    ]) {
      await show(t, ServiceLogo(remote, path: path, child: icon));
      expect(find.byType(Image), findsNothing);
      expect(find.byType(VectorGraphic), findsNothing);
      expect(find.byIcon(Icons.cloud_outlined), findsOneWidget);
    }
  });

  testWidgets('a pin finds the service of its remote', (t) async {
    await show(
      t,
      const ServiceLogo(
        Remote(name: 'c', type: 's3', fs: 'c:'),
        child: icon,
      ),
      remotes: const [
        Remote(name: 'c', type: 's3', fs: 'c:', service: 'cloudflare'),
      ],
    );
    expect(find.byType(VectorGraphic), findsOneWidget);
  });

  testWidgets('every logo can be drawn', (t) async {
    for (final MapEntry(key: id, value: file) in kServiceLogos.entries) {
      final asset = '$_folder/$file';
      await show(t, ServiceLogoOf(id, child: icon));
      await t.runAsync(() async {
        if (file.endsWith('.svg')) {
          final picture = await vg.loadPicture(AssetBytesLoader(asset), null);
          expect(picture.size.isEmpty, isFalse, reason: id);
          picture.picture.dispose();
        } else {
          Object? failed;
          await precacheImage(
            AssetImage(asset),
            t.element(find.byType(ServiceLogoOf)),
            onError: (e, _) => failed = e,
          );
          expect(failed, isNull, reason: id);
        }
      });
    }
  });
}

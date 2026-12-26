import 'package:airclone/src/state/app_info.dart';
import 'package:airclone/src/state/install_source.dart';
import 'package:airclone/src/update/update_fetch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Example app',
      packageName: 'example.app',
      version: '1.2.3',
      buildNumber: '123',
      buildSignature: 'example-build',
    );
  });

  test(
    'direct update checks send only a release request and app user agent',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response('{"tag_name":"v2.0.0"}', 200);
      });
      addTearDown(client.close);
      final container = ProviderContainer(
        overrides: [
          installSourceProvider.overrideWith(
            (_) => const InstallSource(
              channel: InstallChannel.directDownload,
              storeName: 'releases',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final app = await http.runWithClient(
        () => container.read(updateCheckProvider.future),
        () => client,
      );
      expect((app as ReleaseUpdateInfo).latestTag, 'v2.0.0');
      expect(await newestReleaseTag(client: client), 'v2.0.0');

      expect(requests, hasLength(2));
      for (final request in requests) {
        expect(request.method, 'GET');
        expect(
          request.url,
          Uri.parse(
            'https://api.github.com/repos/GigaionLLC/Airclone/releases/latest',
          ),
        );
        expect(request.headers, hasLength(1));
        expect(request.headers.entries.single.key.toLowerCase(), 'user-agent');
        expect(request.headers.entries.single.value, 'airclone');
        expect(request.bodyBytes, isEmpty);
      }
    },
  );

  test('a store install never sends a release request', () async {
    final client = MockClient((_) async => fail('Unexpected update request'));
    addTearDown(client.close);
    final container = ProviderContainer(
      overrides: [
        installSourceProvider.overrideWith(
          (_) => const InstallSource(
            channel: InstallChannel.appStore,
            storeName: 'App Store',
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(
      await http.runWithClient(
        () => container.read(updateCheckProvider.future),
        () => client,
      ),
      isA<StoreManagedUpdates>(),
    );
  });
}

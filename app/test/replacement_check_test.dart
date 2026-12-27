/// What is looked at before something is replaced, and what a look that could
/// not be taken means.
library;

import 'package:airclone/src/state/replacement_check.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

/// A storage that is not a disk here, with a folder `F`.
class _Cloud implements RcloneClient {
  bool slow = false;
  bool offline = false;
  Map<String, dynamic>? item = {'Name': 'F', 'Path': 'F', 'IsDir': true};
  List<Map<String, dynamic>> inside = [
    {'Path': 'a.txt', 'Name': 'a.txt', 'IsDir': false, 'Size': 1},
    {'Path': 'sub', 'Name': 'sub', 'IsDir': true, 'Size': -1, 'ModTime': 'now'},
  ];
  final asked = <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    asked.add((method, params ?? const {}));
    if (offline) throw RcloneException(method, 'offline');
    return switch (method) {
      'operations/fsinfo' => {
        'Features': {'SlowModTime': slow},
      },
      'operations/stat' => {'item': item},
      'operations/list' => {'list': inside},
      _ => <String, dynamic>{},
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const at = (fs: 'cloud:', path: 'F');

  Map<String, dynamic> optionsOf(_Cloud cloud, String method) =>
      cloud.asked.lastWhere((c) => c.$1 == method).$2['opt']
          as Map<String, dynamic>;

  test('a folder is looked at one level deep', () async {
    final cloud = _Cloud();
    final check = await ReplacementCheck.capture(cloud, at);
    expect(optionsOf(cloud, 'operations/list')['recurse'], isNot(true));
    expect(await check.stillApproved(cloud), isTrue);

    // A folder's own time says little.
    cloud.inside[1]['ModTime'] = 'later';
    expect(await check.stillApproved(cloud), isTrue);
    cloud.inside[0]['Size'] = 2;
    expect(await check.stillApproved(cloud), isFalse);
  });

  test('times are left out of a folder where they are slow', () async {
    final cloud = _Cloud()..slow = true;
    await ReplacementCheck.capture(cloud, at);
    expect(optionsOf(cloud, 'operations/list')['noModTime'], isTrue);
    // The one thing asked about by name is asked in full, with no checksum.
    final stat = cloud.asked.lastWhere((c) => c.$1 == 'operations/stat').$2;
    expect(stat.containsKey('opt'), isFalse);
  });

  test('what is seen to be gone is not replaced', () async {
    final cloud = _Cloud();
    final check = await ReplacementCheck.capture(cloud, at);
    cloud.item = null;
    expect(await check.stillApproved(cloud), isFalse);
  });

  test('what cannot be looked at does not stop the person', () async {
    final cloud = _Cloud();
    final check = await ReplacementCheck.capture(cloud, at);
    cloud.offline = true;
    expect(await check.stillApproved(cloud), isTrue);

    final never = await ReplacementCheck.capture(cloud, at);
    cloud.offline = false;
    expect(await never.stillApproved(cloud), isTrue);
  });
}

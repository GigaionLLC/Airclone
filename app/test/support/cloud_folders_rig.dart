/// Remotes with folders, in a config that `config/update` changes.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/cloud_folders.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/layout_kit/side_list.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'shell_harness.dart';

class FoldersClient extends ShellClient {
  FoldersClient(Map<String, String> folders)
    : config = {
        for (final e in folders.entries)
          e.key: {
            'type': 'sftp',
            'host': 'files.example.com',
            if (e.value.isNotEmpty) kCloudFolderKey: e.value,
          },
      };
  final Map<String, Map<String, String>> config;

  /// The config cannot be written.
  bool readOnly = false;

  Map<String, String> get written => {
    for (final e in config.entries)
      if ((e.value[kCloudFolderKey] ?? '') case final f when f.isNotEmpty)
        e.key: f,
  };

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'config/update') {
      calls.add((method, params!));
      if (readOnly) throw StateError('read only');
      config[params['name']]!.addAll(
        (params['parameters'] as Map).cast<String, String>(),
      );
      return {};
    }
    return super.rpc(method, params);
  }

  List<Override> get overrides => [
    remotesProvider.overrideWith((ref) async {
      ref.watch(engineControllerProvider);
      return [
        for (final e in config.entries)
          Remote(
            name: e.key,
            type: e.value['type']!,
            fs: '${e.key}:',
            folder: cloudFolderFrom(e.value[kCloudFolderKey]),
          ),
      ];
    }),
  ];
}

/// The clouds and their folders on the side bar, from the top down. A folder is
/// in brackets, and what is in one is further in.
List<String> cloudLines(WidgetTester t) {
  final all =
      find
          .byWidgetPredicate(
            (w) =>
                w is KitSideRow &&
                !w.heading &&
                ((w.folder ?? '').isNotEmpty ||
                    w.place != null &&
                        w.place!.path.isEmpty &&
                        !w.place!.remote.isLocal),
          )
          .evaluate()
          .toList()
        ..sort((a, b) => _top(a).compareTo(_top(b)));
  return [
    for (final e in all)
      switch (e.widget as KitSideRow) {
        KitSideRow(:final folder?) => '[$folder]',
        final r => r.place!.label,
      },
  ];
}

double _top(Element e) =>
    (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;

Finder folderRow(String folder) => find.byWidgetPredicate(
  (w) => w is KitSideRow && !w.heading && w.folder == folder,
);

Finder cloudRow(String name) => find.byWidgetPredicate(
  (w) => w is KitSideRow && w.place?.label == name && w.place!.path.isEmpty,
);

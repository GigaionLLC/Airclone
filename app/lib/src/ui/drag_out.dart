/// What a drag of files offers to other programs, and how the app knows its own.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../native/recycle_bin_paths.dart' show exactPath;
import '../state/host_platform.dart';
import 'pane_drag.dart';

/// Where everything in [data] is on this computer, from all of its folders.
/// Empty for the files of a remote: there is no file to give away. In a browser
/// too, where the disk is that of another computer.
///
/// Always one path for each thing that is dragged: a program that got fewer
/// would copy those without a word, and the user might then delete them all.
Future<List<String>> pathsToDrag(
  PaneDragData data, {
  bool? windows,
  Future<List<String>> Function(String folder) namesIn = _namesIn,
}) async {
  if (!data.remote.isLocal || HostPlatform.isWeb) return const [];
  final onWindows = windows ?? HostPlatform.isWindows;
  final fs = data.remote.fs.endsWith('/')
      ? data.remote.fs
      : '${data.remote.fs}/';
  // Few names need a look at their folder, and each folder is read once.
  final names = <String, List<String>>{};
  Future<String> pathOf(String path) async {
    while (true) {
      String? unread;
      try {
        final exact = exactPath(
          fs,
          path,
          windows: onWindows,
          namesIn: (folder) {
            final known = names[folder];
            if (known == null) unread = folder;
            return known!;
          },
        );
        return onWindows ? _short(exact) : exact;
      } catch (_) {
        final folder = unread;
        // The name as it is listed: a program that finds no such file says so.
        if (folder == null) {
          return onWindows ? '$fs$path'.replaceAll('/', r'\') : '$fs$path';
        }
        try {
          names[folder] = await namesIn(folder);
        } catch (_) {
          names[folder] = const [];
        }
      }
    }
  }

  return [
    for (final folder in data.folders)
      for (final file in folder.files)
        await pathOf(joinPath(folder.parentPath, file.name)),
  ];
}

Future<List<String>> _namesIn(String folder) async => [
  await for (final e in Directory(folder).list(followLinks: false))
    e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1),
];

/// [exact] without the prefix that few programs understand.
String _short(String exact) => exact.startsWith(r'\\?\UNC\')
    ? '\\\\${exact.substring(8)}'
    : exact.startsWith(r'\\?\')
    ? exact.substring(4)
    : exact;

/// Windows (CF_HDROP) and Linux (text/uri-list) pass files on as one list, which
/// the drag library can also put together from one item per file. But it hands
/// over each item by itself: 5,000 of them took six seconds before the drag
/// began, and as one list they take none.
///
/// The Windows paths do not go by way of a `Uri`, which writes some servers
/// otherwise and refuses others.
const _fileList = SimpleValueFormat<List<String>>(
  windows: SimplePlatformCodec(
    formats: ['NativeShell_CF_15'],
    onEncode: _dropFiles,
  ),
  linux: SimplePlatformCodec(formats: ['text/uri-list'], onEncode: _uriList),
);

/// The library ends the last path and the list.
String _dropFiles(List<String> paths, PlatformFormat _) => paths.join('\x00');

/// The library ends the last line.
String _uriList(List<String> paths, PlatformFormat _) =>
    paths.map(_uri).join('\r\n');

Uri _uri(String path) => Uri.file(path, windows: false);

/// A Mac takes one file per item, and nothing else.
bool get _oneByOne => defaultTargetPlatform == TargetPlatform.macOS;

/// The item that stands for the drag of [data] in the app itself: it has all of
/// it as `localData`. For other programs it has the files at [paths], but see
/// [withOtherFiles].
DragItem dragItemFor(PaneDragData data, List<String> paths) {
  final item = DragItem(
    localData: data.toJson(),
    suggestedName: data.count == 1 ? data.files.first.name : null,
  );
  // First, for programs that take the first thing they know.
  if (paths.isNotEmpty) {
    item.add(_oneByOne ? Formats.fileUri(_uri(paths.first)) : _fileList(paths));
  }
  // The names. Also what drop regions of the app wait for: see
  // NativePaneDropRegion.
  item.add(
    Formats.plainText(
      [
        for (final folder in data.folders)
          for (final file in folder.files) file.name,
      ].join('\n'),
    ),
  );
  return item;
}

/// [first] with whatever of [paths] the item of [dragItemFor] could not hold. The
/// app itself passes over these items: they have no `localData`.
DragConfiguration withOtherFiles(DragConfiguration first, List<String> paths) {
  if (!_oneByOne || paths.length < 2) return first;
  // Each has to have a picture. The first one shows them all.
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder);
  final picture = recorder.endRecording();
  final nothing = picture.toImageSync(1, 1);
  picture.dispose();
  final at = first.items.first.image.rect.topLeft & const Size(1, 1);
  final others = [
    for (final path in paths.skip(1))
      DragConfigurationItem(
        item: DragItem()..add(Formats.fileUri(_uri(path))),
        image: TargetedWidgetSnapshot(
          WidgetSnapshot.image(nothing.clone()),
          at,
        ),
      ),
  ];
  nothing.dispose();
  return DragConfiguration(
    items: [...first.items, ...others],
    allowedOperations: first.allowedOperations,
    options: first.options,
  );
}

/// Whether [session] is a drag of this app.
bool isOwnDrag(DropSession session) =>
    session.items.any((i) => i.localData is Map);

/// What a drag of this app carries, or null for one of another program.
PaneDragData? ownDragIn(DropSession session) => _own[session] ??= () {
  for (final item in session.items) {
    if (item.localData case final Map own) {
      return PaneDragData.fromJson(Map<String, dynamic>.from(own));
    }
  }
  return null;
}();
final _own = Expando<PaneDragData>();

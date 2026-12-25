/// The Windows side of `explorer_places.dart`. It only reads: nothing here can
/// change what Explorer shows.
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'registry_read_io.dart';

/// A folder on the left side of Explorer. [program] is what the program that
/// keeps it calls itself, such as `Proton Drive`, and null in Quick access.
typedef ExplorerFolder = ({String name, String path, String? program});

final _ole = DynamicLibrary.open('ole32.dll');
final _shell = DynamicLibrary.open('shell32.dll');

// ---- The shell ----

final class _Guid extends Struct {
  @Array(16)
  external Array<Uint8> bytes;
}

typedef _Object = Pointer<Pointer<Pointer<Void>>>;

Pointer<NativeFunction<T>> _method<T extends Function>(_Object o, int at) =>
    o.value[at].cast<NativeFunction<T>>();

void _release(_Object o) => _method<Uint32 Function(_Object)>(
  o,
  2,
).asFunction<int Function(_Object)>()(o);

final _coInitialize = _ole
    .lookupFunction<
      Int32 Function(Pointer<Void>, Uint32),
      int Function(Pointer<Void>, int)
    >('CoInitializeEx');
final _coUninitialize = _ole.lookupFunction<Void Function(), void Function()>(
  'CoUninitialize',
);
final _coTaskFree = _ole
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'CoTaskMemFree',
    );
final _guidFrom = _ole
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Pointer<_Guid>),
      int Function(Pointer<Utf16>, Pointer<_Guid>)
    >('CLSIDFromString');
final _itemFromPath = _shell
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<_Guid>,
        Pointer<_Object>,
      ),
      int Function(
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<_Guid>,
        Pointer<_Object>,
      )
    >('SHCreateItemFromParsingName');
final _knownFolder = _shell
    .lookupFunction<
      Int32 Function(
        Pointer<_Guid>,
        Uint32,
        Pointer<Void>,
        Pointer<Pointer<Utf16>>,
      ),
      int Function(Pointer<_Guid>, int, Pointer<Void>, Pointer<Pointer<Utf16>>)
    >('SHGetKnownFolderPath');

/// Null when [text] is no GUID.
Pointer<_Guid>? _guid(Allocator a, String text) {
  final g = a<_Guid>();
  return _guidFrom(text.toNativeUtf16(allocator: a), g) < 0 ? null : g;
}

String? _taken(Pointer<Pointer<Utf16>> out) {
  if (out.value == nullptr) return null;
  final text = out.value.toDartString();
  _coTaskFree(out.value.cast());
  return text.isEmpty ? null : text;
}

String? _knownPath(String id) => using((a) {
  final g = _guid(a, id);
  if (g == null) return null;
  const dontLookAtTheDisk = 0x4000;
  final out = a<Pointer<Utf16>>();
  final got = _knownFolder(g, dontLookAtTheDisk, nullptr, out);
  final path = _taken(out);
  return got < 0 ? null : path;
});

const _shellItem = '{43826D1E-E718-42EE-BC55-A1E261C37BFE}';
const _shown = 0;
const _onDisk = 0x80058000;

String? _nameOf(_Object item, int which) => using((a) {
  final out = a<Pointer<Utf16>>();
  final got =
      _method<Int32 Function(_Object, Uint32, Pointer<Pointer<Utf16>>)>(
        item,
        5,
      ).asFunction<int Function(_Object, int, Pointer<Pointer<Utf16>>)>()(
        item,
        which,
        out,
      );
  return got < 0 ? null : _taken(out);
});

/// Folders on a disk, and not a ZIP file, which the shell opens like one.
bool _isFolder(_Object item) => using((a) {
  const folder = 0x20000000;
  const file = 0x00400000;
  const onDisk = 0x40000000;
  final out = a<Uint32>();
  final got =
      _method<Int32 Function(_Object, Uint32, Pointer<Uint32>)>(
        item,
        6,
      ).asFunction<int Function(_Object, int, Pointer<Uint32>)>()(
        item,
        folder | file | onDisk,
        out,
      );
  return got >= 0 && out.value & (folder | file | onDisk) == folder | onDisk;
});

_Object? _itemAt(String name) => using((a) {
  final out = a<_Object>();
  final got = _itemFromPath(
    name.toNativeUtf16(allocator: a),
    nullptr,
    _guid(a, _shellItem)!,
    out,
  );
  return got < 0 || out.value == nullptr ? null : out.value;
});

/// Quick access as Explorer has it, pinned folders and often used ones.
List<ExplorerFolder> _quickAccess() => using((a) {
  final home = _itemAt('shell:::{679F85CB-0220-4080-B29B-5540CC05AAB6}');
  if (home == null) return const [];
  final out = a<_Object>();
  final int got;
  try {
    got =
        _method<
              Int32 Function(
                _Object,
                Pointer<Void>,
                Pointer<_Guid>,
                Pointer<_Guid>,
                Pointer<_Object>,
              )
            >(home, 3)
            .asFunction<
              int Function(
                _Object,
                Pointer<Void>,
                Pointer<_Guid>,
                Pointer<_Guid>,
                Pointer<_Object>,
              )
            >()(
          home,
          nullptr,
          _guid(a, '{94F60519-2850-4924-AA5A-D15E84868039}')!,
          _guid(a, '{70629033-E363-4A28-A567-0DB78006E6D7}')!,
          out,
        );
  } finally {
    _release(home);
  }
  if (got < 0 || out.value == nullptr) return const [];
  final all = out.value;
  final next =
      _method<
            Int32 Function(_Object, Uint32, Pointer<_Object>, Pointer<Uint32>)
          >(all, 3)
          .asFunction<
            int Function(_Object, int, Pointer<_Object>, Pointer<Uint32>)
          >();
  final folders = <ExplorerFolder>[];
  final one = a<_Object>();
  final count = a<Uint32>();
  try {
    // It lists recent files too, so there is an end to it.
    for (var i = 0; i < 500; i++) {
      count.value = 0;
      if (next(all, 1, one, count) != 0 || count.value != 1) break;
      final item = one.value;
      try {
        if (!_isFolder(item)) continue;
        final path = _nameOf(item, _onDisk);
        if (path == null) continue;
        folders.add((
          name: _nameOf(item, _shown) ?? path,
          path: path,
          program: null,
        ));
      } finally {
        _release(item);
      }
    }
  } finally {
    _release(all);
  }
  return folders;
});

/// The folders that programs have put into Explorer, as it orders them: those
/// that Windows itself knows (OneDrive), and then the others by name.
({List<ExplorerFolder> first, List<ExplorerFolder> others}) _ofPrograms() {
  final first = <ExplorerFolder>[];
  final others = <ExplorerFolder>[];
  const list =
      r'Software\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace';
  for (final id in registryKeys(registryCurrentUser, list)) {
    final at = 'CLSID\\$id';
    final bag = '$at\\Instance\\InitPropertyBag';
    if (registryNumber(
          registryClassesRoot,
          at,
          'System.IsPinnedToNameSpaceTree',
        ) !=
        1) {
      continue;
    }
    final known = registryText(registryClassesRoot, bag, 'TargetKnownFolder');
    final path = known == null
        ? registryText(registryClassesRoot, bag, 'TargetFolderPath')
        : _knownPath(known);
    if (path == null) continue;
    final program = registryText(registryClassesRoot, at, '') ?? '';
    final item = _itemAt('shell:::$id');
    final String name;
    try {
      name = item == null ? program : _nameOf(item, _shown) ?? program;
    } finally {
      if (item != null) _release(item);
    }
    if (name.isEmpty) continue;
    (known == null ? others : first).add((
      name: name,
      path: path,
      program: program,
    ));
  }
  int byName(ExplorerFolder a, ExplorerFolder b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());
  return (first: first..sort(byName), others: others..sort(byName));
}

/// All of them, from the top down. A folder that is gone may be among them. Only
/// for Windows, and not on the main thread: the shell can take its time.
List<ExplorerFolder> windowsExplorerFolders([Object? _]) {
  const apartment = 0x2 | 0x4; // And no OLE1.
  if (_coInitialize(nullptr, apartment) < 0) return const [];
  try {
    final programs = _ofPrograms();
    return [...programs.first, ..._quickAccess(), ...programs.others];
  } finally {
    _coUninitialize();
  }
}

/// Where the user's own folders are, by what `LocalKind` calls them.
Map<String, String> windowsKnownFolders([Object? _]) => {
  for (final MapEntry(:key, :value) in const {
    'home': '{5E6C858F-0E22-4760-9AFE-EA3317B67173}',
    'desktop': '{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}',
    'documents': '{FDD39AD0-238F-46AF-ADB4-6C85480369C7}',
    'downloads': '{374DE290-123F-4565-9164-39C4925E467B}',
    'pictures': '{33E28130-4E1E-4676-835A-98395C3BC3BB}',
    'music': '{4BD8D571-6D19-48D3-BE97-422220080E43}',
    'videos': '{18989B1D-99B5-455B-841C-AB7C74E4DDFC}',
  }.entries)
    key: ?_knownPath(value),
};

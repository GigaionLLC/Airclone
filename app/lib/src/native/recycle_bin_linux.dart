/// The Trash of a Linux desktop, through GIO, which every GTK app has loaded.
///
/// GIO keeps to the Trash specification of freedesktop.org: the Trash in the home
/// folder, or one at the top of another disk, with the note on where a file came
/// from. In a sandbox such as Flatpak it asks the desktop to do it, through the
/// Trash portal. It moves a link itself, never what the link leads to.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../state/build_flavor.dart';
import '../state/recycle_bin.dart';

final class _GError extends Struct {
  @Uint32()
  external int domain;
  @Int32()
  external int code;
  external Pointer<Utf8> message;
}

class _Gio {
  _Gio(DynamicLibrary gio, DynamicLibrary object, DynamicLibrary glib)
    : newForPath = gio
          .lookupFunction<
            Pointer<Void> Function(Pointer<Utf8>),
            Pointer<Void> Function(Pointer<Utf8>)
          >('g_file_new_for_path'),
      trash = gio
          .lookupFunction<
            Int32 Function(
              Pointer<Void>,
              Pointer<Void>,
              Pointer<Pointer<_GError>>,
            ),
            int Function(
              Pointer<Void>,
              Pointer<Void>,
              Pointer<Pointer<_GError>>,
            )
          >('g_file_trash'),
      queryInfo = gio
          .lookupFunction<
            Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Utf8>,
              Int32,
              Pointer<Void>,
              Pointer<Pointer<_GError>>,
            ),
            Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Utf8>,
              int,
              Pointer<Void>,
              Pointer<Pointer<_GError>>,
            )
          >('g_file_query_info'),
      getBoolean = gio
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Utf8>),
            int Function(Pointer<Void>, Pointer<Utf8>)
          >('g_file_info_get_attribute_boolean'),
      ioErrors = gio.lookupFunction<Uint32 Function(), int Function()>(
        'g_io_error_quark',
      ),
      unref = object
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('g_object_unref'),
      freeError = glib
          .lookupFunction<
            Void Function(Pointer<_GError>),
            void Function(Pointer<_GError>)
          >('g_error_free');

  final Pointer<Void> Function(Pointer<Utf8>) newForPath;
  final int Function(Pointer<Void>, Pointer<Void>, Pointer<Pointer<_GError>>)
  trash;
  final Pointer<Void> Function(
    Pointer<Void>,
    Pointer<Utf8>,
    int,
    Pointer<Void>,
    Pointer<Pointer<_GError>>,
  )
  queryInfo;
  final int Function(Pointer<Void>, Pointer<Utf8>) getBoolean;
  final int Function() ioErrors;
  final void Function(Pointer<Void>) unref;
  final void Function(Pointer<_GError>) freeError;

  /// Null when this computer has no GIO.
  static final _Gio? instance = () {
    try {
      return _Gio(
        DynamicLibrary.open('libgio-2.0.so.0'),
        DynamicLibrary.open('libgobject-2.0.so.0'),
        DynamicLibrary.open('libglib-2.0.so.0'),
      );
    } catch (_) {
      return null;
    }
  }();
}

const _noTrash = 'This place has no Trash.';

/// Why nothing in [folder] can go to the Trash, or null when it can. [probe] is
/// a path in it; without one, any that is there is asked about.
String? linuxWhyNoTrash(String folder, {String? probe}) {
  final gio = _Gio.instance;
  if (gio == null) return 'This computer has no Trash.';
  // The desktop decides there, and says so only when it is asked to do it. A no
  // from it leads to the question.
  if (kRunningInFlatpak) return null;
  var path = probe;
  if (path == null) {
    try {
      path = Directory(folder).listSync(followLinks: false).firstOrNull?.path;
    } on FileSystemException {
      return _noTrash;
    }
    if (path == null) return null; // Nothing to ask about, nor to delete.
  }
  final text = path.toNativeUtf8();
  final what = 'access::can-trash'.toNativeUtf8();
  final file = gio.newForPath(text);
  try {
    final info = gio.queryInfo(file, what, 1, nullptr, nullptr);
    if (info == nullptr) return _noTrash;
    final can = gio.getBoolean(info, what) != 0;
    gio.unref(info);
    return can ? null : _noTrash;
  } finally {
    gio.unref(file);
    malloc
      ..free(text)
      ..free(what);
  }
}

/// Moves what is at [path] to the Trash.
void linuxTrash(String path) {
  final gio = _Gio.instance;
  if (gio == null) throw const BinRefused('This computer has no Trash.');
  final text = path.toNativeUtf8();
  final error = calloc<Pointer<_GError>>();
  final file = gio.newForPath(text);
  try {
    if (gio.trash(file, nullptr, error) != 0) return;
    final e = error.value;
    if (e == nullptr) throw const BinRefused('The Trash did not take it.');
    // G_IO_ERROR_NOT_FOUND, _PERMISSION_DENIED, _READ_ONLY and _BUSY. What a
    // sandbox answers has none of them.
    final why = e.ref.domain == gio.ioErrors()
        ? switch (e.ref.code) {
            1 => 'It is not there any more.',
            14 => 'You do not have permission to delete it.',
            21 => 'This place is read-only.',
            26 => 'Another program is using it.',
            _ => null,
          }
        : null;
    gio.freeError(e);
    throw why == null
        ? const BinRefused('The Trash did not take it.')
        : BinFailed(why);
  } finally {
    gio.unref(file);
    calloc.free(error);
    malloc.free(text);
  }
}

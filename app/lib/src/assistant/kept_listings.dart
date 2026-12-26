/// The last listings and search results, for the pages after the first.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'gate.dart';

/// All rows, of which a page is a part.
typedef Listing = ({List<RcloneFile> rows, int scanned, bool cut});

/// Read once, so that a big folder in a cloud is not read again for each page,
/// and what changes meanwhile is neither missed nor there twice.
///
/// It allows nothing: only a call that the gate has let through gets here, and
/// it gets no more than what the same program was told of the same folder.
class KeptListings {
  KeptListings(this._now);
  final DateTime Function() _now;

  static const most = 4;
  static const time = Duration(seconds: 60);

  /// Of all of them together, roughly in bytes.
  static const mostSize = 64 * 1024 * 1024;

  /// The one used last at the end.
  final _all = <Object, ({Listing listing, int size, DateTime at})>{};
  Timer? _tidy;

  @visibleForTesting
  int get length => _all.length;

  /// The connection and the engine are the objects themselves. The rest is where
  /// the path leads to now, which a link or a setting can have changed.
  static Object _keyOf(AllowedCall call) {
    final at = call.target!;
    return (
      (call.caller, call.client, call.command, call.args['query']),
      (at.place.id, at.place.remote, at.path, at.fs, at.noLinksFs),
      (at.mayHaveLinks, at.followsLinks, at.disk, at.onDisk),
    );
  }

  /// What [call] goes on in: what was kept, or else what [read] says now. A call
  /// without a cursor always reads.
  Future<Listing> of(AllowedCall call, Future<Listing> Function() read) async {
    _dropOld();
    final key = _keyOf(call);
    final known = _all.remove(key);
    final listing = call.args['cursor'] != null && known != null
        ? known.listing
        : await read();
    _keep(key, listing);
    return listing;
  }

  void _keep(Object key, Listing listing) {
    final size = listing.rows.fold(
      0,
      (sum, f) => sum + 200 + 2 * (f.name.length + f.path.length),
    );
    if (size > mostSize) return;
    _all.remove(key);
    _all[key] = (listing: listing, size: size, at: _now());
    while (_all.length > most ||
        _all.values.fold(0, (sum, k) => sum + k.size) > mostSize) {
      _all.remove(_all.keys.first);
    }
    // Also when nobody asks any more.
    _tidy?.cancel();
    _tidy = Timer(time, _all.clear);
  }

  void _dropOld() {
    final now = _now();
    _all.removeWhere((_, k) => now.difference(k.at).abs() >= time);
  }
}

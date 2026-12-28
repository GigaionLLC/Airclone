import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether a NEW transfer-options window starts with "Keep file details
/// (metadata)" ticked, remembered across launches.
///
/// Only the options dialog writes this, and only when the person ticks "Use
/// this choice for new tasks" and confirms the window. Saved tasks never read
/// it: their own JSON value decides, and old JSON without the field stays off.
/// Off by default.
class KeepFileDetailsDefault extends Notifier<bool> {
  static const _key = 'transfer_keep_file_details_default';

  late Future<void> _ready;
  bool _chosen = false;

  @override
  bool build() {
    _ready = _load();
    return false;
  }

  /// Completes once the saved value has been read. A failed read leaves it
  /// off rather than keeping a new window waiting.
  Future<void> get ready => _ready;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getBool(_key);
      // A choice made while this was still in flight wins over the late read.
      if (!_chosen) state = v ?? false;
    } catch (_) {
      if (!_chosen) state = false;
    }
  }

  Future<void> _writes = Future<void>.value();

  Future<void> set(bool value) {
    _chosen = true;
    state = value;
    // Chain disk writes so a slower earlier write cannot land after a newer
    // one; a failed write is caught and still lets the next one run.
    final next = _writes.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_key, value);
      } catch (_) {
        // Best-effort: the in-memory value still applies for this session.
      }
    });
    _writes = next;
    return next;
  }
}

/// The remembered "Keep file details" default for new transfer windows.
final keepFileDetailsDefaultProvider =
    NotifierProvider<KeepFileDetailsDefault, bool>(KeepFileDetailsDefault.new);

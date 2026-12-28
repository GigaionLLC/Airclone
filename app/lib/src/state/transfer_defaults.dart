import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether a NEW transfer-options window starts with "Keep file details"
/// ticked, remembered across launches.
///
/// Only the options dialog writes this, and only when the person ticks "Use
/// this choice for new tasks" and confirms the window. Saved tasks never read
/// it: their own JSON value decides, and old JSON without the field stays off.
/// Off by default.
class KeepFileDetailsDefault extends Notifier<bool> {
  static const _key = 'transfer_keep_file_details_default';

  @override
  bool build() {
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getBool(_key);
      if (v != null) state = v;
    } catch (_) {
      // Unreadable preferences keep the shipped default (off).
    }
  }

  Future<void> set(bool value) async {
    state = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, value);
    } catch (_) {
      // Best-effort: the in-memory value still applies for this session.
    }
  }
}

/// The remembered "Keep file details" default for new transfer windows.
final keepFileDetailsDefaultProvider =
    NotifierProvider<KeepFileDetailsDefault, bool>(KeepFileDetailsDefault.new);

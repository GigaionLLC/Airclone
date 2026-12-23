/// Google limits the sign-in that every rclone app shares, and what Airclone
/// does about it: say so, and why, before people meet a slow cloud.
///
/// rclone has one client id for Google Drive and Google Photos built in. Google
/// "heavily rate limits" it from 1 April 2027 (rclone's announcement,
/// [kGoogleNewsUrl], 2026-11-26). It is not switched off. A client id of one's
/// own is not affected, and "Sign in again" moves a remote over to it: rclone
/// asks for one whenever a remote has none.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'remotes_provider.dart';

/// The announcement, by the author of rclone.
const kGoogleNewsUrl =
    'https://forum.rclone.org/t/google-drive-and-google-photos-users-action-required/54005/28';

/// From this day Google limits the shared sign-in.
final kGoogleLimitsFrom = DateTime(2027, 4);

/// Whether that has begun. Replaced by tests.
final googleLimitsNowProvider = Provider<bool>(
  (_) => !DateTime.now().isBefore(kGoogleLimitsFrom),
);

const kGooglePhotosType = 'google photos';

/// rclone's own guide. Linked rather than copied: it changes when Google's
/// pages change.
String ownClientIdGuide(String? type) => type == kGooglePhotosType
    ? 'https://rclone.org/googlephotos/#making-your-own-client-id'
    : 'https://rclone.org/drive/#making-your-own-client-id';

/// Whether the remote with [config] is signed in to Google with the client id
/// that all of rclone shares. A service account has none.
bool sharesGoogleSignIn(Map<Object?, Object?> config) {
  bool has(String key) => '${config[key] ?? ''}'.trim().isNotEmpty;
  return (config['type'] == 'drive' || config['type'] == kGooglePhotosType) &&
      has('token') &&
      !has('client_id') &&
      !has('service_account_file') &&
      !has('service_account_credentials') &&
      '${config['env_auth']}' != 'true';
}

/// The names of the remotes [sharesGoogleSignIn] is true for.
final sharedGoogleRemotesProvider = Provider<Set<String>>((ref) {
  final remotes = ref.watch(remotesProvider).valueOrNull ?? const [];
  return {
    for (final r in remotes)
      if (r.sharesGoogleSignIn) r.name,
  };
});

/// Whether [error], in the engine's words, says that there were too many
/// requests.
bool looksRateLimited(String? error) {
  final e = (error ?? '').toLowerCase();
  return const [
    'too many requests',
    'rate limit',
    'ratelimit',
    'quota exceeded for quota',
  ].any(e.contains);
}

/// The remotes whose notice was closed.
class GoogleNoticeClosed extends Notifier<Set<String>> {
  static const _key = 'google_shared_notice_closed';

  @override
  Set<String> build() {
    _load();
    // Until it is read: nothing is shown that was closed before.
    return const {'*'};
  }

  Future<void> _load() async {
    Set<String> saved = const {};
    try {
      final p = await SharedPreferences.getInstance();
      saved = {...?p.getStringList(_key)};
    } catch (_) {
      // Shown again.
    }
    state = {...saved, ...state}..remove('*');
  }

  Future<void> close(String remote) async {
    state = {...state, remote};
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_key, state.where((n) => n != '*').toList());
    } catch (_) {
      // best-effort
    }
  }
}

final googleNoticeClosedProvider =
    NotifierProvider<GoogleNoticeClosed, Set<String>>(GoogleNoticeClosed.new);

/// Whether the notice about the shared sign-in is shown for the remote [name].
final showsGoogleNoticeProvider = Provider.family<bool, String>((ref, name) {
  if (!ref.watch(sharedGoogleRemotesProvider).contains(name)) return false;
  final closed = ref.watch(googleNoticeClosedProvider);
  return !closed.contains('*') && !closed.contains(name);
});

@visibleForTesting
const googleNoticeKey = GoogleNoticeClosed._key;

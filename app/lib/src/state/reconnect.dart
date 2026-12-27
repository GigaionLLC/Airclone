/// "Sign in again": which remotes can do it, and which failures call for it.
///
/// A remote's OAuth token can stop working long after the remote was added —
/// revoked by the user, expired by the provider, or retired with the client_id
/// that issued it. rclone's own answer is `rclone config reconnect`; Airclone's
/// is the "Sign in again" action, driven by `AddRemoteController.startReconnect`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';

import 'providers_provider.dart';

/// The `config_*` answer that makes rclone replace an existing token rather
/// than ask "Token already configured - replace it?". Ephemeral (the `config_`
/// prefix), so rclone never writes it to the config.
const kRefreshTokenAnswer = 'config_refresh_token';

/// The questions rclone's iCloud (`iclouddrive`) config asks, and the synthetic
/// one Airclone adds when Apple will not take the saved password.
const kICloudCodeQuestion = 'config_2fa';
const kICloudSmsQuestion = 'config_2fa_sms';
const kICloudPhoneQuestion = 'config_2fa_phone';
const kICloudPasswordQuestion = 'config_apple_password';

/// Whether rclone signs this backend in through a browser OAuth redirect.
///
/// Detected from the backend's own options — every OAuth backend carries a
/// `token` — rather than from a list of provider names we would have to keep
/// in step with rclone.
bool providerUsesBrowserSignIn(RcloneProvider? p) =>
    p != null && p.options.any((o) => o.name == 'token');

/// Whether rclone signs this backend in with a verification code Apple sends
/// to the person's devices — iCloud Drive and Photos.
///
/// Detected from rclone's options, not its name: an `iclouddrive` backend has
/// `trust_token` and `cookies` (both hidden) and no OAuth `token`. That keeps
/// every other backend on exactly the path it had before.
bool providerUsesCodeSignIn(RcloneProvider? p) =>
    p != null &&
    !p.options.any((o) => o.name == 'token') &&
    p.options.any((o) => o.name == 'trust_token') &&
    p.options.any((o) => o.name == 'cookies');

/// Whether rclone runs a sign-in for this backend — an OAuth redirect or
/// Apple's verification code.
bool providerUsesSignIn(RcloneProvider? p) =>
    providerUsesBrowserSignIn(p) || providerUsesCodeSignIn(p);

/// Whether a remote of backend [type] can "Sign in again".
///
/// False while the provider list is still loading, so the action appears once
/// it is known to apply rather than being offered and then refused.
final remoteUsesSignInProvider = Provider.family<bool, String>((ref, type) {
  final list = ref.watch(providersProvider).valueOrNull;
  if (list == null) return false;
  for (final p in list) {
    if (p.name == type) return providerUsesSignIn(p);
  }
  return false;
});

/// Whether a remote of backend [type] signs in with Apple's verification code
/// rather than a browser redirect. See [providerUsesCodeSignIn].
final remoteUsesCodeSignInProvider = Provider.family<bool, String>((ref, type) {
  final list = ref.watch(providersProvider).valueOrNull;
  if (list == null) return false;
  for (final p in list) {
    if (p.name == type) return providerUsesCodeSignIn(p);
  }
  return false;
});

/// Phrases rclone and the OAuth providers use when a token no longer works.
///
/// Matched case-insensitively against an error already shown to the user. Only
/// ever consulted for a remote that uses a sign-in, which is what makes a broad
/// entry like `401` safe: on an OAuth backend that is the token talking.
const _expiredSignInPhrases = [
  'invalid_grant',
  'cannot fetch token',
  "couldn't fetch token",
  'failed to refresh token',
  'token expired',
  'expired or revoked',
  'empty token found',
  'config reconnect',
  'invalid_token',
  'invalidauthenticationtoken',
  'unauthenticated',
  'unauthorized',
  '401',
];

/// Apple's wording when an iCloud session has ended. Only the exact phrases,
/// never a bare status code: the 421 branch also needs "Invalid global
/// session", which is Apple's text, so no other backend's 421 is mistaken for
/// a sign-in problem.
const _icloudExpiredSignInPhrases = ['please reauth', 'x-apple-webauth-token'];

final _status421 = RegExp(r'\b421\b');

/// True when [message] reads like a sign-in that has stopped working.
///
/// The shared list covers OAuth backends; the iCloud branches match Apple's
/// own ended-session messages (`trust token expired, please reauth`, HTTP 421
/// with `Invalid global session`, `Missing X-APPLE-WEBAUTH-TOKEN`). The last
/// two are narrow on purpose: "trust token expired" already matches
/// `token expired` above, and `421` only counts beside "Invalid global
/// session", never alone.
bool looksLikeExpiredSignIn(String? message) {
  if (message == null || message.isEmpty) return false;
  final m = message.toLowerCase();
  if (_expiredSignInPhrases.any(m.contains)) return true;
  if (_icloudExpiredSignInPhrases.any(m.contains)) return true;
  return m.contains('invalid global session') && _status421.hasMatch(m);
}

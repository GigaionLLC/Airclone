/// "Sign in again": which remotes can do it, and which failures call for it.
///
/// A remote's OAuth token can stop working long after the remote was added —
/// revoked by the user, expired by the provider, or retired with the client_id
/// that issued it. rclone's own answer is `rclone config reconnect`; Airclone's
/// is the "Sign in again" action, driven by `AddRemoteController.startReconnect`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/rclone_version.dart';
import 'engine_mode.dart';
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
const kICloudAppleIdOption = 'apple_id';

/// The Apple ID option name when [p] is an iCloud (code sign-in) backend.
///
/// Detected from the provider's own options, exactly as [providerUsesCodeSignIn]
/// does — never from a backend or remote name. Null for every other backend.
String? appleIdOptionFor(RcloneProvider? p) {
  if (!providerUsesCodeSignIn(p)) return null;
  for (final o in p!.options) {
    if (o.name == kICloudAppleIdOption) return o.name;
  }
  return null;
}

/// Trims the spaces around an Apple ID, and lower-cases it when it is an
/// e-mail address (it holds an `@`). A phone number keeps its case and inner
/// spaces, only the surrounding spaces go.
///
/// **Only an Apple ID goes through here.** A password must never be trimmed,
/// case-folded or otherwise changed.
String normalizeAppleId(String raw) {
  final trimmed = raw.trim();
  return trimmed.contains('@') ? trimmed.toLowerCase() : trimmed;
}

/// rclone 1.76.1's answer when Apple refuses the SRP completion with HTTP 403
/// (`authSRPComplete: sign in failed: incorrect username or password`), which
/// rclone returns for a wrong Apple ID and password alike — and which Apple
/// also returns sometimes when both are right.
const String kAppleSignInRefusedMessage =
    'Apple refused the sign-in. Check the Apple ID and the normal password of '
    'your Apple Account (a password made for a single app does not work). '
    'Web access to iCloud has to be on. After several tries, wait a day, '
    'because Apple may refuse for a while. Apple can refuse a correct '
    'password too.';

/// Whether [raw] is rclone's known 403 refusal for an iCloud sign-in of the
/// code sign-in [provider].
///
/// The redacted form (`authSRPComplete = ` then `<redacted>`, then
/// `in failed: incorrect username or password`) is matched too, in case a
/// message already passed through `redactSensitive`. Other answers — 401
/// with a service code, 400
/// with `-900007`, 503 — carry an HTTP status and body, and must stay as they
/// are so their code remains visible. Any other cloud's
/// `incorrect username or password` is not this refusal and stays as it is.
bool isAppleSignInRefused(String raw, RcloneProvider? provider) {
  if (!providerUsesCodeSignIn(provider)) return false;
  final m = raw.toLowerCase();
  if (!m.contains('incorrect username or password')) return false;
  if (RegExp(r'sign in failed:\s*\d{3}\b').hasMatch(m)) return false;
  if (RegExp(r'\bhttp error \d{3}\b').hasMatch(m)) return false;
  return true;
}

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

/// rclone 1.75 introduced `config/oauthstatus`. Older libraries have no log to
/// read the sign-in link from either, so an in-process browser sign-in cannot
/// work there.
const String kBrowserSignInInProcessMin = '1.75.0';

/// True only for a browser sign-in while the RUNNING engine is the in-process
/// kind and older than 1.75.
bool inProcessCannotShowBrowserSignIn({
  required EngineMode? mode,
  required String? version,
}) {
  if (mode != EngineMode.inProcess || version == null) return false;
  final running = RcloneVersion.parse(version);
  final min = RcloneVersion.parse(kBrowserSignInInProcessMin);
  return running != null && min != null && running.compareTo(min) < 0;
}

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

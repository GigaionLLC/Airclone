/// Plain words for "the remote did not let us in", shared by every layout.
library;

import 'reconnect.dart';

/// What the services behind rclone answer to a wrong user name or password.
/// Lower case. "Permission denied" is not here: that is said to people who did
/// get in, too.
const _refusedPhrases = [
  'unauthorized',
  'unauthenticated',
  'authentication failed',
  'authentication failure',
  'unable to authenticate',
  'invalid credentials',
  'invalid username or password',
  'incorrect username or password',
  'bad username or password',
  'wrong username or password',
  'incorrect password',
  'invalid password',
  'wrong password',
  'login incorrect',
  'login failed',
  'logon failure',
  'logon is invalid',
  'user cannot log in',
];

const _refusedKeyPhrases = ['invalidaccesskeyid', 'signaturedoesnotmatch'];

/// A bare 401 can be part of a file name or a port.
final _status401 = RegExp(r'\b(http|status|code|error)\W+(code\W+)?401\b');

/// Whether [error] says that the remote refused its user name, password or keys,
/// which are then to be corrected where the remote is edited. Never for one that
/// uses a sign-in ([usesSignIn]): that is done again instead.
bool looksLikeWrongPassword(String error, {required bool usesSignIn}) =>
    !usesSignIn &&
    signInFailureReason(error, remote: '', usesSignIn: false) != null;

/// Why [remote] cannot be opened when [error], in the engine's words, says that
/// it refused the sign-in. Null for any other failure. [usesSignIn] is
/// `remoteUsesSignInProvider`: those have no password to check.
String? signInFailureReason(
  String error, {
  required String remote,
  required bool usesSignIn,
}) {
  if (usesSignIn) {
    return looksLikeExpiredSignIn(error)
        ? 'The sign-in for $remote no longer works.'
        : null;
  }
  final e = error.toLowerCase();
  if (_refusedKeyPhrases.any(e.contains)) {
    return '$remote did not accept the access keys. Check them and try again.';
  }
  if (_refusedPhrases.any(e.contains) || _status401.hasMatch(e)) {
    return '$remote did not accept the user name or password. Check them and '
        'try again.';
  }
  return null;
}

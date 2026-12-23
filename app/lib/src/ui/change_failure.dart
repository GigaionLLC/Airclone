import '../state/listing_error.dart';
import '../state/sign_in_failure.dart';

/// Why nothing could be changed on [remote], in words for people. [error] is
/// what the engine said. Null for a failure this does not know: then the engine
/// has the word. What is called one of [names] says nothing about why: a folder
/// can be named "Read only".
String? changeFailureReason(
  String error, {
  required String remote,
  required bool isLocal,
  bool usesSignIn = false,
  Iterable<String> names = const [],
}) {
  // A shorter name has none of the phrases below in it.
  for (final name in names.where((n) => n.length > 7)) {
    error = error.replaceAll(name, '...');
  }
  final e = error.toLowerCase();
  bool says(List<String> phrases) => phrases.any(e.contains);
  if (signInFailureReason(error, remote: remote, usesSignIn: usesSignIn)
      case final why?) {
    return why;
  }
  if (looksReadOnly(error)) {
    return '$remote can only be read, not changed.';
  }
  if (says(const [
    'permission denied',
    'access is denied',
    'accessdenied',
    'access denied',
    'forbidden',
    'insufficient permission',
  ])) {
    return 'You do not have permission to change it.';
  }
  if (says(const ['being used by another process'])) {
    return 'It is open in another program.';
  }
  if (looksLikeMissingFolder(error) || says(const ['object not found'])) {
    return 'It is not there any more.';
  }
  if (says(const [
    'no such host',
    'connection refused',
    'connection reset',
    'network is unreachable',
    'no route to host',
    'i/o timeout',
    'deadline exceeded',
    'connectex',
  ])) {
    return isLocal ? 'It did not answer.' : '$remote did not answer.';
  }
  return null;
}

/// Whether the engine's [error] says that something can only be read.
bool looksReadOnly(String error) {
  final e = error.toLowerCase();
  return const [
        'method not allowed',
        'read only',
        'read-only',
        'readonly',
      ].any(e.contains) ||
      _status405.hasMatch(e);
}

/// A bare 405 can be part of a file name.
final _status405 = RegExp(r'\b(http|status|code|error)\W+(code\W+)?405\b');

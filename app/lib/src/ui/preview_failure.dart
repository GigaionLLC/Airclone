import '../state/diagnostics.dart' show redactSensitive;

/// Why a preview shows nothing, as a title and a sentence for people. What this
/// does not know keeps the words of the [error].
({String title, String detail}) previewFailure(Object error) {
  final said = redactSensitive('$error');
  final e = said.toLowerCase();
  bool says(List<String> phrases) => phrases.any(e.contains);
  if (says(const ['fpdf_err_password'])) {
    return (
      title: 'No preview available',
      detail: 'This PDF is protected with a password.',
    );
  }
  if (says(const [
    'invalid image data',
    'is an empty file',
    'could not decompress image',
    'could not instantiate image codec',
    'fpdf_err',
    'failed to recognize file format',
    'unrecognized file format',
  ])) {
    return (
      title: 'No preview available',
      detail:
          'The file is damaged or empty, or of a kind that Airclone cannot '
          'show.',
    );
  }
  if (says(const [
    'socketexception',
    'clientexception',
    'connection refused',
    'connection closed',
    'timeoutexception',
    'http 5',
    'statuscode: 5',
  ])) {
    return (
      title: 'Could not load the file',
      detail: 'It did not answer. Check the connection and try again.',
    );
  }
  if (says(const ['http 404', 'statuscode: 404'])) {
    return (
      title: 'Could not load the file',
      detail: 'It is not there any more.',
    );
  }
  return (title: 'Could not load the file', detail: said);
}

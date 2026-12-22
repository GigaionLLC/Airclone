/// What a failed folder listing says about the rows already on screen.
library;

/// Phrases rclone uses when the folder, or the remote it was on, is not there
/// any more. Matched case-insensitively against the listing's error text.
const _missingFolderPhrases = [
  'directory not found',
  'object not found',
  'file not found',
  'bucket not found',
  'nosuchbucket',
  'is a file not a directory',
  "didn't find section in config file",
];

/// True when [message] says the listed folder no longer exists.
///
/// Any other failure (offline, rate limited, signed out) says nothing about
/// the folder, so its last known rows stay useful. After this one they are
/// known to be wrong and must go.
bool looksLikeMissingFolder(String message) {
  final m = message.toLowerCase();
  return _missingFolderPhrases.any(m.contains);
}

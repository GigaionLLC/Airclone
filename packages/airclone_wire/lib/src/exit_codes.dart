/// Process exit codes and error-code to exit-code mapping (BUILD-PLAN §4).
library;

abstract final class CliExit {
  static const int ok = 0;
  static const int failed = 1;
  static const int usage = 2;
  static const int notApproved = 3;
  static const int refused = 4;
  static const int interrupted = 130;
  static const int brokenPipe = 141;
}

const String kBadArgumentsCode = 'bad_arguments';
const String kCouldNotStartCode = 'could_not_start';
const String kNotConfirmedCode = 'not_confirmed';
const String kTerminalRequiredCode = 'terminal_required';

const Set<String> _notApprovedCodes = {
  'approval_declined',
  'approval_timeout',
  'approval_stale',
  'needs_approval',
};

const Set<String> _refusedCodes = {
  'not_allowed_place',
  'not_allowed_permission',
  'path_outside',
  'link_outside',
  'limit',
  'binary',
  'too_large',
  'no_window',
  'off',
  'cli_off',
  'console_off',
  'console_forbidden',
  'console_engine',
  'console_cwd',
  'console_refused',
  'host_unavailable',
  'busy',
  'handover',
  'settings_damaged',
  'dry_run_only',
};

int exitCodeForErrorCode(String code) {
  if (_notApprovedCodes.contains(code)) return CliExit.notApproved;
  if (_refusedCodes.contains(code)) return CliExit.refused;
  if (code == 'config_locked' ||
      code == 'engine' ||
      code == 'bad_request' ||
      code == 'place_unclear' ||
      code == kBadArgumentsCode ||
      code == kCouldNotStartCode) {
    return CliExit.usage;
  }
  if (code == kTerminalRequiredCode || code == kNotConfirmedCode) {
    return CliExit.refused;
  }
  return CliExit.failed;
}

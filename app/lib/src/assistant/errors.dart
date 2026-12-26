/// Why a command was not done.
///
/// The texts are fixed. Nothing the engine, the system or the caller said may
/// get into one: that can hold a path of this computer, an address or a sign-in.
enum AssistantCode {
  badRequest('bad_request', 'Airclone does not know this command, or not so.'),
  off(
    'off',
    'Assistant access is off in Airclone Settings → Assistant access.',
  ),
  cliOff('cli_off', 'Commands in a terminal are off in Airclone Settings.'),
  consoleOff(
    'console_off',
    'rclone commands in the terminal are off in Airclone Settings → Assistant '
        'access. Turn on both "Let commands in a terminal use Airclone" and '
        '"rclone commands in the terminal" there.',
  ),
  consoleForbidden(
    'console_forbidden',
    'rclone commands in the terminal are only for commands in a terminal.',
  ),
  consoleEngine(
    'console_engine',
    'rclone commands in the terminal need the rclone program engine. Choose '
        'Binary in Airclone Settings → Engine.',
  ),
  consoleCwd(
    'console_cwd',
    'The folder this command was started in is not there, so nothing was run.',
  ),
  consoleRefused('console_refused', 'The console refused this command.'),
  settingsDamaged(
    'settings_damaged',
    'The settings for assistants could not be read, so the switches are off. '
        'Open Airclone Settings → Assistant access.',
  ),
  notAllowedPlace(
    'not_allowed_place',
    'Not allowed: this place is not shared with assistants. Change this in '
        'Airclone Settings → Assistant access.',
  ),
  notAllowedPermission(
    'not_allowed_permission',
    'Not allowed: this assistant is not allowed to do this here. Change this in '
        'Airclone Settings → Assistant access.',
  ),
  placeUnclear(
    'place_unclear',
    'More than one place has this name. Use its id, which the list of places '
        'shows.',
  ),
  notAvailable('not_available', 'This is not available yet.'),
  pathOutside(
    'path_outside',
    'That path is outside the places shared with assistants. Paths start at '
        'the top of the place without a leading "/".',
  ),
  linkOutside(
    'link_outside',
    'That link leads outside the places shared with assistants.',
  ),
  notFound('not_found', 'There is nothing with that name.'),
  exists(
    'exists',
    'Something with that name is already there; nothing was replaced.',
  ),
  notText('binary', 'That file is not text, so it was not read.'),
  onlineOnly(
    'online_only',
    'That file is only online, so it was not read. Download it first.',
  ),
  limit('limit', 'Too much was asked for in one call.'),
  readEnough(
    'limit',
    'Too much was read from this place in the last hour. Try again later.',
  ),
  tooMany('limit', 'Too many calls in a minute. Wait a little.'),
  busy('busy', 'Airclone is busy with other calls. Try again in a moment.'),
  configLocked(
    'config_locked',
    'The rclone config is encrypted and no password is remembered, so Airclone '
        'cannot start.',
  ),
  approvalDeclined('approval_declined', 'The user did not allow this.'),
  askedEnough(
    'approval_declined',
    'The last two questions were not allowed or not answered, so assistants '
        'cannot ask again for 5 minutes. Nothing was done.',
    inList: 'asked_enough',
  ),
  approvalTimeout(
    'approval_timeout',
    'Nobody answered the question in Airclone within 2 minutes, so nothing was '
        'done.',
  ),
  approvalStale(
    'approval_stale',
    'Something changed after the question was asked, so nothing was done. Look '
        'again before you repeat this.',
  ),
  dryRunOnly(
    'dry_run_only',
    'This place is set to dry run only now, so nothing was done.',
  ),
  noWindow(
    'no_window',
    'Airclone has to ask the user first and could not show its window, so '
        'nothing was done.',
  ),
  cancelled('cancelled', 'Cancelled.'),
  engine('engine', 'Airclone could not do this.'),
  engineDown(
    'engine',
    'The engine of Airclone is not running. Open Airclone to see why.',
  );

  const AssistantCode(this.wire, this.text, {String? inList})
    : inList = inList ?? wire;

  /// Its name for programs, which never changes.
  final String wire;

  /// Its name in the list of what was done.
  final String inList;
  final String text;
}

class AssistantError implements Exception {
  const AssistantError(this.code, [String? message]) : _message = message;

  final AssistantCode code;
  final String? _message;
  String get message => _message ?? code.text;

  @override
  String toString() => 'AssistantError(${code.wire})';
}

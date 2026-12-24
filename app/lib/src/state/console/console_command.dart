import 'package:flutter/foundation.dart' show listEquals;

import '../engine_flags.dart';
import 'rclone_commands.dart';

/// A parsed console command line — **argv, never a shell string**.
///
/// We tokenize with [parseEngineFlags] (the same quote-aware tokenizer the
/// engine-flags box uses), take `token[0]` as the verb, and pass everything else
/// through verbatim. Nothing is ever concatenated into a string handed to a
/// shell, so shell-metacharacter injection is a non-issue by construction. All
/// safety classification is done on these parsed tokens.
class ConsoleCommand {
  const ConsoleCommand(this.tokens);

  factory ConsoleCommand.parse(String raw) =>
      ConsoleCommand(parseEngineFlags(raw));

  /// The full tokenization of the command line.
  final List<String> tokens;

  bool get isEmpty => tokens.isEmpty;

  /// The leading verb (`token[0]`), e.g. `ls`, `copy`, `sync`.
  String get verb => tokens.isEmpty ? '' : tokens.first;

  /// Everything after the verb — positional args AND flags, verbatim.
  List<String> get args => tokens.length <= 1 ? const [] : tokens.sublist(1);

  /// Just the flag tokens (start with `-`), for classification/help.
  List<String> get flags => args.where((t) => t.startsWith('-')).toList();

  /// The safety tier, considering the verb and its flags (see [classifyTier]).
  CommandTier get tier => classifyTier(verb, flags);

  bool get isDryRun =>
      flags.map(flagName).contains('--dry-run') || flags.contains('-n');

  /// `core/command` params. `command` is the verb; everything else (positional
  /// args AND flags) goes into `arg` verbatim — rclone parses the flags from the
  /// arg list exactly as it would on a real CLI, so there is no shell and no
  /// opt-splitting to get wrong. `returnType` defaults to the buffered form.
  Map<String, dynamic> toRcParams({String returnType = 'COMBINED_OUTPUT'}) => {
    'command': verb,
    'arg': args,
    'returnType': returnType,
  };

  /// A copy with `--dry-run` appended (idempotent) — the destructive preview run.
  ConsoleCommand withDryRun() =>
      isDryRun ? this : ConsoleCommand([...tokens, '--dry-run']);

  /// The exact command that will run, `rclone`-prefixed, tokens quoted where
  /// they contain a space of any kind. Secret redaction is layered on in Phase 2.
  String preview() => 'rclone $line';

  /// The command as it can be typed: parsing it gives the same tokens.
  String get line => tokens.map(quoteToken).join(' ');
}

/// [raw] without the blanks around it, for the history. Never with
/// [String.trim], here or anywhere a command line is read: that also takes away
/// spaces which are no blanks to the console, such as U+00A0, and a folder whose
/// name ends in one would become the folder without it.
String tidyLine(String raw) {
  final tidy = raw.replaceAll(RegExp(r'^[ \t\r\n]+|[ \t\r\n]+$'), '');
  // Inside a quote that is still open they are part of the name.
  return listEquals(parseEngineFlags(tidy), parseEngineFlags(raw)) ? tidy : raw;
}

/// Every space there is, and two characters that are as good as one: a name that
/// begins or ends in one has to be seen to.
final _anySpace = RegExp(r'[\s\u0085\ufeff]');

/// [token] as it is typed and shown: in quotes when it is empty or has a space
/// of any kind.
String quoteToken(String token) =>
    token.isEmpty || token.contains(_anySpace) ? '"$token"' : token;

/// A flag token's name without any `=value` suffix
/// (`--max-depth=1` → `--max-depth`). Shared with the catalog classifier.
String flagName(String flag) {
  final eq = flag.indexOf('=');
  return eq < 0 ? flag : flag.substring(0, eq);
}

/// [cmd]'s arguments with the engine's own config file pinned onto them.
///
/// The console dispatches through `core/command`, which re-execs a FRESH rclone
/// process. That child inherits the parent engine's environment but NOT its
/// `--config` flag, so without this it resolves a config file on its own — and
/// rclone reports a config it cannot open as an EMPTY one rather than an error.
/// The symptom is every remote answering `didn't find section in config file`
/// while the sidebar, served by the parent, still lists them: a divergence with
/// no error anywhere to explain it.
///
/// Pinning used to happen only when the user had set a config-path override,
/// which left the DEFAULT-config case — the common one — free to diverge.
///
/// A `--config` the USER typed always wins: it is an explicit instruction, and
/// rclone lets the last occurrence of a repeated flag win, so appending ours
/// after theirs would silently override it. [configPath] null/empty leaves the
/// argv untouched and the child resolves its own, as before.
List<String> withConfigArg(ConsoleCommand cmd, String? configPath) {
  if (configPath == null || configPath.isEmpty) return cmd.args;
  if (cmd.flags.map(flagName).contains('--config')) return cmd.args;
  return [...cmd.args, '--config', configPath];
}

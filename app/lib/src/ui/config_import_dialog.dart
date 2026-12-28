import 'package:file_selector/file_selector.dart';

import '../state/display_name.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/cache_crypto.dart';
import '../state/config_io.dart';
import '../state/config_transfer_controller.dart';
import '../state/diagnostics.dart';
import '../state/cloud_folders.dart';
import '../state/other_programs/found_programs.dart';
import '../state/other_programs/server_list.dart';
import '../state/remote_summary.dart';
import '../state/service_id.dart';
import 'layout_kit/service_logo.dart';
import 'dialog_body.dart';
import 'layout_kit/service_name.dart';
import 'theme/tokens.dart';
import 'overflow_name.dart';

/// Opens the config Import wizard (plan §3): pick a file → (decrypt if needed) →
/// preview the incoming remotes with collision renames → merge, or replace. This
/// is "Import File Config" — opening a file. QR import is a separate, phone-camera
/// flow (see scan_from_desktop_sheet.dart), never a file pick.
///
/// [initialBytes] skips the file picker and starts from content the caller
/// already holds — the restore path for the outside-the-sandbox backup
/// (external_config_backup.dart). Everything after that step is identical, which
/// is the point: a restore gets the same passphrase prompt, the same mandatory
/// preview with endpoint summaries, and the same collision handling as any other
/// import, rather than a second, less-reviewed code path.
Future<void> showConfigImportDialog(
  BuildContext context, {
  List<int>? initialBytes,
  String initialName = '',
}) => showDialog<void>(
  context: context,
  builder: (_) =>
      _ConfigImportDialog(initialBytes: initialBytes, initialName: initialName),
);

/// Wizard steps. [pick] chooses a file; [passphrase]/[rclonePassword] unlock the
/// two encrypted source kinds; [preview] is the heart (remote list + collision
/// renames + merge/replace); [confirmReplace] is the destructive guard;
/// [applying] runs it; [report] shows the per-remote outcome; [error] is a dead
/// end with a Close/Back.
enum _ImportStep {
  pick,
  passphrase,
  rclonePassword,
  preview,
  confirmReplace,
  applying,
  report,
  error,
}

class _ConfigImportDialog extends ConsumerStatefulWidget {
  const _ConfigImportDialog({this.initialBytes, this.initialName = ''});

  /// Content to import instead of showing the file picker (see
  /// [showConfigImportDialog]).
  final List<int>? initialBytes;
  final String initialName;

  @override
  ConsumerState<_ConfigImportDialog> createState() =>
      _ConfigImportDialogState();
}

class _ConfigImportDialogState extends ConsumerState<_ConfigImportDialog> {
  /// rclone's remote-name charset: letters and digits of any language, `_`, `-`,
  /// `.`, `+`, `@` and, inside, spaces. Used to
  /// validate a collision rename before apply (config/create would reject the
  /// rest, e.g. `:` `/` `\`).
  static final RegExp _validRemoteName = RegExp(
    r'^[\p{L}\p{N}_.+@](?:[\p{L}\p{N}_.+@ -]*[\p{L}\p{N}_.+@-])?$',
    unicode: true,
  );

  _ImportStep _step = _ImportStep.pick;

  ConfigFormat? _format;
  // The picked bytes live ONLY here (RAM), never in provider state, and are
  // dropped when the dialog closes — they may contain recoverable secrets.
  List<int>? _bytes;
  String _sourceName = '';

  ConfigModel? _incoming;
  ConfigModel? _existing;
  List<ImportDecision>? _plan;

  // Editable rename fields, one per COLLIDING incoming remote (keyed by its
  // original name), pre-seeded from planImport's `-imported` suffix.
  final _renames = <String, TextEditingController>{};

  // Merge, but let a colliding remote land ON the one already using its name
  // instead of beside it. Off by default: renaming keeps both and is always
  // recoverable, while replacing discards settings that may be the only copy.
  /// Colliding remotes the user has chosen to OVERWRITE rather than rename.
  ///
  /// Per remote rather than one switch for the whole import: a config carried
  /// between machines is usually a mix — some remotes genuinely changed and
  /// should land on top, others must not. All-or-nothing forced the user to
  /// hand-edit a `-imported` suffix off every name they wanted replaced.
  final _replace = <String>{};

  /// Set when it comes from another program: FileZilla, WinSCP or Cyberduck.
  ServerList? _servers;

  /// Those of [_servers] that are not wanted.
  final _left = <String>{};

  // Secrets live only in these controllers (disposed on close).
  final _passphrase = TextEditingController();
  final _rclonePw = TextEditingController();

  String? _secretError; // inline retry error on the two unlock steps
  String? _previewError; // rename validation error on the preview step
  String? _errorMessage; // terminal error text
  MergeReport? _report; // merge outcome
  int? _replacedCount; // replace outcome
  bool _busy = false;

  ConfigTransferController get _ctrl =>
      ref.read(configTransferControllerProvider);

  DiagnosticsLog get _log => ref.read(diagnosticsProvider.notifier);

  @override
  void initState() {
    super.initState();
    final bytes = widget.initialBytes;
    if (bytes == null) return;
    // Caller-supplied content: jump straight past the pick step. Deferred to
    // after the first frame so the sniff/decode can call setState safely.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _acceptBytes(bytes, widget.initialName);
    });
  }

  @override
  void dispose() {
    _passphrase.dispose();
    _rclonePw.dispose();
    _disposeRenames();
    super.dispose();
  }

  void _disposeRenames() {
    for (final c in _renames.values) {
      c.dispose();
    }
    _renames.clear();
  }

  // --- Flow -----------------------------------------------------------------

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final List<int> bytes;
    final String name;
    // The pick and the read are the two steps that can fail for reasons OUTSIDE
    // the config format — a cancelled/denied picker, or a URI the platform hands
    // back that we can't read (Android returns a `content://` document, not a
    // path). Without this guard those threw out of the button callback: the
    // dialog kept its spinner forever and told the user nothing.
    try {
      // Several, because Cyberduck has a file for each server.
      final files = await openFiles(confirmButtonText: 'Import');
      if (files.isEmpty) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final all = [for (final f in files) await f.readAsBytes()];
      final servers = readServerLists(all);
      if (servers != null) {
        if (mounted) await _showServers(servers);
        return;
      }
      if (files.length > 1) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _step = _ImportStep.error;
          _errorMessage =
              'Choose one file. Only bookmarks of Cyberduck can be chosen '
              'together.';
        });
        return;
      }
      bytes = all.single;
      name = files.single.name;
    } catch (e) {
      _log.error('config-import', 'Could not read the picked file', detail: e);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _step = _ImportStep.error;
        _errorMessage =
            "Couldn't read that file ($e). If you picked it from a cloud or "
            'download provider, copy it to this device first and try again.';
      });
      return;
    }
    if (!mounted) return;
    await _acceptBytes(bytes, name);
  }

  /// The preview for [servers] out of another program.
  Future<void> _showServers(ServerList servers) async {
    setState(() => _busy = true);
    try {
      final model = await ref.read(otherProgramsImportProvider).config(servers);
      if (!mounted) return;
      _servers = servers;
      _sourceName = servers.program;
      await _enterPreviewWith(model);
    } catch (e) {
      _log.error('config-import', 'Could not take over the list', detail: e);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _step = _ImportStep.error;
        _errorMessage = '$e';
      });
    }
  }

  /// Sniffs [bytes] and routes to the next step: straight to the preview for a
  /// plaintext config, or to the matching unlock step for an encrypted one.
  /// Shared by the file picker and the caller-supplied ([widget.initialBytes])
  /// entry points so both land in the same mandatory review.
  Future<void> _acceptBytes(List<int> bytes, String name) async {
    final format = detectConfigFormat(bytes);
    setState(() {
      _bytes = bytes;
      _sourceName = name;
      _format = format;
      _busy = false;
    });
    switch (format) {
      case ConfigFormat.rcloneIni:
      case ConfigFormat.dumpJson:
        await _decodeAndPreview();
      case ConfigFormat.aircloneEnvelope:
        setState(() => _step = _ImportStep.passphrase);
      case ConfigFormat.rcloneEncrypted:
        setState(() => _step = _ImportStep.rclonePassword);
      case ConfigFormat.unknown:
        setState(() {
          _step = _ImportStep.error;
          _errorMessage =
              "That file isn't a recognised rclone or Airclone config.";
        });
    }
  }

  /// Parses the picked bytes (with the entered secret, if any), reads the live
  /// config, plans the merge, and moves to the preview. A wrong secret stays on
  /// the unlock step with an inline retry; a corrupt/unknown file is terminal.
  Future<void> _decodeAndPreview({
    String? passphrase,
    String? rclonePassword,
  }) async {
    final bytes = _bytes;
    final format = _format;
    if (bytes == null || format == null) return;
    setState(() {
      _busy = true;
      _secretError = null;
    });
    try {
      final incoming = await _ctrl.parseImport(
        bytes: bytes,
        format: format,
        passphrase: passphrase,
        rclonePassword: rclonePassword,
      );
      await _enterPreviewWith(incoming);
    } on WrongPassphrase {
      setState(() {
        _busy = false;
        _secretError = 'Wrong passphrase — try again.';
      });
    } on WrongRcloneConfigPassword {
      setState(() {
        _busy = false;
        _secretError = 'Wrong password — try again.';
      });
    } on CorruptEnvelope catch (e) {
      setState(() {
        _busy = false;
        _step = _ImportStep.error;
        _errorMessage = "This isn't a valid Airclone export (${e.message}).";
      });
    } catch (e) {
      _log.error('config-import', 'Could not decode the config', detail: e);
      setState(() {
        _busy = false;
        _step = _ImportStep.error;
        _errorMessage = e is ConfigTransferError ? e.message : '$e';
      });
    }
  }

  /// Given a decoded incoming config (from a file OR an Offline QR), read the
  /// live config, plan the merge, seed the collision-rename fields, and show the
  /// MANDATORY preview. Shared by the file path and the QR path so both land in
  /// the exact same review before anything is written. Caller wraps this in the
  /// try that owns error/retry handling; it only throws through.
  Future<void> _enterPreviewWith(ConfigModel incoming) async {
    final existing = await _ctrl.activeConfigModel();
    if (!mounted) return;
    final plan = planImport(existing, incoming);
    _disposeRenames();
    for (final d in plan) {
      if (d.collision) {
        _renames[d.name] = TextEditingController(
          text: d.renamedTo ?? '${d.name}-imported',
        );
      }
    }
    setState(() {
      _incoming = incoming;
      _existing = existing;
      _plan = plan;
      _busy = false;
      _step = _ImportStep.preview;
    });
  }

  /// Builds the final, user-edited decision list from the rename fields and
  /// validates it before applying: every collision needs a non-empty name, no
  /// two remotes may land on the same final name, and a rename must not silently
  /// overwrite an existing remote. Returns null (and sets [_previewError]) on a
  /// validation failure.
  List<ImportDecision>? _editedPlan() {
    final plan = _plan!;
    final existing = _existing ?? const {};
    final edited = <ImportDecision>[];
    final finals = <String>[];
    for (final d in plan) {
      if (_left.contains(d.name)) continue;
      var renamedTo = d.renamedTo;
      // Replace mode short-circuits the rename entirely: the decision keeps its
      // own name and the create lands on the existing remote. The rename field's
      // contents are deliberately ignored rather than validated — nothing will
      // be written under that name.
      if (d.collision && _replace.contains(d.name)) {
        finals.add(d.name);
        edited.add(
          ImportDecision(
            name: d.name,
            type: d.type,
            collision: true,
            replaceExisting: true,
          ),
        );
        continue;
      }
      if (d.collision) {
        final v = _renames[d.name]!.text.trim();
        if (v.isEmpty) {
          setState(
            () => _previewError = 'Give "${displayName(d.name)}" a new name.',
          );
          return null;
        }
        // Validate against rclone's remote-name charset up front, so an invalid
        // rename (e.g. containing ':' '/' '\') is caught inline rather than
        // surfacing later as a per-remote "didn't import" from config/create.
        if (!_validRemoteName.hasMatch(v)) {
          setState(
            () => _previewError =
                '"$v" isn\'t a valid remote name — use letters, numbers, '
                'spaces, "_", "-", "+", "@" or ".".',
          );
          return null;
        }
        renamedTo = v;
      }
      final finalName = renamedTo ?? d.name;
      finals.add(finalName);
      edited.add(
        ImportDecision(
          name: d.name,
          type: d.type,
          collision: d.collision,
          renamedTo: renamedTo,
        ),
      );
    }
    if (finals.toSet().length != finals.length) {
      setState(
        () => _previewError = 'Two remotes would land on the same name.',
      );
      return null;
    }
    for (final d in edited) {
      // A replace is an overwrite the user asked for by name, so the
      // "would land on an existing remote" check does not apply to it.
      if (d.replaceExisting) continue;
      if (d.collision && existing.containsKey(d.renamedTo)) {
        setState(
          () => _previewError =
              '"${d.renamedTo}" already exists — pick another name.',
        );
        return null;
      }
    }
    return edited;
  }

  Future<void> _applyMerge() async {
    final edited = _editedPlan();
    if (edited == null) return;
    setState(() {
      _previewError = null;
      _busy = true;
      _step = _ImportStep.applying;
    });
    try {
      final incoming = {..._incoming!};
      if (_servers case final servers?) {
        final encrypting = await ref
            .read(otherProgramsImportProvider)
            .encrypting(servers, [for (final d in edited) d.name]);
        for (final name in encrypting) {
          incoming[name] = {...incoming[name]!, 'explicit_tls': 'true'};
        }
      }
      final report = await _ctrl.applyMerge(incoming, edited);
      for (final f in report.failed) {
        _log.error(
          'config-import',
          'Remote "${displayName(f.name)}" did not import',
          detail: f.error,
        );
      }
      if (!mounted) return;
      setState(() {
        _report = report;
        _busy = false;
        _step = _ImportStep.report;
      });
    } catch (e) {
      _log.error('config-import', 'Merge failed', detail: e);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _step = _ImportStep.error;
        _errorMessage = e is ConfigTransferError ? e.message : '$e';
      });
    }
  }

  Future<void> _applyReplace() async {
    setState(() {
      _busy = true;
      _step = _ImportStep.applying;
    });
    try {
      final incoming = _incoming!;
      await _ctrl.applyReplace(incoming);
      if (!mounted) return;
      setState(() {
        _replacedCount = incoming.length;
        _busy = false;
        _step = _ImportStep.report;
      });
    } catch (e) {
      _log.error('config-import', 'Replace failed', detail: e);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _step = _ImportStep.error;
        _errorMessage = e is ConfigTransferError ? e.message : '$e';
      });
    }
  }

  // --- Views ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Dialog(
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: DialogBody(
        width: 540,
        child: Padding(
          padding: const EdgeInsets.all(Space.x5),
          child: SingleChildScrollView(
            child: switch (_step) {
              _ImportStep.pick => _pickView(c),
              _ImportStep.passphrase => _secretView(c, envelope: true),
              _ImportStep.rclonePassword => _secretView(c, envelope: false),
              _ImportStep.preview => _previewView(c),
              _ImportStep.confirmReplace => _confirmReplaceView(c),
              _ImportStep.applying => _busyView(c, 'Applying…'),
              _ImportStep.report => _reportView(c),
              _ImportStep.error => _errorView(c),
            },
          ),
        ),
      ),
    );
  }

  Widget _busyView(AircloneColors c, String label) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox(height: Space.x4),
      const CircularProgressIndicator(strokeWidth: 2),
      const SizedBox(height: Space.x3),
      Text(label, style: TextStyle(color: c.textMuted, fontSize: 13)),
      const SizedBox(height: Space.x4),
    ],
  );

  Widget _pickView(AircloneColors c) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _title(c, Icons.file_download_outlined, 'Import File Config'),
      const SizedBox(height: Space.x2),
      Text(
        'Bring in remotes from a file: an rclone.conf, an rclone config-dump, an '
        'Airclone encrypted export, or the servers of FileZilla, WinSCP or '
        'Cyberduck. Encrypted sources prompt for their password, and you preview '
        'everything before anything is written.',
        style: TextStyle(color: c.textFaint, fontSize: 12),
      ),
      for (final found
          in ref.watch(foundProgramsProvider).valueOrNull ??
              const <ServerList>[]) ...[
        const SizedBox(height: Space.x2),
        OutlinedButton(
          onPressed: _busy ? null : () => _showServers(found),
          child: Text(
            '${found.program} on this computer  ·  '
            '${found.servers.length} '
            'server${found.servers.length == 1 ? '' : 's'}',
          ),
        ),
      ],
      const SizedBox(height: Space.x4),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        runSpacing: Space.x2,
        children: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text('Cancel', style: TextStyle(color: c.textMuted)),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _pick,
            icon: _busy
                ? const SizedBox(
                    height: 14,
                    width: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.folder_open_outlined, size: 16),
            label: const Text('Choose a file…'),
          ),
        ],
      ),
    ],
  );

  Widget _secretView(AircloneColors c, {required bool envelope}) {
    final controller = envelope ? _passphrase : _rclonePw;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(
          c,
          Icons.lock_outline,
          envelope ? 'Encrypted export' : 'Encrypted config',
        ),
        const SizedBox(height: Space.x2),
        Text(
          envelope
              ? 'This Airclone export is encrypted. Enter its passphrase to '
                    'decrypt and preview it.'
              : 'This rclone config is encrypted. Enter its config password to '
                    'decrypt and preview it.',
          style: TextStyle(color: c.textFaint, fontSize: 12),
        ),
        const SizedBox(height: Space.x2),
        Text(
          displayName(_sourceName),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: c.textMuted, fontSize: 11),
        ),
        const SizedBox(height: Space.x3),
        TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          textCapitalization: TextCapitalization.none,
          onSubmitted: (_) => _submitSecret(envelope),
          decoration: InputDecoration(
            isDense: true,
            hintText: envelope ? 'Passphrase' : 'Config password',
            hintStyle: TextStyle(color: c.textFaint, fontSize: 13),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.md),
            ),
          ),
          style: TextStyle(color: c.text, fontSize: 13),
        ),
        if (_secretError != null) ...[
          const SizedBox(height: Space.x2),
          Text(_secretError!, style: TextStyle(color: c.error, fontSize: 12)),
        ],
        const SizedBox(height: Space.x4),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: Text('Cancel', style: TextStyle(color: c.textMuted)),
            ),
            const SizedBox(width: Space.x2),
            FilledButton.icon(
              onPressed: _busy ? null : () => _submitSecret(envelope),
              icon: _busy
                  ? const SizedBox(
                      height: 14,
                      width: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.lock_open, size: 16),
              label: const Text('Unlock'),
            ),
          ],
        ),
      ],
    );
  }

  void _submitSecret(bool envelope) {
    if (envelope) {
      _decodeAndPreview(passphrase: _passphrase.text);
    } else {
      _decodeAndPreview(rclonePassword: _rclonePw.text);
    }
  }

  Widget _previewView(AircloneColors c) {
    final plan = _plan ?? const [];
    final collisions = plan.where((d) => d.collision).length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(c, Icons.fact_check_outlined, 'Review import'),
        const SizedBox(height: Space.x2),
        Text(
          plan.isEmpty
              ? 'This file has no remotes to import.'
              : '${plan.length} remote${plan.length == 1 ? '' : 's'} from '
                    '${displayName(_sourceName)}'
                    '${collisions > 0 ? '  ·  $collisions name${collisions == 1 ? '' : 's'} already in use' : ''}',
          style: TextStyle(color: c.textFaint, fontSize: 12),
        ),
        const SizedBox(height: Space.x3),
        for (final d in plan) _decisionRow(c, d),
        if (_servers case final servers? when servers.skipped.isNotEmpty) ...[
          const SizedBox(height: Space.x2),
          Text(
            'Not taken over',
            style: TextStyle(
              color: c.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          for (final s in servers.skipped)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${displayName(s.name)}: ${displayName(s.why)}',
                style: TextStyle(color: c.textMuted, fontSize: 11),
              ),
            ),
        ],
        if (_previewError != null) ...[
          const SizedBox(height: Space.x2),
          Text(_previewError!, style: TextStyle(color: c.error, fontSize: 12)),
        ],
        // Only once they have opted in. Leading with the cost of a mode nobody
        // has chosen is noise on the common path, and noise is what gets
        // scrolled past on the path where it matters.
        if (collisions > 0 && _replace.isNotEmpty) ...[
          const SizedBox(height: Space.x3),
          _replaceWarning(c),
        ],
        const SizedBox(height: Space.x4),
        // A Wrap, not a Row: Cancel + "Replace instead…" + Merge are together
        // wider than a phone-sized dialog, so a Row clipped **Merge** off the
        // right edge — the flow completed fine, but on a phone there was no
        // button to press. Wrapping puts Merge on its own line instead; on a
        // desktop-width dialog all three still sit on one.
        Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            // The mode sits WITH the action it modifies, so what Merge is about
            // to do is legible at the moment of pressing it rather than in a
            // control scrolled off the top. On a narrow dialog the Wrap drops it
            // onto its own line above the buttons, which is the same reason the
            // buttons are in a Wrap at all.
            if (collisions > 0) _replaceCheckbox(c, collisions),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Cancel', style: TextStyle(color: c.textMuted)),
            ),
            // Servers of another program are never a whole config.
            if (plan.isNotEmpty && _servers == null)
              TextButton(
                onPressed: () =>
                    setState(() => _step = _ImportStep.confirmReplace),
                child: Text(
                  'Replace instead…',
                  style: TextStyle(color: c.error),
                ),
              ),
            FilledButton.icon(
              onPressed: plan.every((d) => _left.contains(d.name))
                  ? null
                  : _applyMerge,
              icon: Icon(
                _replace.isEmpty ? Icons.merge_type : Icons.swap_horiz,
                size: 16,
              ),
              // The button states the actual outcome. "Merge" over a plan that
              // overwrites six of your remotes is not a description of it.
              label: Text(
                _replace.isNotEmpty
                    ? 'Replace + merge'
                    : _servers == null
                    ? 'Merge'
                    : 'Import',
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// "Replace all" — ticks every colliding remote's own box at once.
  ///
  /// Merge's only answer to a name clash was a rename, so re-importing a
  /// corrected config left `foo` and `foo-imported` side by side with the app
  /// still using the stale `foo`. Replacing is the other reasonable intent — but
  /// it is the destructive one, so it stays opt-in, per import, never remembered.
  ///
  /// It used to be all-or-nothing, which was the wrong shape: a config carried
  /// between machines is a MIX, and one switch meant hand-editing a `-imported`
  /// suffix off every name you actually wanted replaced. This one is tristate —
  /// with some ticked it shows a dash rather than claiming all or none, and
  /// pressing it from there selects all.
  Widget _replaceCheckbox(AircloneColors c, int collisions) {
    final colliding = [
      for (final d in _plan ?? const <ImportDecision>[])
        if (d.collision) d.name,
    ];
    final all = colliding.isNotEmpty && colliding.every(_replace.contains);
    final none = !colliding.any(_replace.contains);
    void toggle() => setState(() {
      if (all) {
        _replace.clear();
      } else {
        _replace.addAll(colliding);
      }
      _previewError = null;
    });
    return InkWell(
      onTap: toggle,
      borderRadius: BorderRadius.circular(Radii.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x1,
          vertical: Space.x1,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 20,
              width: 20,
              child: Checkbox(
                value: all ? true : (none ? false : null),
                tristate: true,
                visualDensity: VisualDensity.compact,
                onChanged: (_) => toggle(),
              ),
            ),
            const SizedBox(width: Space.x2),
            Flexible(
              child: Text(
                all
                    ? 'Replacing all $collisions'
                    : 'Replace all $collisions existing',
                style: TextStyle(
                  color: all ? c.error : c.textMuted,
                  fontSize: 12,
                  fontWeight: all ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// What replacing costs, shown only once it has been chosen.
  ///
  /// Not a generic "this overwrites" line: naming the encrypted case is the
  /// point. A crypt remote replaced with a different password or salt still
  /// connects and still reports free space — it simply stops being able to read
  /// the names of what it stored, and the folder lists as empty.
  Widget _replaceWarning(AircloneColors c) => Container(
    padding: const EdgeInsets.all(Space.x2),
    decoration: BoxDecoration(
      color: c.warningBg,
      borderRadius: BorderRadius.circular(Radii.sm),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.warning_amber_rounded, size: 15, color: c.warning),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Text(
            'The imported settings win, and the current ones are gone. An '
            'encrypted remote replaced with a different password or salt can '
            'no longer read what it stored: the files stay where they are, but '
            'the folder lists as empty. Your config is backed up first either '
            'way.',
            style: TextStyle(color: c.textMuted, fontSize: 11, height: 1.35),
          ),
        ),
      ],
    ),
  );

  Widget _decisionRow(AircloneColors c, ImportDecision d) {
    final typeLabel = d.type.isEmpty ? 'unknown type' : serviceName(d.type);
    final endpoint = [
      remoteEndpointSummary(_incoming?[d.name] ?? const {}),
      if (_servers != null) _incoming?[d.name]?[kCloudFolderKey] ?? '',
    ].where((s) => s.isNotEmpty).join('  ·  ');
    final note = _servers?.servers
        .where((s) => s.name == d.name)
        .firstOrNull
        ?.note;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (_servers != null) ...[
            SizedBox(
              height: 20,
              width: 20,
              child: Checkbox(
                value: !_left.contains(d.name),
                visualDensity: VisualDensity.compact,
                semanticLabel: d.name,
                onChanged: (on) => setState(() {
                  on ?? true ? _left.remove(d.name) : _left.add(d.name);
                  _previewError = null;
                }),
              ),
            ),
            const SizedBox(width: Space.x2),
          ],
          ServiceLogoOf(
            d.collision
                ? null
                : serviceIdOf(d.type, _incoming?[d.name] ?? const {}),
            child: Icon(
              d.collision ? Icons.sync_problem_outlined : Icons.cloud_outlined,
              size: 16,
              color: d.collision ? c.warning : c.textMuted,
            ),
          ),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: OverflowName(
                        d.name,
                        style: TextStyle(
                          color: c.text,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.x2),
                    Text(
                      typeLabel,
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                  ],
                ),
                // The remote's endpoint (host/url/…) — surfaced so a swapped or
                // poisoned import (a picked QR image is untrusted) can't silently
                // re-point a remote at an attacker's target unseen (plan §5).
                if (endpoint.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      endpoint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.textMuted, fontSize: 11),
                    ),
                  ),
                if (note != null && note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      note,
                      style: TextStyle(color: c.warning, fontSize: 11),
                    ),
                  ),
                if (d.collision && _replace.contains(d.name)) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.swap_horiz, size: 13, color: c.error),
                      const SizedBox(width: Space.x1),
                      Expanded(
                        child: OverflowName(
                          'Replaces your existing "${displayName(d.name)}"',
                          style: TextStyle(color: c.error, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ] else if (d.collision) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        'Import as',
                        style: TextStyle(color: c.textFaint, fontSize: 11),
                      ),
                      const SizedBox(width: Space.x2),
                      Expanded(
                        child: SizedBox(
                          height: 32,
                          child: TextField(
                            controller: _renames[d.name],
                            decoration: InputDecoration(
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: Space.x2,
                                vertical: Space.x2,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(Radii.sm),
                              ),
                            ),
                            style: TextStyle(color: c.text, fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _confirmReplaceView(AircloneColors c) {
    // The held config password is the live "encrypted?" signal (as in Settings →
    // Config). When set, the replacement is re-encrypted so encryption-at-rest is
    // never silently dropped — say so explicitly so consent is informed.
    final encrypted = ref.watch(cachePassphraseProvider) != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(c, Icons.warning_amber_rounded, 'Replace your whole config?'),
        const SizedBox(height: Space.x3),
        Container(
          padding: const EdgeInsets.all(Space.x3),
          decoration: BoxDecoration(
            color: c.errorBg,
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 16, color: c.error),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  'This overwrites your ENTIRE active rclone config with the '
                  '${_incoming?.length ?? 0} imported remote(s) and restarts the '
                  'engine. Your current remotes are backed up first (Settings → '
                  'Config → Restore a backup), but every remote not in this file '
                  'will disappear until you restore.',
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        if (encrypted) ...[
          const SizedBox(height: Space.x2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lock_outline, size: 16, color: c.textMuted),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  'Your config is encrypted — the replacement will be '
                  're-encrypted with your current config password so your '
                  'secrets stay encrypted at rest.',
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: Space.x4),
        // Wrap for the same reason as the preview step's actions: this is the
        // destructive confirm, so its button must never be off-screen.
        Wrap(
          alignment: WrapAlignment.end,
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            TextButton(
              onPressed: () => setState(() => _step = _ImportStep.preview),
              child: Text('Back', style: TextStyle(color: c.textMuted)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: c.error,
                foregroundColor: c.onPrimary,
              ),
              onPressed: _applyReplace,
              child: const Text('Replace config'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _reportView(AircloneColors c) {
    final report = _report;
    // Replace outcome (no per-remote report).
    if (report == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(c, Icons.check_circle_outline, 'Config replaced'),
          const SizedBox(height: Space.x3),
          Text(
            'Replaced your config with ${_replacedCount ?? 0} remote(s) and '
            'restarted the engine.',
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
          const SizedBox(height: Space.x4),
          _doneButton(c),
        ],
      );
    }
    final ok = report.allOk;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(
          c,
          ok ? Icons.check_circle_outline : Icons.report_problem_outlined,
          ok
              ? 'Imported ${report.created.length + report.replaced.length} '
                    'remote(s)'
              : 'Imported with problems',
        ),
        const SizedBox(height: Space.x3),
        if (report.created.isNotEmpty) ...[
          Text(
            'Merged',
            style: TextStyle(
              color: c.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: Space.x1),
          for (final name in report.created)
            _outcomeRow(c, Icons.check, c.success, name, null),
        ],
        // Listed apart from Merged, not folded into it: these landed ON a
        // remote the user already had, and that is the line worth re-reading.
        if (report.replaced.isNotEmpty) ...[
          const SizedBox(height: Space.x3),
          Text(
            'Replaced',
            style: TextStyle(
              color: c.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: Space.x1),
          for (final name in report.replaced)
            _outcomeRow(c, Icons.swap_horiz, c.warning, name, null),
        ],
        if (report.failed.isNotEmpty) ...[
          const SizedBox(height: Space.x3),
          Text(
            "Didn't import",
            style: TextStyle(
              color: c.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: Space.x1),
          for (final f in report.failed)
            _outcomeRow(c, Icons.close, c.error, f.name, f.error),
        ],
        const SizedBox(height: Space.x4),
        _doneButton(c),
      ],
    );
  }

  Widget _outcomeRow(
    AircloneColors c,
    IconData icon,
    Color tint,
    String name,
    String? detail,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 14, color: tint),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                displayName(name),
                style: TextStyle(color: c.text, fontSize: 12),
              ),
              if (detail != null)
                Text(
                  detail,
                  style: TextStyle(color: c.textFaint, fontSize: 11),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _errorView(AircloneColors c) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _title(c, Icons.error_outline, "Couldn't import"),
      const SizedBox(height: Space.x3),
      SelectableText(
        _errorMessage ?? 'Unknown error',
        style: TextStyle(color: c.textMuted, fontSize: 12),
      ),
      const SizedBox(height: Space.x2),
      Text(
        'This was recorded in Settings → Diagnostics, where you can copy a '
        'redacted report to attach to a bug report.',
        style: TextStyle(color: c.textFaint, fontSize: 11),
      ),
      const SizedBox(height: Space.x4),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Close', style: TextStyle(color: c.textMuted)),
          ),
          const SizedBox(width: Space.x2),
          FilledButton(
            onPressed: () => setState(() {
              _step = _ImportStep.pick;
              _errorMessage = null;
            }),
            child: const Text('Start over'),
          ),
        ],
      ),
    ],
  );

  Widget _doneButton(AircloneColors c) => Align(
    alignment: Alignment.centerRight,
    child: FilledButton(
      onPressed: () => Navigator.of(context).pop(),
      child: const Text('Done'),
    ),
  );

  Widget _title(AircloneColors c, IconData icon, String text) => Row(
    children: [
      Icon(icon, size: 20, color: c.primary),
      const SizedBox(width: Space.x2),
      Expanded(
        child: Text(
          text,
          style: TextStyle(
            color: c.text,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

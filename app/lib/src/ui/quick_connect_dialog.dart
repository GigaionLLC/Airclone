/// The window of Quick Connect: type or paste a server, and it opens. Nothing is
/// saved unless the user asks for it.
library;

import '../state/display_name.dart';

import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browser_controller.dart';
import '../state/host_platform.dart';
import '../state/mac_bookmarks.dart' show bookmarksRequired;
import '../state/quick/quick_connections.dart';
import '../state/quick/quick_login.dart';
import '../state/remote_setup_recipes.dart' show suggestRemoteName;
import 'dialog_body.dart';
import 'theme/tokens.dart';

/// Asks for a server and opens it in the active pane. Something in [address] is
/// filled in.
Future<void> showQuickConnect(
  BuildContext context, {
  String address = '',
}) async {
  final done = await showDialog<QuickConnection>(
    context: context,
    builder: (_) => QuickConnectDialog(address: address),
  );
  if (done == null || !context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
  container
      .read(paneProvider(container.read(activePaneProvider)).notifier)
      .goTo(done.remote, done.folder, place: true);
}

class QuickConnectDialog extends ConsumerStatefulWidget {
  const QuickConnectDialog({super.key, this.address = ''});
  final String address;

  @override
  ConsumerState<QuickConnectDialog> createState() => _QuickConnectDialogState();
}

class _QuickConnectDialogState extends ConsumerState<QuickConnectDialog> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _port = TextEditingController();
  final _password = TextEditingController();
  final _region = TextEditingController();
  final _bucket = TextEditingController();
  final _passwordFocus = FocusNode();
  final _serverFocus = FocusNode();

  var _kind = QuickKind.sftp;
  var _folder = '';
  var _privacy = FtpPrivacy.ask;
  var _withKey = false;
  String _keyFile = '';
  String _keyText = '';
  var _showPassword = false;

  /// The parts came from an address.
  var _filledIn = false;
  var _showRecent = false;
  String? _missing;
  QuickFailure? _failure;
  var _showDetails = false;
  QuickAttempt? _attempt;

  /// What is asked just now, and where the answer goes.
  (QuickQuestion, String, Completer<bool>)? _question;

  @override
  void initState() {
    super.initState();
    _serverFocus.addListener(_leftServer);
    if (widget.address.isNotEmpty) {
      final login = readQuickAddress(widget.address);
      login == null ? _server.text = widget.address : _fill(login);
    }
  }

  @override
  void dispose() {
    _attempt?.stop();
    for (final c in [_server, _user, _port, _password, _region, _bucket]) {
      c.dispose();
    }
    _passwordFocus.dispose();
    _serverFocus.dispose();
    super.dispose();
  }

  void _fill(QuickLogin login) {
    _kind = login.kind;
    _server.text = login.server;
    _user.text = login.user;
    _port.text = login.port == null ? '' : '${login.port}';
    if (login.password.isNotEmpty) _password.text = login.password;
    _region.text = login.region;
    if (login.kind == QuickKind.s3) {
      _bucket.text = login.folder;
      _folder = '';
    } else {
      _folder = login.folder;
    }
    _privacy = login.privacy;
    _withKey = login.keyFile.isNotEmpty;
    _keyFile = login.keyFile;
    _keyText = '';
    _failure = null;
    _missing = null;
  }

  void _typedServer(String text) {
    final login = readQuickAddress(text);
    setState(() {
      _missing = null;
      _filledIn = false;
      // While typing "anna@files.example.com:2222" the parts would jump away
      // under the fingers. A whole address is only taken apart when it came in
      // one piece; the rest when the field is left.
      if (login == null || text.length - _lastLength < 4) return;
      _fill(login);
      _filledIn = true;
    });
    _lastLength = _server.text.length;
    if (_filledIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _passwordFocus.requestFocus();
      });
    }
  }

  var _lastLength = 0;

  QuickLogin get _login => QuickLogin(
    kind: _kind,
    server: _server.text.trim(),
    port: _kind.hasPort && _port.text.trim().isNotEmpty
        ? int.tryParse(_port.text.trim()) ?? 0
        : null,
    user: _user.text.trim(),
    password: _password.text,
    keyFile: _kind == QuickKind.sftp && _withKey ? _keyFile : '',
    keyText: _kind == QuickKind.sftp && _withKey ? _keyText : '',
    region: _kind == QuickKind.s3 ? _region.text.trim() : '',
    folder: _kind == QuickKind.s3 ? _bucket.text.trim() : _folder,
    privacy: _privacy,
  );

  /// Splits a whole address that was typed and not pasted.
  void _takeApart() {
    if (!_server.text.contains('@') && !_kind.hasPort) return;
    var typed = readQuickAddress(_server.text);
    if (typed == null) return;
    // Without "ftp://" in front, the kind that was chosen stands.
    final named = _server.text.contains(RegExp(r'://|^\s*\\\\'));
    if (!named && _kind != QuickKind.sftp && typed.kind != _kind) {
      final port = typed.port ?? _portAtEnd(_server.text);
      typed = typed.copyWith(kind: _kind, port: () => port);
    }
    final (user, password, port) = (_user.text, _password.text, _port.text);
    final sameKind = typed.kind == _kind;
    _fill(typed);
    if (typed.user.isEmpty) _user.text = user;
    if (typed.password.isEmpty) _password.text = password;
    if (typed.port == null && sameKind) _port.text = port;
    _lastLength = _server.text.length;
  }

  static int? _portAtEnd(String text) =>
      int.tryParse(RegExp(r':(\d+)\s*$').firstMatch(text)?[1] ?? '');

  /// On to the next field: now the parts may move.
  void _leftServer() {
    if (!mounted || _serverFocus.hasFocus || _attempt != null) return;
    setState(_takeApart);
  }

  Future<void> _connect() async {
    _takeApart();
    final login = _login;
    final missing =
        login.missing ??
        (_kind == QuickKind.sftp && _withKey && !login.usesKey
            ? 'Choose the key file.'
            : null);
    if (missing != null) return setState(() => _missing = missing);
    final attempt = QuickAttempt();
    setState(() {
      _attempt = attempt;
      _failure = _missing = null;
      _showDetails = _showRecent = false;
    });
    try {
      final done = await ref
          .read(quickActionsProvider)
          .connect(login, ask: _ask, attempt: attempt);
      if (mounted) Navigator.of(context).pop(done);
    } on QuickStopped {
      if (mounted) setState(() => _attempt = null);
    } on QuickFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _attempt = null;
        _failure = e;
        if (e.wrongLogin) _password.clear();
      });
      (e.wrongLogin ? _passwordFocus : _serverFocus).requestFocus();
    }
  }

  Future<bool> _ask(QuickQuestion question, {String fingerprint = ''}) {
    final answer = Completer<bool>();
    if (!mounted) return Future.value(false);
    setState(() => _question = (question, fingerprint, answer));
    return answer.future;
  }

  void _answer(bool yes) {
    final asked = _question;
    setState(() => _question = null);
    asked?.$3.complete(yes);
  }

  Future<void> _chooseKey() async {
    // A phone hands out a copy that goes away, so there its text is what counts.
    // And in the Mac App Store Airclone may open it only until it closes.
    final byText = HostPlatform.isMobile || bookmarksRequired;
    try {
      final file = await openFile(confirmButtonText: 'Choose');
      if (file == null) return;
      if (await file.length() > 64 * 1024) throw const FormatException();
      final text = utf8.decode(await file.readAsBytes());
      if (!text.contains('PRIVATE KEY') && !text.startsWith('PuTTY-User-Key')) {
        throw const FormatException();
      }
      if (!mounted) return;
      setState(() {
        _keyFile = byText ? '' : file.path;
        _keyText = byText ? text : '';
        _keyName = file.name;
        _missing = null;
      });
    } catch (_) {
      if (mounted) setState(() => _missing = 'This is no private key.');
    }
  }

  String _keyName = '';

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final asked = _question;
    if (asked != null) return _questionDialog(c, asked.$1, asked.$2);
    final busy = _attempt != null;
    return AlertDialog(
      scrollable: true,
      title: Row(
        children: [
          Icon(Icons.bolt, color: c.primary),
          const SizedBox(width: Space.x2),
          const Expanded(child: Text('Quick Connect')),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      content: DialogBody(width: 500, child: busy ? _connecting(c) : _form(c)),
      actions: [
        Wrap(
          alignment: WrapAlignment.end,
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            if (busy)
              OutlinedButton(
                onPressed: () => setState(() {
                  _attempt!.stop();
                  _attempt = null;
                }),
                child: const Text('Stop'),
              )
            else ...[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: _connect,
                child: Text(
                  _failure == null || _failure!.wrongLogin
                      ? 'Connect'
                      : 'Try again',
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _connecting(AircloneColors c) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Space.x3),
    child: Row(
      children: [
        const SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
        const SizedBox(width: Space.x4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Connecting to ${_login.host}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (_kind != QuickKind.s3 && _user.text.trim().isNotEmpty)
                Text(
                  'Signing in as ${_user.text.trim()}',
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _form(AircloneColors c) {
    final recent = ref.watch(quickRecentProvider);
    final s3 = _kind == QuickKind.s3;
    final port = _kind.hasPort;
    void typed(String _) {
      if (_missing != null) setState(() => _missing = null);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Connect once. Nothing is saved unless you ask for it.',
          style: TextStyle(color: c.textMuted, fontSize: 13),
        ),
        const SizedBox(height: Space.x4),
        if (_failure case final f?) ...[
          _failureBox(c, f),
          const SizedBox(height: Space.x4),
        ],
        TextField(
          key: const ValueKey('quick-server'),
          controller: _server,
          focusNode: _serverFocus,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
          onChanged: _typedServer,
          decoration: InputDecoration(
            labelText: s3 ? 'Address of the service' : 'Server',
            hintText: switch (_kind) {
              QuickKind.webdav =>
                'cloud.example.com/remote.php/dav/files/anna/',
              QuickKind.s3 => 'Empty for Amazon',
              QuickKind.smb => 'nas.local',
              _ => 'files.example.com, or a whole address',
            },
            border: const OutlineInputBorder(),
            helperText: _filledIn ? 'Filled in from the address' : null,
            helperStyle: TextStyle(color: c.success),
          ),
        ),
        const SizedBox(height: Space.x4),
        _kinds(c),
        const SizedBox(height: Space.x4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 5,
              child: TextField(
                key: const ValueKey('quick-user'),
                controller: _user,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.next,
                onChanged: typed,
                decoration: InputDecoration(
                  labelText: s3
                      ? 'Access key ID'
                      : _kind == QuickKind.sftp
                      ? 'User name'
                      : 'User name (if there is one)',
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            if (port) ...[
              const SizedBox(width: Space.x3),
              Expanded(
                flex: 2,
                child: TextField(
                  key: const ValueKey('quick-port'),
                  controller: _port,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(5),
                  ],
                  textInputAction: TextInputAction.next,
                  onChanged: typed,
                  decoration: InputDecoration(
                    labelText: 'Port',
                    hintText: _privacy == FtpPrivacy.implicit
                        ? '990'
                        : '${_kind.port}',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: Space.x4),
        if (_kind == QuickKind.sftp && _withKey) ...[
          OutlinedButton.icon(
            onPressed: _chooseKey,
            icon: const Icon(Icons.key, size: 18),
            label: Text(
              _keyName.isNotEmpty
                  ? _keyName
                  : _keyFile.isNotEmpty
                  ? _keyFile
                  : 'Choose the key file…',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: Space.x4),
        ],
        TextField(
          key: const ValueKey('quick-password'),
          controller: _password,
          focusNode: _passwordFocus,
          obscureText: !_showPassword,
          autocorrect: false,
          enableSuggestions: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          textCapitalization: TextCapitalization.none,
          onChanged: typed,
          onSubmitted: (_) => _connect(),
          decoration: InputDecoration(
            labelText: s3
                ? 'Secret key'
                : _kind == QuickKind.sftp && _withKey
                ? 'Password of the key (if it has one)'
                : 'Password',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: _showPassword ? 'Hide' : 'Show',
              icon: Icon(
                _showPassword ? Icons.visibility_off : Icons.visibility,
                size: 18,
              ),
              onPressed: () => setState(() => _showPassword = !_showPassword),
            ),
          ),
        ),
        if (s3) ...[
          const SizedBox(height: Space.x4),
          Row(
            children: [
              for (final (field, label) in [
                (_region, 'Region (if you know it)'),
                (_bucket, 'Bucket (if you know it)'),
              ]) ...[
                if (field == _bucket) const SizedBox(width: Space.x3),
                Expanded(
                  child: TextField(
                    controller: field,
                    autocorrect: false,
                    onChanged: typed,
                    decoration: InputDecoration(
                      labelText: label,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        if (_missing case final why?)
          Padding(
            padding: const EdgeInsets.only(top: Space.x2),
            child: Text(
              displayText(why),
              style: TextStyle(color: c.error, fontSize: 13),
            ),
          ),
        const SizedBox(height: Space.x2),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Space.x3,
          children: [
            if (_kind == QuickKind.sftp)
              TextButton(
                onPressed: () => setState(() {
                  _withKey = !_withKey;
                  _missing = null;
                }),
                child: Text(
                  _withKey
                      ? 'Use a password instead'
                      : 'Use a key file instead',
                ),
              ),
            if (_folder.isNotEmpty)
              Text(
                'Opens in: ${displayName(_folder)}',
                style: TextStyle(color: c.textMuted, fontSize: 12),
              ),
            if (recent.isNotEmpty)
              TextButton.icon(
                onPressed: () => setState(() => _showRecent = !_showRecent),
                icon: Icon(
                  _showRecent ? Icons.expand_less : Icons.history,
                  size: 18,
                ),
                label: const Text('Recent'),
              ),
          ],
        ),
        if (_showRecent && recent.isNotEmpty) _recentList(c, recent),
      ],
    );
  }

  Widget _kinds(AircloneColors c) => Wrap(
    spacing: Space.x2,
    runSpacing: Space.x2,
    children: [
      for (final k in QuickKind.values)
        ChoiceChip(
          label: Text(k.title),
          tooltip: k.hint,
          selected: k == _kind,
          showCheckmark: false,
          onSelected: (_) => setState(() {
            _kind = k;
            _privacy = FtpPrivacy.ask;
            _missing = _failure = null;
          }),
        ),
    ],
  );

  Widget _failureBox(AircloneColors c, QuickFailure f) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(Space.x3),
      decoration: BoxDecoration(
        color: c.error.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: c.error),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  f.title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(f.help, style: const TextStyle(fontSize: 13)),
                if (f.details.isNotEmpty && !_showDetails)
                  InkWell(
                    onTap: () => setState(() => _showDetails = true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        'Show details',
                        style: TextStyle(color: c.primary, fontSize: 13),
                      ),
                    ),
                  ),
                if (_showDetails)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.x2),
                    child: SelectableText(
                      f.details,
                      style: TextStyle(color: c.textMuted, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _recentList(AircloneColors c, List<QuickLogin> recent) => Container(
    margin: const EdgeInsets.only(top: Space.x2),
    decoration: BoxDecoration(
      border: Border.all(color: c.border),
      borderRadius: BorderRadius.circular(Radii.md),
    ),
    clipBehavior: Clip.antiAlias,
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final l in recent)
            ListTile(
              dense: true,
              leading: const Icon(Icons.dns_outlined, size: 18),
              title: Text(l.host, overflow: TextOverflow.ellipsis),
              trailing: Text(
                l.kind == QuickKind.s3 || l.user.isEmpty
                    ? l.kind.title
                    : '${l.user}, ${l.kind.title}',
                style: TextStyle(color: c.textMuted, fontSize: 12),
              ),
              onTap: () {
                setState(() {
                  _password.clear();
                  _fill(l);
                  _keyName = '';
                  _showRecent = false;
                });
                _passwordFocus.requestFocus();
              },
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: ref.read(quickRecentProvider.notifier).clear,
              child: const Text('Clear this list'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _questionDialog(AircloneColors c, QuickQuestion q, String print) {
    final host = _login.host;
    final (title, text) = switch (q) {
      QuickQuestion.newServer => (
        'Is this the right server?',
        'Airclone has not seen $host before. If you were given a fingerprint, '
            'compare it:',
      ),
      QuickQuestion.otherKey => (
        'This may be another server',
        '$host has another key than before. It may have been set up again, or '
            'someone else is answering. Its fingerprint now:',
      ),
      QuickQuestion.noKey => (
        'Airclone could not check this server',
        '$host did not show its key, so Airclone cannot tell whether it is the '
            'right one.',
      ),
      QuickQuestion.notPrivate => (
        'This connection is not private',
        '$host does not encrypt the connection. Others on the network could read '
            'your password and your files.',
      ),
      QuickQuestion.noProof => (
        '$host could not prove who it is',
        'It encrypts, but with a certificate that it made itself. That is common '
            'for a server at home. Anywhere else, do not go on.',
      ),
    };
    // Where going on is the usual thing, that button stands out.
    final usual = q == QuickQuestion.newServer;
    final no = Text(usual ? 'Cancel' : 'Do not connect');
    final yes = Text(usual ? 'Yes, connect' : 'Connect anyway');
    return PopScope(
      onPopInvokedWithResult: (_, _) => _answer(false),
      child: AlertDialog(
        scrollable: true,
        title: Row(
          children: [
            Icon(
              usual ? Icons.bolt : Icons.warning_amber_rounded,
              color: usual ? c.primary : c.warning,
            ),
            const SizedBox(width: Space.x2),
            Expanded(child: Text(title)),
          ],
        ),
        content: DialogBody(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(displayText(text)),
              if (print.isNotEmpty) ...[
                Container(
                  margin: const EdgeInsets.symmetric(vertical: Space.x3),
                  padding: const EdgeInsets.all(Space.x3),
                  color: c.surfaceSunken,
                  child: SelectableText(
                    print,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                ),
                Text(
                  'Not sure? Ask the person who runs the server.',
                  style: TextStyle(color: c.textMuted, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        actions: [
          Wrap(
            alignment: WrapAlignment.end,
            spacing: Space.x2,
            runSpacing: Space.x2,
            children: usual
                ? [
                    TextButton(onPressed: () => _answer(false), child: no),
                    FilledButton(
                      autofocus: true,
                      onPressed: () => _answer(true),
                      child: yes,
                    ),
                  ]
                : [
                    TextButton(onPressed: () => _answer(true), child: yes),
                    FilledButton(
                      autofocus: true,
                      onPressed: () => _answer(false),
                      child: no,
                    ),
                  ],
          ),
        ],
      ),
    );
  }
}

/// Asks for a name and keeps [c] for good.
Future<void> saveQuickConnection(
  BuildContext context,
  WidgetRef ref,
  QuickConnection c,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _SaveDialog(c),
  );
  if (name != null) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Saved as "${displayName(name)}".')),
    );
  }
}

class _SaveDialog extends ConsumerStatefulWidget {
  const _SaveDialog(this.connection);
  final QuickConnection connection;

  @override
  ConsumerState<_SaveDialog> createState() => _SaveDialogState();
}

class _SaveDialogState extends ConsumerState<_SaveDialog> {
  late final _name = TextEditingController(
    text: suggestRemoteName(
      widget.connection.remote.type,
      const {},
      preferred: widget.connection.login.host.split('.').first.length > 2
          ? widget.connection.login.host.split('.').first
          : widget.connection.login.host,
    ),
  );
  String? _problem;
  var _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    // What rclone allows in a name.
    if (!RegExp(
      r'^[\p{L}\p{N}_.+@]+( *[\p{L}\p{N}_.+@-]+)*$',
      unicode: true,
    ).hasMatch(name)) {
      return setState(
        () => _problem = name.isEmpty
            ? 'Type a name.'
            : 'Only letters, numbers, spaces and _ - . + @ can be in a name.',
      );
    }
    setState(() => _busy = true);
    final problem = await ref
        .read(quickActionsProvider)
        .save(widget.connection, name);
    if (!mounted) return;
    if (problem == null) return Navigator.of(context).pop(name);
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return AlertDialog(
      scrollable: true,
      title: const Text('Save this connection'),
      content: DialogBody(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              enabled: !_busy,
              onChanged: (_) {
                if (_problem != null) setState(() => _problem = null);
              },
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: 'Name',
                errorText: _problem,
                errorMaxLines: 4,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: Space.x3),
            Text(
              'It is then among your clouds, also after a restart. The login is '
              'saved with it, in the config of rclone.',
              style: TextStyle(color: c.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Disconnects [c], after a question while something is being copied.
Future<void> askDisconnectQuick(
  BuildContext context,
  WidgetRef ref,
  QuickConnection c,
) async {
  final all = ref.read(quickActionsProvider);
  final running = all.running(c);
  if (running > 0) {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('Disconnect ${displayName(c.name)}?'),
        content: Text(
          running == 1
              ? 'A transfer is still running. It may stop if you disconnect now.'
              : '$running transfers are still running. They may stop if you '
                    'disconnect now.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Disconnect'),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep it open'),
          ),
        ],
      ),
    );
    if (yes != true) return;
  }
  await all.disconnect(c);
}

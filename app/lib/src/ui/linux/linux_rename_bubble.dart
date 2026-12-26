/// Renaming in a bubble that points at the item.
library;

import '../../state/display_name.dart';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../rclone/models/remote.dart';
import '../../state/hidden_files.dart' show isWindowsDisk, takenNameText;
import 'linux_bubble.dart';
import 'linux_button.dart';
import 'linux_style.dart';

/// What is known about the names in a folder, to check a new one against while it
/// is typed.
@immutable
class LinuxNameRules {
  const LinuxNameRules({
    required this.file,
    required this.siblings,
    required this.isHidden,
    required this.windowsDisk,
    required this.ignoresCase,
  });

  /// The one that gets a new name.
  final RcloneFile file;

  /// Everything in its folder, what is not on the screen too.
  final List<RcloneFile> siblings;

  /// Whether one of them is not on the screen.
  final bool Function(RcloneFile file) isHidden;
  final bool windowsDisk;

  /// `A.txt` and `a.txt` are one name there. The remote is asked again before
  /// anything is renamed, so not knowing it costs no file.
  final bool ignoresCase;

  static bool windowsDiskOf(Remote remote) => isWindowsDisk(remote);

  /// Why [name] cannot be used, or null. Nothing is wrong with the old one.
  String? problemWith(String name) {
    if (name == file.name) return null;
    if (name.isEmpty) return 'A name is needed.';
    if (name == '.' || name == '..') {
      return '"${displayName(name)}" cannot be used as a name.';
    }
    if (name.contains('/')) return 'A name cannot contain "/".';
    if (windowsDisk) {
      final bad = _windowsSigns.firstMatch(name)?.group(0);
      if (bad != null) {
        return bad.codeUnitAt(0) < 32
            ? 'A name cannot contain that sign here.'
            : 'A name cannot contain "$bad" here.';
      }
      if (name.endsWith('.') || name.endsWith(' ')) {
        return 'A name cannot end with a dot or a space here.';
      }
      if (_windowsNames.hasMatch(name)) {
        return 'Windows keeps "${displayName(name)}" for itself.';
      }
    }
    String same(String s) => ignoresCase ? s.toLowerCase() : s;
    final wanted = same(name);
    var self = false;
    for (final f in siblings) {
      // Its own name in other letters is free.
      if (!self && f.name == file.name && f.isDir == file.isDir) {
        self = true;
        continue;
      }
      if (same(f.name) == wanted) {
        return takenNameText(f.name, isHidden(f) ? f : null);
      }
    }
    return null;
  }

  /// Something to know about [name], which can be used all the same.
  String? warningFor(String name) =>
      !windowsDisk && name.startsWith('.') && !file.name.startsWith('.')
      ? 'With a dot in front it will be a hidden '
            '${file.isDir ? 'folder' : 'file'}.'
      : null;

  static final _windowsSigns = RegExp(r'[\\:*?"<>|\x00-\x1f]');
  static final _windowsNames = RegExp(
    r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$',
    caseSensitive: false,
  );
}

/// Asks for a new name for the item at [anchor], which can move: see [follow].
/// [rename] does it, and answers why it could not; the bubble then stays, with
/// the reason. Completes when it is closed, with whether it was renamed by then.
Future<bool> showLinuxRename(
  BuildContext context, {
  required Rect anchor,
  required ValueListenable<Rect?> follow,
  required ValueListenable<LinuxNameRules?> rules,
  required Future<String?> Function(String name) rename,
}) async =>
    await showLinuxBubble<bool>(
      context,
      anchor: anchor,
      follow: follow,
      width: LinuxSizes.renameBubble,
      label: 'Rename',
      builder: (_, close) =>
          LinuxRenameForm(rules: rules, rename: rename, close: close),
    ) ??
    false;

class LinuxRenameForm extends StatefulWidget {
  const LinuxRenameForm({
    super.key,
    required this.rules,
    required this.rename,
    required this.close,
  });

  /// They change when the folder is listed again. Null once the item is gone.
  final ValueListenable<LinuxNameRules?> rules;
  final Future<String?> Function(String name) rename;
  final ValueChanged<bool?> close;

  @override
  State<LinuxRenameForm> createState() => _LinuxRenameFormState();
}

class _LinuxRenameFormState extends State<LinuxRenameForm> {
  late LinuxNameRules _rules = widget.rules.value!;
  late final TextEditingController _text;
  final _focus = FocusNode(debugLabel: 'new name');

  /// Why the last try failed, until the name is another one.
  String? _failed;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final file = _rules.file;
    final dot = file.isDir ? -1 : file.name.lastIndexOf('.');
    _text = TextEditingController.fromValue(
      TextEditingValue(
        text: file.name,
        selection: TextSelection(
          baseOffset: 0,
          extentOffset: dot > 0 ? dot : file.name.length,
        ),
      ),
    );
    widget.rules.addListener(_rulesChanged);
  }

  @override
  void dispose() {
    widget.rules.removeListener(_rulesChanged);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _rulesChanged() {
    if (widget.rules.value case final now?) setState(() => _rules = now);
  }

  /// Blanks around it are a slip, unless it had them before.
  String get _name =>
      _text.text == _rules.file.name ? _rules.file.name : _text.text.trim();
  bool get _ready =>
      !_busy &&
      _name != _rules.file.name &&
      _name.isNotEmpty &&
      _rules.problemWith(_name) == null;

  Future<void> _submit() async {
    if (_busy) return;
    if (_name == _rules.file.name) return widget.close(null);
    if (!_ready) return _focus.requestFocus();
    setState(() {
      _busy = true;
      _failed = null;
    });
    final why = await widget.rename(_name);
    if (!mounted) return;
    if (why == null) return widget.close(true);
    setState(() {
      _busy = false;
      _failed = why;
    });
    _focus.requestFocus();
  }

  /// The Enter that ends it is used up here: the files must not hear of it and
  /// open something.
  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final enter =
        e.logicalKey == LogicalKeyboardKey.enter ||
        e.logicalKey == LogicalKeyboardKey.numpadEnter;
    // While an input method is composing, it belongs to that.
    if (!enter || _text.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    if (e is KeyDownEvent) _submit();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final problem = _failed ?? _rules.problemWith(_name);
    final note = problem ?? _rules.warningFor(_name);
    final corners = BorderRadius.circular(LinuxSizes.radius);
    OutlineInputBorder edge(Color color) => OutlineInputBorder(
      borderRadius: corners,
      borderSide: BorderSide(color: color, width: LinuxSizes.frame),
    );
    const gap = SizedBox(height: LinuxSizes.cardRadius);
    final line = MediaQuery.textScalerOf(context).scale(LinuxSizes.nameLine);
    return Padding(
      padding: const EdgeInsets.all(LinuxSizes.bubbleInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _rules.file.isDir ? 'Rename folder' : 'Rename file',
            textAlign: TextAlign.center,
            style: s.bigTitle,
          ),
          gap,
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _key,
            child: Semantics(
              label: 'New name',
              child: TextField(
                controller: _text,
                focusNode: _focus,
                autofocus: true,
                selectAllOnFocus: false,
                readOnly: _busy,
                style: s.body.copyWith(
                  height: LinuxSizes.nameLine / LinuxStyle.textSize,
                ),
                cursorColor: s.color.text,
                textAlignVertical: TextAlignVertical.center,
                textInputAction: TextInputAction.done,
                onEditingComplete: _submit,
                onChanged: (_) => setState(() => _failed = null),
                inputFormatters: [
                  FilteringTextInputFormatter.singleLineFormatter,
                ],
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: s.color.field,
                  hoverColor: Colors.transparent,
                  // What makes it as high as every field.
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: LinuxSizes.radius,
                    vertical: max(0, (s.size.field - line) / 2),
                  ),
                  enabledBorder: edge(s.color.field),
                  focusedBorder: edge(
                    problem == null ? s.color.frame : s.color.warningFrame,
                  ),
                ),
              ),
            ),
          ),
          if (note != null) ...[
            const SizedBox(height: LinuxSizes.sidebarInset),
            Semantics(
              liveRegion: true,
              child: Text(
                note,
                style: problem == null
                    ? s.second
                    : s.body.copyWith(color: s.color.warning),
              ),
            ),
          ],
          gap,
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (_busy) ...[
                SizedBox.square(
                  dimension: LinuxSizes.sidebarIcon,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: s.color.second,
                    semanticsLabel: 'Renaming',
                  ),
                ),
                const SizedBox(width: LinuxSizes.cardRadius),
              ],
              LinuxTextButton(
                label: 'Rename',
                action: LinuxAction.main,
                height: s.size.button,
                onPressed: _ready ? _submit : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

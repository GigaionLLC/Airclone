import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../layout_kit/facts.dart' show groupDigits;
import 'linux_button.dart';
import 'linux_dialog.dart';
import 'linux_style.dart';

/// Whether [name] is what [pattern] says: * is any text, ? is one sign, and
/// capitals do not matter. An empty pattern is nothing.
bool linuxMatches(String name, String pattern) {
  final wanted = pattern.trim();
  return wanted.isNotEmpty &&
      _fits(name.toLowerCase().runes.toList(), _signs(wanted));
}

List<int> _signs(String pattern) => pattern.toLowerCase().runes.toList();

const _any = 0x2A, _one = 0x3F;

/// Sign by sign, going back only to the last *. A pattern with many of them
/// takes no longer for it, which a regular expression can.
bool _fits(List<int> name, List<int> pattern) {
  var (at, n) = (0, 0);
  var (star, from) = (-1, 0);
  while (n < name.length) {
    if (at < pattern.length && pattern[at] == _any) {
      star = at++;
      from = n;
    } else if (at < pattern.length &&
        (pattern[at] == _one || pattern[at] == name[n])) {
      at++;
      n++;
    } else if (star >= 0) {
      at = star + 1;
      n = ++from;
    } else {
      return false;
    }
  }
  while (at < pattern.length && pattern[at] == _any) {
    at++;
  }
  return at == pattern.length;
}

/// What is on the screen in [s] and matches [pattern]: names in a flat view,
/// paths where folders open in place. [of] is how much there is.
({Set<String> found, int of}) _matching(BrowserState s, String pattern) {
  final all = s.viewMode.byPath
      ? [
          for (final r in s.treeRows)
            if (r.isEntry) (r.file.name, r.path),
        ]
      : [for (final f in s.visibleEntries) (f.name, f.name)];
  return (
    found: {
      for (final (name, key) in all)
        if (linuxMatches(name, pattern)) key,
    },
    of: all.length,
  );
}

/// Selects everything on the screen that matches [pattern] and nothing else, in
/// whichever view it is, and says how many that is.
int linuxSelectMatching(
  BrowserController pane,
  BrowserState s,
  String pattern,
) {
  final found = _matching(s, pattern).found;
  if (s.viewMode.byPath) {
    pane.clearSelection();
    found.forEach(pane.toggleTreeSelect);
  } else {
    pane.setSelection(found);
  }
  return found.length;
}

/// Select items matching. For `linuxSpec`.
Future<void> showLinuxPattern(CommandScope s) => showLinuxDialog<void>(
  s,
  label: 'Select items matching',
  builder: (_) => _Pattern(s),
);

class _Pattern extends ConsumerStatefulWidget {
  const _Pattern(this.scope);
  final CommandScope scope;

  @override
  ConsumerState<_Pattern> createState() => _PatternState();
}

class _PatternState extends ConsumerState<_Pattern> {
  final _text = TextEditingController();
  final _field = FocusNode(debugLabel: 'pattern');

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    _field.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _field.dispose();
    super.dispose();
  }

  BrowserState get _state => ref.read(paneProvider(widget.scope.pane));

  void _done() {
    // As it is now: the folder may have been listed again.
    if (_matching(_state, _text.text).found.isEmpty) {
      return _field.requestFocus();
    }
    linuxSelectMatching(widget.scope.controller, _state, _text.text);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    ref.watch(paneProvider(widget.scope.pane));
    final (:found, :of) = _matching(_state, _text.text);
    final typed = _text.text.trim().isNotEmpty;
    final corners = BorderRadius.circular(LinuxSizes.radius);
    OutlineInputBorder line(Color color, double width) => OutlineInputBorder(
      borderRadius: corners,
      borderSide: BorderSide(color: color, width: width),
    );
    return LinuxDialogCard(
      width: LinuxSizes.pattern,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinuxDialogStrip(
              start: [
                LinuxTextButton(
                  label: 'Cancel',
                  height: s.size.button,
                  padding: LinuxSizes.cardPadding,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
              title: Semantics(
                header: true,
                child: Text(
                  'Select items matching',
                  textAlign: TextAlign.center,
                  style: s.title,
                ),
              ),
              end: [
                LinuxTextButton(
                  label: 'Select',
                  action: LinuxAction.main,
                  height: s.size.button,
                  padding: LinuxSizes.cardPadding,
                  onPressed: found.isEmpty ? null : _done,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                LinuxSizes.menuText,
                LinuxSizes.dialogInset,
                LinuxSizes.menuText,
                LinuxSizes.menuText,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ExcludeSemantics(child: Text('Pattern', style: s.title)),
                  const SizedBox(height: LinuxSizes.stripInset),
                  Semantics(
                    label: 'Pattern',
                    child: TextField(
                      controller: _text,
                      focusNode: _field,
                      autofocus: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: s.body,
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: s.color.field,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: LinuxSizes.radius,
                          vertical: LinuxSizes.radius,
                        ),
                        constraints: BoxConstraints(minHeight: s.size.field),
                        enabledBorder: line(
                          s.lines ? s.color.text : Colors.transparent,
                          1,
                        ),
                        focusedBorder: line(s.color.frame, LinuxSizes.frame),
                      ),
                      onSubmitted: (_) => _done(),
                    ),
                  ),
                  const SizedBox(height: LinuxSizes.stripInset),
                  Semantics(
                    liveRegion: typed,
                    child: Text(
                      !typed
                          ? 'Examples: *.png, file??.txt, pict*.???'
                          : found.isEmpty
                          ? 'Nothing here matches'
                          : '${groupDigits(found.length)} of '
                                '${groupDigits(of)} here '
                                '${found.length == 1 ? 'matches' : 'match'}',
                      style: s.second,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

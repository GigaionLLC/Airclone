import 'dart:math';

import '../state/display_name.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../rclone/models/job.dart';
import '../state/browser_controller.dart';
import '../state/console/console_autocomplete.dart';
import '../state/console/console_command.dart';
import '../state/console/console_controller.dart';
import '../state/console/console_folder.dart';
import '../state/console/console_redaction.dart';
import '../state/console/rclone_commands.dart';
import '../state/engine_controller.dart';
import '../state/jobs_controller.dart';
import '../state/name_conflict.dart' show remoteEnd;
import '../state/pane_layout.dart';
import '../state/remotes_provider.dart';
import '../state/server_links.dart';
import 'commands/console_commands.dart';
import 'console_folder_name.dart';
import 'theme/tokens.dart';

/// The rclone command console — a pane that runs an arbitrary rclone command and
/// shows its output, instead of a folder view. Keyed by [consoleId] so it keeps
/// its own scrollback across tab switches.
///
/// Phase 2: token-aware autocomplete (subcommands / flags / remotes) with
/// rclone.org doc links, a redacted exact-command preview, and secret redaction
/// applied to output. Streaming + Stop (Phase 3) and the mobile RC-method
/// console (Phase 4) come later.
///
/// With [pane] it is the console below the files of that pane, and knows the
/// folder that is open there: see `console_folder.dart` for what that means for a
/// command.
class ConsolePane extends ConsumerStatefulWidget {
  const ConsolePane({
    super.key,
    required this.consoleId,
    this.pane,
    this.onClose,
    this.onOwnTab,
    this.closeTip = 'Close the console',
  });
  final String consoleId;
  final int? pane;

  /// Buttons in the title, for a console that is not a tab.
  final VoidCallback? onClose;
  final VoidCallback? onOwnTab;
  final String closeTip;

  @override
  ConsumerState<ConsolePane> createState() => _ConsolePaneState();
}

class _ConsolePaneState extends ConsumerState<ConsolePane> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  final _popScroll = ScrollController(); // the suggestion popover's own scroll
  final _previewScroll = ScrollController();
  int _lastLogLen = 0;
  int _sel = 0; // selected suggestion index

  /// Fixed row height of a suggestion, so keyboard nav can scroll the popover to
  /// keep the highlighted row in view.
  static const double _suggestionExtent = 30;
  bool _popClosed = false; // Escape hides the popover until the next edit

  /// Whether there was room to show the suggestions. Keys never act on a list
  /// that nobody sees.
  bool _popFits = true;

  /// Command-history cursor: null = editing the live buffer (not recalling);
  /// otherwise an index into the controller's history (oldest → newest).
  int? _histIdx;

  /// The partial line stashed when recall started, restored on ↓ past the newest.
  String _histStash = '';

  String get _id => widget.consoleId;
  bool get _isPanel => widget.pane != null;

  @override
  void initState() {
    super.initState();
    // What was typed is kept while another tab is in front.
    _input.text = ref.read(consoleControllerProvider(_id)).draft;
    _input.addListener(_keepDraft);
    _takeKeyboard(ref.read(consoleFocusProvider));
    // The popover's visibility gates on _inputFocus.hasFocus (in _suggestions),
    // so rebuild when focus changes — hide the suggestions on blur, restore them
    // on refocus — instead of leaving a stale popover until the next keystroke.
    _inputFocus.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  void _keepDraft() {
    final p = consoleControllerProvider(_id);
    if (ref.read(p).draft != _input.text) {
      ref.read(p.notifier).setDraft(_input.text);
    }
  }

  void _takeKeyboard(String? id) {
    if (id != _id) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(consoleFocusProvider.notifier).state = null;
      _inputFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _inputFocus.removeListener(_onFocusChange);
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    _popScroll.dispose();
    _previewScroll.dispose();
    super.dispose();
  }

  List<String> get _remoteNames => savedOnly(
    ref.read(remotesProvider).valueOrNull,
  ).map((r) => r.name).toList();

  /// What is typed. Read as it is: see [tidyLine] for why it is never trimmed.
  ConsoleCommand get _typed => ConsoleCommand.parse(_input.text);

  List<Suggestion> _suggestions() {
    // No popover on an empty prompt: it would just be the full command menu, and
    // it must stay clear so ↑/↓ recall command history (terminal-style) there.
    if (_popClosed || !_inputFocus.hasFocus || _typed.isEmpty) {
      return const [];
    }
    final pane = widget.pane;
    final files = pane == null ? null : ref.read(paneProvider(pane));
    return suggestFor(
      _input.text,
      remotes: _remoteNames,
      folder: files == null ? null : ConsoleFolder.of(files),
      // Only what is listed already.
      entries: files == null || files.openLoading
          ? const []
          : files
                .shownIn(files.openFolder, files.openEntries)
                .map((e) => e.name),
    );
  }

  /// What the typed line means now, beside the folder that is open now.
  ConsoleResolution _resolve(ConsoleCommand typed) => resolveConsole(
    typed,
    folder: widget.pane == null
        ? null
        : ConsoleFolder.of(ref.read(paneProvider(widget.pane!))),
    remotes: _remoteNames,
  );

  /// Writes the open folder into the line, for the user to look at. Nothing
  /// runs.
  void _insert(ConsoleCommand offer) {
    _recall(offer.line);
    _inputFocus.requestFocus();
  }

  /// What Tab writes into the line in place of a suggestion: the offer to insert
  /// the open folder, unless the highlighted suggestion would add something else.
  ConsoleCommand? _tabInserts(
    ConsoleCommand typed,
    ConsoleCommand? offer,
    List<Suggestion> shown,
  ) {
    if (offer == null || shown.isEmpty) return offer;
    if (_sel != 0) return null;
    final then = ConsoleCommand.parse(
      applySuggestion(_input.text, shown.first.value),
    ).tokens;
    return listEquals(then, typed.tokens) || listEquals(then, offer.tokens)
        ? offer
        : null;
  }

  void _apply(Suggestion s) {
    _input.text = applySuggestion(_input.text, s.value);
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
    setState(() {
      _sel = 0;
      _popClosed = false;
      _histIdx = null;
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final sug = _popFits ? _suggestions() : const <Suggestion>[];
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      if (sug.isNotEmpty) {
        setState(() => _popClosed = true);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (k == LogicalKeyboardKey.tab &&
        !HardwareKeyboard.instance.isShiftPressed) {
      final typed = _typed;
      if (_tabInserts(typed, _resolve(typed).offer, sug) case final offer?) {
        _insert(offer);
        return KeyEventResult.handled;
      }
    }
    // Popover open → arrows drive the suggestion list; Tab accepts.
    if (sug.isNotEmpty) {
      if (k == LogicalKeyboardKey.arrowDown) {
        setState(() => _sel = (_sel + 1) % sug.length);
        _revealSelected();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowUp) {
        setState(() => _sel = (_sel - 1 + sug.length) % sug.length);
        _revealSelected();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.tab) {
        _apply(sug[_sel.clamp(0, sug.length - 1)]);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    // Popover closed → arrows walk the command history (terminal-style).
    if (k == LogicalKeyboardKey.arrowUp) return _historyPrev();
    if (k == LogicalKeyboardKey.arrowDown) return _historyNext();
    return KeyEventResult.ignored;
  }

  /// Recall the previous (older) command into the input.
  KeyEventResult _historyPrev() {
    final hist = ref.read(consoleControllerProvider(_id)).history;
    if (hist.isEmpty) return KeyEventResult.ignored;
    if (_histIdx == null) {
      _histStash = _input.text; // remember the in-progress line
      _histIdx = hist.length - 1;
    } else if (_histIdx! > 0) {
      _histIdx = _histIdx! - 1;
    } else {
      return KeyEventResult.handled; // already at the oldest
    }
    _recall(hist[_histIdx!]);
    return KeyEventResult.handled;
  }

  /// Move toward newer commands; stepping past the newest restores the stash.
  KeyEventResult _historyNext() {
    if (_histIdx == null) return KeyEventResult.ignored; // not recalling
    final hist = ref.read(consoleControllerProvider(_id)).history;
    if (_histIdx! < hist.length - 1) {
      _histIdx = _histIdx! + 1;
      _recall(hist[_histIdx!]);
    } else {
      _histIdx = null;
      _recall(_histStash);
      _histStash = '';
    }
    return KeyEventResult.handled;
  }

  /// Drop [text] into the input (cursor at end) without opening the popover.
  void _recall(String text) {
    _input.text = text;
    _input.selection = TextSelection.collapsed(offset: text.length);
    setState(() => _popClosed = true);
  }

  /// Keep the highlighted suggestion in view while arrowing through a long list.
  void _revealSelected() {
    if (!_popScroll.hasClients) return;
    final pos = _popScroll.position;
    final top = _sel * _suggestionExtent;
    final bottom = top + _suggestionExtent;
    double? to;
    if (top < pos.pixels) {
      to = top; // above the viewport → bring it to the top edge
    } else if (bottom > pos.pixels + pos.viewportDimension) {
      to =
          bottom - pos.viewportDimension; // below → bring it to the bottom edge
    }
    if (to != null) _popScroll.jumpTo(to.clamp(0.0, pos.maxScrollExtent));
  }

  Future<void> _submit() async {
    final ctrl = ref.read(consoleControllerProvider(_id).notifier);
    if (ref.read(consoleControllerProvider(_id)).running) return;
    final line = _input.text;
    final typed = ConsoleCommand.parse(line);
    if (typed.isEmpty) return;
    // The folder of this moment. From here on the command is what it is,
    // wherever the files go: the user confirms the one that runs.
    final resolved = _resolve(typed);
    _inputFocus.requestFocus();
    if (resolved.refusal case final why?) {
      // The line stays, to be completed.
      ctrl.refuse(why);
      setState(() => _popClosed = true);
      return;
    }
    final cmd = resolved.command;
    if (cmd.tier == CommandTier.destructive) {
      final ok = await _confirmDestructive(cmd);
      if (ok != true || !mounted) return;
    }
    ctrl.setDraft(line);
    // Takes the draft before anything else, so the line can go right after.
    final started = ctrl.run(command: cmd);
    _input.clear();
    setState(() {
      _popClosed = false;
      _histIdx = null;
      _histStash = '';
    });
    await started;
  }

  Future<void> _openDoc(String? url) async {
    if (url == null) return;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  /// Whether [cmd] names a remote with an SFTP server behind it. Then it follows
  /// the links there, as the rclone command does everywhere.
  Future<bool> _followsLinks(ConsoleCommand cmd) async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return false;
    for (final arg in cmd.args) {
      if (arg.startsWith('-') || remoteEnd(arg) == 0) continue;
      try {
        if (await ServerLinks(client).without(arg) != arg) return true;
      } catch (_) {
        // The command will say what is wrong with it.
      }
    }
    return false;
  }

  Future<bool?> _confirmDestructive(ConsoleCommand cmd) async {
    final followsLinks = await _followsLinks(cmd);
    if (!mounted) return false;
    final c = AircloneTheme.of(context);
    return showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        // The command is shown whole, however long it is.
        scrollable: true,
        backgroundColor: c.surfaceRaised,
        title: const Text('Run a destructive command?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This can delete or overwrite data and cannot be undone. Consider '
              'adding --dry-run first.',
              style: TextStyle(color: c.textMuted, fontSize: 13),
            ),
            if (followsLinks) ...[
              const SizedBox(height: Space.x2),
              Text(
                'On this SFTP server, rclone treats a link to a folder as that '
                'folder: its files can be deleted too.',
                style: TextStyle(color: c.error, fontSize: 13),
              ),
            ],
            const SizedBox(height: Space.x3),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Space.x3),
              decoration: BoxDecoration(
                color: c.surfaceSunken,
                borderRadius: BorderRadius.circular(Radii.sm),
              ),
              child: Text(
                redactedPreview(cmd),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Run anyway'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final st = ref.watch(consoleControllerProvider(_id));
    ref.listen(consoleFocusProvider, (_, id) => _takeKeyboard(id));
    final folder = widget.pane == null
        ? null
        : ref.watch(paneProvider(widget.pane!).select(ConsoleFolder.of));

    if (st.log.length != _lastLogLen) {
      _lastLogLen = st.log.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }

    final live = _resolve(_typed);
    final suggestions = _suggestions();

    // Stable keys are load-bearing here, not cosmetic. The popover + preview are
    // CONDITIONAL siblings rendered directly above the input row, and every child
    // is a Container — so without keys, when the popover appears/disappears the
    // children list length changes and Flutter re-matches by position+type,
    // repurposing the input row's element (with its TextField) as the popover.
    // That tears down the field, drops its focus, which empties the suggestion
    // list (it gates on hasFocus), which removes the popover — a focus thrash
    // that reads as "I typed and suddenly couldn't type anymore". Keys pin each
    // child's identity so the input keeps its element + focus across the change.
    //
    // A click on any of it is no click outside the field, which would hand the
    // keyboard to the files.
    return TextFieldTapRegion(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onTap: _inputFocus.requestFocus,
        child: ColoredBox(
          color: c.surfaceSunken,
          child: LayoutBuilder(
            builder: (context, box) =>
                _parts(context, c, st, folder, live, suggestions, box),
          ),
        ),
      ),
    );
  }

  Widget _parts(
    BuildContext context,
    AircloneColors c,
    ConsoleState st,
    ConsoleFolder? folder,
    ConsoleResolution live,
    List<Suggestion> suggestions,
    BoxConstraints box,
  ) {
    // As a panel it can be low. The title with its folder and the input are
    // always there; in a window that has no room even for them, the input is.
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final height = max(box.maxHeight, leastConsoleRows(scale));
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.bottomCenter,
        minHeight: height,
        maxHeight: height,
        child: Column(
          children: [
            KeyedSubtree(
              key: const ValueKey('console-header'),
              child: _header(c, folder),
            ),
            Expanded(
              key: const ValueKey('console-middle'),
              child: LayoutBuilder(
                builder: (context, box) =>
                    _middle(c, st, live, suggestions, box.maxHeight, scale),
              ),
            ),
            KeyedSubtree(
              key: const ValueKey('console-input'),
              child: _inputRow(c, st),
            ),
          ],
        ),
      ),
    );
  }

  /// What is between the title and the input, in [room]. The preview has the
  /// height it needs, because it says what would run; the output has the rest,
  /// and the suggestions lie over that.
  Widget _middle(
    AircloneColors c,
    ConsoleState st,
    ConsoleResolution live,
    List<Suggestion> suggestions,
    double room,
    double scale,
  ) {
    return Column(
      children: [
        Expanded(
          key: const ValueKey('console-above'),
          child: LayoutBuilder(
            builder: (context, box) {
              final left = box.maxHeight;
              _popFits = left >= _suggestionExtent + 2;
              return Stack(
                children: [
                  Column(
                    children: [
                      if (!_isPanel ||
                          st.log.isEmpty && left >= 60 + 80 * scale)
                        _engineBanner(c),
                      Expanded(
                        key: const ValueKey('console-output'),
                        // No hint half under the suggestions.
                        child: st.log.isEmpty && suggestions.isNotEmpty
                            ? const SizedBox.expand()
                            : _output(c, st),
                      ),
                      if (!_isPanel || left >= 30 + 30 * scale)
                        _progressRow(c, st),
                    ],
                  ),
                  if (suggestions.isNotEmpty && _popFits)
                    Positioned(
                      key: const ValueKey('console-popover'),
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _popover(c, suggestions, min(240, left)),
                    ),
                ],
              );
            },
          ),
        ),
        if (!live.command.isEmpty)
          ConstrainedBox(
            key: const ValueKey('console-preview'),
            constraints: BoxConstraints(maxHeight: room),
            child: _previewBar(c, live, suggestions),
          ),
      ],
    );
  }

  /// Honest degradation strip on the in-process/FFI engine: it runs the curated
  /// RC-method console, so text-output commands (cat/tree/raw streams) aren't
  /// available. Absent on the desktop/Android binary engine (full CLI).
  Widget _engineBanner(AircloneColors c) {
    final client = ref.watch(engineControllerProvider).client;
    if (!consoleIsPartial(client)) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: c.info.withValues(alpha: 0.10),
      padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 5),
      child: Row(
        children: [
          Icon(Icons.memory, size: 13, color: c.info),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Text(
              'This version of Airclone runs only a part of the commands. cat '
              'and tree are among those that do not work here.',
              style: TextStyle(color: c.textMuted, fontSize: 11, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }

  /// Live progress for a Path-B async command (in-process engine), driven by the
  /// same job the Jobs panel shows. Absent for streaming / instant / idle.
  Widget _progressRow(AircloneColors c, ConsoleState st) {
    final id = st.activeJobId;
    if (id == null) return const SizedBox.shrink();
    final jobs = ref.watch(jobsControllerProvider);
    Job? job;
    for (final j in jobs) {
      if (j.id == id) {
        job = j;
        break;
      }
    }
    if (job == null || !job.isRunning) return const SizedBox.shrink();
    final j = job;
    final pct = j.total > 0 ? j.progress : null;
    final detail = j.total > 0
        ? '${(j.progress * 100).toStringAsFixed(0)}%  ·  ETA ${j.etaLabel}'
        : 'working…';
    return Container(
      width: double.infinity,
      color: c.surface,
      padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            displayText(detail),
            style: TextStyle(color: c.textMuted, fontSize: 11),
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.sm),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 3,
              backgroundColor: c.surfaceSunken,
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(AircloneColors c, ConsoleFolder? folder) => Container(
    constraints: const BoxConstraints(minHeight: 30),
    color: c.surface,
    padding: const EdgeInsets.symmetric(horizontal: Space.x3),
    child: Row(
      children: [
        Icon(Icons.terminal, size: 15, color: c.textMuted),
        const SizedBox(width: Space.x2),
        Text(
          'CONSOLE',
          style: TextStyle(
            color: c.textFaint,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        if (_isPanel) ...[
          const SizedBox(width: Space.x2),
          Expanded(
            child: ConsoleFolderName(
              folder,
              style: TextStyle(color: c.textMuted, fontSize: 12),
            ),
          ),
        ] else
          const Spacer(),
        InkWell(
          onTap: () =>
              ref.read(consoleControllerProvider(_id).notifier).clear(),
          borderRadius: BorderRadius.circular(Radii.sm),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Text(
              'Clear',
              style: TextStyle(color: c.textMuted, fontSize: 11.5),
            ),
          ),
        ),
        if (widget.onOwnTab case final open?)
          _titleButton(c, Icons.open_in_new, 'Move to a tab of its own', open),
        if (widget.onClose case final close?)
          _titleButton(c, Icons.close, widget.closeTip, close),
      ],
    ),
  );

  Widget _titleButton(
    AircloneColors c,
    IconData icon,
    String tip,
    VoidCallback onPressed,
  ) => IconButton(
    onPressed: onPressed,
    icon: Icon(icon, size: 15),
    color: c.textMuted,
    tooltip: tip,
    padding: EdgeInsets.zero,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 30, minHeight: 28),
    style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
  );

  Widget _output(AircloneColors c, ConsoleState st) {
    if (st.log.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: Space.x3),
          child: Text(
            _isPanel
                ? 'Type a command and press Enter. ls, lsd and size use the open '
                      'folder when you type no other.\n'
                      '↑ / ↓ earlier commands · Tab takes a suggestion'
                : 'Type an rclone command below and press Enter.\n'
                      'e.g.  lsjson gdrive:   ·   size s3:backup   ·   about gdrive:\n'
                      '↑ / ↓ recall previous commands · Tab accepts a suggestion',
            textAlign: TextAlign.center,
            style: TextStyle(color: c.textFaint, fontSize: 12.5, height: 1.6),
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x3,
        vertical: Space.x2,
      ),
      itemCount: st.log.length,
      itemBuilder: (_, i) {
        final line = st.log[i];
        final color = switch (line.kind) {
          ConsoleLineKind.input => c.primary,
          ConsoleLineKind.error => c.error,
          ConsoleLineKind.system => c.textFaint,
          ConsoleLineKind.output => c.text,
        };
        return SelectableText(
          line.text.isEmpty ? ' ' : line.text,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 12.5,
            height: 1.4,
            color: color,
            fontWeight: line.kind == ConsoleLineKind.input
                ? FontWeight.w600
                : FontWeight.w400,
          ),
        );
      },
    );
  }

  Widget _popover(AircloneColors c, List<Suggestion> sug, double height) {
    final sel = _sel.clamp(0, sug.length - 1);
    return Container(
      constraints: BoxConstraints(maxHeight: height),
      margin: const EdgeInsets.fromLTRB(Space.x3, 0, Space.x3, 0),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: BorderRadius.circular(Radii.sm),
        border: Border.all(color: c.border),
      ),
      child: Scrollbar(
        controller: _popScroll,
        child: ListView.builder(
          controller: _popScroll,
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          itemExtent: _suggestionExtent,
          itemCount: sug.length,
          itemBuilder: (_, i) {
            final s = sug[i];
            final on = i == sel;
            final vColor = s.destructive ? c.error : c.text;
            return InkWell(
              onTap: () => _apply(s),
              child: Container(
                color: on ? c.primary.withValues(alpha: 0.10) : null,
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.x3,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Icon(
                      switch (s.kind) {
                        SuggestionKind.command => Icons.chevron_right,
                        SuggestionKind.flag => Icons.flag_outlined,
                        SuggestionKind.remote => Icons.cloud_outlined,
                        SuggestionKind.folder => Icons.folder_open_outlined,
                      },
                      size: 13,
                      color: c.textFaint,
                    ),
                    const SizedBox(width: Space.x2),
                    Flexible(
                      flex: 3,
                      child: Text(
                        s.value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12.5,
                          color: vColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.x3),
                    Expanded(
                      child: Text(
                        s.help,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.textFaint, fontSize: 11.5),
                      ),
                    ),
                    if (s.docUrl != null)
                      InkWell(
                        onTap: () => _openDoc(s.docUrl),
                        borderRadius: BorderRadius.circular(Radii.sm),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          child: Text(
                            'docs ↗',
                            style: TextStyle(color: c.primary, fontSize: 11),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _previewBar(
    AircloneColors c,
    ConsoleResolution live,
    List<Suggestion> suggestions,
  ) {
    final cmd = live.command;
    final (label, badge) = switch (cmd.tier) {
      _ when live.refusal != null => ('needs a path', c.error),
      CommandTier.safe => ('runs', c.textMuted),
      CommandTier.destructive => ('destructive', c.error),
      CommandTier.blocked => ('blocked', c.error),
    };
    return Container(
      width: double.infinity,
      color: c.surface,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x3,
        vertical: Space.x2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: badge.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(Radii.sm),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: badge,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: Space.x2),
          Expanded(
            // Whole, however long: what is read here is what runs. Where the
            // window has no room for that, its end is in sight, which is where
            // the command goes to, and a scroll bar says that there is more.
            child: Scrollbar(
              controller: _previewScroll,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _previewScroll,
                reverse: true,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: live.refusal == null
                      ? Text(
                          redactedPreview(cmd),
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: c.textMuted,
                          ),
                        )
                      : _refused(
                          c,
                          live.refusal!,
                          live.offer,
                          byTab:
                              _tabInserts(_typed, live.offer, suggestions) !=
                              null,
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Why the line does not run yet, and the same line with the open folder in it.
  /// [byTab]: the key does that now, and does not take a suggestion.
  Widget _refused(
    AircloneColors c,
    String why,
    ConsoleCommand? offer, {
    required bool byTab,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        displayText(why),
        style: TextStyle(fontSize: 12, color: c.textMuted),
      ),
      if (offer != null) ...[
        const SizedBox(height: Space.x1),
        InkWell(
          onTap: () => _insert(offer),
          borderRadius: BorderRadius.circular(Radii.sm),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: byTab
                      ? 'Insert the open folder (Tab):  '
                      : 'Insert the open folder:  ',
                  style: TextStyle(
                    color: c.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: redactedPreview(offer),
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ],
            ),
            style: TextStyle(fontSize: 12, color: c.text),
          ),
        ),
      ],
    ],
  );

  Widget _inputRow(AircloneColors c, ConsoleState st) => Container(
    color: c.surface,
    padding: const EdgeInsets.fromLTRB(Space.x3, Space.x2, Space.x2, Space.x3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          '›',
          style: TextStyle(
            color: c.primary,
            fontFamily: 'monospace',
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Focus(
            onKeyEvent: _onKey,
            child: TextField(
              controller: _input,
              focusNode: _inputFocus,
              autofocus: !_isPanel,
              // Not disabled: that would give the keyboard away.
              readOnly: st.running,
              // A real edit exits history recall + re-arms the popover, and
              // re-selects the top match (scrolled back into view).
              onChanged: (_) {
                setState(() {
                  _popClosed = false;
                  _histIdx = null;
                  _sel = 0;
                });
                if (_popScroll.hasClients) _popScroll.jumpTo(0);
              },
              onSubmitted: (_) => _submit(),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: st.running ? 'running…' : 'rclone command…',
                hintStyle: TextStyle(color: c.textFaint, fontSize: 13),
              ),
              inputFormatters: [
                FilteringTextInputFormatter.deny(RegExp('[\n\r]')),
              ],
            ),
          ),
        ),
        const SizedBox(width: Space.x2),
        if (st.running) ...[
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: Space.x2),
          OutlinedButton(
            onPressed: () =>
                ref.read(consoleControllerProvider(_id).notifier).stop(),
            style: OutlinedButton.styleFrom(
              foregroundColor: c.error,
              side: BorderSide(color: c.error.withValues(alpha: 0.5)),
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: Space.x3),
            ),
            child: const Text('Stop'),
          ),
        ] else
          FilledButton(
            onPressed: _submit,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: Space.x3),
            ),
            child: const Text('Run'),
          ),
      ],
    ),
  );
}

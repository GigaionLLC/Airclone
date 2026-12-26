/// "Choose how Airclone looks": one card for each look. Shown once by
/// [LookIntroGate], and any time from Settings > Appearance.
///
/// The app behind it wears what is chosen at once (`lookPreviewProvider`).
/// Closing the page any other way than with "Use this look", Back included,
/// puts everything back as it was.
library;

import '../state/display_name.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/app_layout.dart';
import '../state/desktop_window.dart';
import '../state/device_form.dart';
import '../state/host_platform.dart';
import '../state/look_intro.dart';
import '../state/look_preview.dart';
import '../state/skin.dart';
import 'look_intro_choice.dart';
import 'theme/motion.dart';
import 'theme/tokens.dart';
import 'tv.dart' show TvOwnText, tvOverscan;

/// Why the page is on screen, which decides its words and what is preselected:
/// a look picked before, else the suggested one.
enum LookIntroReason {
  /// A first install.
  newInstall,

  /// Once for someone who already had Airclone.
  update,

  /// They asked for it. What they have is preselected, picked or not.
  settings,
}

/// Opens the page and deals with the answer. Completes when it is closed.
Future<void> showLookIntro(BuildContext context, LookIntroReason reason) async {
  // The widget that asked may be gone by the answer: the shell can change.
  final container = ProviderScope.containerOf(context, listen: false);
  final chosen = await Navigator.of(context, rootNavigator: true).push<Look>(
    PageRouteBuilder<Look>(
      settings: const RouteSettings(name: 'look-intro'),
      opaque: false,
      barrierColor: Colors.black38,
      transitionDuration: motionDuration(
        context,
        const Duration(milliseconds: 180),
      ),
      reverseTransitionDuration: motionDuration(
        context,
        const Duration(milliseconds: 120),
      ),
      pageBuilder: (_, _, _) => LookIntroPage(reason: reason),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
  final preview = container.read(lookPreviewProvider.notifier);
  // Nobody new ends up in a look that is not on offer.
  final look =
      chosen ??
      (reason == LookIntroReason.newInstall
          ? container.read(newUserLookProvider)
          : null);
  look == null ? preview.undo() : unawaited(preview.use(look));
  unawaited(container.read(lookIntroProvider.notifier).answered());
}

/// Around the home screen: shows the page when it is due, as soon as the window
/// can be seen and nothing else is asking something.
class LookIntroGate extends ConsumerStatefulWidget {
  const LookIntroGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<LookIntroGate> createState() => _LookIntroGateState();
}

class _LookIntroGateState extends ConsumerState<LookIntroGate>
    with WidgetsBindingObserver {
  /// The window has been on screen.
  bool _seen = false;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    if (!ref.read(lookIntroProvider)) return;
    if (HostPlatform.isDesktop) {
      unawaited(_waitForWindow());
    } else {
      _seen = true;
    }
  }

  /// Started in the tray there is no window yet. The runners report it as the
  /// app being resumed when it is first opened.
  Future<void> _waitForWindow() async {
    if (await DesktopWindow.startedHidden()) {
      if (mounted) WidgetsBinding.instance.addObserver(this);
      return;
    }
    _windowSeen();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    WidgetsBinding.instance.removeObserver(this);
    _windowSeen();
  }

  void _windowSeen() {
    _seen = true;
    _askSoon();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also again whenever the last dialog over the home screen closes.
    if (ModalRoute.isCurrentOf(context) ?? true) _askSoon();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _askSoon() {
    if (!_seen || !mounted) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _ask())
      ..ensureVisualUpdate();
  }

  Future<void> _ask() async {
    if (_asking || !mounted || !ref.read(lookIntroProvider)) return;
    _asking = true;
    try {
      if (!await ref.read(lookIntroProvider.notifier).stillDue()) return;
      // A dialog may have come up meanwhile; its closing asks again.
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      final isNew = ref.read(lookStartProvider)?.isNew ?? false;
      await showLookIntro(
        context,
        isNew ? LookIntroReason.newInstall : LookIntroReason.update,
      );
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class LookIntroPage extends ConsumerStatefulWidget {
  const LookIntroPage({super.key, required this.reason});
  final LookIntroReason reason;

  @override
  ConsumerState<LookIntroPage> createState() => _LookIntroPageState();
}

class _LookIntroPageState extends ConsumerState<LookIntroPage> {
  /// Only what was touched here. Until then the page follows the app, which may
  /// still be reading its settings when it opens.
  LookRow? _picked;

  /// There is more on the page than fits.
  bool _scrolls = false;

  bool get _isNew => widget.reason == LookIntroReason.newInstall;

  /// What the page opens on.
  LookRow _first(
    DeviceForm form,
    List<LookRow> offered,
    LookRow suggested,
    Look now,
  ) {
    if (widget.reason == LookIntroReason.settings) {
      for (final row in offered) {
        if (row.look == now) return row;
      }
    }
    return pickedLook(
          form,
          savedLayout: ref.watch(savedLayoutsProvider)[form],
          savedSkin: ref.watch(savedSkinProvider),
          now: now,
          rows: offered,
          statusOn: ref.watch(layoutStatusProvider),
        ) ??
        suggested;
  }

  final _cards = <LookRow, GlobalKey>{};
  LookRow? _inView;

  /// The card the page opens on can be below the edge. It can also change once,
  /// when the settings have been read. With a quarter of it in sight the page
  /// stays at the top, or its title would be gone; the line at the button names
  /// the choice.
  void _bringIntoView(LookRow row) {
    if (_picked != null || row == _inView) return;
    _inView = row;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final card = _cards[row]?.currentContext;
      if (!mounted || card == null) return;
      final view = Scrollable.of(card).context.findRenderObject()! as RenderBox;
      final box = card.findRenderObject()! as RenderBox;
      final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
      if (top + box.size.height / 4 <= view.size.height) return;
      Scrollable.ensureVisible(
        card,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  Look? _shown;

  /// The app wears [look] from the next frame on.
  void _wear(Look look, Look now) {
    if (look == _shown || (_shown == null && look == now)) return;
    _shown = look;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Not when it was closed in this very frame: then the app is itself again.
      if (!mounted || _shown != look) return;
      if (ModalRoute.of(context)?.isActive ?? false) {
        ref.read(lookPreviewProvider.notifier).show(look);
      }
    });
  }

  /// Once: a second press while it fades out would close what is behind it.
  void _close([Look? look]) {
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.of(context).pop(look);
    }
  }

  // -- Building -----------------------------------------------------------

  /// The layouts have letters of their own size on a television, and the page
  /// must not move away under somebody who tries one.
  @override
  Widget build(BuildContext context) =>
      TvOwnText(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final c = AircloneTheme.of(context);
    final form = ref.watch(deviceFormProvider);
    final window = MediaQuery.sizeOf(context);
    final now = ref.watch(currentLookProvider);
    final system = ref.watch(lookSystemProvider);
    final rows = ref.watch(lookRowsProvider);
    final statusOn = ref.watch(layoutStatusProvider);
    final offered = ref.watch(offeredLooksProvider);
    final meant = lookMeantFor(system, form, rows: rows, statusOn: statusOn);
    final suggested = suggestLook(system, form, rows: rows, statusOn: statusOn);
    // Unfolding a phone can change what is on offer.
    final selected = offered.contains(_picked)
        ? _picked!
        : _first(form, offered, suggested, now);
    final look = selected.look;
    _wear(look, now);
    _bringIntoView(selected);

    final tv = form == DeviceForm.tv;
    // In a browser window this narrow Airclone is arranged as on a phone.
    final drawnAs = form == DeviceForm.web && window.width < 700
        ? DeviceForm.phone
        : form;
    final fills = tv || window.width < 700 || window.height < 560;
    final title = widget.reason == LookIntroReason.update
        ? 'New: choose how Airclone looks'
        : 'Choose how Airclone looks';

    final size = ButtonStyle(
      visualDensity: VisualDensity.standard,
      minimumSize: const WidgetStatePropertyAll(Size(180, 48)),
      // The same line as around a choice that has the keyboard.
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(
                color: c.text,
                width: 2,
                strokeAlign: BorderSide.strokeAlignOutside,
              )
            : null,
      ),
    );
    Text words(String text) => Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: tv ? 16 : 14),
    );
    final keep = _isNew || look == now
        ? null
        : OutlinedButton(
            style: size,
            onPressed: _close,
            child: words('Keep what I have now'),
          );
    final wide = window.width >= 600;
    // In a low window two buttons would leave no room for the cards, so this one
    // comes after the last card. Beside each other they need less.
    final low =
        window.height / MediaQuery.textScalerOf(context).scale(1) <
        (wide ? 250 : 400);
    // The card may be below the edge here, and the button must not choose
    // something that was never named.
    final named = _scrolls
        ? Text(
            'Selected: ${displayName(selected.name)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: wide ? TextAlign.start : TextAlign.center,
            style: TextStyle(color: c.text, fontSize: 13),
          )
        : null;
    final buttons = [
      FilledButton(
        style: size,
        onPressed: () => _close(look),
        child: words('Use this look'),
      ),
      if (!low) ?keep,
    ];

    final page = Column(
      mainAxisSize: fills ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          fit: fills ? FlexFit.tight : FlexFit.loose,
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (n) {
              final scrolls = n.metrics.maxScrollExtent > 0;
              if (scrolls != _scrolls) {
                setState(() {
                  _scrolls = scrolls;
                  // What is below the cards has just become higher or lower.
                  _inView = null;
                });
              }
              return false;
            },
            // Groups of their own: by position alone, Tab would go to the button
            // before the choices that are scrolled out of sight below it.
            child: FocusTraversalGroup(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  fills ? Space.x4 : Space.x5,
                  fills ? Space.x3 : Space.x5,
                  fills ? Space.x4 : Space.x5,
                  Space.x4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(c, title, tv: tv),
                    const SizedBox(height: Space.x4),
                    LookCardGrid(
                      form: drawnAs,
                      cards: [
                        for (final row in offered)
                          LookLayoutCard(
                            key: _cards.putIfAbsent(row, GlobalKey.new),
                            row: row,
                            form: drawnAs,
                            selected: row == selected,
                            autofocus: row == selected,
                            large: tv,
                            labels: [
                              if (!_isNew && row.look == now)
                                (Icons.check, 'What you use now'),
                              // Not on one that only stands in for the look meant
                              // for this device.
                              if (row == suggested && row == meant)
                                (Icons.thumb_up_outlined, 'Suggested'),
                              if (statusOn(row.layout, form) ==
                                  LayoutStatus.experimental)
                                (Icons.science_outlined, 'Experimental'),
                            ],
                            onTap: () => setState(() => _picked = row),
                          ),
                      ],
                    ),
                    if (low && keep != null) ...[
                      const SizedBox(height: Space.x3),
                      keep,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        Divider(height: 1, thickness: 1, color: c.border),
        Padding(
          padding: EdgeInsets.fromLTRB(
            Space.x4,
            wide || named == null ? Space.x2 : Space.x1,
            Space.x4,
            Space.x2,
          ),
          child: FocusTraversalGroup(
            child: wide
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: Space.x2,
                    children: [
                      if (named != null) Expanded(child: named),
                      for (final button in buttons.reversed)
                        Flexible(flex: 2, child: button),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: Space.x2,
                    children: [?named, ...buttons],
                  ),
          ),
        ),
      ],
    );

    final surface = Material(
      color: c.surface,
      elevation: fills ? 0 : 8,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(fills ? 0 : Radii.lg),
        side: fills ? BorderSide.none : BorderSide(color: c.borderStrong),
      ),
      child: fills
          ? SafeArea(
              child: tv ? Padding(padding: tvOverscan, child: page) : page,
            )
          : page,
    );

    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: title,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
        child: fills
            ? SizedBox.expand(child: surface)
            : SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.x5),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: surface,
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _header(AircloneColors c, String title, {required bool tv}) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(
                  color: c.text,
                  fontSize: tv ? 24 : 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: Space.x1),
            Text(switch (widget.reason) {
              LookIntroReason.newInstall =>
                'You can change this any time in Settings > Appearance.',
              // The app behind the page may look different already.
              LookIntroReason.update =>
                'Nothing changes until you press Use this look. You can also '
                    'choose later in Settings > Appearance.',
              LookIntroReason.settings =>
                'Try any of these. Nothing is saved until you press Use this '
                    'look.',
            }, style: TextStyle(color: c.textMuted, fontSize: tv ? 16 : 13)),
          ],
        ),
      ),
      // A remote has a Back button.
      if (!tv)
        IconButton(
          onPressed: _close,
          icon: const Icon(Icons.close, size: 20),
          color: c.textMuted,
          tooltip: _isNew && ref.watch(newUserLookProvider) != null
              ? 'Close'
              : 'Close without changing anything',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        ),
    ],
  );
}

/// "Choose how Airclone looks": layout, skin and theme on one page. Shown once
/// by [LookIntroGate], and any time from Settings > Appearance.
///
/// The app behind it wears what is chosen at once (`lookPreviewProvider`).
/// Closing the page any other way than with its button, Back included, puts
/// everything back as it was.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/app_layout.dart';
import '../state/desktop_window.dart';
import '../state/device_form.dart';
import '../state/host_platform.dart';
import '../state/look_intro.dart';
import '../state/look_preview.dart';
import 'look_intro_choice.dart';
import 'look_intro_preview.dart';
import 'theme/motion.dart';
import 'theme/tokens.dart';
import 'tv.dart' show tvOverscan;

/// Why the page is on screen, which decides its words and what is preselected.
enum LookIntroReason {
  /// A first install: the suggested look is preselected.
  newInstall,

  /// Once for someone who already had Airclone: what they have is preselected.
  update,

  /// They asked for it.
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
  chosen == null ? preview.undo() : unawaited(preview.use(chosen));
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
  // Only what was touched here. The rest follows the app, which may still be
  // reading its settings when the page opens.
  AppLayout? _layout;
  final _skins = <AppLayout, Skin>{};
  ThemeMode? _theme;

  bool get _isNew => widget.reason == LookIntroReason.newInstall;

  /// A layout that is not finished on this device is here only for someone who
  /// asked to see those.
  List<LookRow> _offered(DeviceForm form) {
    final statusOn = ref.watch(lookStatusProvider);
    final experimental = ref.watch(showExperimentalLayoutsProvider);
    return [
      for (final row in ref.watch(lookRowsProvider))
        if (switch (statusOn(row.layout, form)) {
          LayoutStatus.confirmed => true,
          LayoutStatus.experimental => experimental,
          LayoutStatus.unsupported => false,
        })
          row,
    ];
  }

  LookSuggestion _suggested(DeviceForm form) => suggestLook(
    ref.watch(lookSystemProvider),
    form,
    rows: ref.watch(lookRowsProvider),
    statusOn: ref.watch(lookStatusProvider),
  );

  Skin _skinOf(AppLayout layout, LookSuggestion suggested) =>
      _skins[layout] ??
      (_isNew && layout == suggested.layout
          ? suggested.skin
          : ref.watch(layoutSkinProvider(layout)));

  /// What is selected now.
  Look _look(List<LookRow> offered, LookSuggestion suggested, Look now) {
    final wanted = _layout ?? (_isNew ? suggested.layout : now.layout);
    // Unfolding a phone can change what is on offer.
    final layout = offered.any((r) => r.layout == wanted) ? wanted : now.layout;
    return (
      layout: layout,
      skin: _skinOf(layout, suggested),
      theme: _theme ?? now.theme,
    );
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

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final form = ref.watch(deviceFormProvider);
    final window = MediaQuery.sizeOf(context);
    final now = ref.watch(currentLookProvider);
    final offered = _offered(form);
    final suggested = _suggested(form);
    final look = _look(offered, suggested, now);
    _wear(look, now);

    final tv = form == DeviceForm.tv;
    final fills = tv || window.width < 700 || window.height < 560;
    final title = widget.reason == LookIntroReason.update
        ? 'New: choose how Airclone looks'
        : 'Choose how Airclone looks';

    final page = Column(
      mainAxisSize: fills ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          fit: fills ? FlexFit.tight : FlexFit.loose,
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
                  _layouts(c, form, offered, suggested, look, now, tv: tv),
                  // The skins last, because a layout can have none to
                  // choose from: nothing may move under the pointer when
                  // another layout is picked.
                  if (offered.length > 1) ...[
                    ..._themeChoices(c, look, tv: tv),
                    ..._skinChoices(c, look, offered, tv: tv, reserve: !fills),
                  ] else ...[
                    ..._skinChoices(c, look, offered, tv: tv, first: true),
                    ..._themeChoices(
                      c,
                      look,
                      tv: tv,
                      first: look.layout.skins.length < 2,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        Divider(height: 1, thickness: 1, color: c.border),
        // The cards may all be below the edge here, and the button must not
        // choose something that was never named.
        if (offered.length > 1 &&
            window.height / MediaQuery.textScalerOf(context).scale(1) < 400)
          Padding(
            padding: const EdgeInsets.only(
              left: Space.x4,
              right: Space.x4,
              top: Space.x1,
            ),
            child: Text(
              'Selected: ${look.layout.label}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.text, fontSize: 13),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.x4,
            vertical: Space.x2,
          ),
          child: Align(
            alignment: window.width < 600
                ? Alignment.center
                : Alignment.centerRight,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: 48,
                minWidth: window.width < 600 ? double.infinity : 180,
              ),
              child: FocusTraversalGroup(
                child: FilledButton(
                  style: ButtonStyle(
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
                  ),
                  onPressed: () => _close(look),
                  child: Text(
                    !_isNew && look == now ? 'Keep my look' : 'Use this look',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: tv ? 16 : 14),
                  ),
                ),
              ),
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
                      constraints: const BoxConstraints(maxWidth: 760),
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
            Text(
              widget.reason == LookIntroReason.settings
                  ? 'Try any of these. Nothing is saved until you press the button.'
                  : 'You can change this any time in Settings > Appearance.',
              style: TextStyle(color: c.textMuted, fontSize: tv ? 16 : 13),
            ),
          ],
        ),
      ),
      // A remote has a Back button.
      if (!tv)
        IconButton(
          onPressed: _close,
          icon: const Icon(Icons.close, size: 20),
          color: c.textMuted,
          tooltip: 'Close without changing anything',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        ),
    ],
  );

  Widget _layouts(
    AircloneColors c,
    DeviceForm form,
    List<LookRow> offered,
    LookSuggestion suggested,
    Look look,
    Look now, {
    required bool tv,
  }) {
    // Nothing to choose between: a picture of how it will look.
    if (offered.length < 2) {
      final row = offered.firstOrNull;
      if (row == null) return const SizedBox.shrink();
      return Center(
        child: ExcludeSemantics(
          child: LookPreviewPicture(
            drawing: row.drawing,
            form: form,
            skin: look.skin,
            height: min(150, MediaQuery.sizeOf(context).height * 0.3),
          ),
        ),
      );
    }
    final statusOn = ref.watch(lookStatusProvider);
    final system = ref.watch(lookSystemProvider);
    // While the layout meant for this system is on the page but not finished,
    // calling another one the suggestion for it would only confuse.
    final settled = !offered.any(
      (row) =>
          row.suggestedOn.contains(system) &&
          row.suggestedForms.contains(form) &&
          statusOn(row.layout, form) != LayoutStatus.confirmed,
    );
    final cards = [
      for (final row in offered)
        LookLayoutCard(
          row: row,
          form: form,
          skin: _skinOf(row.layout, suggested),
          selected: row.layout == look.layout,
          autofocus: row.layout == look.layout,
          large: tv,
          labels: [
            if (!_isNew && row.layout == now.layout)
              (Icons.check, 'What you use now'),
            if (settled && row.layout == suggested.layout)
              (Icons.thumb_up_outlined, _suggestedFor(system, form)),
            if (statusOn(row.layout, form) == LayoutStatus.experimental)
              (Icons.science_outlined, 'Experimental'),
          ],
          onTap: () => setState(() => _layout = row.layout),
        ),
    ];
    return LookSection(
      title: 'Layout',
      large: tv,
      child: LookCardGrid(form: form, cards: cards),
    );
  }

  static String _suggestedFor(LookSystem system, DeviceForm form) =>
      'Suggested for ${switch (form) {
        DeviceForm.phone => 'phones',
        DeviceForm.tablet => 'tablets',
        DeviceForm.tv => 'TV',
        DeviceForm.web => 'the browser',
        DeviceForm.desktop => system.label.isEmpty ? 'this computer' : system.label,
      }}';

  /// With [reserve], a layout without a choice leaves the room empty that the
  /// others need, so the page keeps its height.
  List<Widget> _skinChoices(
    AircloneColors c,
    Look look,
    List<LookRow> offered, {
    required bool tv,
    bool first = false,
    bool reserve = false,
  }) {
    var skins = skinsFor(look.layout);
    final none = skins.length < 2;
    if (none && reserve) {
      for (final row in offered) {
        final other = skinsFor(row.layout);
        if (other.length > skins.length) skins = other;
      }
    }
    if (skins.length < 2) return const [];
    final section = LookSection(
      title: 'Skin',
      large: tv,
      child: LookChoiceRow(
        children: [
          for (final skin in skins)
            LookTile(
              label: skin.label,
              selected: skin == look.skin,
              autofocus: first && skin == look.skin,
              large: tv,
              leading: LookPreviewPicture(
                drawing: drawSkinSwatch,
                form: DeviceForm.desktop,
                skin: skin,
                height: 28,
              ),
              onTap: () => setState(() => _skins[look.layout] = skin),
            ),
        ],
      ),
    );
    return [
      const SizedBox(height: Space.x4),
      if (none)
        Visibility(
          visible: false,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: section,
        )
      else
        section,
    ];
  }

  List<Widget> _themeChoices(
    AircloneColors c,
    Look look, {
    required bool tv,
    bool first = false,
  }) => [
    const SizedBox(height: Space.x4),
    LookSection(
      title: 'Theme',
      large: tv,
      child: LookChoiceRow(
        children: [
          for (final (theme, icon, label) in const [
            (ThemeMode.system, Icons.brightness_auto_outlined, 'System'),
            (ThemeMode.light, Icons.light_mode_outlined, 'Light'),
            (ThemeMode.dark, Icons.dark_mode_outlined, 'Dark'),
          ])
            LookTile(
              label: label,
              selected: theme == look.theme,
              autofocus: first && theme == look.theme,
              large: tv,
              leading: Icon(icon, size: 18, color: c.textMuted),
              onTap: () => setState(() => _theme = theme),
            ),
        ],
      ),
    ),
  ];
}

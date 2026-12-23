import 'dart:math' show max;

import 'package:flutter/material.dart';

import '../../state/host_platform.dart';

/// Design tokens — the single source of truth for spacing, radius, and color.
/// Mirrors `wiki/core/06-design-system.md`. UI must reference these, never raw hex.

/// Whether the system's text size is so large that a line of words has no room
/// beside a control on a phone.
bool hasLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 14;

/// 4px-base spacing scale.
abstract final class Space {
  static const double x1 = 4;
  static const double x2 = 8;
  static const double x3 = 12;
  static const double x4 = 16;
  static const double x5 = 24;
  static const double x6 = 32;
  static const double x8 = 48;
}

/// Corner radii.
abstract final class Radii {
  static const double sm = 4;
  static const double md = 8;
  static const double lg = 12;
  static const double full = 999;
}

/// Semantic color palette. Two instances: [AircloneColors.light] / `.dark`.
@immutable
class AircloneColors {
  const AircloneColors({
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSunken,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.primary,
    required this.primaryHover,
    required this.onPrimary,
    required this.secondary,
    required this.success,
    required this.successBg,
    required this.warning,
    required this.warningBg,
    required this.error,
    required this.errorBg,
    required this.info,
  });

  final Color surface;
  final Color surfaceRaised;
  final Color surfaceSunken;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color textMuted;
  final Color textFaint;
  final Color primary;
  final Color primaryHover;
  final Color onPrimary;
  final Color secondary;
  final Color success;
  final Color successBg;
  final Color warning;
  final Color warningBg;
  final Color error;
  final Color errorBg;
  final Color info;

  static const light = AircloneColors(
    surface: Color(0xFFF7F8FA),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceSunken: Color(0xFFEDEFF3),
    border: Color(0xFFE2E5EB),
    borderStrong: Color(0xFFC4C9D4),
    text: Color(0xFF1A1D23),
    textMuted: Color(0xFF5C6470),
    textFaint: Color(0xFF8A929E),
    primary: Color(0xFF2F7DF6),
    primaryHover: Color(0xFF1F6AE0),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFF7C5CFC),
    success: Color(0xFF1FA672),
    successBg: Color(0xFFE4F7EF),
    warning: Color(0xFFD9882B),
    warningBg: Color(0xFFFBF0E1),
    error: Color(0xFFE14B4B),
    errorBg: Color(0xFFFBE6E6),
    info: Color(0xFF3B82C4),
  );

  static const dark = AircloneColors(
    surface: Color(0xFF16181D),
    surfaceRaised: Color(0xFF1F2229),
    surfaceSunken: Color(0xFF101216),
    border: Color(0xFF2C313B),
    borderStrong: Color(0xFF3C434F),
    text: Color(0xFFECEEF2),
    textMuted: Color(0xFF9AA2AF),
    textFaint: Color(0xFF6B7280),
    primary: Color(0xFF5C9CFF),
    primaryHover: Color(0xFF7AB0FF),
    onPrimary: Color(0xFF0B1220),
    secondary: Color(0xFFA48BFF),
    success: Color(0xFF3FD49A),
    successBg: Color(0xFF10322A),
    warning: Color(0xFFF0B45E),
    warningBg: Color(0xFF3A2C14),
    error: Color(0xFFFF6B6B),
    errorBg: Color(0xFF3A1A1A),
    info: Color(0xFF6BA6E0),
  );

  /// Windows 11 File Explorer palette — neutral grays + the Windows blue accent.
  static const windowsLight = AircloneColors(
    surface: Color(0xFFF3F3F3),
    surfaceRaised: Color(0xFFFBFBFB),
    surfaceSunken: Color(0xFFEAEAEA),
    border: Color(0xFFE2E2E2),
    borderStrong: Color(0xFFCCCCCC),
    text: Color(0xFF1B1B1B),
    textMuted: Color(0xFF5A5A5A),
    textFaint: Color(0xFF8A8A8A),
    primary: Color(0xFF005FB8),
    primaryHover: Color(0xFF0078D4),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFF005FB8),
    success: Color(0xFF0F7B0F),
    successBg: Color(0xFFE3F2E3),
    warning: Color(0xFF9D5D00),
    warningBg: Color(0xFFFBF0E1),
    error: Color(0xFFC42B1C),
    errorBg: Color(0xFFFDE7E9),
    info: Color(0xFF005FB8),
  );

  static const windowsDark = AircloneColors(
    surface: Color(0xFF202020),
    surfaceRaised: Color(0xFF2B2B2B),
    surfaceSunken: Color(0xFF303030),
    border: Color(0xFF393939),
    borderStrong: Color(0xFF4A4A4A),
    text: Color(0xFFFFFFFF),
    textMuted: Color(0xFFC8C8C8),
    textFaint: Color(0xFF919191),
    primary: Color(0xFF4CC2FF),
    primaryHover: Color(0xFF6FD0FF),
    onPrimary: Color(0xFF00344D),
    secondary: Color(0xFF4CC2FF),
    success: Color(0xFF6CCB5F),
    successBg: Color(0xFF11301B),
    warning: Color(0xFFFCE100),
    warningBg: Color(0xFF3A3416),
    error: Color(0xFFFF99A4),
    errorBg: Color(0xFF442726),
    info: Color(0xFF4CC2FF),
  );

  /// macOS Finder palette — soft neutral grays + the macOS blue accent.
  static const macosLight = AircloneColors(
    surface: Color(0xFFECECEC),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceSunken: Color(0xFFF2F2F2),
    border: Color(0xFFDCDCDC),
    borderStrong: Color(0xFFC2C2C2),
    text: Color(0xFF1D1D1F),
    textMuted: Color(0xFF6E6E73),
    textFaint: Color(0xFF8E8E93),
    primary: Color(0xFF007AFF),
    primaryHover: Color(0xFF0A84FF),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFF007AFF),
    success: Color(0xFF28A745),
    successBg: Color(0xFFE5F5E9),
    warning: Color(0xFFB8860B),
    warningBg: Color(0xFFFBF2DE),
    error: Color(0xFFFF3B30),
    errorBg: Color(0xFFFDE6E5),
    info: Color(0xFF007AFF),
  );

  static const macosDark = AircloneColors(
    surface: Color(0xFF1E1E1E),
    surfaceRaised: Color(0xFF2A2A2A),
    surfaceSunken: Color(0xFF333333),
    border: Color(0xFF3A3A3A),
    borderStrong: Color(0xFF4D4D4D),
    text: Color(0xFFFFFFFF),
    textMuted: Color(0xFFB0B0B5),
    textFaint: Color(0xFF7E7E83),
    primary: Color(0xFF0A84FF),
    primaryHover: Color(0xFF3D9BFF),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFF0A84FF),
    success: Color(0xFF32D74B),
    successBg: Color(0xFF12331A),
    warning: Color(0xFFFFD60A),
    warningBg: Color(0xFF3A3416),
    error: Color(0xFFFF453A),
    errorBg: Color(0xFF3D1F1D),
    info: Color(0xFF0A84FF),
  );

  /// GNOME / Adwaita palette — Adwaita grays + the Adwaita blue accent.
  static const gnomeLight = AircloneColors(
    surface: Color(0xFFFAFAFB),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceSunken: Color(0xFFF0F0F0),
    border: Color(0xFFE0E0E0),
    borderStrong: Color(0xFFCDCDCD),
    text: Color(0xFF2E3436),
    textMuted: Color(0xFF5E5C64),
    textFaint: Color(0xFF9A9996),
    primary: Color(0xFF3584E4),
    primaryHover: Color(0xFF1C71D8),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFF3584E4),
    success: Color(0xFF2EC27E),
    successBg: Color(0xFFE4F6EE),
    warning: Color(0xFFC88A04),
    warningBg: Color(0xFFFBF2DE),
    error: Color(0xFFE01B24),
    errorBg: Color(0xFFFCE7E8),
    info: Color(0xFF3584E4),
  );

  static const gnomeDark = AircloneColors(
    surface: Color(0xFF242424),
    surfaceRaised: Color(0xFF303030),
    surfaceSunken: Color(0xFF1E1E1E),
    border: Color(0xFF3A3A3A),
    borderStrong: Color(0xFF505050),
    text: Color(0xFFFFFFFF),
    textMuted: Color(0xFFC0BFBC),
    textFaint: Color(0xFF8E8D89),
    primary: Color(0xFF78AEED),
    primaryHover: Color(0xFF99C1F1),
    onPrimary: Color(0xFF1A1A1A),
    secondary: Color(0xFF78AEED),
    success: Color(0xFF8FF0A4),
    successBg: Color(0xFF13371F),
    warning: Color(0xFFF8E45C),
    warningBg: Color(0xFF3A3416),
    error: Color(0xFFFF7B63),
    errorBg: Color(0xFF3D2120),
    info: Color(0xFF78AEED),
  );

  /// The palette for a given [skin] + [brightness]. Skins without a dedicated
  /// palette fall back to the default Airclone look.
  static AircloneColors forSkin(Skin skin, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (skin) {
      Skin.windows => dark ? windowsDark : windowsLight,
      Skin.macos => dark ? macosDark : macosLight,
      Skin.gnome => dark ? gnomeDark : gnomeLight,
      Skin.airclone => dark ? AircloneColors.dark : AircloneColors.light,
    };
  }

  /// Interpolates every channel — used by [AircloneTheme.lerp] so theme/skin
  /// switches animate smoothly instead of snapping.
  static AircloneColors lerp(AircloneColors a, AircloneColors b, double t) =>
      AircloneColors(
        surface: Color.lerp(a.surface, b.surface, t)!,
        surfaceRaised: Color.lerp(a.surfaceRaised, b.surfaceRaised, t)!,
        surfaceSunken: Color.lerp(a.surfaceSunken, b.surfaceSunken, t)!,
        border: Color.lerp(a.border, b.border, t)!,
        borderStrong: Color.lerp(a.borderStrong, b.borderStrong, t)!,
        text: Color.lerp(a.text, b.text, t)!,
        textMuted: Color.lerp(a.textMuted, b.textMuted, t)!,
        textFaint: Color.lerp(a.textFaint, b.textFaint, t)!,
        primary: Color.lerp(a.primary, b.primary, t)!,
        primaryHover: Color.lerp(a.primaryHover, b.primaryHover, t)!,
        onPrimary: Color.lerp(a.onPrimary, b.onPrimary, t)!,
        secondary: Color.lerp(a.secondary, b.secondary, t)!,
        success: Color.lerp(a.success, b.success, t)!,
        successBg: Color.lerp(a.successBg, b.successBg, t)!,
        warning: Color.lerp(a.warning, b.warning, t)!,
        warningBg: Color.lerp(a.warningBg, b.warningBg, t)!,
        error: Color.lerp(a.error, b.error, t)!,
        errorBg: Color.lerp(a.errorBg, b.errorBg, t)!,
        info: Color.lerp(a.info, b.info, t)!,
      );
}

/// How a layout is painted. Users choose it together with the layout, as one
/// look (`kLookRows`). Until they have, it is the one of the host OS
/// ([Skin.forHost]).
enum Skin {
  airclone,
  windows,
  macos,
  gnome;

  /// The skin that matches the host OS's native file manager. Android/iOS get
  /// the brand look (the phone shell has its own Material grammar anyway).
  static Skin forHost() {
    if (HostPlatform.isWindows) return Skin.windows;
    if (HostPlatform.isMacOS) return Skin.macos;
    if (HostPlatform.isLinux) return Skin.gnome;
    return Skin.airclone;
  }
}

/// Per-skin visual axes that the file managers actually differ on (typography,
/// density). Folded into [AircloneTheme]; the default [SkinTokens.airclone]
/// reproduces today's exact look. The OS variants are starting points, refined
/// when each skin is built out.
@immutable
class SkinTokens {
  const SkinTokens({
    required this.fontFamily,
    required this.fontFamilyFallback,
    required this.bodySize,
    required this.rowHeight,
    required this.density,
    required this.selectionRadius,
    required this.rowDividers,
  });

  /// Primary UI font (falls back through [fontFamilyFallback] when absent).
  final String fontFamily;
  final List<String> fontFamilyFallback;

  /// List/Details body text size.
  final double bodySize;

  /// Details-row height with a mouse and text of the usual size. What a row
  /// really gets is [AircloneTheme.rowHeightOf].
  final double rowHeight;

  final VisualDensity density;

  /// Corner radius of the row selection/hover highlight (0 = square).
  final double selectionRadius;

  /// Whether Details rows are separated by a thin divider line. When false
  /// (Explorer/Finder style) the selection + hover are rounded fills instead.
  final bool rowDividers;

  static SkinTokens of(Skin skin) => switch (skin) {
    Skin.airclone => airclone,
    Skin.windows => windows,
    Skin.macos => macos,
    Skin.gnome => gnome,
  };

  /// Discrete axes (font family) can't interpolate, so snap at the midpoint.
  static SkinTokens lerp(SkinTokens a, SkinTokens b, double t) =>
      t < 0.5 ? a : b;

  static const airclone = SkinTokens(
    fontFamily: 'Segoe UI',
    fontFamilyFallback: ['Segoe UI', 'Inter', 'Roboto'],
    bodySize: 13,
    rowHeight: 36,
    density: VisualDensity.standard,
    selectionRadius: 0,
    rowDividers: true,
  );

  static const windows = SkinTokens(
    fontFamily: 'Segoe UI Variable Text',
    fontFamilyFallback: ['Segoe UI Variable Text', 'Segoe UI', 'Inter'],
    bodySize: 13,
    rowHeight: 28,
    density: VisualDensity.compact,
    selectionRadius: 4,
    rowDividers: false,
  );

  static const macos = SkinTokens(
    fontFamily: 'SF Pro Text',
    fontFamilyFallback: [
      'SF Pro Text',
      '.AppleSystemUIFont',
      'Helvetica Neue',
      'Inter',
    ],
    bodySize: 13,
    rowHeight: 24,
    density: VisualDensity.compact,
    selectionRadius: 6,
    rowDividers: false,
  );

  static const gnome = SkinTokens(
    fontFamily: 'Adwaita Sans',
    fontFamilyFallback: ['Adwaita Sans', 'Cantarell', 'Inter', 'Roboto'],
    bodySize: 14,
    rowHeight: 38,
    density: VisualDensity.standard,
    selectionRadius: 8,
    rowDividers: false,
  );
}

/// The least height of a file row on a touch device, whatever the skin.
const double kTouchRowHeight = 36;

/// How a skin draws the sidebar selection.
enum SidebarSelection {
  /// Airclone: a left accent bar + faint fill.
  leftAccentBar,

  /// Explorer/GNOME: a rounded pill of faint accent fill (inset from the edge),
  /// plus a short left accent indicator (Explorer).
  roundedPill,

  /// Finder: a solid system-accent pill with white label text.
  accentFillPill,
}

/// How a skin styles sidebar section headers.
enum SectionHeaderStyle {
  /// Airclone: ALL-CAPS, letter-spaced.
  caps,

  /// Explorer/Finder/GNOME: Title Case, muted, no letter-spacing.
  titleCase,
}

/// Per-skin CHROME presentation — the arrangement/labels/decoration that make a
/// skin read like its OS file manager, layered on top of [SkinTokens] (which
/// covers font/density/colors). Pure data (no BuildContext/Riverpod) so it is
/// unit-testable; selected once via [SkinChrome.of] and reached through
/// [AircloneTheme.chromeOf].
@immutable
class SkinChrome {
  const SkinChrome({
    required this.sidebarSelection,
    required this.sectionHeaderStyle,
    required this.colouredFolderIcons,
    required this.tileShowsSubtitle,
    required this.sidebarItemInset,
    required this.showActivePaneDot,
    required this.newButtonLabel,
    required this.searchAlwaysVisible,
    required this.showDetailsToggle,
    required this.toolbarAboveSidebar,
    required this.compactBranding,
    required this.segmentedViewSwitcher,
    required this.unifiedToolbar,
    this.statusBarViewToggles = false,
  });

  /// Sidebar row selection treatment.
  final SidebarSelection sidebarSelection;

  /// Sidebar section-header typography.
  final SectionHeaderStyle sectionHeaderStyle;

  /// Tint known-folder sidebar icons (Explorer/Finder) vs monochrome.
  final bool colouredFolderIcons;

  /// Show the second `remote.type` line on sidebar tiles (an Airclone tell).
  final bool tileShowsSubtitle;

  /// Horizontal inset so selection pills don't run edge-to-edge.
  final double sidebarItemInset;

  /// Show the small active-pane indicator dot in the address row (Airclone).
  final bool showActivePaneDot;

  /// Label for the "New" command (Explorer's "New ▾"); null = icon-only.
  final String? newButtonLabel;

  /// Dock a wide, always-visible Search field at the far right of the address
  /// row (Explorer/Finder) instead of a toggled filter box.
  final bool searchAlwaysVisible;

  /// Pin a "Details" pane toggle at the far right of the command row (Explorer).
  final bool showDetailsToggle;

  /// Hoist the pane toolbar to a full-width band across the top, above the
  /// sidebar — Explorer/Finder put their toolbar there, so the sidebar starts
  /// *below* it rather than running the whole left edge. Airclone keeps the
  /// toolbar beside the sidebar (each pane owns its own). Single-pane only.
  final bool toolbarAboveSidebar;

  /// Quiet the app top bar for OS skins: drop the cloud glyph + "Airclone"
  /// wordmark + version label and use the flat base surface, so the window
  /// reads like a native file manager rather than a branded app. Functional
  /// controls (sidebar/bandwidth/pane/details/jobs/settings) are unaffected.
  final bool compactBranding;

  /// Replace the "View ▾" dropdown in the command bar with a Finder/Adwaita
  /// segmented control (List · Icons · Gallery). The icon-size presets and
  /// per-remote Thumbnails toggle stay in the still-rendered "View" menu.
  final bool segmentedViewSwitcher;

  /// Collapse the (hoisted) pane toolbar's two rows — address + command — into
  /// a single Finder-style row: Back/Forward, the breadcrumb as the title, the
  /// view switcher, an overflow (⋯) menu of file verbs, and search. Only takes
  /// effect on the hoisted top band, so dual-pane never builds a unified bar.
  final bool unifiedToolbar;

  /// Show Explorer's tiny list/thumbnails view toggles at the status bar's
  /// right edge (they act on the active pane).
  final bool statusBarViewToggles;

  static SkinChrome of(Skin skin) => switch (skin) {
    Skin.airclone => airclone,
    Skin.windows => windows,
    Skin.macos => macos,
    Skin.gnome => gnome,
  };

  /// Chrome layout can't interpolate — snap at the midpoint.
  static SkinChrome lerp(SkinChrome a, SkinChrome b, double t) =>
      t < 0.5 ? a : b;

  static const airclone = SkinChrome(
    sidebarSelection: SidebarSelection.leftAccentBar,
    sectionHeaderStyle: SectionHeaderStyle.caps,
    colouredFolderIcons: false,
    tileShowsSubtitle: true,
    sidebarItemInset: 0,
    showActivePaneDot: true,
    newButtonLabel: null,
    searchAlwaysVisible: false,
    showDetailsToggle: false,
    toolbarAboveSidebar: false,
    compactBranding: false,
    segmentedViewSwitcher: false,
    unifiedToolbar: false,
  );

  static const windows = SkinChrome(
    sidebarSelection: SidebarSelection.roundedPill,
    sectionHeaderStyle: SectionHeaderStyle.titleCase,
    colouredFolderIcons: true,
    tileShowsSubtitle: false,
    sidebarItemInset: 4,
    showActivePaneDot: false,
    newButtonLabel: 'New',
    searchAlwaysVisible: true,
    showDetailsToggle: true,
    toolbarAboveSidebar: true,
    compactBranding: true,
    segmentedViewSwitcher: true,
    unifiedToolbar: false,
    statusBarViewToggles: true,
  );

  static const macos = SkinChrome(
    sidebarSelection: SidebarSelection.accentFillPill,
    sectionHeaderStyle: SectionHeaderStyle.titleCase,
    colouredFolderIcons: true,
    tileShowsSubtitle: false,
    sidebarItemInset: 6,
    showActivePaneDot: false,
    newButtonLabel: null,
    searchAlwaysVisible: true,
    showDetailsToggle: false,
    toolbarAboveSidebar: true,
    compactBranding: true,
    segmentedViewSwitcher: true,
    unifiedToolbar: true,
  );

  static const gnome = SkinChrome(
    sidebarSelection: SidebarSelection.roundedPill,
    sectionHeaderStyle: SectionHeaderStyle.titleCase,
    colouredFolderIcons: false,
    tileShowsSubtitle: false,
    sidebarItemInset: 4,
    showActivePaneDot: false,
    newButtonLabel: null,
    searchAlwaysVisible: false,
    showDetailsToggle: false,
    toolbarAboveSidebar: true,
    compactBranding: true,
    segmentedViewSwitcher: true,
    unifiedToolbar: false,
  );
}

/// Exposes [AircloneColors] + the active skin's [SkinTokens] + [SkinChrome]
/// through the widget tree via `Theme.of`.
@immutable
class AircloneTheme extends ThemeExtension<AircloneTheme> {
  const AircloneTheme({
    required this.colors,
    this.tokens = SkinTokens.airclone,
    this.chrome = SkinChrome.airclone,
  });
  final AircloneColors colors;
  final SkinTokens tokens;
  final SkinChrome chrome;

  /// The semantic palette (the common lookup — most widgets use `c.primary`).
  static AircloneColors of(BuildContext context) =>
      Theme.of(context).extension<AircloneTheme>()!.colors;

  /// The active skin's layout/typography tokens.
  static SkinTokens tokensOf(BuildContext context) =>
      Theme.of(context).extension<AircloneTheme>()!.tokens;

  /// How high a file row is, for the rows and for everything that scrolls to
  /// one: the skin's [SkinTokens.rowHeight], more for a finger, and never less
  /// than its text needs.
  static double rowHeightOf(BuildContext context) {
    final t = tokensOf(context);
    final touch = switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS => kTouchRowHeight,
      _ => 0.0,
    };
    final text = MediaQuery.textScalerOf(context).scale(t.bodySize) * 1.5;
    return max(max(t.rowHeight, touch), text);
  }

  /// The active skin's chrome presentation delegate.
  static SkinChrome chromeOf(BuildContext context) =>
      Theme.of(context).extension<AircloneTheme>()!.chrome;

  @override
  AircloneTheme copyWith({
    AircloneColors? colors,
    SkinTokens? tokens,
    SkinChrome? chrome,
  }) => AircloneTheme(
    colors: colors ?? this.colors,
    tokens: tokens ?? this.tokens,
    chrome: chrome ?? this.chrome,
  );

  @override
  AircloneTheme lerp(ThemeExtension<AircloneTheme>? other, double t) {
    if (other is! AircloneTheme) return this;
    return AircloneTheme(
      colors: AircloneColors.lerp(colors, other.colors, t),
      tokens: SkinTokens.lerp(tokens, other.tokens, t),
      chrome: SkinChrome.lerp(chrome, other.chrome, t),
    );
  }
}

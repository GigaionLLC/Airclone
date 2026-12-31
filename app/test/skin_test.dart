import 'package:airclone/src/state/skin.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('default skin is Windows and applies its palette', () {
    final t = AppTheme.build(Skin.windows, Brightness.light);
    expect(t.textTheme.bodyMedium, isNotNull);
    final ext = t.extension<AircloneTheme>()!;
    expect(ext.tokens.fontFamily, 'Segoe UI Variable Text');
    expect(ext.tokens.rowHeight, 28);
    expect(ext.colors.primary, AircloneColors.windowsLight.primary);
    expect(
      AppTheme.light().extension<AircloneTheme>()!.colors,
      AircloneColors.windowsLight,
    );
    expect(
      AppTheme.dark().extension<AircloneTheme>()!.colors,
      AircloneColors.windowsDark,
    );
  });

  test('each skin maps to its own palette', () {
    expect(
      AircloneColors.forSkin(Skin.windows, Brightness.dark),
      AircloneColors.windowsDark,
    );
    expect(
      AircloneColors.forSkin(Skin.windows, Brightness.light),
      AircloneColors.windowsLight,
    );
    expect(
      AircloneColors.forSkin(Skin.macos, Brightness.dark),
      AircloneColors.macosDark,
    );
    expect(
      AircloneColors.forSkin(Skin.macos, Brightness.light),
      AircloneColors.macosLight,
    );
    expect(
      AircloneColors.forSkin(Skin.gnome, Brightness.dark),
      AircloneColors.gnomeDark,
    );
    expect(
      AircloneColors.forSkin(Skin.gnome, Brightness.light),
      AircloneColors.gnomeLight,
    );
    // Each palette really differs from the default.
    for (final s in [Skin.macos, Skin.gnome]) {
      expect(
        AircloneColors.forSkin(s, Brightness.dark).surface,
        isNot(AircloneColors.windowsDark.surface),
        reason: '$s should have its own surface',
      );
    }
  });

  test('SkinChrome.of returns the right delegate', () {
    // Finder: accent-fill pill selection; Explorer: rounded pill + coloured icons.
    expect(
      SkinChrome.of(Skin.macos).sidebarSelection,
      SidebarSelection.accentFillPill,
    );
    expect(
      SkinChrome.of(Skin.windows).sidebarSelection,
      SidebarSelection.roundedPill,
    );
    expect(SkinChrome.of(Skin.windows).colouredFolderIcons, isTrue);
    expect(SkinChrome.of(Skin.gnome).colouredFolderIcons, isFalse);
    for (final s in [Skin.windows, Skin.macos, Skin.gnome]) {
      expect(SkinChrome.of(s).tileShowsSubtitle, isFalse, reason: '$s');
      expect(
        SkinChrome.of(s).sectionHeaderStyle,
        SectionHeaderStyle.titleCase,
        reason: '$s',
      );
      expect(SkinChrome.of(s).toolbarAboveSidebar, isTrue, reason: '$s');
      expect(SkinChrome.of(s).compactBranding, isTrue, reason: '$s');
      expect(SkinChrome.of(s).segmentedViewSwitcher, isTrue, reason: '$s');
    }
    // The single-row unified toolbar is Finder-only (not Explorer/GNOME).
    expect(SkinChrome.of(Skin.macos).unifiedToolbar, isTrue);
    expect(SkinChrome.of(Skin.windows).unifiedToolbar, isFalse);
    expect(SkinChrome.of(Skin.gnome).unifiedToolbar, isFalse);
    // The theme carries the chrome.
    expect(
      AppTheme.build(
        Skin.macos,
        Brightness.dark,
      ).extension<AircloneTheme>()!.chrome,
      SkinChrome.macos,
    );
  });

  test('every skin renders dividerless rounded rows', () {
    for (final s in Skin.values) {
      expect(SkinTokens.of(s).rowDividers, isFalse, reason: '$s');
    }
  });

  test('SkinTokens.of returns the right bundle per skin', () {
    expect(SkinTokens.of(Skin.windows).rowHeight, 28);
    expect(SkinTokens.of(Skin.macos).rowHeight, 24);
    expect(SkinTokens.of(Skin.gnome).bodySize, 14);
  });

  test('AircloneTheme.lerp actually interpolates colors (not a no-op)', () {
    const a = AircloneTheme(colors: AircloneColors.windowsLight);
    const b = AircloneTheme(colors: AircloneColors.windowsDark);
    final mid = a.lerp(b, 0.5);
    expect(
      mid.colors.surface,
      Color.lerp(
        AircloneColors.windowsLight.surface,
        AircloneColors.windowsDark.surface,
        0.5,
      ),
    );
    expect(mid.colors.surface, isNot(AircloneColors.windowsLight.surface));
  });

  test(
    'skinProvider persists + round-trips, defaulting to Windows',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(skinProvider), Skin.windows);
      await c.read(savedSkinProvider.notifier).set(Skin.macos);
      expect(c.read(skinProvider), Skin.macos);

      // A fresh container loads the persisted value.
      final c2 = ProviderContainer();
      addTearDown(c2.dispose);
      c2.read(skinProvider); // trigger build + async load
      await Future<void>.delayed(Duration.zero);
      expect(c2.read(skinProvider), Skin.macos);
    },
  );

  test('Skin.forHost is Windows on every host', () {
    expect(Skin.forHost(), Skin.windows);
  });

  test('a retired Airclone skin key loads as none picked', () async {
    SharedPreferences.setMockInitialValues({'skin': 'airclone'});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(skinProvider);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(savedSkinProvider), isNull);
    expect(c.read(skinProvider), Skin.windows);
  });

  test('a skin of a newer version shows as none picked, and stays', () async {
    SharedPreferences.setMockInitialValues({'skin': 'someday'});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(skinProvider);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(savedSkinProvider), isNull);
    expect(c.read(skinProvider), Skin.forHost());
    await c.read(savedSkinProvider.notifier).keep(Skin.forHost());
    final p = await SharedPreferences.getInstance();
    expect(p.getString('skin'), 'someday');
  });

  test('a skin picked while the stored one is read wins', () async {
    SharedPreferences.setMockInitialValues({'skin': 'gnome'});
    await SharedPreferences.getInstance();
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(savedSkinProvider.notifier).set(Skin.macos);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(skinProvider), Skin.macos);
  });
}

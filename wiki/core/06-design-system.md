---
type: "core"
name: "Design System & UI Standards"
status: "stable"
dependencies: ["05-app-structure"]
description: "The single source of truth for Airclone's visual design — tokens, typography, spacing, elevation, and core components."
---

# 🎨 Design System

The single source of truth for visual design *intent*. **Components reference only semantic tokens,
never raw hex**, and all semantic colours have light and dark values.

**The tokens are Dart, and [`ui/theme/tokens.dart`](../../app/lib/src/ui/theme/tokens.dart) is the
implementation this page describes** — `Space.x1…x8` (there is no `x7`), `Radii.sm/md/lg/full`, and
the `AircloneTheme` `ThemeExtension` with its three lookups, which most of the UI already reads:
`AircloneTheme.of(context)` for the `AircloneColors` palette, `.tokensOf(context)` for the active
skin's `SkinTokens`, and `.chromeOf(context)` for its `SkinChrome`. The `--color-*` / `--space-*`
names below are the *semantic vocabulary* the code mirrors, not identifiers you can type; take the
value from `tokens.dart`, and add it there first if it is missing.

**When to read this:** before you write or change any UI — a screen, dialog, row, button, chip or
status indicator — and any time you are about to pick a colour, size, spacing, radius or focus
treatment. [`AGENT.md`](../../AGENT.md) §3 sends you here first: take the token, never a raw value.

## 🧭 Design Principles

1. **Every cloud feels local** — one surface for all backends; no "cloud mode."
2. **Direct manipulation first** — drag to move/copy/sync; dialogs are for precision, not basics.
3. **Safe by default, powerful on demand** — dry-run + diff before destructive ops; advanced controls
   one disclosure away.
4. **Progressive disclosure of power** — sane defaults up front; VFS modes, bandwidth windows, filter
   rules, conflict strategies behind "Advanced."
5. **Always-on observability** — transfers/jobs/mounts are never hidden behind a screen you must
   remember to open.

**Voice & microcopy:** warm, concise, scannable. Plain language over jargon ("Two-way sync" not
"bisync"; "Mirror →" not `--delete-dest`). Every dangerous confirmation gets a one-line "what's about
to happen" explainer. No emoji in product UI.

## 🌈 Color Tokens

The values below are the **Windows Style** palette (the default); macOS Style and Linux Style bring their
own light and dark palettes from `tokens.dart` and every widget reads the active one through
`AircloneTheme.of(context)`.

| Token | Role | Light | Dark |
| :--- | :--- | :--- | :--- |
| `--color-surface` | App background | `#F3F3F3` | `#202020` |
| `--color-surface-raised` | Cards, panels | `#FBFBFB` | `#2B2B2B` |
| `--color-surface-sunken` | Wells, input bg | `#EAEAEA` | `#303030` |
| `--color-border` | Dividers, outlines | `#E2E2E2` | `#393939` |
| `--color-border-strong` | Focused/active outline | `#CCCCCC` | `#4A4A4A` |
| `--color-text` | Primary text | `#1B1B1B` | `#FFFFFF` |
| `--color-text-muted` | Secondary text | `#5A5A5A` | `#C8C8C8` |
| `--color-text-faint` | Tertiary/meta | `#8A8A8A` | `#919191` |
| `--color-primary` | Brand, primary actions | `#005FB8` | `#4CC2FF` |
| `--color-primary-hover` | Primary hover | `#0078D4` | `#6FD0FF` |
| `--color-on-primary` | Text on primary | `#FFFFFF` | `#00344D` |
| `--color-secondary` | Secondary accent | `#005FB8` | `#4CC2FF` |
| `--color-success` | Connected, complete | `#0F7B0F` | `#6CCB5F` |
| `--color-success-bg` | Success surface | `#E3F2E3` | `#11301B` |
| `--color-warning` | Changed, caution | `#9D5D00` | `#FCE100` |
| `--color-warning-bg` | Warning surface | `#FBF0E1` | `#3A3416` |
| `--color-error` | Failure, destructive | `#C42B1C` | `#FF99A4` |
| `--color-error-bg` | Error surface | `#FDE7E9` | `#442726` |
| `--color-info` | Neutral info | `#005FB8` | `#4CC2FF` |
| `--color-diff-only-a` | "Only in source" | `#3B82C4` | `#6BA6E0` |
| `--color-diff-only-b` | "Only in dest" | `#7C5CFC` | `#A48BFF` |
| `--color-overlay` | Modal scrim | `rgba(16,18,22,.45)` | `rgba(0,0,0,.6)` |

`AircloneColors` carries the first nineteen of these as named fields (`surface`, `surfaceRaised`,
`surfaceSunken`, `border`, `borderStrong`, `text`, `textMuted`, `textFaint`, `primary`,
`primaryHover`, `onPrimary`, `secondary`, `success`, `successBg`, `warning`, `warningBg`, `error`,
`errorBg`, `info`). The last three — the two diff colours and the scrim — are **design intent with no
token behind them yet**; they reuse `info` and `secondary` by value. Add the field before citing one.

**Diff/status legend** (reused identically in the sync dialog and Compare view): match = `--color-success`,
changed = `--color-warning`, only-in-source = `--color-diff-only-a`, only-in-dest = `--color-diff-only-b`.

### Skins

The palette is not the whole visual identity. A **skin** — `enum Skin { windows, macos, gnome }` — is
three things at once, all installed together by
[`AppTheme.build(skin, brightness)`](../../app/lib/src/ui/theme/app_theme.dart):

- **`AircloneColors.forSkin`** — that skin's palette in light and dark.
- **`SkinTokens.of`** — the per-OS axes the real file managers differ on: font family + fallbacks,
  body size, row height, `VisualDensity`, selection radius, row dividers.
- **`SkinChrome.of`** — the largest of the three, and the one most likely to be what you need:
  fourteen per-skin layout switches (sidebar selection style, section-header style, coloured folder
  icons, tile subtitle, sidebar inset, active-pane dot, New-button label, always-visible search,
  Details toggle, hoisted toolbar, compact branding, segmented view switcher, unified Finder toolbar,
  status-bar view toggles), read through `AircloneTheme.chromeOf(context)`.

Each style wears its own skin (`AppLayout.skins`, `kLookRows`): Windows Style the Windows skin, macOS
Style the macOS skin, Linux Style the GNOME skin. `Skin.forHost()` and `AppTheme.light()` / `.dark()`
use Windows; Windows Style is the default on every system. Light and dark are a separate setting
(`ThemeMode.system` by default). So **never branch on `Platform.isWindows` for looks** — the host OS does
not choose the skin; the active one comes with the style the user chose. Add a `SkinChrome` field instead
— the rule [DESIGN.md](../../DESIGN.md) already states. A stored `skin` key from an earlier version is read
only to map that old choice to its row (`savedSkinProvider` in [07-state-context.md](07-state-context.md)).

## 🔠 Typography Scale

System stack: `-apple-system, "Segoe UI", Roboto, "Inter", sans-serif`. Monospace for paths/sizes:
`"JetBrains Mono", ui-monospace, monospace` with `font-variant-numeric: tabular-nums`.

| Token | Size / line-height | Weight | Use |
| :--- | :--- | :--- | :--- |
| `--text-display` | 28 / 34 | 700 | Onboarding headers |
| `--text-h1` | 22 / 28 | 600 | View titles |
| `--text-h2` | 18 / 24 | 600 | Section headers, dialog titles |
| `--text-body` | 14 / 20 | 400 | Default UI text, file rows |
| `--text-body-strong` | 14 / 20 | 600 | Emphasis, remote names |
| `--text-label` | 12 / 16 | 500 | Field labels, chips |
| `--text-meta` | 12 / 16 | 400 | Sizes, timestamps (mono, tabular) |
| `--text-caption` | 11 / 14 | 400 | Hints, status-bar text |

> Touch comfort wants `--text-body` at 16/22 — **not built**: body size is `SkinTokens.bodySize` on every
> platform. Any skin can be worn on a phone or tablet, so a file row there is at least 36px
> (`kTouchRowHeight`), also under the skins made for a mouse.

## 🔳 Spacing, Radius & Elevation

4px base spacing scale, shipped as `Space`: `x1` 4 · `x2` 8 · `x3` 12 · `x4` 16 · `x5` 24 · `x6` 32 ·
`x8` 48. **There is no `x7`** — the jump from 32 to 48 is deliberate, so do not add one to fill the
gap.

Radius, shipped as `Radii`: `sm` 4px · `md` 8px (cards, buttons) · `lg` 12px (mobile cards, modals) ·
`full` 999px (chips, toggles).

| Elevation | Light | Dark | Use |
| :--- | :--- | :--- | :--- |
| `--elevation-0` | none | none | Flush rows |
| `--elevation-1` | `0 1px 2px rgba(20,22,28,.06)` | `0 1px 2px rgba(0,0,0,.4)` | Cards, panels |
| `--elevation-2` | `0 4px 12px rgba(20,22,28,.10)` | `0 4px 12px rgba(0,0,0,.5)` | Popovers, dropdowns |
| `--elevation-3` | `0 12px 32px rgba(20,22,28,.16)` | `0 12px 32px rgba(0,0,0,.6)` | Modals, drag-ghost |

The typography scale and this elevation ramp are **design intent, not tokens**: `tokens.dart` has no
type-scale or elevation constants, and the app expresses type through `SkinTokens.bodySize` plus
Material's own text theme, and depth through Material surfaces. Treat the tables above as the target
if you formalise either — not as identifiers to cite.

## 🧩 Key Components

See the [Components Index](../components/components-index.md) for the full catalog. Anchors:

- **Remote card** — `--surface-raised`, `--radius-md`, `--elevation-1`, padding `--space-3`. Provider
  icon (28px) + name (`--text-body-strong`) + connection dot (`--color-success` up / `--color-error`
  down) + storage bar (4px track, `--color-primary` fill) + muted usage label. The mobile design adds
  a **"Show in Files"** toggle row, for the day that bridge exists — see
  [02-product-context.md](02-product-context.md).
- **File row** — height is `AircloneTheme.rowHeightOf(context)`, for the row and for everything that
  scrolls to one: the skin's `SkinTokens.rowHeight` (Windows 28 · macOS 24 · GNOME 38), at
  least 36 on Android and iOS, and never less than the text needs at the user's text size
  ([`explorer_file_area_tile.dart`](../../app/lib/src/ui/explorer/explorer_file_area_tile.dart),
  [`mac_list_row.dart`](../../app/lib/src/ui/mac/mac_list_row.dart),
  [`linux_list_row.dart`](../../app/lib/src/ui/linux/linux_list_row.dart)).
  Leading type icon/thumbnail, name (`--text-body`, truncates), trailing meta (size + modified,
  `--text-meta` mono tabular). Hover `--surface-sunken`; selected = `--color-primary` 12%-alpha bg +
  left accent bar; status-glyph slot for transfer state.
- **Transfer row** — type label + `source → dest` (mono, middle-truncating) + progress bar
  (`--color-primary`, `--color-error` on fail) + speed + ETA + status chip; indeterminate shimmer
  while starting.
- **Job chip** — `--radius-full`, `--text-label`. Running (`--color-info` + spinner) · Success
  (`--color-success-bg`/`--color-success`) · Failed (`--color-error-bg`/`--color-error`) · Scheduled
  (muted outline) · Watching (`--color-secondary`).
- **Primary button** — `--color-primary` bg, `--color-on-primary` text, `--radius-md`, padding
  `--space-2 --space-4`, `--text-body-strong`; hover `--color-primary-hover`; focus 2px
  `--color-primary` ring @40%; disabled 40% opacity. Secondary = transparent + `--color-border-strong`
  outline. Destructive = `--color-error` bg.

## ♿ Accessibility & Responsive

- **Contrast:** all text/bg pairs meet WCAG AA (4.5:1 body, 3:1 large). **Status is never
  color-only** — pair every dot/chip with an icon and text label.
- **Keyboard (desktop):** what ships is `Alt+←/→/↑` and `Backspace` to navigate, `F5` refresh,
  `Ctrl+L` / `Alt+D` to edit the path, `Ctrl+F` search this folder, `Ctrl+Shift+F` search here and in subfolders, `Ctrl+K` palette,
  `Ctrl+T`/`Ctrl+W` tabs, `Ctrl+I` inspector, `F2` rename, `Del` delete, `Enter` open, `Space` Quick
  Look, `Esc` clear (then step out of the search), `Ctrl+A/C/X/V`, type-to-jump, and `F1` for the cheat sheet —
  [`shortcuts_dialog.dart`](../../app/lib/src/ui/shortcuts_dialog.dart) is the list to mirror, so
  extend it in the same change. **Not yet:** arrow-key row navigation outside the Windows Style tree view
  ([`explorer_file_area_tree.dart`](../../app/lib/src/ui/explorer/explorer_file_area_tree.dart) is the only
  view with a cursor), `Tab` as a
  pane switch (nothing binds it — it is Flutter's focus traversal), Shift-range and Ctrl-click
  selection (multi-select is the row checkbox), and `Cmd` chords: the app declares no `meta`
  activators, so every chord above is Ctrl on macOS too. Visible 2px `--color-primary` focus ring on
  every interactive element. Every drag has a keyboard-equivalent (copy/move via menu).
- **Screen readers (target, not built):** the accessibility layer here is Flutter `Semantics`, not
  ARIA — pane rows want labels, the jobs dock wants a `liveRegion`, chrome toggles want `toggled`.
  Today the only annotated widget in the app is
  [`overflow_name.dart`](../../app/lib/src/ui/overflow_name.dart); everywhere else ships the
  framework's defaults.
- **Touch (mobile):** 44×44px minimum targets; primary actions in the thumb zone; destructive actions
  confirm, never a bare swipe; honor OS dynamic-type. The file row misses this today at 36px — it is
  the first thing a touch-density pass has to satisfy.
- **Motion & themes:** respect `prefers-reduced-motion` and `prefers-color-scheme` (with manual
  override). Every animation of the app's own takes its duration from `motionDuration`, and scrolls
  with `glideTo` / `glideToPage`, in [motion.dart](../../app/lib/src/ui/theme/motion.dart); a test
  fails on one that does not. Spinners keep turning. All meaning survives in monochrome/high-contrast.

**Each style chooses its form from the device and the window size.** Shared fitting lives in
[`fit.dart`](../../app/lib/src/ui/layout_kit/fit.dart) (used by Windows Style through
[`explorer_form.dart`](../../app/lib/src/ui/explorer/explorer_form.dart), and by macOS Style), and Linux
Style has [`linux_fit.dart`](../../app/lib/src/ui/linux/linux_fit.dart). A phone or television gets the
touch or TV form; medium and wide windows get that style's wide or medium shell. Inside a form the sidebar,
the second pane and the inspector are **user toggles, not width rules**, each with its own provider,
so a narrow desktop window keeps whatever the user chose rather than rearranging itself. How the two
sides of a split stand is one rule for every style, from the room the files have and the size of the text:
beside each other, one above the other, or one at a time
([`sides_fit.dart`](../../app/lib/src/ui/layout_kit/sides_fit.dart)). Cite the style's fit/spec before
adding another number.

> The same domain/RC client and component primitives back both form factors — only the layout shell
> and navigation model differ. See [05-app-structure.md](05-app-structure.md) for the layouts and
> wireframes.

## 🔗 Related

- [../components/components-index.md](../components/components-index.md) — the catalog of primitives
  built from these tokens; check it before writing a new widget.
- [DESIGN.md](../../DESIGN.md) — the brand and visual reference that accompanies this doc.
- [05-app-structure.md](05-app-structure.md) — where those components sit in the desktop and mobile
  shells, with wireframes.
- [20-explorer-design.md](20-explorer-design.md) — how the tokens apply to the explorer: view modes,
  inspector, thumbnails, native feel.
- [03-user-journey.md](03-user-journey.md) — the per-platform tour these visuals must hold up across.
- [12-utility-standards.md](12-utility-standards.md) — the shared formatters behind the size, date
  and speed strings rendered in `--text-meta`.
- [11-validation-standards.md](11-validation-standards.md) — how errors and destructive-action
  confirmations are worded and surfaced.
- [00-system-index.md](00-system-index.md) — the master router.

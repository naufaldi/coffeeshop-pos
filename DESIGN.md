# Coffeeshop register design: espresso and black

The register is a warm off-white counter with white cards on it, near-black actions and no loud accent color. Product art sits on a neutral grey tile; status shows as soft green, amber, red or blue pills. This file is the source of truth for the look of `apps/pos`; `apps/pos/lib/ui/theme.dart` implements it and the prototype at `docs/prototypes/espresso.html` shows it.

Direction B was chosen by naufaldi from four references: American Coffee (menu and order details) for the look, Plate for status pills and cards, Fellow for the grid and order panel.

## Rules an agent follows

1. Use a token from this file, by name. Never type a new color, size, radius or duration in a widget. If a value is missing, add a token here first, with its OKLCH value and contrast check.
2. Read colors from `PaymentTheme.of(context)` (`theme.accent`, `theme.surface` …) inside Rakit-styled widgets. Use `Palette` only for values Rakit has no field for (`Palette.actionRaised`, `Palette.onActionMuted`).
3. There is exactly one primary action color: `action`, near-black. Primary buttons, the selected category chip, the selected tile outline and the tile's "+" use it. Selected counts are dark text on `surface`, not another filled action. The stepper uses muted controls and reserves `danger` for removing the last item.
4. Status is never conveyed by color alone: every pill has an icon and a word.
5. Prefer a Rakit widget to a local one. The table in [Rakit mapping](#every-token-maps-to-a-rakit-setting) says which setting carries each token; `docs/rakit-gaps.md` lists what Rakit cannot do yet. Never patch a Rakit problem here: file a `from-pos` issue and mark any workaround `// TODO(rakit#<issue>)`.

Use published Rakit components in real register flows. The current public API comes from upstream Git revision `c88a575` after v0.12.1. POS owns layout and cashier state. Rakit owns component behavior, theming, semantics and motion. Exercise both together across phone and tablet sizes, enlarged text and reduced motion. Keep a reproducible record of gaps in [Rakit UI gaps](docs/rakit-gaps.md). Avoid local clones, package patches and dependency overrides.

## Color

All values are picked in OKLCH and converted to sRGB. Neutrals share hue 55–75 at chroma ≤ 0.01, so they read warm without looking beige. Contrast is WCAG 2 relative luminance, computed from the hex values below.

| Token | OKLCH | Hex | Use |
| --- | --- | --- | --- |
| `canvas` | 0.962 0.004 75 | `#F4F2EF` | Page behind everything: menu, sidebar, app bar |
| `surface` | 0.995 0.002 75 | `#FEFDFC` | Cards, the order panel, sheets, action bar |
| `surfaceMuted` | 0.938 0.004 75 | `#ECEAE8` | Grey area behind product art, category counts, neutral pills, nav indicator |
| `outline` | 0.902 0.005 75 | `#E1DEDB` | Hairlines, card edges, product tile and category chip edges (decorative, 1.3:1) |
| `border` | 0.640 0.008 65 | `#908B87` | Edges of inputs and secondary buttons (3.3:1 on surface) |
| `ink` | 0.225 0.008 55 | `#1F1B18` | Text |
| `muted` | 0.490 0.010 60 | `#655F5B` | Secondary text, art glyphs |
| `action` | 0.235 0.010 55 | `#221D1A` | The one action color |
| `onAction` | 0.985 0.003 75 | `#FBFAF8` | Text and icons on `action` |
| `actionRaised` | 0.320 0.010 55 | `#37322E` | A raised block on `action` (launch mark) |
| `onActionMuted` | 0.760 0.010 65 | `#B6B0AB` | Secondary text on `action` |
| `success` / tint | 0.470 0.100 150 / 0.950 0.035 150 | `#296A3B` / `#DFF6E2` | Synced, online |
| `warning` / tint | 0.500 0.105 65 / 0.955 0.040 80 | `#8B5511` / `#FFEED3` | Saved on device, offline, pending |
| `danger` / tint | 0.500 0.165 27 / 0.945 0.024 25 | `#AE2E2A` / `#FDE7E5` | Failed save, needs attention |
| `info` / tint | 0.480 0.090 250 / 0.950 0.020 250 | `#32618E` / `#E5F0FC` | Syncing, notices |

### Contrast checked

| Pair | Ratio | Floor |
| --- | --- | --- |
| `ink` on `canvas` / `surface` / `surfaceMuted` | 15.3 / 16.8 / 14.3 | 4.5 |
| `muted` on `canvas` / `surface` / `surfaceMuted` | 5.6 / 6.2 / 5.2 | 4.5 |
| `onAction` on `action` | 16.0 | 4.5 |
| `onActionMuted` on `action` | 7.8 | 4.5 |
| `border` on `surface` | 3.3 | 3 (non-text) |
| `success` / `warning` / `danger` / `info` on own tint | 5.7 / 5.4 / 5.5 / 5.6 | 4.5 |
| Each status foreground on `surface` | ≥ 6.1 | 4.5 |

`outline` (1.3:1) and `surface` on `canvas` (1.1:1) are decorative separation only. A card edge is never the only cue that something is a control: each product tile has a filled "+", chips and buttons are filled when selected or primary.

Dark mode is out of scope for the demo. When it comes, mirror the neutrals and re-pick the tints per role on the same hues.

## Type

One family: Plus Jakarta Sans (Regular, SemiBold, Bold, ExtraBold; static files because Flutter does not map weight onto a variable axis). Numbers that change (prices, totals, counts, steppers) use tabular figures through `PaymentType.tabular`.

Rakit's roles are the scale. `PaymentTheme.typeScaleByShortestSide` is `{600: 1.15}`: once the window's shortest side reaches 600 dp a 15/20 row becomes 17/23; phones, phones on their side and large text keep `1`.

| Role | Phone | Tablet | Weight | Where |
| --- | --- | --- | --- | --- |
| `PosText.brand` | 18/24 | 18/24 | 800, −0.2 | Shop name in the sidebar |
| `PosText.panelTitle` | 18/24 | 22/28 | 700, −0.1 / −0.3 | "Menu", "Pesanan" |
| App bar title | 18/24 | 18/24 | 700 | Section name |
| `PaymentType.label` | 15/20 | 17/23 | 400–600 | Product names, chip labels, order lines |
| `PaymentType.caption` | 13/18 | 15/21 | 400 | Unit price, metadata |
| `AmountText` row / total | 15/20 · 20/28 | ×1.15 | 700 | Prices, line totals |
| `PaymentType.display` | 32 | ×1.15 | 700 | Launch title |

`PosText.panelTitle` drops to its phone size when the person has large text on (`armsLength`), so their scale does the job and words such as "Cappuccino" never break mid-word.

## Layout

Tablet first, landscape 1280×800 dp is the reference.

```
┌──────────┬──────────────────────────────────────┬──────────────────┐
│ Brand    │ Kasir                       [Offline]│                  │
│          │ Menu                                 │  Pesanan  4 item │
│ ▣ Kasir  │ [Semua 10] [Kopi 4] [Non-kopi 3] …    │ ┌──────────────┐ │
│   Riwayat│ ┌────┐ ┌────┐ ┌────┐                  │ │▢ Es Kopi Susu│ │
│   Demo   │ │tile│ │tile│ │tile│                  │ │  Rp36.000 −2+│ │
│          │ └────┘ └────┘ └────┘                  │ └──────────────┘ │
│          │                                      │ Total   [Bayar]  │
└──────────┴──────────────────────────────────────┴──────────────────┘
 sidebar 248   menu grid on canvas                  order card 340/380
```

- **Navigation.** All from `AdaptiveNavShell`. ≥ 840 dp wide and ≥ 500 dp tall: the sidebar, full height, brand on top, app bar over the content only (`appBarPlacement: content`). Below that, `compactNavigation: bar`: a bottom bar on phones and upright tablets, a rail on a phone on its side.
- **Split.** ≥ 720 dp wide (`splitBreakpoint`): the order is a floating white card at the right, inset 16 dp from the canvas edges, 340 dp wide under 900 dp and 380 dp above. Narrower: the order is its own step behind **Lihat pesanan**.
- **Menu filters.** The tablet title scrolls away. At 500 dp tall and above, pin the horizontally scrolling `PaymentCategoryChips` on `canvas` at their natural height. Below 500 dp, let the strip scroll away to leave room for products. Changing category shows the first matching product and keeps the order. Reselecting a category, changing quantity or rotating preserves the catalog offset within the available range.
- **Menu grid.** Tiles up to 220 dp wide on a tablet and 180 on a phone, times the text scale, each with a 4:3 picture area (`mediaAspectRatio`) and a dark "+" (`onAdd`). Every row is `PaymentProductTile.gridExtent` tall for the cell width, never an aspect ratio. Short screens and large text switch to the row layout, at least 240 dp wide times the text scale so names never break mid-word. At large tablet text sizes, scale the vertical `group` gap with the text to separate rows under the pinned strip.
- **Order panel.** Header (title, item count, outlined **Kosongkan**), then one bordered line per item: grey thumbnail (64 dp tablet, 56 phone, hidden at large text), name and `qty × unit`. Give the line total and stepper their own full-width row. Move the stepper below the price when they cannot fit side by side. Totals below, then the action bar with the total and **Bayar tunai**. Drop the cash icon when enlarged text needs room beside the total; restore it when the bar stacks.

### Spacing

Rakit's roles on an 8 dp base, through `theme.space(PaymentSpace.<role>)` only.

| Role | dp | Use here |
| --- | --- | --- |
| `inline` | 4 | Name → price, title → caption |
| `related` | 8 | Between chips, between order lines, inside a line |
| `block` | 12 | Tile padding, tile gap on a phone, thumbnail → text |
| `group` | 16 | Panel padding, tile gap on a tablet, phone gutter |
| `section` | 24 | Tablet gutter around the menu |

### Radius and elevation

| Token | dp | Use |
| --- | --- | --- |
| `radius` | 16 | Cards, product tiles, the order panel |
| `controlRadius` | 12 | Buttons, chips, thumbnails, order lines, inputs |
| `tagRadius` | 999 | Pills and badges |
| `sheetRadius` | 24 | Sheets and side sheets |

Inner radii follow outer − padding: a 12 dp line inside the 16 dp panel at 16 dp padding reads as independent, so it keeps the control radius.

Elevation has one level, `cardShadow`, for white cards on the canvas: a 1 dp contact shadow (ink at 4%) and a 16 dp ambient one offset 6 dp (ink at 6%), always with the `outline` hairline. Nothing else casts a shadow.

## Motion

Motion confirms a cause; it never decorates. All of it comes from Rakit and goes still under reduced motion.

| What | Motion | Source |
| --- | --- | --- |
| Tile press | Scale to 0.98 while held | `PaymentProductTile` (`PaymentPressScale.surface`) |
| First add to an item | Count badge fades and scales in from 0.95; outline fades in | `PaymentProductTile` |
| Chip press | Scale to 0.96 | `PaymentPressScale` |
| New order line | Fades in and rises 8 dp, once | `PaymentEnterOnce` |
| Change appears at checkout | Cross-fade | `PaymentMotion.fullWidthSwap` |
| Next step (order, pay, receipt) | Fade-rise 8 dp in, fade back | `PaymentPageTransitionsBuilder` |
| Category switch | Chip fill fades in 150 ms; the grid swaps at once | `PaymentCategoryChips` |
| Stepper count | Instant | Done many times an hour |

Durations are Rakit's: press 100 ms, quick 150 ms, enter 220 ms, exit 150 ms; enter uses ease-out. Do not add a duration or curve outside `PaymentMotion`.

## Every token maps to a Rakit setting

| Token | Rakit / Flutter setting |
| --- | --- |
| `canvas` | `PaymentTheme.canvas`, `ThemeData.scaffoldBackgroundColor`, `AppBarTheme.backgroundColor` |
| `surface` | `PaymentTheme.surface`, `ColorScheme.surface` |
| `surfaceMuted` | `PaymentTheme.surfaceMuted`, `ColorScheme.surfaceContainerHigh(est)`, nav indicator colors |
| `outline` | `PaymentTheme.outline` and `cardBorder`, `ColorScheme.outlineVariant`, `DividerThemeData.color` |
| `border` | `PaymentTheme.copyWith(border:)`, `ColorScheme.outline` |
| `ink` | `PaymentTheme.textPrimary`, `ColorScheme.onSurface` |
| `muted` | `PaymentTheme.textSecondary`, `ColorScheme.onSurfaceVariant`, `PaymentTheme.neutral.foreground` |
| `action` | `PaymentTheme.accent`, `ColorScheme.primary` |
| `onAction` | `PaymentTheme.onAccent`, `ColorScheme.onPrimary` |
| `actionRaised`, `onActionMuted` | None: `Palette` constants on the launch panel |
| `success`, `warning`, `danger`, `info` + tints | `PaymentTheme.success/warning/danger/info` as `ToneColors(foreground, container)` |
| Type family | `ThemeData.fontFamily` (every Rakit role inherits it) |
| Tablet type scale | `PaymentTheme.typeScaleByShortestSide` = `{600: 1.15}` |
| Amount weight | `PaymentTheme.amountWeight` = w700 |
| Spacing roles | `PaymentTheme.spacing` = 8 (default), read with `space(PaymentSpace.*)` |
| `radius`, `controlRadius`, `tagRadius`, `sheetRadius` | Same-named `PaymentTheme` fields |
| `cardShadow` | None: a `BoxShadow` list in `theme.dart`, used through `cardDecoration` |
| Page transition | `PageTransitionsTheme` with `PaymentPageTransitionsBuilder` |
| Breakpoints 840 / 720 | `AdaptiveNavShell.breakpoint` / `splitBreakpoint` (`wideBreakpoint`, `splitBreakpoint` in `widgets.dart`) |

## Which widget to use

| Need | Use |
| --- | --- |
| A product in the menu | `PaymentProductTile` with `media: ProductArt(category)`, `mediaAspectRatio` and `onAdd`, rows sized by `gridExtent` |
| Change a line's quantity or remove it | `PaymentQuantityStepper` with `onRemove` |
| A sale's sync state | `SyncBadge` → `PaymentSyncBadge` |
| Quick cash amounts | `PaymentAmountChoice` |
| A new order line appearing | `PaymentEnterOnce` |
| Category filter | `PaymentCategoryChips` with counts |
| App-bar sync status | `PaymentSyncBadge.connection` with `onPressed` (`SyncStatus`) |
| An empty panel | `StateMessage` with `layout: StateMessageLayout.stacked` |
| A summary beside the action bar | `PaymentSummary(showHeadline: false)` |
| A receipt whose status shows elsewhere | `PaymentReceipt(showStatus: false)` |

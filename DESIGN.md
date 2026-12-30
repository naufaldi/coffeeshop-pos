# Coffeeshop register design: espresso and black

The register uses a near-white canvas, square product photos, a white order ticket and near-black actions. Color identifies status. The photo, price and quantity tell the cashier what is in the order. This file describes the Flutter register in `apps/pos`. The earlier prototype at `docs/prototypes/espresso.html` predates the photo grid.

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
| `canvas` | 0.985 0.003 75 | `#FBFAF8` | Page behind everything: menu, rail, app bar |
| `surface` | 1 0 0 | `#FFFFFF` | Cards, the order panel, sheets, action bar |
| `surfaceMuted` | 0.938 0.004 75 | `#ECEAE8` | Grey area behind product art, category counts, neutral pills, nav indicator |
| `outline` | 0.902 0.005 75 | `#E1DEDB` | Hairlines, card edges, product tile and category chip edges (decorative, 1.3:1) |
| `border` | 0.640 0.008 65 | `#908B87` | Edges of inputs and secondary buttons (3.4:1 on surface) |
| `ink` | 0.225 0.008 55 | `#1F1B18` | Text |
| `muted` | 0.490 0.010 60 | `#655F5B` | Secondary text |
| `action` | 0.209 0 0 | `#181818` | The one action color |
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
| `ink` on `canvas` / `surface` / `surfaceMuted` | 16.4 / 17.1 / 14.3 | 4.5 |
| `muted` on `canvas` / `surface` / `surfaceMuted` | 6.0 / 6.3 / 5.2 | 4.5 |
| `onAction` on `action` | 17.0 | 4.5 |
| `onActionMuted` on `action` | 8.3 | 4.5 |
| `border` on `surface` | 3.4 | 3 (non-text) |
| `success` / `warning` / `danger` / `info` on own tint | 5.7 / 5.4 / 5.5 / 5.6 | 4.5 |
| Each status foreground on `surface` | ≥ 6.1 | 4.5 |

`outline` (1.3:1) and `surface` on `canvas` (1.0:1) are decorative separation only. A card edge is never the only cue that something is a control: each product tile has a filled "+", chips and buttons are filled when selected or primary.

Dark mode is out of scope for the demo. When it comes, mirror the neutrals and re-pick the tints per role on the same hues.

## Type

One family: Plus Jakarta Sans (Regular, SemiBold, Bold, ExtraBold; static files because Flutter does not map weight onto a variable axis). Numbers that change (prices, totals, counts, steppers) use tabular figures through `PaymentType.tabular`.

Rakit's roles are the scale. `PaymentTheme.typeScaleByShortestSide` is `{600: 1.15}`: once the window's shortest side reaches 600 dp a 15/20 row becomes 17/23; phones, phones on their side and large text keep `1`.

| Role | Phone | Tablet | Weight | Where |
| --- | --- | --- | --- | --- |
| `PosText.brand` | 18/24 | 18/24 | 800, −0.2 | Shop name in the app bar |
| `PosText.panelTitle` | 18/24 | 22/28 | 700, −0.1 / −0.3 | "Pesanan" |
| App bar title | 18/24 | 18/24 | 700 | Section name |
| `PaymentType.label` | 15/20 | 17/23 | 400–600 | Product names, chip labels, order lines |
| `PaymentType.caption` | 13/18 | 15/21 | 400 | Unit price, metadata |
| `AmountText` row / total | 15/20 · 20/28 | ×1.15 | 700 | Prices, line totals |
| `PaymentType.display` | 32 | ×1.15 | 700 | Launch title |

`PosText.panelTitle` drops to its phone size when the person has large text on (`armsLength`), so their scale does the job and words such as "Cappuccino" never break mid-word.

## Layout

The reference tablet is 1280 x 800 dp at normal text size.

- **Navigation.** Use the labeled 88 dp rail from `AdaptiveNavShell` at 840 dp and wider or below 480 dp tall. Otherwise show the bottom bar. Set the sidebar breakpoint to infinity. The register app bar holds the shop name and sync status. Start the catalog with filters.
- **Split.** At least 720 dp wide and 500 dp tall, reserve 340 dp for the white ticket and a 1 dp hairline at its leading edge. On smaller windows the order opens through **Lihat pesanan**.
- **Filters.** Pin the horizontal `PaymentCategoryChips` strip at its natural height on windows at least 500 dp tall. On shorter windows it scrolls away. A category change reveals the first match and keeps the order. Reselecting a category, changing quantity or rotating preserves scroll position within the available range.
- **Photo grid.** At default tablet scale allow four columns at 1280 dp, three at 1024 and two at 839 and 840. Reserve room for price and a 48 dp add target before choosing the column count. Target 220 dp tiles on tablets and 180 on phones, adjusted for text scale. Use `PaymentProductTile.gridExtent` with square media and two name lines. Short windows and large text use rows targeting at least 240 dp times text scale. Hide the photo when a row needs room for its label and controls.
- **Photography.** Each catalog ID maps to a bundled 512 x 512 WebP under `assets/menu/`. Use the same ID on the ticket. Fill the square with `BoxFit.cover` and clip to the control radius. Keep photos decorative so the screen reader announces the product once.
- **Ticket.** Show the item count once beside the heading and a quiet **Kosongkan** action. Separate items with hairlines. Place the name, quantity and unit price beside a 64 dp tablet or 56 dp phone thumbnail. Hide thumbnails at large text sizes. Place the stepper beside the right-aligned amount, letting the amount wrap below when necessary. The pinned action bar carries the total and **Bayar**.

### Spacing

Rakit's roles on an 8 dp base, through `theme.space(PaymentSpace.<role>)` only.

| Role | dp | Use here |
| --- | --- | --- |
| `inline` | 4 | Name → price, title → caption |
| `related` | 8 | Between chips and in split catalog gutters under 410 dp of remaining width |
| `block` | 12 | Tile padding, tile gap on a phone, thumbnail → text |
| `group` | 16 | Ticket padding, tablet column gap, phone gutter |
| `section` | 24 | Regular tablet gutter around the menu |

Use two `group` spaces (32 dp) between tablet rows to separate controls from the pinned filters after scrolling.

### Radius and elevation

| Token | dp | Use |
| --- | --- | --- |
| `radius` | 16 | Cards and product tiles |
| `controlRadius` | 12 | Standard buttons, thumbnails and inputs |
| `tagRadius` | 999 | Badges, filter chips and the ticket action |
| `sheetRadius` | 24 | Sheets and side sheets |

Scope `pillControls` to the category strip and ticket footer. It maps Rakit's control radius to the tag radius there.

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
| Breakpoints 840 / 720 | `AdaptiveNavShell.railBreakpoint` / `splitBreakpoint` (`railBreakpoint`, `splitBreakpoint` in `widgets.dart`) |

## Which widget to use

| Need | Use |
| --- | --- |
| A product in the menu | `PaymentProductTile` with `media: ProductArt(item.id)`, `mediaAspectRatio` and `onAdd`, rows sized by `gridExtent` |
| Change a line's quantity or remove it | `PaymentQuantityStepper` with `onRemove` |
| A sale's sync state | `SyncBadge` → `PaymentSyncBadge` |
| Quick cash amounts | `PaymentAmountChoice` |
| A new order line appearing | `PaymentEnterOnce` |
| Category filter | `PaymentCategoryChips` with counts |
| App-bar sync status | `PaymentSyncBadge.connection` with `onPressed` (`SyncStatus`) |
| An empty panel | `StateMessage` with `layout: StateMessageLayout.stacked` |
| A summary beside the action bar | `PaymentSummary(showHeadline: false)` |
| A receipt whose status shows elsewhere | `PaymentReceipt(showStatus: false)` |

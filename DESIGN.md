# Coffeeshop register design: cool canvas, dark rail and indigo actions

The register uses a cool off-white canvas (`#F2F3F8`), white rounded cards, isolated product photos, a dark icon rail (`#202022`), a floating white order ticket, and indigo actions (`#354CC0`). Color identifies primary actions and status. The isolated photo, muted price and inline stepper tell the cashier what is in the order. This file describes the Flutter register in `apps/pos`.

## Rules an agent follows

1. Use a token from this file, by name. Never type a new color, size, radius or duration in a widget. If a value is missing, add a token here first with its contrast check.
2. Read colors from `PaymentTheme.of(context)` (`theme.accent`, `theme.surface`, …) inside Rakit-styled widgets. Use `Palette` only for values Rakit has no field for (`Palette.rail`, `Palette.railRaised`, `Palette.railIcon`, `Palette.railIconActive`, `Palette.railLogo`, `Palette.actionTint`, `Palette.onActionTint`, `Palette.chipSelected`).
3. There is one primary action color: `action` (`#354CC0`), used for primary buttons, the outlined `+ Tambah` control, and the solid inline card stepper. The active category chip uses `chipSelected` (`#242424`) with white text. Status uses `Tones`.
4. Status is never conveyed by color alone: every pill has an icon and a word.
5. Prefer a Rakit widget to a local one. The table in [Rakit mapping](#every-token-maps-to-a-rakit-setting) says which setting carries each token; `docs/rakit-gaps.md` lists what Rakit cannot do yet. Never patch a Rakit problem here: document the gap with evidence and file a `from-pos` issue.

Use published Rakit components in real register flows. The current public API comes from upstream Git revision `c88a575` after v0.12.1. POS owns layout and cashier state. Rakit owns component behavior, theming, semantics and motion. Exercise both together across phone and tablet sizes, enlarged text and reduced motion. Keep a reproducible record of gaps in [Rakit UI gaps](docs/rakit-gaps.md). Avoid local clones, package patches and dependency overrides.

## Color

Contrast is WCAG 2 relative luminance, computed from the sRGB hex values below.

| Token | Hex | Use |
| --- | --- | --- |
| `canvas` | `#F2F3F8` | Page behind everything: menu, top bar, checkout, history, demo |
| `surface` | `#FFFFFF` | Menu cards, floating order ticket, ticket thumbnail frame, search field, sheets, white sections |
| `surfaceMuted` | `#F3F4F8` | Pill stepper background, neutral badges |
| `outline` | `#E4E5EC` | Hairlines, card edges, resting search border (decorative) |
| `border` | `#7A7C8C` | Edges of inputs and secondary buttons (4.1:1 on surface) |
| `ink` | `#19191B` | Primary text |
| `muted` | `#54535E` | Secondary text and muted prices |
| `action` | `#354CC0` | Primary indigo action (`Bayar`, `+ Tambah` outline, solid card stepper) |
| `onAction` | `#FFFFFF` | Text and icons on `action` and `chipSelected` |
| `actionTint` | `#DDDFF7` | Operator avatar background (`KT`) and bottom-nav active pill |
| `onActionTint` | `#2E398F` | Text on `actionTint` |
| `rail` | `#202022` | Dark navigation rail and launch brand panel |
| `railRaised` | `#2C2D33` | Raised coffee mark container on `rail` |
| `railIcon` | `#BBBCC3` | Inactive rail icons and muted text on `rail` |
| `railIconActive` | `#FFFFFF` | Active rail icon, left active indicator bar, launch title |
| `railLogo` | `#798AFF` | Coffee mark on `rail` |
| `chipSelected` | `#242424` | Active category pill fill |
| `success` / tint | `#296A3B` / `#DFF6E2` | Synced, online |
| `warning` / tint | `#8B5511` / `#FFEED3` | Saved on device, offline, pending |
| `danger` / tint | `#AE2E2A` / `#FDE7E5` | Failed save, needs attention |
| `info` / tint | `#32618E` / `#E5F0FC` | Syncing, notices |

### Contrast checked

| Pair | Ratio | Floor |
| --- | --- | --- |
| `ink` on `canvas` / `surface` / `surfaceMuted` | 15.8 / 17.5 / 15.9 | 4.5 |
| `muted` on `canvas` / `surface` / `surfaceMuted` | 6.9 / 7.7 / 7.0 | 4.5 |
| `onAction` on `action` | 7.3 | 4.5 |
| `action` on `surface` | 7.3 | 4.5 |
| `onActionTint` on `actionTint` | 7.9 | 4.5 |
| `railIcon` on `rail` | 8.9 | 4.5 |
| `railIconActive` on `rail` | 16.1 | 4.5 |
| `railLogo` on `rail` | 5.8 | 4.5 |
| `onAction` on `chipSelected` | 15.3 | 4.5 |
| `border` on `surface` | 4.1 | 3 (non-text) |
| `success` / `warning` / `danger` / `info` on own tint | ≥ 5.4 | 4.5 |

Dark mode is out of scope for the demo.

## Type

One family: Plus Jakarta Sans (Regular, SemiBold, Bold, ExtraBold; static files because Flutter does not map weight onto a variable axis). Numbers that change (prices, totals, counts, steppers) use tabular figures through `PaymentType.tabular`.

Rakit's roles are the scale. `PaymentTheme.typeScaleByShortestSide` is `{600: 1.15}`: once the window's shortest side reaches 600 dp a 15/20 row becomes 17/23; phones, phones on their side and large text keep `1`.

| Role | Phone | Tablet | Weight | Where |
| --- | --- | --- | --- | --- |
| `PosText.brand` | 18/24 | 18/24 | 800, −0.2 | Compact brand headings |
| `PosText.panelTitle` | 18/24 | 22/28 | 700, −0.2 / −0.4 | "Detail pesanan", section headers |
| App bar title | 18/24 | 18/24 | 700 | Secondary routes |
| `PaymentType.label` | 15/20 | 17/23 | 400–600 | Product names, chip labels, order lines |
| `PaymentType.caption` | 13/18 | 15/21 | 400 | Unit price (`/ gelas`, `/ porsi`), metadata |
| `AmountText` row / total | 15/20 · 20/28 | ×1.15 | 400 / 700 | Muted card prices, bold line totals |
| `PaymentType.display` | 32 | ×1.15 | 700 | Launch title |

`PosText.panelTitle` drops to its phone size when large text is active (`armsLength`), so the user's own scale does the work without mid-word breaks.

## Layout

The reference tablet is 1280 × 800 dp at normal text size.

- **Navigation.** Show a dark icon rail (`#202022`, 76 dp at `>= 1100` dp and 64 dp otherwise) below the top status bar inset (keeping light `canvas` behind the system status bar so dark system clock/icons stay legible on both the register and launch screens) when width is at least 840 dp or height is below 480 dp. Place the indigo coffee mark at top, grid (`Kasir`) and receipt (`Riwayat`) below with a 4 dp white left active indicator and a visible white focus outline on keyboard focus, and `Demo` pinned to the bottom. On portrait phones and narrow tall windows show a white bottom navigation bar. Keep body scroll position, search focus and widget state stable across rotation with persistent `GlobalKey`s.
- **Top bar.** On `Kasir`, show a white `PaymentTextField.search` (`Cari menu`, max width 420 dp, radius 14 dp) on the left and `SyncStatus` plus the `KT` / `Kasir tamu` / `Coffeeshop` operator badge on the right. Collapse the operator text below 820 dp content width and hide the operator badge below 600 dp or at large text so search and sync stay accessible.
- **Split.** At least 720 dp wide and 500 dp tall, show the floating white rounded order ticket (`344` dp wide with `24` dp margin and `24` dp internal padding at `>= 1000` dp; `316` dp wide with `16` dp margin and `16` dp padding on narrower split tablets or at large text). On phones and short landscape windows the order opens as its own step through **Lihat pesanan**.
- **Filters.** Pin a compact horizontal `PaymentCategoryChips` strip (`Semua menu`, `Kopi`, `Non-kopi`, `Makanan`, no counts, dark `#242424` active pill) when height is at least 500 dp; scroll away on shorter windows. Category or search changes jump catalog scroll to 0; retapping the active category preserves scroll position. Empty search results show `StateMessage` and a **Tampilkan semua menu** reset action.
- **Menu grid (Galeri).** Lazy `SliverGrid.builder` with extents sized from actual catalog names, constraints and font scale: 3 columns at 1280 dp (showing two complete rows including all 6 action buttons above the gesture inset), 2 columns on narrower tablets and phones, and a responsive row fallback (`SliverList`) on short screens (`< 500` dp) or large text (`>= 150%`). Presentation orders featured items first (`Es Kopi Susu`, `Roti Bakar Cokelat`, `Matcha Latte`, `Cappuccino`, `Es Teh Lemon`, `Pisang Goreng`, then remaining fixture items) without modifying the versioned catalog fixture. Each airy white rounded card (`16` dp padding when cell width is at least 220 dp, `12` dp on narrower cards) shows an isolated `BoxFit.contain` product photo (`108–204` dp, growing with viewport height on taller tablets and expanding vertical whitespace once usable catalog height reaches 760 dp), semibold name (`-0.25` tracking), muted tabular price, and a full-width 48 dp outlined indigo `+ Tambah` button swapping to a solid indigo inline `- / qty / +` stepper (capped at 99).
- **Photography.** Each catalog ID maps to a bundled isolated WebP under `assets/menu/`. Use `BoxFit.contain` and `excludeFromSemantics: true` so the surrounding control announces the product once.
- **Ticket.** Floating white rounded card titled **Detail pesanan** (pinned above the scrolling line list on split tablets at normal text) with a close (`×`) icon that opens a confirmation dialog before clearing. Each line shows a white (`surface`) rounded thumbnail (`68` dp on wide split tickets, `56` dp on narrower tickets and phones, 4 dp inner padding, `outline` hairline, hidden at large text), name, right-aligned tabular line total, muted unit price (`Rp… / gelas` or `Rp… / porsi`), a `#F3F4F8` pill stepper (`- / qty / +`) and a per-line remove (`trash`) button. The fixed footer shows **Jumlah item**, **Total**, and a full-width indigo **Bayar** button with a leading arrow (`→ Bayar` for now; see `docs/rakit-gaps.md`).

### Spacing

Rakit's roles on an 8 dp base, through `theme.space(PaymentSpace.<role>)` only.

| Role | dp | Use here |
| --- | --- | --- |
| `inline` | 4 | Name → price, title → caption |
| `related` | 8 | Between chips, compact gutters, summary rows |
| `block` | 12 | Card grid gap, card internal spacing, thumbnail → text |
| `group` | 16 | Ticket padding, phone gutter, compact split margin |
| `section` | 24 | Wide tablet catalog gutter, checkout/receipt card padding |

### Radius and elevation

| Token | dp | Use |
| --- | --- | --- |
| `radius` | 20 | Menu cards, floating order ticket, white section cards |
| `controlRadius` | 12 | Buttons, inline card stepper, thumbnails, inputs |
| `searchRadius` | 14 | Top search field (`PaymentFieldTheme`) |
| `tagRadius` | 999 | Category pills, pill stepper, status badges |
| `sheetRadius` | 24 | Sheets and side sheets |

Elevation is minimal: `cardShadow` uses a subtle 1 dp contact shadow (`#19191B` at 3%) and a soft 12 dp ambient shadow (`#19191B` at 4%) paired with the `outline` hairline.

## Motion

Motion confirms a cause; it never decorates. All of it comes from Rakit (`PaymentMotion`, `PaymentPressScale`, `PaymentEnterOnce`, `PaymentPageTransitionsBuilder`) and goes still under reduced motion (`MediaQuery.disableAnimations`).

## Every token maps to a Rakit setting

| Token | Rakit / Flutter setting |
| --- | --- |
| `canvas` | `PaymentTheme.canvas`, `ThemeData.scaffoldBackgroundColor`, `AppBarTheme.backgroundColor` |
| `surface` | `PaymentTheme.surface`, `ColorScheme.surface`, `PaymentFieldTheme.fillColor` (search) |
| `surfaceMuted` | `PaymentTheme.surfaceMuted`, `ColorScheme.surfaceContainerHigh(est)` |
| `outline` | `PaymentTheme.outline` and `cardBorder`, `ColorScheme.outlineVariant`, `DividerThemeData.color` |
| `border` | `PaymentTheme.copyWith(border:)`, `ColorScheme.outline` |
| `ink` | `PaymentTheme.textPrimary`, `ColorScheme.onSurface` |
| `muted` | `PaymentTheme.textSecondary`, `ColorScheme.onSurfaceVariant`, `PaymentTheme.neutral.foreground` |
| `action` | `PaymentTheme.accent`, `ColorScheme.primary` |
| `onAction` | `PaymentTheme.onAccent`, `ColorScheme.onPrimary` |
| `rail`, `railRaised`, `railIcon`, `railIconActive`, `railLogo` | `Palette` constants on the dark rail and launch panel |
| `actionTint`, `onActionTint` | `ColorScheme.primaryContainer` / `onPrimaryContainer`, `Palette` on operator avatar & bottom nav |
| `chipSelected` | Scoped `PaymentTheme.accent` in `categoryChipTheme` for `PaymentCategoryChips` |
| `success`, `warning`, `danger`, `info` + tints | `PaymentTheme.success/warning/danger/info` as `ToneColors(foreground, container)` |
| Type family | `ThemeData.fontFamily` (`PlusJakartaSans`) |
| Tablet type scale | `PaymentTheme.typeScaleByShortestSide` = `{600: 1.15}` |
| Amount weight | `PaymentTheme.amountWeight` = `w700` |
| `radius`, `controlRadius`, `tagRadius`, `sheetRadius` | Same-named `PaymentTheme` fields (20 / 12 / 999 / 24) |
| `searchRadius` | Scoped `PaymentFieldTheme.borderRadius` = `BorderRadius.circular(14)` |
| Page transition | `PageTransitionsTheme` with `PaymentPageTransitionsBuilder` |
| Breakpoints 840 / 720 | `railBreakpoint` / `splitBreakpoint` in `widgets.dart` |

## Which widget to use

| Need | Use |
| --- | --- |
| Search menu | `PaymentTextField.search` scoped with `searchFieldTheme` |
| Category filter | `PaymentCategoryChips` (no counts) scoped with `categoryChipTheme` |
| Menu card controls | `PaymentButton` (outlined indigo `+ Tambah`) + `PaymentIconButton` (solid indigo inline stepper) |
| Ticket line controls | `PaymentIconButton` (pill stepper + per-line trash) + `AmountText` + `PaymentEnterOnce` |
| A sale's sync state | `SyncBadge` → `PaymentSyncBadge` |
| Quick cash amounts | `PaymentAmountChoice` |
| App-bar sync status | `PaymentSyncBadge.connection` with `onPressed` (`SyncStatus`) |
| An empty panel or empty search | `StateMessage` with `layout: StateMessageLayout.stacked` |
| A summary beside the action bar | `PaymentSummary(showHeadline: false)` |
| A receipt whose status shows elsewhere | `PaymentReceipt(showStatus: false)` |
| History list | `PaymentCollection` + `PaymentRecordCard(openWholeCard: true)` |

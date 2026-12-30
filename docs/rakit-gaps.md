# Rakit UI gaps found while building the register

Building the Coffeeshop register on Rakit UI shows where the kit fits a point-of-sale app and where it still falls short. The [pinned revision](../apps/pos/pubspec.yaml) includes the product count, stepper, confirmation and navigation body-state updates after `v0.12.1`. Older sections record what earlier releases lacked.

The rule: POS never patches, forks or copies Rakit code. Each Rakit problem gets a [`from-pos` issue](https://github.com/naufaldi/flutter_ui_payment/issues?q=label%3Afrom-pos) with a repro and screenshot (images in `docs/rakit-issues/`). When POS cannot run without a workaround, the workaround is marked `// TODO(rakit#<issue>)` and removed when the fixing release is pinned.

## On Rakit main `c88a575` (after 0.12.1)

### `AdaptiveNavShell` rail slot and theme limits

Reproduced on `rakit_ui` Git revision `c88a5753b07f7e3eec8e7a698b11ed8f3969978e` (`lib/src/navigation/navigation.dart`). The tablet register shell needs a full-height 64–76 dp dark icon rail (`#202022`) beside the top search bar, with a top brand mark (`Icons.coffee_outlined` in `#798AFF`), primary destinations (`Kasir`, `Riwayat`) with a 4 dp white left active bar, and a bottom-pinned destination (`Demo`).

Expected: `AdaptiveNavShell` allows configuring rail width, rail surface/foreground theme, top brand header, bottom-pinned footer destination, start-edge active indicator, and `appBarPlacement: content` (or header inside content column) while the rail is active.

Actual: When `compactNavigation == AdaptiveNavCompactNavigation.bar` and `breakpoint == double.infinity`, `_AdaptiveNavShellState` forces `placement = AdaptiveNavAppBarPlacement.full` (app bar spans above the rail) and renders `_NavRail` with a hardcoded `width: 88` and `ColoredBox(color: theme.surface)`. `_NavRail` ignores `sidebarHeader` and `sidebarFooter`, renders every item in a single `ListView` with stacked icon-over-label `_NavDestination` cells and a muted pill indicator, and offers no rail color/width/slot parameters.

POS composition: `apps/pos/lib/ui/register_shell.dart` composes the dark rail, white bottom navigation bar, persistent body `GlobalKey`, and top bar using public Rakit primitives (`PaymentPressScale`, `PaymentTextField.search`, `PaymentSyncBadge`, `PaymentTheme`, `PaymentType`, `PaymentLocalizations`). Upstream `from-pos` issue pending filing.

### `PaymentProductTile` has no full-width footer / inline stepper slot

Reproduced on `rakit_ui` Git revision `c88a5753b07f7e3eec8e7a698b11ed8f3969978e` (`lib/src/commerce/commerce.dart`). The cashier menu cards show an isolated product photo (`BoxFit.contain`), product name, muted price, and a full-width 48 dp footer control that swaps between an outlined indigo `+ Tambah` button and a solid indigo inline `- / quantity / +` stepper.

Expected: `PaymentProductTile` exposes a full-width footer action slot (or inline stepper mode) and optional `BoxFit` / transparent media container without forcing a top-right count badge and a 36 dp circular `+` button beside the price.

Actual: `PaymentProductTile` hardcodes `_AddButton` (a 36 dp circular `IconButton` on the price row) and `_CountBadge` (in the media corner), paints `tint ?? theme.surfaceMuted` behind `media`, and offers no footer slot or inline decrement/stepper control.

POS composition: `apps/pos/lib/ui/menu_screen.dart` composes `_MenuGridCard` / `_MenuRowCard` from public Rakit controls (`PaymentButton`, `PaymentIconButton`, `AmountText`, `PaymentTheme`, `PaymentType`, `PaymentLocalizations`) without cloning kit internals. Upstream `from-pos` issue pending filing.

### `PaymentButton` has no trailing icon placement

Reproduced on `rakit_ui` Git revision `c88a5753b07f7e3eec8e7a698b11ed8f3969978e` (`lib/src/controls/buttons.dart`). The ticket's primary **Bayar** CTA in the `2-kasir.html` design places a forward arrow after the label (`Bayar →`).

Expected: `PaymentButton` supports placing `icon` at the trailing end of the label (for example via an icon-alignment parameter) while keeping Rakit's press scale, focus ring, loading state and sizing.

Actual: `PaymentButton` always renders `icon` on the leading side (`→ Bayar`) and exposes no trailing-icon parameter.

POS usage: `apps/pos/lib/ui/menu_screen.dart` keeps `PaymentButton(label: 'Bayar', icon: Icons.arrow_forward)` with the leading arrow rather than cloning button internals. Upstream `from-pos` issue pending filing.

### Category labels briefly blend into the chip fill

Reproduced with Flutter 3.44.6 and `rakit_ui` Git revision `c88a5753b07f7e3eec8e7a698b11ed8f3969978e`. A cashier switching from **Semua** to **Makanan** should be able to read both labels throughout the change. The label colors switch immediately while the fills animate from the previous selection. This also occurs outside the POS scroll layout.

To reproduce in a widget test, use the POS `buildTheme()` in a Material app and render `PaymentCategoryChips` with Semua (10) and Makanan (3). Start at index 0, update `selectedIndex` in `onSelected`, settle, then tap Makanan by touch. Pump once without advancing time, then advance to each elapsed time below. Repeat with `MediaQueryData(disableAnimations: true)`.

The probe read each label's rendered `RichText` color and its enclosing animated box's current solid fill. Contrast uses (lighter luminance + 0.05) / (darker luminance + 0.05). The first frame pairs `#1F1B18` with `#221D1A` on Semua and `#FBFAF8` with `#FEFDFC` on Makanan.

| Elapsed since selection | Semua | Makanan | Reduced motion, Semua / Makanan |
| --- | --- | --- | --- |
| 0 ms | 1.02:1 | 1.03:1 | 16.83:1 / 15.99:1 |
| 16 ms | 4.13:1 | 2.55:1 | 16.83:1 / 15.99:1 |
| 32 ms | 9.04:1 | 6.15:1 | 16.83:1 / 15.99:1 |
| 150 ms | 16.83:1 | 15.99:1 | 16.83:1 / 15.99:1 |

Upstream `from-pos` issue pending filing. No POS workaround or known fixing release. Link the issue, fix and release here when available. After upgrading, repeat the frame samples and the register category tests in both motion modes.

### Navigation state

`AdaptiveNavShell` keeps the body mounted when the layout crosses between the bottom bar, rail and sidebar ([#452](https://github.com/naufaldi/flutter_ui_payment/issues/452)), so rotating no longer returns the menu or history to the top. The pixel offset is kept (clamped to the new extent), not the same item in view, because column counts change; the cart was already host-owned and survives as before. POS covers this with rotation tests in `layout_test.dart` (menu and cart at 200% text on a phone, history on a tablet, each rotating away and back).

## On Rakit 0.12.1

`PaymentReceipt` gives the selectable transaction ID a 48 dp minimum target even without a copy button ([#441](https://github.com/naufaldi/flutter_ui_payment/issues/441)). The POS tablet test runs the standard Android tap-target check with no exception for `ID transaksi`. This release also fixes the selectable `PaymentCode` value ([#444](https://github.com/naufaldi/flutter_ui_payment/issues/444)); POS does not use that widget.

## On Rakit 0.12.0

Rakit chooses the rail below 480 dp without a POS breakpoint override ([#430](https://github.com/naufaldi/flutter_ui_payment/issues/430)). The category filter uses `chipKey` in widget tests ([#431](https://github.com/naufaldi/flutter_ui_payment/issues/431)), and row tiles center their name and price in taller grid cells ([#432](https://github.com/naufaldi/flutter_ui_payment/issues/432)). History uses `openWholeCard` with a read-only amount and status badges ([#433](https://github.com/naufaldi/flutter_ui_payment/issues/433)).

Still open on 0.12.0 (fixed in 0.12.1):

| Problem | Issue | What POS did on 0.12.0 |
| --- | --- | --- |
| `PaymentReceipt` made the transaction ID a selectable long-press target only 23 dp tall, below Android's 48 dp minimum | [#441](https://github.com/naufaldi/flutter_ui_payment/issues/441) | The tablet tap-target check skipped that one node |

## On Rakit 0.11.0

0.11.0 closed most of what 0.10.0 lacked, and the app switched to the kit's version:

| Was local or missing on 0.10.0 | Now from Rakit 0.11.0 |
| --- | --- |
| Git dependency on tag `v0.10.0` | `rakit_ui: 0.11.0` from pub.dev |
| `CategoryChip` in `widgets.dart` with the warm `chip` count | `PaymentCategoryChips` with counts; the selected chip is filled in the dark action color |
| `SyncStatusButton` on `PaymentBadge` | `PaymentSyncBadge.connection` with `label` (short text) and `onPressed` (opens the sync sheet) |
| Material `NavigationBar` and `NavigationRail` | `AdaptiveNavShell(compactNavigation: bar, railBreakpoint:)` |
| `MaterialApp.builder` swapping `typeScale` by width and large text | `PaymentTheme.typeScaleByShortestSide: {600: 1.15}` |
| Category glyph on a 48 dp block | `PaymentProductTile.mediaAspectRatio` (4:3 picture area) |
| Whole tile as the only add target | `PaymentProductTile.onAdd`, a dark "+" with its own 48 dp target |
| Grid row height recomputed from Rakit's internal sizes | `PaymentProductTile.gridExtent` |
| Tiles edged in the 3:1 input `border` | `PaymentTheme.cardBorder` set to the `outline` hairline |
| Tests found a cash amount by its text | `PaymentAmountChoice.cellKey` |

Problems still open on 0.11.0 (fixed in 0.12.0):

| Problem | Issue | What POS did on 0.11.0 |
| --- | --- | --- |
| `AdaptiveNavShell` picks the sidebar by width alone, so a phone on its side (915×412 dp) gets the full sidebar instead of the rail | [#430](https://github.com/naufaldi/flutter_ui_payment/issues/430) | Passes `breakpoint: double.infinity` under 500 dp tall (`register_shell.dart`, `TODO(rakit#430)`) |
| `PaymentCategoryChips` cannot key a single chip | [#431](https://github.com/naufaldi/flutter_ui_payment/issues/431) | The test finds the chip by its spoken label (`register_flow_test.dart`, `TODO(rakit#431)`) |
| The row layout of `PaymentProductTile` sits at the top of a `gridExtent` row when the name takes one line, leaving an empty band below | [#432](https://github.com/naufaldi/flutter_ui_payment/issues/432) | Nothing; the band shows at large text and on short screens |
| `PaymentRecordCard.onOpen` misses the amount and footer (first seen on 0.9.0) | [#433](https://github.com/naufaldi/flutter_ui_payment/issues/433) | An outer `GestureDetector` opens the receipt (`history_screen.dart`, `TODO(rakit#433)`) |

## On Rakit 0.10.0 (espresso redesign)

The espresso and black redesign (`DESIGN.md`) moved the app to Rakit 0.10.0 and replaced local widgets with the kit's:

| Was local | Now from Rakit |
| --- | --- |
| `ProductTile`, `_Pressable`, `_CountBadge` | `PaymentProductTile` |
| `QuantityStepper` | `PaymentQuantityStepper` with `onRemove` |
| `SyncBadge` on `PaymentBadge` | `PaymentSyncBadge` (the app's `SyncBadge` only maps the state) |
| Quick-amount `Wrap` of buttons | `PaymentAmountChoice` |
| `EnterRise` | `PaymentEnterOnce` |
| `_RakitPageTransitions` | `PaymentPageTransitionsBuilder` |
| `scaffoldBackgroundColor` only | `PaymentTheme.canvas` too |
| App-only `PosText.productName` | `PaymentTheme.typeScale` (1.15 on tablets) |
| Brand under a full-width app bar | `AdaptiveNavShell(appBarPlacement: content, splitBreakpoint:)` |
| `PaymentQuote(id: 'cart', expiresAt: DateTime(9999))` | `PaymentQuote` without either |
| Total shown twice at checkout | `PaymentSummary(showHeadline: false)` |
| Two status bands on a receipt | `PaymentReceipt(showStatus: false)` |
| Start-aligned empty order | `StateMessage(layout: stacked)` |

Problems hit on 0.10.0. All but the record card target ([#433](https://github.com/naufaldi/flutter_ui_payment/issues/433)) are fixed in 0.11.0.

| Problem | What the app needed | What the app did instead | Suggested Rakit change |
| --- | --- | --- | --- |
| 0.10.0 is tagged but pub.dev still serves 0.9.0 | The release that has the POS widgets | `rakit_ui` as a git dependency on tag `v0.10.0` | Publish 0.10.0 to pub.dev |
| `PaymentProductTile` media slot is a fixed 48 dp square | A large product photo on a grey tile, as in the references | Category glyph on a 48 dp grey block (`ProductArt`) | A `stacked` layout with a full-width media area, such as a `mediaAspectRatio` |
| `PaymentProductTile` has no visible add control | The dark "+" button of the references | The whole tile adds one, with the count badge as feedback | An optional trailing add button |
| `PaymentProductTile` draws its edge in `theme.border`, the 3:1 input edge | A hairline card edge, as on the order lines | Kept the heavier edge; lightening `border` would weaken input edges | Use `outline` for the resting edge (the selected ring already marks state), or take an edge color |
| `PaymentProductTile` sizes to content but a grid needs a fixed row height | Rows that fit two name lines at any text size | The app recomputes the tile's height from Rakit's internal sizes (12 dp padding, 48 dp media, 15/20 label, 1 dp border) | Expose the tile's intrinsic height for a text scale, or a sliver grid that sizes rows to content |
| Still no selectable chip with a count | Category chips with counts and one highlighted | `CategoryChip` in `widgets.dart` | A single-select chip with a count slot |
| `PaymentAmountChoice` cells take no key | Tests that tap one amount | Tests find the cell's text inside the choice | Key each cell from its option, or document the text finder |
| `PaymentSyncBadge` has no connection states | An app-bar chip for offline, online and pending count | `SyncStatusButton` on `PaymentBadge` | An app-bar status chip that opens a details sheet |
| `typeScale` is a fixed theme value | 1.15 on tablets, 1 on phones and at large text | `MaterialApp.builder` swaps the theme extension by width and `PaymentType.isLarge` | A width-aware default, or document the builder pattern |
| `AdaptiveNavShell` still puts phone navigation in a drawer | A bottom bar on phones | Material `NavigationBar` and `NavigationRail` | A bottom-navigation mode |

## Found on 0.9.0

## Used from Rakit

`PaymentButton`, `PaymentBanner`, `PaymentBadge`, `AmountText`, `Money` and `MoneyFormat`, `PaymentCurrencyField`, `PaymentActionBar`, `PaymentPropertyList`, `PaymentReceipt`, `PaymentRecordCard`, `PaymentSection`, `PaymentSwitch`, `PaymentIconButton`, `PaymentSheet` with `showPaymentSheet` and `showPaymentSideSheet` (tablet), `showPaymentConfirmDialog`, `AdaptiveNavShell` with `sidebarHeader` (tablet sidebar), `PaymentTabs` (menu categories), `PaymentSummary` and `PaymentQuote` (checkout), `PaymentStepIndicator` (checkout and receipt), `StatusHeader` (receipt sync state), `PaymentMotion` (curves, durations, `fadeRise`, `fadeScale`, `fullWidthSwap`), `StateMessage`, `PaymentType` and `PaymentTheme`.

The app's look lives in `apps/pos/lib/ui/theme.dart`: the palette is set through `PaymentTheme.copyWith` and the font through `ThemeData.fontFamily`, which every Rakit role inherits.

### Gaps

| Gap | What the app did | Suggested Rakit addition |
| --- | --- | --- |
| No product or catalog tile with an add action and a quantity indicator | `ProductTile` in a `SliverGrid` | A selectable product card with price, image or icon slot and a count |
| No quantity stepper | `QuantityStepper` from two `PaymentIconButton`s | A stepper with 48 dp targets, a remove state at 1 and min/max |
| No status for local versus synced records; `TransactionRecord` only carries `PaymentStatus` | `SyncBadge` on `PaymentBadge` | A sync or upload state vocabulary (saved on device, syncing, synced, needs attention) |
| No compact connection or sync indicator for an app bar | `SyncStatusButton` | An app-bar status chip that opens a details sheet |
| `AdaptiveNavShell` puts phone navigation in a drawer | Material `NavigationBar` on phones | A bottom-navigation mode for the narrow layout |
| No single-select filter chips; `PaymentChip` is for applied filters | `PaymentTabs` since the tablet redesign | Selectable category chips, for filters that are not views |
| No quick-amount tender buttons, and `PaymentCurrencyField` has no controller, so a quick amount resets the field through a new key | `PaymentButton` row and a keyed field | Preset amount chips, and a controller or value on `PaymentCurrencyField` |
| `PaymentReceipt` always says **Pembayaran berhasil**, with no cash tendered or change rows and no status slot | Extra `PaymentPropertyList` and banner below the receipt | Optional title, extra rows and a status slot for cash receipts |
| `PaymentEmptyMessage` is data, not a widget, and there is no standalone empty-state widget for a panel | `StateMessage` | Document `StateMessage` as the empty-state widget, or make `PaymentEmptyMessage` render |
| The `tabular` text extension and `ViewFooter` are not exported | `PaymentType.tabular(style)` and a plain sheet footer | Export them, or document the public alternatives |
| `PaymentRecordCard.onOpen` covers only the title block, so tapping the amount or footer does nothing; at large text the stacked amount leaves a dead band in the middle of the card | An outer `GestureDetector` on the history cards, with Rakit's `onOpen` kept for focus and TalkBack | Make the whole card the open target |
| `AdaptiveNavShell` has no rail for short landscape phones | Material `NavigationRail` when the phone is in landscape | A rail mode for compact-height layouts |
| No compact label for status chips on narrow app bars | A short visible label with the full text as the spoken label | A short label next to the full semantic label |

### Found in the tablet redesign

Restyling the register for a counter tablet (color, layout, type, motion) used more of the kit and hit these. None is fixed in Rakit here; each says what the app needed and what it did instead.

| Problem | What the app needed | What the app did instead | Suggested Rakit change |
| --- | --- | --- | --- |
| `PaymentType` has fixed sizes (15 sp labels, 17 sp titles) and no scale or density | Larger product names, panel titles and prices read from arm's length on a tablet | App-owned `PosText` styles in `theme.dart` for product names and panel titles; Rakit text keeps its phone sizes, so the ticket, summary and receipt rows stay 15 sp on the tablet | A type scale or a `PaymentDensity.comfortable` / `large` on `PaymentTheme` that every role follows |
| `PaymentSection` title, `PaymentReceipt` title and the action-bar total have no style hook | One heading size across a two-column screen | Used `PaymentSection` for both checkout panels so they match each other, but they cannot match the app's 22 sp panel titles elsewhere | Let section titles follow the type scale above, or take a `titleStyle` |
| `AmountText.style` accepts color and decoration only | A 17 sp price on a phone tile, between `row` (15) and `large` (20) | `AmountTextVariant.large` on tablet tiles, `row` on phones | A size between row and large, or honour `fontSize` |
| `AdaptiveNavShell` always draws a full-width `AppBar` above the sidebar | The brand at the top-left of a full-height sidebar | Brand in `sidebarHeader` under the app bar, and the app bar title changed to the section name (`Kasir`) so it does not repeat the brand | An option to put the title and actions inside the body column, so the sidebar runs full height |
| `AdaptiveNavShell` ties the sidebar and the content split to one breakpoint | A tablet held upright (800 dp) should keep the bottom bar but still show the menu beside the order | App-side `isSplit` (720 dp) for the menu and ticket, separate from the 840 dp sidebar breakpoint | Document that pattern, or expose the shell's current mode to the body |
| No product or catalog tile (still) | Category tint, price, count badge, press feedback | `ProductTile` with `_Pressable` (0.97 scale on `PaymentMotion.press`) and `_CountBadge` (`PaymentMotion.fadeScale`) | A selectable product card with a media slot, count and built-in press feedback |
| No press feedback on non-button surfaces | Tiles that confirm a tap | A local `Listener` + `AnimatedScale` using Rakit's `pressedScale` value and `press` duration | Export the kit's internal press wrapper (`PaymentPressable`) |
| No enter animation for a list item that appears | New order lines that rise in once | `EnterRise` in `widgets.dart`: an `AnimationController` driving `PaymentMotion.fadeRise` | A `PaymentMotion.enterOnce` widget, or animated insertion in `PaymentList` |
| No page transition from Rakit | Screen pushes that match the kit's 8 dp fade-rise | A `PageTransitionsBuilder` in `theme.dart` around `PaymentMotion.fadeRise` (220 ms in, 150 ms back, none under reduced motion) | Ship `PaymentPageTransitionsBuilder` |
| `PaymentQuote` requires `expiresAt` and an `id` | A cash cart summary that never expires | `expiresAt: DateTime(9999)` and `id: 'cart'` | Make `expiresAt` optional, or add a lightweight `PaymentSummary.lines` constructor |
| `PaymentSummary` always shows the 32 sp display total above the lines at normal text | A compact recap next to the tender panel; the action bar already shows the total | Kept it, so the total appears twice on checkout | A flag to hide the headline total |
| `PaymentReceipt` still hard-codes **Pembayaran berhasil** in a green status band | Its own status (saved on device, syncing, synced) | A `StatusHeader` beside the receipt on tablets and above it on phones, so a tablet receipt shows two status bands | Optional title and tone, or a status slot (also listed above) |
| `PaymentStepIndicator` can't be `const` (its assert reads `steps.length`) | `const` step lists for the analyzer | Non-const instances | Move the check out of the const constructor's initializer |
| `StateMessage` lays the icon beside the text and aligns to the start | A centred empty state in the order ticket | Kept it centred in the panel as a block; the text stays start-aligned | A centred, stacked layout option for panel empty states |
| Quick-amount buttons: `PaymentButtonGroup` allows one primary and stacks the emphasized one first when it overflows | A row of tender amounts with one selected | A `Wrap` of `PaymentButton`s, primary for the selected amount; on a 360 dp phone the third amount wraps to a second row | A segmented single-select control, or a selectable amount chip |
| No `PaymentTheme` field for the page canvas | A canvas darker than the card surface | `ThemeData.scaffoldBackgroundColor` and app-bar colors set outside Rakit | A `canvas` token, so kit sheets and panels can contrast with it |

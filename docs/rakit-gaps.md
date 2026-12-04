# Rakit UI gaps found while building the register

Building the Coffeeshop register UI on Rakit UI 0.9.0 showed where the kit fits a point-of-sale app and where the app had to fill in. Each gap below is built locally in `apps/pos/lib/ui/widgets.dart` on Rakit tokens, and is a candidate for an issue on [flutter_ui_payment](https://github.com/naufaldi/flutter_ui_payment).

## Used from Rakit

`PaymentButton`, `PaymentBanner`, `PaymentBadge`, `AmountText`, `Money` and `MoneyFormat`, `PaymentCurrencyField`, `PaymentActionBar`, `PaymentPropertyList`, `PaymentReceipt`, `PaymentRecordCard`, `PaymentSection`, `PaymentSwitch`, `PaymentIconButton`, `PaymentSheet` with `showPaymentSheet`, `showPaymentConfirmDialog`, `AdaptiveNavShell` (tablet sidebar), `StateMessage` and `PaymentTheme`.

## Gaps

| Gap | What the app did | Suggested Rakit addition |
| --- | --- | --- |
| No product or catalog tile with an add action and a quantity indicator | `ProductTile` in a `SliverGrid` | A selectable product card with price, image or icon slot and a count |
| No quantity stepper | `QuantityStepper` from two `PaymentIconButton`s | A stepper with 48 dp targets, a remove state at 1 and min/max |
| No status for local versus synced records; `TransactionRecord` only carries `PaymentStatus` | `SyncBadge` on `PaymentBadge` | A sync or upload state vocabulary (saved on device, syncing, synced, needs attention) |
| No compact connection or sync indicator for an app bar | `SyncStatusButton` | An app-bar status chip that opens a details sheet |
| `AdaptiveNavShell` puts phone navigation in a drawer | Material `NavigationBar` on phones | A bottom-navigation mode for the narrow layout |
| No single-select filter chips; `PaymentChip` is for applied filters | Material `ChoiceChip` | Selectable category chips |
| No quick-amount tender buttons, and `PaymentCurrencyField` has no controller, so a quick amount resets the field through a new key | `PaymentButton` row and a keyed field | Preset amount chips, and a controller or value on `PaymentCurrencyField` |
| `PaymentReceipt` always says **Pembayaran berhasil**, with no cash tendered or change rows and no status slot | Extra `PaymentPropertyList` and banner below the receipt | Optional title, extra rows and a status slot for cash receipts |
| `PaymentEmptyMessage` is data, not a widget, and there is no standalone empty-state widget for a panel | `StateMessage` | Document `StateMessage` as the empty-state widget, or make `PaymentEmptyMessage` render |
| The `tabular` text extension and `ViewFooter` are not exported | `PaymentType.tabular(style)` and a plain sheet footer | Export them, or document the public alternatives |
| `PaymentRecordCard.onOpen` covers only the title block, so tapping the amount or footer does nothing; at large text the stacked amount leaves a dead band in the middle of the card | An outer `GestureDetector` on the history cards, with Rakit's `onOpen` kept for focus and TalkBack | Make the whole card the open target |
| `AdaptiveNavShell` has no rail for short landscape phones | Material `NavigationRail` when the phone is in landscape | A rail mode for compact-height layouts |
| No compact label for status chips on narrow app bars | A short visible label with the full text as the spoken label | A short label next to the full semantic label |

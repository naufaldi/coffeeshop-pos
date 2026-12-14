# Coffeeshop POS app (UI slice)

A clickable Flutter register built with [Rakit UI 0.12.0](https://github.com/naufaldi/flutter_ui_payment/releases/tag/v0.12.0), pinned to the Git tag `v0.12.0`. The look follows [DESIGN.md](../../DESIGN.md). It covers the whole guest flow: launch, **Coba Coffeeshop**, the menu, the cart, cash checkout with change, the receipt, sales history and the offline/sync status.

The data and services are fakes in memory (`lib/services/fake_services.dart`) behind the interfaces in `lib/services/services.dart`. Drift storage, the Worker sync client and Clerk replace them later without changing the screens. Nothing survives a process restart yet, and there is no network, Clerk key or real payment.

## Run it on an Android emulator

Requires Flutter 3.44.6 (Dart 3.12.2) and an Android emulator.

```sh
cd apps/pos
flutter pub get
flutter emulators --launch FlutterPayment_API37_2   # phone; PixelTablet_API37 for the tablet layout
flutter run
```

Try this flow:

1. **Coba Coffeeshop** opens the register offline. The badge at the top right reads **Offline**.
2. Tap 2× Es Kopi Susu and 1× Roti Bakar Cokelat. On a phone, tap **Lihat pesanan**; a tablet shows the cart beside the menu.
3. **Bayar tunai** → enter Rp40.000 to see it rejected, then pick **Rp50.000**: change is Rp2.000.
4. **Simpan penjualan** shows receipt `CS-0001`, marked **Tersimpan di perangkat**.
5. **Riwayat** lists it with the example receipts. Tap the status badge, or open **Demo**, and switch **Koneksi internet** on: the sale moves to **Menyinkronkan**, then **Tersinkron**.
6. **Demo** also has **Gagalkan penyimpanan berikutnya** (the cart stays when a save fails) and **Reset demo**.

Rotate the emulator mid-order: the cart stays. Landscape phones get Rakit's rail instead of its bottom bar. For 200% text, set the font scale with `adb shell settings put system font_scale 2.0` (reset with `1.0`).

## Layout

| Path | What it holds |
| --- | --- |
| `lib/domain/models.dart` | Catalog items, sale lines, sales and sync state; integer rupiah |
| `lib/services/` | Service interfaces, the fixture menu and the in-memory fakes |
| `lib/register/register_controller.dart` | Cart, checkout, history and sync for one visit |
| `lib/ui/` | Screens: launch, shell, menu and cart, checkout, receipt, history, demo, sync sheet |

## Checks

```sh
dart format --output=none --set-exit-if-changed lib test integration_test test_driver
flutter analyze
flutter test
# Screenshots of every step, saved to build/screenshots:
flutter drive --driver=test_driver/integration_driver.dart \
  --target=integration_test/flow_screenshots_test.dart \
  --dart-define=CAPTURE_DEVICE=phone -d <serial>
# Optional: --dart-define=PACE_MS=1200 slows steps for a screen recording;
# --dart-define=ROTATE=true prints ROTATE_NOW and waits for the host to rotate
# the device (adb shell cmd window user-rotation lock 1), then checks the cart.
```

`test/layout_test.dart` runs the flow at phone 200%, phone landscape (100% and 200%), tablet landscape 200% and tablet portrait, and fails on overflow or a tap that misses its target. `test/tablet_accessibility_test.dart` rotates a tablet mid-order at 100% and 200% text, types short cash at 200% with the keyboard up, and checks that every tap target is at least 48 dp.

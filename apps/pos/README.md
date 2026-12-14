# Coffeeshop POS app

A clickable Flutter register built with [Rakit UI 0.12.0](https://github.com/naufaldi/flutter_ui_payment/releases/tag/v0.12.0), pinned to the Git tag `v0.12.0`. The look follows [DESIGN.md](../../DESIGN.md). It covers the whole guest flow: launch, **Coba Coffeeshop**, the menu, the cart, cash checkout with change, the receipt, sales history and the local storage status.

The menu and example receipts come from the bundled fixture (`assets/catalog.v1.json`, a copy of [`fixtures/catalog.v1.json`](../../fixtures/README.md)). Cash sales are stored in the tablet's SQLite database through Drift (`lib/services/local_store.dart`): one transaction commits the sale, its receipt number and its frozen lines, so a receipt survives a force-stop and a failed write leaves nothing behind. The app runs local-only: nothing is uploaded and nothing claims to be synced. An unfinished order is kept through rotation but not through a restart. There is no network, Clerk key or real payment yet; the Worker sync client plugs in behind `SyncGateway` in `lib/services/services.dart`.

## Run it on an Android emulator

Requires Flutter 3.44.6 (Dart 3.12.2) and an Android emulator.

```sh
cd apps/pos
flutter pub get
flutter emulators --launch FlutterPayment_API37_2   # phone; PixelTablet_API37 for the tablet layout
flutter run
```

Try this flow:

1. **Coba Coffeeshop** opens the register in airplane mode too. The badge at the top right reads **Tersimpan di perangkat**.
2. Tap 2× Es Kopi Susu and 1× Roti Bakar Cokelat. On a phone, tap **Lihat pesanan**; a tablet shows the cart beside the menu.
3. **Bayar tunai** → enter Rp40.000 to see it rejected, then pick **Rp50.000**: change is Rp2.000.
4. **Simpan penjualan** shows receipt `CS-0001`, marked **Tersimpan di perangkat**.
5. Force-stop the app (`adb shell am force-stop dev.naufaldi.coffeeshop.coffeeshop_pos` or swipe it away) and reopen it: **Riwayat** still lists `CS-0001` with the same lines, total and change, beside the example receipts. The cart starts empty.
6. **Demo** has **Gagalkan penyimpanan berikutnya**: the next save or reset fails halfway and rolls back, so the cart and history stay as they were. **Reset demo** warns first; **Batal** changes nothing, and **Hapus dan reset** deletes the recorded sales and the open order for good and restores the example history.

Rotate the emulator mid-order: the cart stays. Landscape phones get Rakit's rail instead of its bottom bar. For 200% text, set the font scale with `adb shell settings put system font_scale 2.0` (reset with `1.0`).

## Layout

| Path | What it holds |
| --- | --- |
| `lib/domain/models.dart` | Catalog items, sale lines, sales and sync state; integer rupiah |
| `lib/services/` | Service interfaces, the fixture loader, the Drift store (`local_store.dart`, generated `local_store.g.dart`) and the simulated sync gateway used by sync tests |
| `drift_schemas/` | Exported schema per version, for migration tests |
| `lib/register/register_controller.dart` | Cart, checkout, history and sync for one visit |
| `lib/ui/` | Screens: launch, shell, menu and cart, checkout, receipt, history, demo, sync sheet |

## Checks

After changing the tables in `lib/services/local_store.dart`, bump `schemaVersion`, then regenerate and export the schema:

```sh
dart run build_runner build
dart run drift_dev schema dump lib/services/local_store.dart drift_schemas/
```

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

`test/local_storage_test.dart` restarts the app on a real SQLite file to check receipt recovery, the rollback of failed saves and resets, double taps and reset. `test/catalog_fixture_test.dart` fails when the bundled catalog differs from `fixtures/`. `test/layout_test.dart` runs the flow at phone 200%, phone landscape (100% and 200%), tablet landscape 200% and tablet portrait, and fails on overflow or a tap that misses its target. `test/tablet_accessibility_test.dart` rotates a tablet mid-order at 100% and 200% text, types short cash at 200% with the keyboard up, and checks that every tap target is at least 48 dp.

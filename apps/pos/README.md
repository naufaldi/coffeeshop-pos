# Coffeeshop POS app

A clickable Flutter register built with [Rakit UI](https://github.com/naufaldi/flutter_ui_payment), pinned to a Git commit in [pubspec.yaml](pubspec.yaml). The look follows [DESIGN.md](../../DESIGN.md). It covers the whole guest flow: launch, **Coba Coffeeshop**, the menu, the cart, cash checkout with change, manual QR, the receipt, sales history and the local storage status.

The menu and example receipts come from the bundled fixture (`assets/catalog.v1.json`, a copy of [`fixtures/catalog.v1.json`](../../fixtures/README.md)). Sales are stored in the tablet's SQLite database through Drift (`lib/services/local_store.dart`): one transaction commits the sale, its receipt number and its frozen lines, so a receipt survives a force-stop and a failed write leaves nothing behind. By default the app runs local-only: nothing is uploaded and nothing claims to be synced. An unfinished order is kept through rotation but not through a restart. There is no Clerk key or real payment yet.

### Manual QR

Choose **Bayar → QR**. The bundled static code is the literal text `COFFEESHOP-DEMO`. It cannot take payment. For a rehearsal, use a fictional amount and simulate the independent check yourself. Back out before saving to leave the cart intact. Returning to QR requires a new check.

For an authorized private build, put the exact public text of the shop's static QR in `assets/qr/shop.txt` (UTF-8, no surrounding whitespace) and rebuild. Do not commit a shop's code, secrets or account data. Leave the file blank to disable QR. A missing or unencodable payload also disables it. Test readability and the recipient separately: the app checks that the payload can be rendered, not what it means. No code is fetched or uploaded.

The amount appears separately. Confirm receipt of that exact amount in the shop's own records before checking the box and tapping **Simpan penjualan**. If you cannot check, do not record a QR sale. **QR manual** identifies a cashier entry, not bank verification. The app never initiates a transfer or receives payment callbacks.

### Test sync

Build with `--dart-define=SYNC_API_URL=http://10.0.2.2:8787/v1` to sync with the local Worker in [services/api](../../services/api/README.md). Each sale then commits its receipt and an upload-queue entry holding the exact payload in one transaction (`lib/services/local_store.dart`). `lib/services/sync_client.dart` creates the guest visit (a random visit ID and a 256-bit capability kept in Android secure storage, never SQLite) at first launch, online or not, then attaches it with a persisted UUIDv7 bootstrap ID created just before the first attach, and uploads the queue in batches of up to 10 on guest start, after a save, on reconnect, on returning to the app and on **Sinkronkan sekarang**. Temporary failures back off with jitter up to 60 s; denied, expired and refused results are shown and not retried. If the first attach itself expires before any sale was sent, the sync sheet explains it and **Sinkronkan sekarang** mints a fresh bootstrap ID for the same visit — visit, receipts and queued sales untouched. **Tersinkron** appears only after the server acknowledges the sale for the active visit. Reset deletes sales and queue and starts a new visit generation in one transaction, then revokes the old sandbox if it can. See [fault scenarios](../../docs/fault-scenarios.md) for the scripts.

## Run it on an Android emulator

Requires Flutter 3.44.6 (Dart 3.12.2) and an Android emulator. On Linux x86_64, `export PATH="$(../../tool/flutter-bootstrap.sh):$PATH"` installs the pinned SDK and runs `flutter pub get`; see [tool/README.md](../../tool/README.md).

```sh
cd apps/pos
flutter pub get
flutter emulators --launch FlutterPayment_API37_2   # phone; PixelTablet_API37 for the tablet layout
flutter run
```

Try this flow:

1. **Coba Coffeeshop** opens the register in airplane mode too. By default the badge reads **Tersimpan di perangkat** (**Di perangkat** on a compact phone). Tap it to see **Mode lokal**. Sales stay on this device even after reconnecting.
2. Tap 2× Es Kopi Susu and 1× Roti Bakar Cokelat. On a phone, tap **Lihat pesanan**; a tablet shows the cart beside the menu.
3. **Bayar** → **Tunai** → enter Rp40.000 to see it rejected, then pick **Rp50.000**: change is Rp2.000.
4. **Simpan penjualan** shows receipt `CS-0001`, marked **Tersimpan di perangkat**. With [test sync](#test-sync) enabled, save offline to see the sale queued. Tap **Transaksi baru**, then the connection badge (**Offline · 1** on a compact phone) to check **Menunggu sinkronisasi** and **Tersinkron** counts. Reconnecting starts an upload attempt. **Online** alone does not confirm it: reopen the receipt in **Riwayat** and look for **Tersinkron** after the server accepts it.
5. Force-stop the app (`adb shell am force-stop dev.naufaldi.coffeeshop.coffeeshop_pos` or swipe it away) and reopen it: **Riwayat** still lists `CS-0001` with the same lines, total and change, beside the example receipts. The cart starts empty.
6. **Demo** has **Gagalkan penyimpanan berikutnya**: the next save or reset fails halfway and rolls back, so the cart and history stay as they were. **Reset demo** warns first; **Batal** changes nothing, and **Hapus dan reset** deletes the recorded sales and the open order for good and restores the example history.

Rotate the emulator mid-order: the cart stays. Landscape phones get Rakit's rail instead of its bottom bar. For 200% text, set the font scale with `adb shell settings put system font_scale 2.0` (reset with `1.0`).

## Layout

| Path | What it holds |
| --- | --- |
| `lib/domain/models.dart` | Catalog items, sale lines, sales and sync state; integer rupiah |
| `lib/services/` | Service interfaces, the fixture loader, the Drift store and upload queue (`local_store.dart`, generated `local_store.g.dart`), the sync client and device adapters (`sync_client.dart`), and the simulated server used by tests |
| `drift_schemas/` | Exported schema per version; `test/generated_migrations/` is generated from it for the upgrade test |
| `lib/register/register_controller.dart` | Cart, checkout, history and sync for one visit |
| `lib/ui/` | Screens: launch, shell, menu and cart, checkout, receipt, history, demo, sync sheet |

## Checks

Before a pull request, run `tool/check.sh pos` from the repository root. It runs the format, analyze and test commands below, checks that the generated files match a fresh generation, and writes nothing. See [CONTRIBUTING.md](../../CONTRIBUTING.md).

After changing the tables in `lib/services/local_store.dart`, bump `schemaVersion`, then regenerate and export the schema:

```sh
dart run build_runner build
dart run drift_dev schema dump lib/services/local_store.dart drift_schemas/
dart run drift_dev schema generate --data-classes --companions drift_schemas/ test/generated_migrations/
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

`test/local_storage_test.dart` restarts the app on a real SQLite file to check receipt recovery, the rollback of failed saves and resets, double taps and reset. `test/catalog_fixture_test.dart` fails when the bundled catalog differs from `fixtures/`. `test/layout_test.dart` runs the flow at phone 200%, phone landscape (100% and 200%), tablet landscape 200% and tablet portrait, and fails on overflow or a tap that misses its target. `test/tablet_accessibility_test.dart` rotates a tablet mid-order at 100% and 200% text, types short cash at 200% with the keyboard up, and checks that every tap target is at least 48 dp. `test/sync_test.dart` covers the upload queue, lost replies, restarts, refusals, late replies after reset, the v1 upgrade and backoff with an in-memory server; `test/live_sync_test.dart` runs the same scripts against the real Worker when given `--dart-define=LIVE_SYNC_API=http://127.0.0.1:8787/v1`.

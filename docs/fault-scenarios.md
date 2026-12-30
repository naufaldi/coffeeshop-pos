# Fault scenarios: tablet sync against local Worker and D1

These scripts check cash and manual QR receipts when the network, the app process or the server's reply fails. Admission caps and expiry cleanup (#7) are enforced by the API and covered by its tests; the on-device quota script still belongs to the device session in #9.

The tablet stays the source of truth. With test sync on, each sale commits its receipt and one upload-queue entry in the same SQLite transaction. The queue entry holds the exact sale payload, so every retry sends the same sale ID and bytes. A sale is marked **Tersinkron** only after the server acknowledges that sale for the active visit. Reset bumps a visit generation in the same transaction that deletes the sales and the queue, so a reply for the old visit changes nothing.

## Start the local API

```sh
cd services/api
pnpm install
pnpm db:migrate:local
pnpm dev                      # http://127.0.0.1:8787, emulator: http://10.0.2.2:8787
```

## Scripts on the real Worker (automated)

`apps/pos/test/live_sync_test.dart` runs the app's own sync code (Drift store on a SQLite file, `CloudSync`, `HttpSyncGateway`) against the running Worker. A proxy in the test forwards to the Worker and can drop or hold its reply after the Worker has committed.

```sh
cd apps/pos
flutter test test/live_sync_test.dart --dart-define=LIVE_SYNC_API=http://127.0.0.1:8787/v1
```

| Script | What happens | Expected |
| --- | --- | --- |
| Mixed offline restart | Record Rp18.000 cash with Rp20.000 tender and another Rp18.000 by manual QR. Reopen SQLite, connect, lose the first reply and replay. | One D1 row per ID. Cash has Rp2.000 change. QR has method `qr_manual` and NULL tender and change. Both receipts sync. |
| Lost reply, then restart | Sell 2× Es Kopi Susu + 1× Roti Bakar Cokelat for Rp50.000 offline. Go online; the Worker stores the sale and the proxy drops the reply. Go offline and sell a second sale. Close the database and reopen the app (a restart), then go online. | Both receipts keep their numbers (`CS-0001`, `CS-0002`) and become **Tersinkron**; the queue is empty; D1 has one row per sale. |
| Exact replay | The retry after the lost reply re-sends `CS-0001` byte for byte. | The Worker answers `accepted` with `replayed: true`; no second row. |
| Another visit's credential | Upload to the visit's sandbox with a different capability. | `401 unauthorized`, not retried. |
| Offline launch | Launch with sync on and no connection, sell, restart, then connect. | The visit ID and capability already exist from the first launch; after reconnect the sale syncs once to the sandbox created then. |
| Lost attach reply | The proxy drops the attach reply after the Worker committed it, then the app retries. | The retry sends the same bootstrap ID and gets the same sandbox; exactly one sandbox row. |
| Expired first attach | Attach against an unreachable server with the device clock 11 minutes behind, sell cash and QR offline, restart with the correct clock and connect. | `bootstrap_expired` is shown and nothing retries automatically. Tap **Sinkronkan sekarang**: a fresh bootstrap ID for the same visit, both sales accepted once, queue bytes unchanged. |
| Reset during upload | A second sale's upload reaches the Worker, which commits it; the proxy holds the reply. Confirm **Reset demo** (revokes the old sandbox), ring up a new sale offline, then release the old reply. | The old reply changes nothing: the reset sale is gone, the new `CS-0001` stays **Tersimpan di perangkat** until it syncs to a new sandbox. The old bootstrap ID cannot reopen the revoked sandbox. |

The test prints its sandbox and sale IDs. Compare local history with D1 afterwards:

```sh
cd services/api
pnpm exec wrangler d1 execute DB --local --command \
  "select sandbox_id, sale_id, receipt_number, method, total_idr, cash_tendered_idr, change_idr from sale order by sandbox_id, receipt_number"
pnpm exec wrangler d1 execute DB --local --command \
  "select sale_id, count(*) n from sale group by sandbox_id, sale_id having n > 1"   # must be empty
```

## Scripts without a server

`apps/pos/test/sync_test.dart` runs on every `flutter test` with an in-memory server and covers: receipt and queue entry committed together (a failed write leaves neither, a double tap saves one), the queue surviving a restart unchanged, a lost reply with a second sale during the outage, a refused sale (`conflict`) and a refused visit (`unauthorized`) shown and never retried while cash keeps working, a late reply after reset, upgrading a local-only v1 database without changing its receipts, capped backoff with jitter and no polling, visit creation at offline launch, renewal of an expired first attach on tap (double tap included), a lost attach reply and a throttled attach keeping its bootstrap ID, and reset during first visit creation.

## On the tablet emulator

Start the API as above, then run the app with sync on:

```sh
cd apps/pos
flutter emulators --launch PixelTablet_API37
flutter run --dart-define=SYNC_API_URL=http://10.0.2.2:8787/v1
```

1. With airplane mode on, **Coba Coffeeshop**, ring up 2× Es Kopi Susu + 1× Roti Bakar Cokelat, pay Rp50.000. The receipt reads **Tersimpan di perangkat**.
2. Force-stop right after saving: `adb shell am force-stop dev.naufaldi.coffeeshop.coffeeshop_pos`. Reopen offline: **Riwayat** still lists `CS-0001`, and the app-bar badge counts one pending sale.
3. Turn airplane mode off. The badge shows **Sinkron…**, then the receipt reads **Tersinkron**. **Sinkronkan sekarang** in the sync sheet retries by hand; returning to the app retries too.
4. To lose a reply on purpose, stop `pnpm dev` while a sync is in flight (or block the emulator's network), save another sale, restart the app, and bring the API back. Compare history with D1 as above.
5. **Demo → Reset demo** names the sales that will be deleted, including those still waiting to sync. Confirm, and the next sale starts at `CS-0001` in a new visit.

A refused sale shows **Perlu dicek** on its receipt and **Ditolak server** in the sync sheet; a refused or expired visit shows **Sinkronisasi berhenti**. In both cases cash keeps working and receipts stay on the tablet until reset.

The orb used to build this has no Android emulator, so steps 1–5 have not been run on a device yet.

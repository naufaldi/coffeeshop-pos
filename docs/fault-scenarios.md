# Fault scenarios: tablet sync against local Worker and D1

These scripts check cash and manual QR receipts when the network, the app process or the server's reply fails. Admission caps and expiry cleanup (#7) are enforced by the API and covered by its tests; the on-device quota and expiry scripts run in the emulator session described below (#9).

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

## Automated emulator session (GitHub-hosted)

[`.github/workflows/android-emulator.yml`](../.github/workflows/android-emulator.yml)
runs the same scripts against release APKs on standard GitHub-hosted Linux
emulators (tablet 2560×1600@320 — 800 dp shortest side — and a phone),
with the local Worker/D1 and a loopback fault proxy
([`tool/emulator/`](../tool/emulator/README.md)) on the same runner. The
pilot job proves boot/install/force-stop mechanics on emulator-path PRs;
the full job (manual dispatch `mode=full`, or the `emulator-full` PR label)
runs `tool/emulator/session.sh` on the tablet, then the phone. Per-criterion
verdicts and evidence links live in [device evidence](device-evidence.md);
a failed boot is an infrastructure failure, never a product result.

Beyond the manual steps below, the session scripts these fault cases on
device, comparing local history with D1 after each. The tablet runs the
full session; the phone runs its core checkout/restart/reconnect phase
and then the same fault chain (restart, lost reply, foreign credential,
reset, quota, expiry, delayed attach):

- **Restart while still offline** — after an offline save, the sanitized
  DB snapshot is compared across a force-stop relaunch (same receipt,
  lines, totals, sale IDs and queued payload hashes), and D1 is queried
  for that sale ID: zero rows is the *expected local-only* state while
  the sale sits in the queue (saved under airplane + proxy block, so
  never forwarded), not a loss. The same sale is then proven to reach
  D1 exactly once after reconnect in the lost-reply leg. This local
  snapshot + D1 pair is how every leg below distinguishes an expected
  local-only receipt (local rows present, D1 count legitimately lower)
  from a missing one (local rows absent) or a duplicate (D1 count above
  the leg's explicit expectation, or the duplicate query non-empty).
- **Lost reply, then restart** — the proxy drops every `sales:sync` reply
  (auto-retry attempts included) while the app is online, the sale stays
  **Tersimpan di perangkat**, a second sale is taken offline, and after a
  force-stop and reconnect both sync once; the proxy log proves the retry
  resent byte-identical payloads and the Worker answered `replayed: true`.
- **Reset during upload** — every sync reply is held (the Worker has
  already committed) while the cashier cancels the reset dialog (sale
  intact), then confirms it; the held reply landing afterwards changes
  nothing in the new visit, whose next sale syncs to a new sandbox.
- **Quota** — after one real synced sale, the runner's throwaway D1 is
  seeded with 29 synthetic sales for that sandbox (the documented
  30-per-sandbox cap, stated in the evidence). The next device sale syncs
  to `quota_exceeded`: the receipt shows **Perlu dicek**, cash keeps
  working, and D1 stays at 30 rows.
- **Expiry** — the sandbox's `expires_at` in the throwaway D1 is moved
  into the past; the next sync stops with `sandbox_expired`, the sync
  sheet shows **Sinkronisasi berhenti**, and receipts stay local.
- **11-minute delayed attach** — the emulator clock is set 11 minutes
  back, a bootstrap ID is persisted against a blocked proxy, sales are
  taken offline, the clock is restored and the first attach is refused
  `bootstrap_expired`; the cashier taps **Sinkronkan sekarang**, the same
  visit renews its bootstrap ID and the queued sales sync once, payloads
  unchanged.
- **Foreign credential (issued second visit, presented from the
  emulator)** — the harness genuinely issues a second visit B through
  `POST /v1/sandboxes` (`tool/emulator/issued_visit.py bootstrap`
  against the loopback Worker). B's capability lives in a `mktemp`
  scratch directory outside the artifact upload root (capability
  file mode 0600);
  `device_http.sh` receives a brief copy under `/sdcard/foreign-check`
  inside the emulator while it builds the request header, and both
  copies are deleted when the phase ends (normal and `EXIT` cleanup).
  Evidence records B's sandbox/visit IDs and a capability SHA-256
  prefix, never the value. From inside the emulator
  (`tool/emulator/device_http.sh` via `adb shell`, curl preferred with
  a toybox `nc` fallback, through the loopback proxy at
  `10.0.2.2:8788`) B's credential first syncs its own synthetic sale to
  B's own sandbox — the positive control proving the credential is
  live (`200 accepted`). The same issued credential is then presented
  from the emulator against visit A's sandbox route with A's visit ID,
  and the Worker answers `401 unauthorized`. D1 is counted before and
  after: A stays at its 2 rows, B stays at its 1 positive-control row,
  the denied sale is absent from both sandboxes, neither sandbox row
  is revoked, and the device's local snapshot (sales, queue, visit
  identity) is unchanged. The proxy log records both attempts by sale
  ID, status and client kind. The pilot job checks the emulator image
  has an HTTP client before the full session relies on this.

## On the tablet emulator by hand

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

Steps 1–5 are what the automated session above runs on the emulators; run them by hand the same way against a local emulator and Worker.

# Device evidence: offline receipts and tablet checkout

Sanitized, repeatable evidence for the device criteria in GitHub tickets
[#3](https://github.com/naufaldi/coffeeshop-pos/issues/3),
[#9](https://github.com/naufaldi/coffeeshop-pos/issues/9),
[#23](https://github.com/naufaldi/coffeeshop-pos/issues/23),
[#25](https://github.com/naufaldi/coffeeshop-pos/issues/25) and the shared
device runs of [#14](https://github.com/naufaldi/coffeeshop-pos/issues/14).
This document records verdicts only. It closes no ticket; disposition stays
with the Captain and the release owner.

## Verdicts used below

- **Device-proven** — exercised on the Android emulator in the cited run
  and judged from the run's own summaries, DB snapshots, D1 counts and
  proxy audit.
- **Test-proven** — covered by existing widget/SQLite/Worker tests, not by
  this device run. Named as test-proven, never as device-proven.
- **Not proven** — not exercised in this work; the gap is stated.
- **Superseded** — replaced by a later design decision; not claimed met.

## Final evidence run

- Workflow: `.github/workflows/android-emulator.yml`, `full` job, opt-in
  only (`workflow_dispatch` with `mode=full`, or the `emulator-full` PR
  label). Standard free `ubuntu-24.04` runner, read-only permissions, no
  secrets. The Worker, D1 and fault proxy bind to loopback only. Job
  bounds: pilot 60 minutes, full up to 240 minutes.
- Run: [52785315936](https://github.com/naufaldi/coffeeshop-pos/actions/runs/52785315936)
  at commit `0ba5b64` — tablet 70 checks PASS, phone 14 checks PASS, zero
  FAIL in either device summary.
- One build served both devices: release APK SHA-256
  `303dbf97379319f254a321160d91ac5aecf5b1f27290af918e8f640dfc00e3a0`
  (1 build, 2 installs, 2 device trials).
- Devices: tablet AVD 2560×1600 @ 320 dpi = 800 dp shortest side (tablet
  layout needs ≥ 600 dp); phone AVD 1080×2400 @ 420 dpi = 411 dp. Image:
  API 35 `google_apis` x86_64. The pilot
  ([run 52726857778](https://github.com/naufaldi/coffeeshop-pos/actions/runs/52726857778),
  since removed with the other development runs) proved the tablet
  dimensions; the cited full run confirms both devices and the APK digest.
- Evidence hygiene: summaries and screenshots carry sale/visit/sandbox IDs
  and SHA-256 hashes of queued payloads only. Credential values, the
  Authorization header, secure-storage contents and raw payloads are never
  printed. Raw DB pulls happen in `mktemp` scratch **outside** the upload
  root and are deleted as soon as the sanitized snapshot exists; a
  workflow guard fails the upload if any `*.sqlite*` file is present.
  Development-run artifacts from before that fix contained raw local DB
  files and were deleted; the cited run is the first clean artifact.
  Keystore proof is entry-key presence only; values are never read.
- Scripts: `docs/fault-scenarios.md` (automated session section) and
  `tool/emulator/README.md`.

## #3 — Drift storage: atomic sale, receipt and outbox

| Criterion | Verdict | Proof |
|---|---|---|
| Local tables keyed to one visit: `visit`, `cart`, `sale`, `outbox`, plus `attempt` stub | Device-proven for visit/sale/outbox; **superseded** for `cart` and `attempt` | DB snapshots show visit generation, sales and queue rows keyed to one visit/sandbox. The cart is in-memory by design (TRD R1: "A cart survives rotation, not process death"; system-design.md: "The register owns the cart in memory"), so no persisted cart table is claimed. Payment attempts are explicitly outside the TRD contract ("not part of this contract"; simulated payment attempts outside this change, `docs/trd.md`), so no `attempt` table or stub is claimed. |
| One transaction writes frozen sale, receipt number and outbox row; receipt shows only after commit; transaction assigns the number | Device-proven (post-save state) and test-proven (atomicity) | Device snapshots show the post-save state — receipt plus exactly one queued row — not commit/UI ordering. Atomicity under failure is test-proven by the offline-with-sync-on test in `apps/pos/test/sync_test.dart` (line 262): a forced write failure leaves no sale and no queue row, and the retry commits receipt and upload entry together. |
| Sale ID allocated before commit; double tap and restart reuse it | Restart reuse device-proven; double-tap test-proven | Before/after-restart payload compare is identical (sale identities and queued payload hashes) on tablet (two restarts) and phone (one restart). Double-tap idempotence is covered by tests in `sync_test.dart`, not exercised on device. |
| Disk failure keeps the cart editable with a visible error (`Gagalkan penyimpanan berikutnya`) | Test-proven only | `failNextWrite` paths in `register_flow_test.dart`, `sync_test.dart`, `tablet_accessibility_test.dart`, `local_storage_test.dart`. Not run on device. |
| Force-stop after save, reopen: same receipt number, lines and totals in Riwayat with Tersimpan di perangkat | Device-proven | Tablet (two force-stop relaunches) and phone (one): receipt identical after restart, lines/totals unchanged, payload hashes identical. PR screenshots: offline receipt and after-restart receipt (tablet). |
| Cart survives process death | **Superseded** | TRD R1 limits cart survival to rotation. Rotation survival is device-proven under #23 below. |
| Numbered schema versions with a migration test (clean install and upgrade with pending outbox) | Test-proven | Generated migrations v1/v2 exercised in `sync_test.dart` (`drift_dev` migrations); `schemaVersion => 3` in `lib/services/local_store.dart`. Upgrade on device was not run. |

## #9 — First-slice failure scripts on device

| Criterion | Verdict | Proof |
|---|---|---|
| `docs/fault-scenarios.md` describes each script and how to run it against local Wrangler/D1 and the emulator | Done in this PR | `docs/fault-scenarios.md` automated-session section (drop, hold, reset, quota, expiry, 11-minute attach, foreign credential) plus `tool/emulator/README.md`. |
| Force stop after commit | Device-proven | Restart phase: tablet two relaunches, phone one (see #3). |
| Cloud accepts, response lost, retry yields one receipt | Device-proven | The proxy dropped the sync reply (dropped-reply outcomes across the app's retries in the proxy log); the receipt stayed device-saved; the retry synced both sales; D1 holds exactly 2 rows, duplicate query empty. |
| Exact replay | Device-proven | The forwarded retry carried the identical payload hash as the device DB's queued payload (device snapshot hash equals proxy-logged hash); the Worker answered `replayed=true`. No Worker-side hash measurement is claimed. |
| Another visit's credential denied | Runner/API-proven only; issued-visit-from-device **not proven** | A fabricated credential (random capability and visit id minted runner-side) presented for the visit's sandbox route was denied `401 unauthorized`; the credential value was never printed. An issued second-visit credential presented from a device was not exercised. |
| Reset during upload | Device-proven | Proxy held the sync reply; dialog named the unsynced sale; cancel kept that sale visible in history; confirm cleared history and bumped the visit generation; fresh sale synced to the new visit; D1 keeps 3 rows under the old sandbox and 1 under the new. |
| Quota fallback to local mode | Device-proven | D1 seeded to the 30-sale cap; device sale refused locally as `quota_exceeded`, receipt stays valid on device, D1 unchanged, cash still works past quota. PR screenshot: `Perlu dicek` receipt. |
| Expiry fallback to local mode | Device-proven | Sandbox expiry seeded in the past; sync sheet shows the stopped state naming `sandbox_expired`; visit issue persisted; D1 unchanged; receipts stay local. PR screenshot: sync sheet. |
| Local history and D1 compared after each script: no missing or duplicate receipts | Device-proven for the compared scripts | Sanitized DB snapshot compare for restart identity; D1 counts after lost-reply (2 rows, 0 duplicates), reset (3 old-sandbox / 1 new-sandbox), quota (30 unchanged, refused sale absent), expiry (1 unchanged) and delayed attach (1 row). The foreign-denial leg has no dedicated D1 count, and restart identity rests on the snapshot compare rather than a D1 query. |
| Phone and tablet run recorded | Device-proven (recorded as logs, summaries, screenshots) | Tablet runs the full session; phone runs the core subset (offline save, restart, reconnect sync, 200% text). A walkthrough clip was **not** recorded — see open gaps. |

Additional device scripts beyond #9's list, all device-proven in the same
run: airplane-mode enable requested via `cmd connectivity` for the tablet portrait
offline save (the preflight OFF state is the only airplane value asserted
by read-back; phone outages are proxy-enforced); Keystore-backed secure
storage holding one guest-capability entry (counted once during the
restart phase, not compared across restarts — later syncs after restarts
succeeded with the stored credential); and the 11-minute delayed attach
(device clock set back 659 s, bootstrap persisted, expired state shown,
renew in the same visit with a fresh bootstrap, sale synced exactly once,
proxy audit saw the Worker `410` then the identical payload hash).

## #23 — Tablet cash checkout in portrait and at 200% text

| Criterion | Verdict | Proof |
|---|---|---|
| Landscape keeps catalog and order visible together; rotate to portrait and back with line items/quantities intact; checkout reachable | Device-proven | Landscape screenshot shows catalog grid and order panel together with items and total. Rotation checks pass in both directions (logical orientation verified by screenshot shape); order intact after each rotation; Bayar reachable in both orientations. |
| At 200% text, tender entry and its error stay reachable with the keyboard open; Save and receipt reachable; touch targets ≥ 48 dp | Device-proven for the tablet portrait scope | Tablet at 200% in portrait: real IME keyboard open in screenshot, `Uang kurang Rp8.000` error visible, Save bar above the keyboard measured 56 dp ≥ 48 dp (tablet Save bar specifically), change row and receipt reached. Landscape at 200% was not exercised, and no phone 48 dp measurement was taken. Physical-device TalkBack performance remains #13. |
| Exercise in both orientations; before/after captures if UI changes | Device-proven (exercise); captures clause not triggered | Both orientations exercised on device. This PR changes no product UI, so no before/after UI pair applies; captures show the current UI as-is. |

## #25 — Sync-enabled tablet receipts queued across restart

| Criterion | Verdict | Proof |
|---|---|---|
| Sync enabled, no connection: one transaction commits receipt and pending upload; force-stop/reopen keeps same receipt, sale ID and payload | Device-proven (post-save state, restart identity); test-proven (atomic transaction) | Offline save with the network blocked (tablet: airplane enable requested via `cmd connectivity` in portrait plus proxy block; phone: proxy block): one receipt, one pending entry; after force-stop the payload compare is identical (tablet two restarts, phone one). Transaction atomicity is test-proven as in #3 (`sync_test.dart` line 262); device snapshots show the resulting state, not commit ordering. |
| Failed local commit leaves no partial receipt or stray upload; retry/double-tap yields one receipt and one pending upload; receipt needs no network | Test-proven (failure path); device-proven (offline receipt) | `failNextWrite` widget/SQLite tests cover the failed-commit path (`sync_test.dart` line 262). On device, receipts were saved and shown with the network blocked. |
| Upgrade an existing local-only database without losing receipts; sync-disabled save never reports a cloud acknowledgement | Test-proven; not device-proven | Migration tests cover upgrade (`sync_test.dart` generated migrations). Sync-disabled behavior is widget-tested (`register_flow_test.dart` line 447, "local only"); the emulator always ran the sync-enabled build, so no sync-disabled device save was exercised. |
| Confirmed Reset Demo clears receipts and pending uploads together; cancel changes neither; after restart old pending uploads stay gone; next visit saves locally | Device-proven for clear/cancel/fresh-save; restart-after-reset test-proven | Reset script: dialog names the queued loss, cancel kept the held sale visible in history, confirm cleared history and bumped the visit generation, fresh sale synced under the new sandbox, D1 retains the old sandbox's committed rows. Persistence of the cleared state across restart is test-proven (`sync_test.dart` line 483), not device-proven — the harness clears app data before the quota phase. |

## #14 — Shared device runs (release gate context)

| Criterion | Verdict | Proof |
|---|---|---|
| Airplane-mode and reconnect paths on phone and landscape tablet | Partially device-proven, with the stated mechanism | Tablet: airplane enable requested via `cmd connectivity` during the portrait offline save (ON state set but not asserted by read-back; only the preflight OFF state is asserted); landscape airplane was not exercised. Phone: outages proxy-enforced only. Reconnect paths device-proven: phone reconnect sync (D1 = 1 row, no duplicates) and tablet lost-reply retry sync. |
| 200% text, keyboard and rotation inspected | Device-proven within the stated scope | Tablet 200% portrait: tender error with real keyboard, Save reachable at 56 dp, receipt reached. Phone 200%: tender error visible and receipt reached, but the phone keyboard screenshot shows no Save bar and no 48 dp measurement was taken on phone. Rotation intact in both orientations on tablet and phone. |
| Logs and a walkthrough clip kept as release evidence | Logs kept; **clip not recorded** | Run summaries, DB snapshots, proxy audit and screenshots are kept as CI artifacts and PR evidence. No walkthrough clip was recorded in this work; that item stays open. |
| Signed APK, full release gate on the exact release commit, "No GitHub Actions" | Out of scope here | This PR adds evidence tooling only. Signing needs an owner decision (#14), deployment (#15) and physical-device TalkBack/performance (#13) remain blocked as recorded in `docs/release-gate.md`. The emulator workflow is not the release gate. |

## Remaining gaps

- Walkthrough clip for #14 not recorded.
- Physical-device proof (TalkBack, performance, hardware-backed Keystore)
  not run; emulator AndroidKeystore-backed storage only. Tracked by #13.
- Fail-next-write, on-device upgrade, sync-disabled save, issued
  second-visit credential from a device, post-reset restart persistence,
  landscape airplane mode and landscape 200% text are not device-proven
  (test-proven where stated).
- Signing, deployment and reviewer sign-off are owner/Captain decisions
  (#14/#15/#16), unchanged by this evidence.

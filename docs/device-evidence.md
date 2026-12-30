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

- **Device-proven** — exercised on the Android emulator in the final run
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
  secrets. The Worker, D1 and fault proxy bind to loopback only.
- Run: [52777041162](https://github.com/naufaldi/coffeeshop-pos/actions/runs/52777041162)
  at commit `6f1a108` — tablet 71 checks PASS, phone 14 checks PASS, zero
  FAIL in either device summary.
- One build served both devices: release APK SHA-256
  `51846938c36351b5634c38e680aced8778ff8d2f31e39657f8f955e4daedd3e2`
  (1 build, 2 installs, 2 device trials).
- Devices: tablet AVD 2560×1600 @ 320 dpi = 800 dp shortest side (tablet
  layout needs ≥ 600 dp); phone AVD 1080×2400 @ 420 dpi = 411 dp. Image:
  API 35 `google_apis` x86_64. Dimensions were first proven in pilot run
  [52726857778](https://github.com/naufaldi/coffeeshop-pos/actions/runs/52726857778).
- Evidence hygiene: summaries and screenshots carry sale/visit/sandbox IDs
  and SHA-256 hashes of queued payloads only. Credential values, the
  Authorization header, secure-storage contents and raw payloads are never
  read, printed or uploaded. The capability is proven present by entry-key
  count only.
- Scripts: `docs/fault-scenarios.md` (automated session section) and
  `tool/emulator/README.md`.

## #3 — Drift storage: atomic sale, receipt and outbox

| Criterion | Verdict | Proof |
|---|---|---|
| Local tables keyed to one visit: `visit`, `cart`, `sale`, `outbox`, plus `attempt` stub | Device-proven for visit/sale/outbox; **superseded** for `cart` and `attempt` | DB snapshots show visit generation, sales and queue rows keyed to one visit/sandbox. The cart is in-memory by design (TRD R1: "A cart survives rotation, not process death"; system-design.md: "The register owns the cart in memory"), so no persisted cart table is claimed. The `attempt` stub was absorbed by the outbox design; no attempt table exists at schema v3. |
| One transaction writes frozen sale, receipt number and outbox row; receipt shows only after commit; transaction assigns the number | Device-proven (receipt-after-commit, queue row present) and test-proven (transaction atomicity) | Every offline save lands a receipt plus exactly one queued row in the same step. Atomicity under failure is covered by `apps/pos/test/local_storage_test.dart`. |
| Sale ID allocated before commit; double tap and restart reuse it | Restart reuse device-proven; double-tap test-proven | Before/after-restart payload compare is identical (sale identities and queued payload hashes) on tablet and phone. Double-tap idempotence is covered by widget tests, not exercised on device. |
| Disk failure keeps the cart editable with a visible error (`Gagalkan penyimpanan berikutnya`) | Test-proven only | `failNextWrite` paths in `register_flow_test.dart`, `sync_test.dart`, `tablet_accessibility_test.dart`, `local_storage_test.dart`. Not run on device. |
| Force-stop after save, reopen: same receipt number, lines and totals in Riwayat with Tersimpan di perangkat | Device-proven | Tablet and phone: receipt identical after two force-stops, lines/totals unchanged, payload hashes identical. PR screenshots: offline receipt and after-restart receipt. |
| Cart survives process death | **Superseded** | TRD R1 limits cart survival to rotation. Rotation survival is device-proven under #23 below. |
| Numbered schema versions with a migration test (clean install and upgrade with pending outbox) | Test-proven | Generated migrations v1/v2 exercised in `sync_test.dart` (`drift_dev` migrations); `schemaVersion => 3` in `lib/services/local_store.dart`. Upgrade on device was not run. |

## #9 — First-slice failure scripts on device

| Criterion | Verdict | Proof |
|---|---|---|
| `docs/fault-scenarios.md` describes each script and how to run it against local Wrangler/D1 and the emulator | Done in this PR | `docs/fault-scenarios.md` automated-session section (drop, hold, reset, quota, expiry, 11-minute attach, foreign credential) plus `tool/emulator/README.md`. |
| Force stop after commit | Device-proven | Restart phase, tablet and phone (see #3). |
| Cloud accepts, response lost, retry yields one receipt | Device-proven | Proxy dropped one sync reply; receipt stayed device-saved; retry synced both sales; D1 holds exactly 2 rows, duplicate query empty. |
| Exact replay | Device-proven | Dropped then retried payload is byte-identical (SHA-256 equal in device DB, proxy log and Worker); Worker answered `replayed=true`. |
| Another visit's credential denied | Device-proven | Foreign credential against the loopback Worker answered `401 unauthorized`; credential value never printed. |
| Reset during upload | Device-proven | Proxy held the sync reply; dialog named the unsynced sale; cancel preserved it; confirm cleared history; fresh sale synced to the new visit; D1 keeps 3 rows under the old sandbox and 1 under the new. |
| Quota fallback to local mode | Device-proven | D1 seeded to the 30-sale cap; device sale refused locally as `quota_exceeded`, receipt stays valid on device, D1 unchanged, cash still works past quota. PR screenshot: `Perlu dicek` receipt. |
| Expiry fallback to local mode | Device-proven | Sandbox expiry seeded in the past; sync sheet shows the stopped state naming `sandbox_expired`; visit issue persisted; D1 unchanged; receipts stay local. PR screenshot: sync sheet. |
| Local history and D1 compared after each script: no missing or duplicate receipts | Device-proven | Sanitized DB snapshot compare per phase plus loopback D1 SQL counts after every script; all counts matched expectations with zero duplicates. |
| Phone and tablet run recorded | Device-proven (recorded as logs, summaries, screenshots) | Tablet runs the full session; phone runs the core subset (offline save, restart, reconnect sync, 200% text). A walkthrough clip was **not** recorded — see open gaps. |

Additional device scripts beyond #9's list, all device-proven in the same
run: airplane-mode toggle read back through `cmd connectivity`
(preflight `airplane_mode_on=0`), with outages additionally enforced by
the loopback proxy; Keystore-backed secure storage holding the guest
capability across restarts (entry-key presence only); and the 11-minute
delayed attach (device clock set back 659 s, bootstrap persisted, expired
state shown, renew in the same visit with a fresh bootstrap, sale synced
exactly once, proxy audit saw the Worker `410` then the identical payload
hash).

## #23 — Tablet cash checkout in portrait and at 200% text

| Criterion | Verdict | Proof |
|---|---|---|
| Landscape keeps catalog and order visible together; rotate to portrait and back with line items/quantities intact; checkout reachable | Device-proven | Landscape screenshot shows catalog grid and order panel together with items and total. Rotation checks pass in both directions (logical orientation verified by screenshot shape); order intact after each rotation; Bayar reachable in both orientations. |
| At 200% text, tender entry and its error stay reachable with the keyboard open; Save and receipt reachable; touch targets ≥ 48 dp | Device-proven for Save bar and tender flow | Real IME keyboard open in screenshots (tablet and phone); `Uang kurang Rp8.000` error visible; Save bar sits above the keyboard with measured height 56 dp ≥ 48 dp; change row and receipt reached at 200%. The 48 dp claim is measured for the Save bar specifically. Physical-device TalkBack performance remains #13. |
| Exercise in both orientations; before/after captures if UI changes | Device-proven (exercise); captures clause not triggered | Both orientations exercised on device. This PR changes no product UI, so no before/after UI pair applies; captures show the current UI as-is. |

## #25 — Sync-enabled tablet receipts queued across restart

| Criterion | Verdict | Proof |
|---|---|---|
| Sync enabled, no connection: one transaction commits receipt and pending upload; force-stop/reopen keeps same receipt, sale ID and payload | Device-proven | Offline save under proxy-blocked network: one receipt, one pending entry; after force-stop the payload compare is identical on tablet and phone. Airplane toggle mechanism verified at preflight; outage proofs do not rely on emulator radio behavior alone. |
| Failed local commit leaves no partial receipt or stray upload; retry/double-tap yields one receipt and one pending upload; receipt needs no network | Test-proven (failure path); device-proven (offline receipt) | `failNextWrite` widget/SQLite tests cover the failed-commit path. On device, receipts were saved and shown with the network blocked. |
| Upgrade an existing local-only database without losing receipts; sync-disabled save never reports a cloud acknowledgement | Test-proven (upgrade); **not proven** (sync-disabled build) | Migration tests cover upgrade. The emulator always ran the sync-enabled build, so a sync-disabled save was not exercised on device; the no-connection queue proof above is the closest device evidence. |
| Confirmed Reset Demo clears receipts and pending uploads together; cancel changes neither; after restart old pending uploads stay gone; next visit saves locally | Device-proven | Reset script: dialog names the queued loss, cancel preserves the held sale, confirm clears history and bumps the visit generation, fresh sale syncs under the new sandbox, D1 retains the old sandbox's committed rows. Restart survival of the cleared state follows the restart compare proven in the same run. |

## #14 — Shared device runs (release gate context)

| Criterion | Verdict | Proof |
|---|---|---|
| Airplane-mode and reconnect paths on phone and landscape tablet | Device-proven, with the stated mechanism | Phone: offline receipt, restart identity, reconnect sync (D1 = 1 row, no duplicates). Tablet: landscape order plus full offline/queue session. Airplane state is toggled and read back via `cmd connectivity`; outages are primarily proxy-enforced, so the proof does not depend on emulator radio behavior alone. |
| 200% text, keyboard and rotation inspected | Device-proven | See #23: 200% tender error with real keyboard, Save reachable at 56 dp, rotation intact in both orientations, tablet and phone. |
| Logs and a walkthrough clip kept as release evidence | Logs kept; **clip not recorded** | Run summaries, DB snapshots, proxy audit and screenshots are kept as CI artifacts and PR evidence. No walkthrough clip was recorded in this work; that item stays open. |
| Signed APK, full release gate on the exact release commit, "No GitHub Actions" | Out of scope here | This PR adds evidence tooling only. Signing needs an owner decision (#14), deployment (#15) and physical-device TalkBack/performance (#13) remain blocked as recorded in `docs/release-gate.md`. The emulator workflow is not the release gate. |

## Remaining gaps

- Walkthrough clip for #14 not recorded.
- Physical-device proof (TalkBack, performance, hardware-backed Keystore)
  not run; emulator AndroidKeystore-backed storage only. Tracked by #13.
- Fail-next-write, on-device upgrade and sync-disabled save are
  test-proven, not device-proven.
- Signing, deployment and reviewer sign-off are owner/Captain decisions
  (#14/#15/#16), unchanged by this evidence.

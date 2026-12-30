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
  bounds: pilot 60 minutes, full up to 330 minutes.
- Run: [52803334188](https://github.com/naufaldi/coffeeshop-pos/actions/runs/52803334188)
  at commit `86b3326` — tablet 84 checks PASS, phone
  82 checks PASS, zero FAIL in either device summary. This
  run supersedes run 52785315936 (at `0ba5b64`, tablet 70 / phone 14):
  the phone now runs the full fault chain, the foreign-credential leg
  presents a genuinely issued second visit from inside the emulator,
  and the restart leg compares against D1. The preceding pilot
  ([52801814539](https://github.com/naufaldi/coffeeshop-pos/actions/runs/52801814539),
  same commit) proved the emulator image's HTTP transport for that leg
  (`device-http-tool`/`device-http-transport` PASS via `nc`; the image
  has no curl).
- One build served both devices: release APK SHA-256
  `73296be88db543bfe766b721ebb5efc09a264de2a732ce4bc5858be66f8aad90`
  (1 build, 2 installs, 2 device trials).
- Devices: tablet AVD 2560×1600 @ 320 dpi = 800 dp shortest side (tablet
  layout needs ≥ 600 dp); phone AVD 1080×2400 @ 420 dpi = 411 dp. Image:
  API 35 `google_apis` x86_64. The cited run's boot summaries confirm
  both devices' dimensions and the APK digest above.
- Evidence hygiene: summaries and screenshots carry sale/visit/sandbox IDs
  and SHA-256 hashes of queued payloads only. Credential values, the
  Authorization header, secure-storage contents and raw payloads are never
  printed. The issued second visit's capability exists in runner
  `mktemp` scratch outside the upload root (capability file mode
  0600) plus a brief copy in
  the emulator's `/sdcard/foreign-check` while `device_http.sh` builds
  the request header; both copies are deleted when the phase ends
  (normal and `EXIT` cleanup), and summaries record only a capability
  SHA-256 prefix. The credential is presented from inside the emulator
  by `device_http.sh`, whose request is never printed. Raw DB
  pulls happen in `mktemp` scratch **outside** the upload
  root and are deleted as soon as the sanitized snapshot exists.
  Uploads use an explicit allowlist of evidence paths (summaries,
  snapshots, screenshots, hierarchy dumps, proxy/worker logs, audit
  text files); incidental runtime files (`*-boot.env`, `*.pid`,
  emulator/boot logs) are not uploaded, and a workflow guard also
  fails the pilot and full uploads if any `*.sqlite*` file is present
  in the artifact directory.
  Development-run artifacts from before that fix contained raw local DB
  files and were deleted. The cited run's downloaded artifact was
  verified sqlite-free with no Authorization/Bearer strings in its
  summaries or logs.
  Keystore proof is entry-key presence only; values are never read.
- Scripts: `docs/fault-scenarios.md` (automated session section) and
  `tool/emulator/README.md`.

## #3 — Drift storage: atomic sale, receipt and outbox

| Criterion | Verdict | Proof |
|---|---|---|
| Local tables keyed to one visit: `visit`, `cart`, `sale`, `outbox`, plus `attempt` stub | Device-proven for visit/sale/outbox; **superseded** for `cart` and `attempt` | DB snapshots show visit generation, sales and queue rows keyed to one visit/sandbox. The cart is in-memory by design (TRD R1: "A cart survives rotation, not process death"; system-design.md: "The register owns the cart in memory"), so no persisted cart table is claimed. Payment attempts are explicitly outside the TRD contract ("not part of this contract"; simulated payment attempts outside this change, `docs/trd.md`), so no `attempt` table or stub is claimed. |
| One transaction writes frozen sale, receipt number and outbox row; receipt shows only after commit; transaction assigns the number | Device-proven (post-save state) and test-proven (atomicity) | Device snapshots show the post-save state — receipt plus exactly one queued row — not commit/UI ordering. Atomicity under failure is test-proven by the offline-with-sync-on test in `apps/pos/test/sync_test.dart` (line 262): a forced write failure leaves no sale and no queue row, and the retry commits receipt and upload entry together. |
| Sale ID allocated before commit; double tap and restart reuse it | Restart reuse device-proven; double-tap test-proven | Before/after-restart payload compare is identical (sale identities and queued payload hashes) across repeated force-stop relaunches on both devices (shared restart phase; the phone core phase adds an earlier one). At the restart moment D1 is also queried for the queued sale ID and holds 0 rows — the expected local-only state (saved under airplane + proxy block, never forwarded), which the later lost-reply leg closes by proving the same sale reaches D1 exactly once. Double-tap idempotence is covered by tests in `sync_test.dart`, not exercised on device. |
| Disk failure keeps the cart editable with a visible error (`Gagalkan penyimpanan berikutnya`) | Test-proven only | `failNextWrite` paths in `register_flow_test.dart`, `sync_test.dart`, `tablet_accessibility_test.dart`, `local_storage_test.dart`. Not run on device. |
| Force-stop after save, reopen: same receipt number, lines and totals in Riwayat with Tersimpan di perangkat | Device-proven | Both devices, repeated force-stop relaunches: receipt identical after restart, lines/totals unchanged, payload hashes identical. PR screenshots: offline receipt and after-restart receipt (tablet). |
| Cart survives process death | **Superseded** | TRD R1 limits cart survival to rotation. Rotation survival is device-proven under #23 below. |
| Numbered schema versions with a migration test (clean install and upgrade with pending outbox) | Test-proven | Generated migrations v1/v2 exercised in `sync_test.dart` (`drift_dev` migrations); `schemaVersion => 3` in `lib/services/local_store.dart`. Upgrade on device was not run. |

## #9 — First-slice failure scripts on device

| Criterion | Verdict | Proof |
|---|---|---|
| `docs/fault-scenarios.md` describes each script and how to run it against local Wrangler/D1 and the emulator | Done in this PR | `docs/fault-scenarios.md` automated-session section (drop, hold, reset, quota, expiry, 11-minute attach, foreign credential) plus `tool/emulator/README.md`. |
| Force stop after commit | Device-proven | Shared restart phase on both devices, repeated relaunches (see #3), plus the restart-moment D1 expected-local-only count. |
| Cloud accepts, response lost, retry yields one receipt | Device-proven | The proxy dropped the sync reply (dropped-reply outcomes across the app's retries in the proxy log); the receipt stayed device-saved; the retry synced both sales; D1 holds exactly 2 rows, duplicate query empty. |
| Exact replay | Device-proven | The forwarded retry carried the identical payload hash as the device DB's queued payload (device snapshot hash equals proxy-logged hash); the Worker answered `replayed=true`. No Worker-side hash measurement is claimed. |
| Another visit's credential denied | Device-proven (genuinely issued second visit, presented from the emulator) | Visit B was issued through the Worker bootstrap route (`foreign-visit-b-issued` PASS; summary records B's sandbox/visit IDs and a capability SHA-256 prefix, never the value). B's credential, presented from inside the emulator via `device_http.sh` through the loopback proxy, first synced its own synthetic sale to B's own sandbox (`foreign-visit-b-positive-control`, `200 accepted` — the credential is live), then the same credential presented from the emulator against visit A's sandbox route with A's visit ID was denied `401 unauthorized` (`foreign-credential-denied`). Denial left both visits unchanged in D1: A stayed at 2 rows, B at its 1 positive-control row, the denied sale is absent from both sandboxes, neither sandbox row is revoked (`foreign-d1-*-unchanged-after-denial`, `foreign-denied-sale-absent-*`, `foreign-sandbox-*-not-revoked`), and the device's local snapshot was unchanged (`foreign-local-history-unchanged`). The proxy audit ties both device-presented attempts to the Worker (`foreign-proxy-audit`). This replaces the previous run's fabricated runner-side credential, which is no longer relied on. |
| Reset during upload | Device-proven | Proxy held the sync reply; dialog named the unsynced sale; cancel kept that sale visible in history; confirm cleared history and bumped the visit generation; fresh sale synced to the new visit; D1 keeps 3 rows under the old sandbox and 1 under the new. |
| Quota fallback to local mode | Device-proven | D1 seeded to the 30-sale cap; device sale refused locally as `quota_exceeded`, receipt stays valid on device, D1 unchanged, cash still works past quota. PR screenshot: `Perlu dicek` receipt. |
| Expiry fallback to local mode | Device-proven | Sandbox expiry seeded in the past; sync sheet shows the stopped state naming `sandbox_expired`; visit issue persisted; D1 unchanged; receipts stay local. PR screenshot: sync sheet. |
| Local history and D1 compared after each script: no missing or duplicate receipts | Device-proven | Every leg compares the sanitized local snapshot with explicit D1 counts: restart (queued sale absent from D1 = expected local-only, then exactly once after reconnect), lost-reply (2 rows, 0 duplicates), foreign denial (both sandboxes unchanged, denied sale absent from both, neither revoked, local snapshot unchanged), reset (3 old-sandbox / 1 new-sandbox), quota (30 unchanged, refused sale absent), expiry (1 unchanged) and delayed attach (1 row). Expected local-only receipts are distinguished from loss by the local snapshot showing the sale + queue entry while D1 legitimately holds fewer rows, and from duplication by the per-leg exact-count and duplicate queries. |
| Phone and tablet run recorded | Device-proven (recorded as logs, summaries, screenshots) | Both devices run the full fault chain in this run (tablet 84 checks, phone 82 checks). A walkthrough clip was **not** recorded — see open gaps. |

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
| Sync enabled, no connection: one transaction commits receipt and pending upload; force-stop/reopen keeps same receipt, sale ID and payload | Device-proven (post-save state, restart identity); test-proven (atomic transaction) | Offline save with the network blocked (tablet: airplane enable requested via `cmd connectivity` in portrait plus proxy block; phone: proxy block in its core phase, airplane + proxy block in the shared restart phase): one receipt, one pending entry; after force-stop the payload compare is identical across repeated relaunches on both devices. Transaction atomicity is test-proven as in #3 (`sync_test.dart` line 262); device snapshots show the resulting state, not commit ordering. |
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
- Fail-next-write, on-device upgrade, sync-disabled save,
  post-reset restart persistence, landscape airplane mode and landscape
  200% text are not device-proven (test-proven where stated).
- Signing, deployment and reviewer sign-off are owner/Captain decisions
  (#14/#15/#16), unchanged by this evidence.

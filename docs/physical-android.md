# Physical Android checks for #13

Operator protocol and result sheet for
[#13](https://github.com/naufaldi/coffeeshop-pos/issues/13): TalkBack on a real
phone and a profile-build performance baseline on a named budget phone. This
document is the gate for #13 and one prerequisite of the
[release gate](release-gate.md) for
[#14](https://github.com/naufaldi/coffeeshop-pos/issues/14); writing it does
not close either issue. Emulator evidence in
[device evidence](device-evidence.md) stays credited to the emulator: widget
semantics assertions and simulated-sync screenshots prove neither spoken
labels nor physical-device speed.

**Status: NOT RUN.** No physical phone was attached to the machine that
prepared this protocol, and no physical result may be entered until a run
happens on a named device with the build and method recorded. Every measured
or heard value below starts blank on purpose.

Nothing here signs for publication, deploys, installs on a personal phone, or
clears, uninstalls or changes settings on a device. The only device
operations are the ones the operator explicitly performs for this run, on a
dedicated lab phone holding synthetic data only.

## 1. Device and build identification

Proposed target: Samsung Galaxy A04s (entry-level, 3–4 GB RAM variants).
Suggested is not available: the run records the actual phone used. If a
different budget phone is substituted, record it and treat timing results as
belonging to that phone only.

Record before any trial. Never paste a device serial, guest capability,
token or raw sync payload into evidence; sale, visit and sandbox IDs and
payload SHA-256 prefixes are the most that may be kept.

| Field | Recorded value |
|---|---|
| Trial set ID | `NOT RUN` |
| Date and operator role | |
| Phone: manufacturer, model, RAM | |
| Android version and security patch | |
| System language, TalkBack version and speech language | |
| Battery level, charging state, thermal state | |
| Commit (`git rev-parse HEAD`) | |
| Flutter version, Node/pnpm versions | |
| Profile build command and mode | |
| APK path and SHA-256 | |
| Builds, installs, trials (count each separately) | |
| Backend: local Worker + isolated local D1, proxy port | |

Build the profile APK once per distinct code and configuration, then reuse
it for every trial in the set, following the repository's device-run rules
in [AGENTS.md](../AGENTS.md):

```sh
cd apps/pos
flutter build apk --profile \
  --dart-define=SYNC_API_URL=http://127.0.0.1:8788/v1
sha256sum build/app/outputs/flutter-apk/app-profile.apk
```

`SYNC_API_URL` is compile-time (`String.fromEnvironment('SYNC_API_URL')` in
[main.dart](../apps/pos/lib/main.dart); empty means local-only, which cannot
run the reconnect or active-sync trials). A physical phone reaches the host
loopback proxy through a USB reverse mapping (`adb -s "$LAB_SERIAL" reverse tcp:8788
tcp:8788`, scoped to the selected device); the proxy at `tool/emulator/proxy.py` forwards to the local
Worker on `127.0.0.1:8787` with an isolated local D1, as in
[tool/emulator/README.md](../tool/emulator/README.md). Do not use the
emulator-only `10.0.2.2` host on physical hardware, and do not substitute a
public endpoint if the tunnel fails: a failed tunnel ends the online trials
as blocked, it does not reroute them.

### Fail-closed device selection

Run preflight before any mutation (install, reverse, settings). It must exit
non-zero, before any device change, when adb is missing, no device is
authorized, more than one device matches, the named device is offline or
unauthorized, or the attached device is an emulator. The operator sets
`LAB_SERIAL` to the serial shown by `adb devices` for the lab phone and
`EXPECTED_MODEL` to the recorded model; serials belong in the operator's
shell only, never in this document or a committed log.

```sh
set -euo pipefail
command -v adb >/dev/null || { echo "preflight: adb not found" >&2; exit 1; }
[[ -n "${LAB_SERIAL:-}" && -n "${EXPECTED_MODEL:-}" ]] \
  || { echo "preflight: set LAB_SERIAL and EXPECTED_MODEL" >&2; exit 1; }
# Refuse emulator serials and network (TCP/IP) targets outright: only a
# confirmed USB transport may be selected.
[[ "$LAB_SERIAL" != emulator-* && "$LAB_SERIAL" != *:* ]] \
  || { echo "preflight: emulator/network target, refusing" >&2; exit 1; }
line="$(adb devices -l | awk -v s="$LAB_SERIAL" '$1 == s')"
state="$(awk '{print $2}' <<<"$line")"
transport="$(awk '{print $3}' <<<"$line")"
[[ "$state" == "device" ]] \
  || { echo "preflight: device not authorized/online" >&2; exit 1; }
[[ "$transport" == usb:* ]] \
  || { echo "preflight: not a USB transport" >&2; exit 1; }
emulator="$(adb -s "$LAB_SERIAL" shell getprop ro.kernel.qemu | tr -d '\r')"
model="$(adb -s "$LAB_SERIAL" shell getprop ro.product.model | tr -d '\r')"
[[ "$emulator" != "1" && "$model" != *sdk_gphone* && "$model" != *sdk* ]] \
  || { echo "preflight: emulator attached, refusing" >&2; exit 1; }
[[ "$model" == "$EXPECTED_MODEL" ]] \
  || { echo "preflight: model mismatch" >&2; exit 1; }
echo "preflight: $model selected over USB"
```

No automatic `adb install`, `pm clear`, `reverse` removal or settings change
runs from this snippet. Fresh-install trials use a dedicated lab phone whose
app data the operator deliberately clears for the run; never clear or
uninstall on a personal phone to follow this protocol. Record which trial
used a fresh install and which reused the installed build.

When adb is unavailable, the correct outcome is the rehearsal result: the
preflight fails and nothing on any device changes. Rehearse that path (and
the no-device path) on the preparation machine and record the exit status;
that rehearsal is local proof of the guard, not physical proof.

## 2. Network isolation, kept distinct

Two proofs must not be conflated:

- **Isolated offline.** No `adb reverse` mapping exists, airplane mode is on
  and the operator verifies radios off (Wi-Fi, mobile, Bluetooth state as
  displayed). Airplane mode does not sever a USB reverse tunnel, so the
  tunnel must be absent — and recorded absent — for offline trials. A sale
  saved here credits only local save: receipt identity, **Tersimpan di
  perangkat**, and persistence after force-stop and reopen.
- **Active sync under controlled delay.** The reverse tunnel is created,
  the proxy is in `forward`, and a real sync through the tunnel is observed
  before any online trial is credited. Record the tunnel, proxy mode and
  radios as separate facts per trial; restoring one is not evidence for the
  other.

Cleanup removes only what the run created: the task's reverse mapping
(`adb -s "$LAB_SERIAL" reverse --remove tcp:8788`), any held reply
(`POST /release` below), and settings the operator changed, restored from
the recorded initial state.

## 3. Timing protocol

No latency budget exists yet for this app; the PRD names this the baseline
to record, not a target to meet. Record raw milliseconds per trial, sample
count, errors, and range and median for repeats. Report first-install cold
trials separately from later cold-process trials on the installed build.
Count builds, installs and trials separately in every report.

Timings, each from a time-aligned input/frame trace plus a screen recording
at a known frame rate (state the frame rate and its measurement uncertainty;
a frame timestamp is not a sub-frame measurement):

| Timing | Start event | End event |
|---|---|---|
| Offline readiness | Launcher tap on the app icon | Guest entry (**Coba Coffeeshop**) visible and tappable |
| Catalog ready | Guest-entry activation (human input, annotated) | Seeded catalog items tappable |
| First sale | Launcher tap | First visible saved receipt frame |
| Cash-save latency | Save activation | First visible saved receipt frame |

Do not substitute Android activity-launch time, process start, or HTTP
latency for these events. A fast rejection or an unfinished asynchronous
save is an error trial, not a fast save: a trial counts only when the
receipt shows the expected identity, lines and total, the sale persists
after force-stop and reopen, and — for online trials — exactly one D1 row
exists for the sale ID after reconnect.

### Trial sets

1. **Cold offline readiness.** Fresh install (or cleared app data on the lab
   phone), airplane mode verified, tunnel absent. Tap launcher icon; time
   to guest entry and to tappable catalog. Repeat cold-process launches on
   the installed build and report them separately.
2. **First sale.** From launch, ring up the standard cart (2× Es Kopi Susu
   at Rp18.000 + 1× Roti Bakar Cokelat at Rp12.000 = Rp48.000), tender
   Rp50.000 cash, Save once. Time launch → first visible saved receipt.
3. **Cash-save latency, sync idle.** Same cart and tender with sync enabled
   and the queue empty; time Save activation → first saved receipt frame.
   Repeat for a median.
4. **Cash-save latency, sync active.** The proof is that sale two's Save
   activation falls inside sale one's held-sync window. The register has
   one cart and a successful Save clears it, so sale two cannot be staged
   before sale one is saved. Instead, queue sale one offline first, stage
   sale two, then bring sale one's retry into the held window:

   1. With no reverse tunnel present (record it absent), save sale one —
      the identical cart and tender — offline. Confirm it is queued:
      receipt reads **Tersimpan di perangkat** and the sync sheet/history
      shows it pending.
   2. Stage sale two: build the identical cart and enter the Rp50.000
      tender, stopping before Save.
   3. Arm the hold. Both control endpoints require POST; `-f` makes any
      HTTP error fail the trial loudly instead of silently not holding:

      ```sh
      curl -fsS -X POST http://127.0.0.1:8789/hold-next \
        -H 'content-type: application/json' -d '{}'
      ```

   4. Create the tunnel scoped to the selected device
      (`adb -s "$LAB_SERIAL" reverse tcp:8788 tcp:8788`), then trigger
      sale one's retry (**Sinkronkan sekarang** or reconnect) and await
      the proxy log's `holding_reply` for sale one's ID; note that
      timestamp (T0). The sync is now in flight and held.
   5. Save sale two from the staged cart during the hold, timing it the
      same way. Record the Save timestamp: it must fall after T0 and
      before release. Release only after a specified, measured hold
      interval shorter than the 10 s sync timeout in
      [sync_client.dart](../apps/pos/lib/services/sync_client.dart), so the
      held reply lands as a success, not a timeout:

      ```sh
      curl -fsS -X POST http://127.0.0.1:8789/release \
        -H 'content-type: application/json' -d '{}'
      ```

   5. Overlap is proven only by time alignment: the proxy log's
      `holding_reply` timestamp for sale one, sale two's Save timestamp,
      and `released_held_reply` must show Save inside the held window.
      A `holding_reply` line alone does not prove overlap. Record missed
      overlaps (Save outside the window, or sync finished first),
      timeouts and errors as separate outcomes, never averaged into
      latency. Afterwards verify: both receipts persist, exactly one D1
      row per sale, no duplicates, and checkout was never blocked by the
      held sync.

No controlled-delay result may be reported as CPU, radio or bandwidth
throttling: the hold adds response delay only. Airplane mode and proxy
`block` (HTTP 503) are outage conditions, not throttling measurements.
This protocol's planned throttling condition is deliberately limited: a
documented held response delay is the reproducible local condition, and it
satisfies "checkout stays usable while sync is slow" without claiming any
shaped link. A real throttle (for example a device network shaper) remains
outstanding — if one is later used, record the actual setting or trace and
report it separately from the delay trial. The delay trial is labelled as
delay, never throttling.

Results table (fill during the run; blank means not run):

| Set | Trial | Start ms | End ms | Duration ms | Errors | Receipt verified | D1 rows |
|---|---|---|---|---|---|---|---|
| Cold offline | `NOT RUN` | | | | | | |
| First sale | `NOT RUN` | | | | | | |
| Save, sync idle | `NOT RUN` | | | | | | |
| Save, sync held | `NOT RUN` | | | | | | |

## 4. TalkBack protocol

Run on the same recorded phone and build, with TalkBack on, speech language
and version recorded in §1. Navigate by swipe and double-tap only, without
sighted assistance, and move focus both forward and back. Every reachable
control on every visited screen gets a row: icon-only controls, disabled
controls, quantity controls, and dismiss/back all count. A control that
cannot be reached or understood is a finding, not a skipped row.

Walk this flow (from PRD P2 and [fault scenarios](fault-scenarios.md)):

1. Launch; find and activate **Coba Coffeeshop**; hear the catalog arrive.
2. Add 2× Es Kopi Susu and 1× Roti Bakar Cokelat; check each item name,
   price, quantity and the Rp48.000 total by ear.
3. Open checkout (**Bayar**); enter a short tender and hear the
   insufficient-cash error; enter Rp50.000 and hear Rp2.000 change.
4. Save exactly once; hear the receipt number, lines, total and
   **Tersimpan di perangkat**; confirm no duplicate save from a second
   activation.
5. Open **Riwayat** and the sync sheet; hear local-vs-cloud status,
   **Sinkronkan sekarang**, and any queued/error state. Check focus stays
   inside the sheet while open and returns sensibly on close.
6. Reconnect, retry from the sheet, and hear the receipt become
   **Tersinkron** with the same number and total.

Inventory (fill during the run; observed speech stays blank until heard):

| Screen | Control (expected meaning) | Observed utterance | Role/state heard | Focus order/return | Result |
|---|---|---|---|---|---|
| Launch | Coba Coffeeshop (guest entry) | | | | `NOT RUN` |
| Catalog/register | Item tiles, quantity steppers, cart/order, Bayar | | | | `NOT RUN` |
| Checkout | Tender entry, short-tender error, change, Save | | | | `NOT RUN` |
| Receipt | Receipt number, lines, total, change, saved-on-device status | | | | `NOT RUN` |
| History/sync sheet | Sync status, Sinkronkan sekarang, dismiss/close | | | | `NOT RUN` |

Checks per control: spoken label matches the visual meaning; role and
selected/disabled state are announced; amounts are spoken understandably
(Rp48.000, Rp2.000 change); focus order follows the task; nothing essential
is reachable only by sight. Steps that could not be performed stay listed
as untested with the reason — they are never credited to the emulator,
whose semantics assertions in
`apps/pos/test/tablet_accessibility_test.dart` and screenshots in
`apps/pos/integration_test/flow_screenshots_test.dart` cover widget labels
and layout, not speech.

Defects found go to separate issues with device, build and reproduction;
this sheet records the defect reference, not a fix.

## 5. Release dependency order

Evidence gaps and next owner actions for issues #13–#16. Local preparation
is done in this repository; approval gates belong to the owner and are
never discharged by a document.

| Order | Issue | Work | Blocked on | Next owner action |
|---|---|---|---|---|
| 1 | #13 | TalkBack walkthrough and profile baseline on a named budget phone (this protocol) | A physical lab phone, a physical operator, and a local Worker/D1+proxy setup | Operator runs §1–§4 and fills the sheets |
| 2 | #14 | Release gate on the exact release commit: lockfiles, format/analyze, Flutter tests, TS typecheck, Vitest core + clean local D1, Worker dry-run, signing setup, physical airplane/reconnect on phone and landscape tablet, 200% text, keyboard, rotation, release-build QR spot check, logs and walkthrough clip | #13 evidence; an owner decision on signing-secret custody for this public repo (release builds currently use the debug key) | Release owner runs [release-gate.md](release-gate.md) §6 pass rule, #13 included; the missing airplane/landscape/target-size checks beyond #13's phone scope stay under #14, not #13 |
| 3 | #15 | Deploy the Worker to `workers.dev` and D1 on the Free plan (separate test/public databases, additive migrations reviewed so the previous Worker still runs), publish the signed APK to GitHub Releases with sideloading notes, and ship the short cash-and-QR walkthrough with a plain account of what was verified and left out | #14 passing on one commit, plus explicit owner approval to deploy and publish | Owner approves; operator applies migrations before the Worker, smoke-tests the published `workers.dev` endpoint and API-down cash, and documents the rollback path |
| 4 | #16 | Five unaided reviewer sessions against the PRD measures: from launch of the installed APK to a saved receipt, then post-attempt questions on local-vs-synced and the nonpayable QR | #15 published installable APK and invited, consenting reviewers | Facilitator observes sessions without helping; targets: ≥4/5 reach a saved receipt within two minutes of launch, ≥4/5 explain local vs synced, 5/5 recognize the QR as nonpayable. Ask after the attempt, turn misunderstood copy into issues, and add no analytics to checkout |

Emulator runs already recorded in [device evidence](device-evidence.md)
partially support #14 (proxy-enforced phone outage, portrait 200% tablet
inspection, rotation). They do not discharge the physical parts of #13 or
#14, the signing criterion, or the walkthrough clip, and no release may be
called passed while those rows are open.

## 6. Local rehearsal proof

What can be rehearsed without hardware, and was before this protocol was
accepted: the preflight guard exits non-zero with adb missing or no device
(noted in §1); the proxy control endpoints (`/hold-next`, `/release`,
`/mode`) respond on loopback and log only sale IDs and payload hashes
([tool/emulator/README.md](../tool/emulator/README.md)); the standard
local checks pass (`tool/check.sh`, `apps/pos/tool/release_apk_test.sh`,
`pnpm deploy:dry-run` in `services/api`). A held synthetic sync through the
loopback proxy rehearses the hold/timing sequence and its logging. None of
this is physical-device evidence and none of it may be entered in the
results tables above.

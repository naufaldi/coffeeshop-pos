# POS release gate

The checks a release candidate must pass on one exact commit before it may be
published. This document is the gate for
[#14](https://github.com/naufaldi/coffeeshop-pos/issues/14); writing it does
not close #14. Signing, the on-device runs and the walkthrough named below
have not been done yet, so no release can pass this gate today. The physical
phone runs TalkBack and the budget-phone baseline are specified in
[physical Android checks](physical-android.md) for
[#13](https://github.com/naufaldi/coffeeshop-pos/issues/13); all of its
results are `NOT RUN` until an operator runs them on a named device.

Nothing here deploys, signs for publication or uploads anything. The Worker
step is a dry run, the APK step builds locally, and publication stays under
[#15](https://github.com/naufaldi/coffeeshop-pos/issues/15), which needs the
owner's approval after #14. Local development checks alone do not authorize
publication (see the [TRD](trd.md#build-order-and-release-gate)).

## 1. Pin the candidate

Run every step on the same commit and record it first:

```sh
git rev-parse HEAD
git status --porcelain   # must be empty
```

Keep with the run: the date, machine, Flutter and Node/pnpm versions, and the
exit status of each step. A pass is only evidence for that commit. If `main`
moves, checks that already passed on unchanged packages do not need a rerun;
a change to a package invalidates that package's checks.

## 2. Automated checks

GitHub Actions runs the same script as local development:
[`.github/workflows/checks.yml`](../.github/workflows/checks.yml) executes
`tool/check.sh` on every pull request and on `main`, one read-only job per
package. There is no separate CI-only gate to keep in sync; fix the script or
the code, not one side. Keep the green run for the exact commit as evidence.

```sh
export PATH="$(tool/flutter-bootstrap.sh --sdk-only):$PATH"   # pinned Flutter 3.44.6, Linux x86_64
npm install --global "$(node -p 'require("./services/api/package.json").packageManager')"  # pinned pnpm, as in checks.yml
tool/check.sh          # both packages; tool/check.sh pos | api for one side
```

The pnpm install matters: a corepack-managed pnpm that cannot switch to the
`packageManager` version fails `tool/check.sh api` at the install step.
`pnpm` then selects the pinned Node for every API script.

What that covers, per
[CONTRIBUTING.md](../CONTRIBUTING.md):

| #14 criterion | Check | Expected evidence |
| --- | --- | --- |
| Lockfiles | `flutter pub get --enforce-lockfile` and `pnpm install --frozen-lockfile` inside `tool/check.sh` | Both succeed without modifying a lockfile |
| Dart format and analyze | `dart format --set-exit-if-changed` on maintained sources, `flutter analyze` with strict casts and the async/dynamic-call rules | Zero findings |
| Generated code | Drift code and schemas regenerated in a scratch copy and diffed | No differences |
| Flutter tests | `flutter test` | All pass, including the layout tests at 200% text in phone portrait/landscape and tablet sizes, and the sync tests against an in-memory server |
| TypeScript strict typecheck | `pnpm typecheck` in `services/api` | Zero errors; do not relax `tsconfig.json` to get green |
| API lint and Effect diagnostics | Biome (`pnpm lint`) and `pnpm lint:effect`, with the file-count guard in `tool/check.sh` | Zero warnings; every project file checked |
| API tests on a clean DB | `pnpm test` in `services/api`: the core suite plus the local-D1 suite (`@cloudflare/vitest-plugin` applying `migrations/` to a fresh database) | All pass, including the limit tests below |

Admission and quota limits (#7) are covered by those API tests, not by
hammering a shared service: 100 new sandboxes per UTC day, 30 new sales per
sandbox lifetime with `quota_exceeded` rejections past the cap, the Workers
rate-limit bindings, and the scheduled cleanup of expired and long-revoked
sandboxes. See the [API reference](../services/api/README.md#admission-caps-rate-limits-and-cleanup-7)
for the exact behavior, including the known limit where a visit refused by
the day cap later gets `bootstrap_expired`. The emulator quota script ran
in the completed #9 device session (see [device evidence](device-evidence.md));
repeating it on physical hardware, where required for release, stays a #14
run — #13 covers only the phone TalkBack walkthrough and profiling baseline.

### Worker dry run

```sh
cd services/api
pnpm deploy:dry-run    # wrangler deploy --dry-run --outdir dist
```

Expected: bundling succeeds and Wrangler reports the bundle size. This proves
the Worker builds; it deploys nothing. `wrangler.jsonc` still carries the
placeholder D1 `database_id` — a real ID is added only when #15 approves a
deployment, so a dry run must never be read as a deployed endpoint.

### Live sync against the real Worker

`tool/check.sh` does not run this; it is skipped unless `LIVE_SYNC_API` is
set. With the local API running in a second terminal:

```sh
cd services/api
pnpm install
pnpm db:migrate:local
pnpm dev               # http://127.0.0.1:8787

cd apps/pos
flutter test test/live_sync_test.dart --dart-define=LIVE_SYNC_API=http://127.0.0.1:8787/v1
```

Expected: all five tests in [fault scenarios](fault-scenarios.md) pass
against the real Worker and local D1 — mixed cash/QR receipts surviving a
restart and a lost reply (the exact replay is answered with
`replayed: true`), legacy invalid receipts not stranding a later sale, a
lost reply with a second offline sale and a restart before retry, a
rolled-back reset retaining the offline queue, and a reply landing after a
confirmed reset changing nothing.
Then confirm the server side, as in that document: one D1 row per sale, and
the duplicate query (`group by sandbox_id, sale_id having n > 1`) empty.
This reuses the existing sync scripts; it adds no new recovery behavior
(#8's client work is not reopened here).

### Release tooling self-test

```sh
cd apps/pos
tool/release_apk_test.sh
```

Runs `release_apk.sh` against a stub `flutter` in about two seconds (cold
build, cache hit, changed source, corrupt entry, failed build). Expected:
all cases pass. See [release_apk.md](../apps/pos/tool/release_apk.md) for
what the cache key covers.

## 3. APK build (local only, not a signed release)

```sh
cd apps/pos
tool/release_apk.sh --no-cache -- --dart-define=SYNC_API_URL=http://10.0.2.2:8787/v1
sha256sum build/release-apk/app-release.apk
```

On a physical phone the same define points at `http://127.0.0.1:8788/v1`
reached through a USB reverse mapping to the host loopback proxy; see
[physical Android checks](physical-android.md) §1. The `10.0.2.2` host above
is emulator-only.

Expected: `build/release-apk/app-release.apk` plus its SHA-256, recorded
with the build command. The sync URL is compile-time
(`String.fromEnvironment('SYNC_API_URL')` in
[main.dart](../apps/pos/lib/main.dart); empty means local-only), so the gate
APK is built with the define above — without it the APK cannot run section
4's reconnect and D1-comparison steps. `--no-cache` forces a fresh build for
gate evidence; later builds may reuse an APK this machine built from
identical inputs (source, lockfile, toolchain and debug keystore are in the
cache key) — record hit or miss. A reused APK is byte-identical to a rebuild
on that machine, per the measurements in
[release_apk.md](../apps/pos/tool/release_apk.md). `release_apk.sh` copies
its result to `build/release-apk/app-release.apk`; a plain
`flutter build apk --release` instead leaves
`build/app/outputs/flutter-apk/app-release.apk`, so checksum the path your
build produced.

**Signing is not set up.** The `release` build type in
[`android/app/build.gradle.kts`](../apps/pos/android/app/build.gradle.kts)
still uses `signingConfigs.getByName("debug")` under a TODO, so release
builds are signed with the machine's debug key. That APK is fine for local
device checks and sideloading a test build. It is **not** a publishable
signed release: do not upload it to GitHub Releases.

Setting up signing is the remaining #14 criterion, and it needs an owner
decision first: this repository is public, so no keystore or plaintext key
configuration may be committed. The ignore rules already cover
`key.properties`, `*.keystore` and `*.jks` under `apps/pos/android/`; the
keystore itself, and any secret configuration (SOPS or otherwise), stay
outside git until the owner decides how a public repository holds them.
Evidence when this is done: the signing configuration wired in
`build.gradle.kts`, the keystore absent from `git ls-files`, and the signer
certificate digest recorded from the built APK — never the keystore or its
passwords.

## 4. On-device runs

The widget layout tests in section 2 are not a substitute for these runs.
[`.github/workflows/android-emulator.yml`](../.github/workflows/android-emulator.yml)
executes them on GitHub-hosted tablet and phone emulators against the
release APK from section 3 (built with the proxy URL
`SYNC_API_URL=http://10.0.2.2:8788/v1`, the proxy forwarding to the local
Worker on loopback); per-criterion verdicts and evidence are recorded in
[device evidence](device-evidence.md). The same steps remain the manual
script for a local emulator, following [fault scenarios](fault-scenarios.md):

- **Airplane mode, then reconnect** — phone and landscape tablet. Offline:
  ring up a cash sale (2× Es Kopi Susu + 1× Roti Bakar Cokelat, Rp50.000
  tender) and confirm the receipt reads **Tersimpan di perangkat**. Back
  online: it becomes **Tersinkron**, via reconnect or **Sinkronkan sekarang**.
  Compare local history with D1 after each step.
- **Process death** — force-stop right after saving, reopen offline: same
  receipt, lines, total and one pending upload with the same ID. Proven on
  the hosted emulators in the completed #9 session; physical repetition is
  owed under #13 (see [physical Android checks](physical-android.md)).
- **Reset** — cancel leaves everything; confirm names the queued loss,
  deletes the local visit, and the next sale starts at `CS-0001` in a new
  visit. A held reply for the old visit changes nothing.
- **Quota and expiry on device** — refused sales show **Perlu dicek** /
  **Ditolak server** while cash keeps working; an expired or refused visit
  shows **Sinkronisasi berhenti** and keeps receipts local.
- **Inspection** — 200% text, keyboard open while typing cash, and rotation
  in both directions, on phone and tablet. Checkout and Save must stay
  reachable with targets of at least 48 dp.

The device fault scripts ran in the completed #9 Android session on hosted
emulators, with per-criterion verdicts in [device evidence](device-evidence.md).
The TalkBack walkthrough and budget-phone profile baseline on a physical
phone remain #13, specified in [physical Android checks](physical-android.md).
Rotation must preserve the cart **and** the catalog and history scroll
position — the behavior fixed for
[#10](https://github.com/naufaldi/coffeeshop-pos/issues/10) and merged to
`main`. A candidate built before that fix fails this item on scroll position
(the cart survives); rerun the gate on a commit containing the fix instead
of waiving the step.

Expected evidence: for each device, the build (commit and APK SHA-256),
captures or a walkthrough clip covering the steps above, and the local
history vs D1 comparison. Keep logs free of guest capabilities, tokens and
raw payloads; the test scripts print sandbox and sale IDs, which are fine to
keep, but never commit a capability.

## 5. Blockers, kept separate

`docs/release-gate.md` (this file) is one of #14's four criteria. The rest
of #14, and #13–#16, stay open and are not consequences of this document:

| Issue | Criterion / work | Blocked on |
| --- | --- | --- |
| #14 | Release signing set up, keystore out of git | Owner decision on secret storage in a public repository, then wiring `build.gradle.kts` |
| #14 | Airplane/reconnect runs on phone and landscape tablet; 200% text, keyboard and rotation inspected | Partially supplied by the emulator session in [device evidence](device-evidence.md) (phone outage was proxy-enforced, tablet airplane ON state not read back, landscape airplane and landscape 200% not exercised, no phone 48 dp measurement); the unperformed physical remainder — landscape airplane, landscape 200% text and phone target measurement — stays under #14 and is not discharged by #13's phone-only TalkBack/baseline runs; the rotation item requires a candidate containing the #10 fix |
| #14 | Logs and a walkthrough clip kept as release evidence | The device runs above; publication itself is #15 |
| #13 | TalkBack walkthrough on a real phone; profile baseline on a named budget phone | A physical lab phone and operator; protocol and `NOT RUN` result sheets in [physical Android checks](physical-android.md); #14 listing it as a dependency does not make this document that proof |
| #15 | Deploy Worker and D1, publish signed APK and walkthrough | Owner approval, after #14 passes; depends on #14 |
| #16 | Five reviewer sessions against the PRD measures | An installable signed APK from #15; depends on #15 |

#14 also lists #9 and #12 as dependencies. #12 was closed as not planned
(superseded by the offline static-QR design in PR #49, see the
[TRD](trd.md)); #9 was closed completed: the hosted-emulator session in
section 4 ran and is recorded in [device evidence](device-evidence.md),
with the physical-device remainder tracked by #13.
The former "No GitHub Actions" criterion is superseded: CI exists and runs
`tool/check.sh` (section 2). Per the
[PRD](prd.md#how-we-know-it-works), the reviewer targets in #16 and the budget-phone
baseline in #13 are proposed release targets, not observed results.

## 6. Pass rule

The gate passes only when sections 2–4 pass on the same commit, with signing
(section 3) in place and the #13 physical checks in
[physical Android checks](physical-android.md) actually run on a named
device (isolated offline and active-sync held-reply trials kept distinct,
TalkBack inventory filled from heard speech). Anything unperformed is listed
as outstanding in the release notes — an unchecked step is a gate that has not passed, not a
passed gate with a footnote. Publishing the APK and walkthrough, and
deploying the Worker, are #15 and need separate approval; passing this gate
does not authorize either.

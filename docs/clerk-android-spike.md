# Clerk Flutter SDK spike on Android — findings and decision

Refs #17. Investigation only: no production runtime changes, no live Clerk
configuration, accounts, credentials, signing, or device runs. Companion
issues: API verification #18, app sign-in mode #19, production instance #20,
read API #21, web admin #22.

## Decision

**No-go for committing to account sync (#18/#19) or web admin (#22)
architecture on this evidence.** Go only for continuing the spike once the
prerequisites below are supplied by the account owner.

What is proven locally is narrow: the pinned SDK resolves on its own and
with the POS runtime constraints copied in, Dart-compiles against its
real types in the SDK-only project, and an app-owned auth interface can
drop bearers that complete after sign-out. Whether a native session
can be created, resumed and signed out on a signed Android build — and
what the native token actually claims — is entirely unverified. The
guest path is unaffected either way (see Isolation).

## Method and environment

- Disposable scratch Flutter projects under a private work directory, not
  committed. Two resolutions: SDK alone, and SDK added to a copy of the
  POS runtime dependency constraints (`apps/pos` at `f7da871`; POS dev
  dependencies — build_runner, drift_dev, integration_test — were not
  copied, and the combined project was only resolved, never compiled).
- Flutter 3.44.6 / Dart 3.12.2 via `tool/flutter-bootstrap.sh --sdk-only`.
- `clerk_flutter: 0.0.18-beta` as named in issue #17 (historical TRD;
  the current `docs/trd.md` excludes Clerk from its slice); resolved
  from pub.dev, lockfile sha256
  `f5531673ed9953a8a9db88a98cd99e9b0ba89cb06860d42a5f491382c52dcf26`.
  Transitive `clerk_auth 0.0.18-beta`.
- Resolved SDK sources read in the pub cache. Counts for this run:
  0 APK builds, 0 installs, 0 device/emulator trials.

Reproduce (setup only — `flutter create` scaffolds a template; the
adapter and its tests, and the second resolution with POS runtime
constraints, are the spike steps on top):

```bash
export PATH="$(tool/flutter-bootstrap.sh --sdk-only):$PATH"
flutter create --org dev.naufaldi.spike --project-name clerk_spike clerk_spike
cd clerk_spike && flutter pub add clerk_flutter:0.0.18-beta && flutter pub get
flutter analyze && flutter test
```

## Observed: compatibility

- Solver passes alone and with the POS runtime constraints copied
  (rakit_ui at `c88a575`, drift 2.35.4, flutter_secure_storage 11.2.0,
  connectivity_plus 7.3.2, qr_flutter 4.1.0, http 1.6.0). No overrides.
  The combined resolution was not compiled: no Clerk imports or adapter
  code were added to it, so combined Dart/Android compilation with the
  full POS dev-dependency set remains unproven.
- SDK floors are Flutter >= 3.27.4 / Dart >= 3.6.2; the pinned toolchain
  satisfies them. Template and POS `android/app/build.gradle.kts` both use
  Java/Kotlin 17 and `flutter.compileSdkVersion` /
  `flutter.minSdkVersion` / `flutter.targetSdkVersion`; no divergence in
  source. Native (Gradle) compilation was **not** run.
- The SDK README is explicit: community-maintained, beta, "breaking
  changes should be expected until the first stable release (1.0.0)".
  Android integration requires the `INTERNET` permission; the POS
  manifest already declares it (`apps/pos/android/app/src/main/AndroidManifest.xml`).

## Observed in SDK source (not runtime-proven)

- Token flow: `Auth.sessionToken()` returns the cached token or polls
  `POST /v1/client/sessions/{sessionId}/tokens`. Requests carry
  `_is_native=true` and an `x-mobile: 1` header on non-web platforms, and
  the persisted client token as `Authorization` when present.
- `SessionToken` parses header/body without verification and reads `exp`
  (with a 10 s safety buffer), `nbf`, and org keys (`org_id`, `o.id`). A
  grep of both packages finds no `azp`, `aud`, or `iss` handling: client
  decode is not verification, and nothing in the SDK proves what a native
  token claims.
- Persistence — the main design risk found. `TokenCache` persists session
  tokens and the client token through a `Persistor`. The default
  `DefaultPersistor` writes plaintext JSON (`clerk_sdk.json`) into the app
  documents directory with a 600 ms debounced save; `terminate()` cancels
  the pending timer, so a force-stop inside the window can drop the write.
  The POS stores its guest capability in `flutter_secure_storage`, never
  SQLite/plain files. Any production use must therefore supply a custom
  secure-store-backed `Persistor` (the config accepts one) and prove
  sign-out/restart clearing on device. This is a prerequisite, not a detail.
- Sign-out awaits the API `signOut()` call, then deletes the persisted
  client key; a stale client-refresh guard exists in `ClerkAuthState`
  (it screens refresh responses, not stale bearers). Behavior on cold
  restart, offline resume and account switch is source-only here.

## Observed locally: adapter and isolation

The spike wraps the real SDK types (`ClerkAuthState.sessionToken().jwt`,
`signOut()`) behind an app-owned `AccountAuth` interface
(sign-in state, fresh bearer, sign-out) with a generation guard: every
sign-out invalidates in-flight fetches, and a missing or throwing bearer
delegate returns null. The guard performs no connectivity check of its
own, and the Clerk delegate can still return a cached JWT
(`Auth.sessionToken()` serves the cache before polling) — so this proves
only stale-completion dropping, not offline semantics. `flutter analyze`
is clean and 5 guard tests pass (unavailable delegate, thrown fetch, good
fetch, stale completion after sign-out dropped, sign-out calls delegate
once and blocks later bearers).
These are deterministic doubles, not Clerk behavior.

Guest isolation: the unchanged POS has no Clerk in `pubspec.yaml` or
`pubspec.lock` (0 matches), and `tool/check.sh pos` passes on `f7da871`
(98 passed, 8 skipped, including the offline cash/QR, restart and
local-only tests). That proves today's guest graph and tests, not account
behavior. The existing guest store holds a single visit
(`local_store.dart`) with its capability in secure storage; it must never
be repurposed as an account store — #19 needs owner/visit-partitioned
storage designed separately.

## Not verified — blockers for #17

Each needs an owner-supplied, authorized setup; none was attempted:

1. Clerk dev instance with Native API enabled, Android package/signing
   identity, redirect/deep-link configuration, and a test identity. No
   clearly matching Coffeeshop instance was visible in the connected
   inventory, and no credentials may be committed to this public repo.
2. Signed spike APK proving online sign-in → fresh bearer → background/
   resume → cold restart → offline resume/expiry → reconnect/refresh →
   sign-out → restart, plus cancellation and account-switch staleness.
   `flutter analyze`/test compile Dart only; no APK was built or signed.
3. Native token claim shape (names/types/presence of `iss`, `sub`, `sid`,
   `azp`, `aud`, client context) compared against browser tokens.
   Record names only — never raw tokens or identities. Until native
   client binding is proven, the #18 verifier must fail closed.

## Dependency and proof plan for #18–#22

- **#18 (after #5, #17):** `jose` verifier against cached issuer JWKS —
  alg/signature/`exp`/`nbf`/`iss`, explicit native vs browser context, no
  broad fallback. Sandbox created from the verified `sub` only —
  client-sent owner/role ignored, and no promotion or merge of a guest
  sandbox into an account sandbox. Tests: wrong issuer, expired, foreign
  account, guest capability on an account route, one enrolled writer per
  sandbox, second installation read-only.
- **#19 (after #8, #17, #18):** "Masuk dengan Clerk" (connectivity
  required) opens a separate account visit; guest receipts never move.
  Proof: guest → A → offline same A → sign-out → B → delayed A retry;
  hidden history locked, pending rows preserved, uploads only with a
  fresh matching session; expiry never blocks guest checkout.
- **#20 (after #15, #19):** production instance, domain and redirects
  (cost/approval gate), signed-APK smoke including wrong-origin and
  bad-token cases; the signed-in build is published only after this
  passes; guest demo unaffected.
- **#21 (after #18):** bounded paginated reads of the current account
  sandbox's synced receipts and fake payment status, scoped to the
  verified `sub`; browser tokens only from the configured origin with
  `azp` checks; guest/foreign/expired denied; unsynced data never shown
  as failed; exact CORS allowlist (CORS is not authorization).
- **#22 (after #21):** read-only React SPA, own sandbox on first screen
  showing synced receipts and fake payment status; Playwright
  two-account/anonymous scope proof, and the admin build plus Playwright
  check join the release gate; no global roles, no web register.

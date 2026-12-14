# Coffeeshop POS — Technical Requirements

**Approved design baseline · 4 December 2026** · Companion: [Product Requirements](prd.md)

Build an Android phone/tablet register that works from a cold start without a connection. A visitor can save a fake cash sale, force-close the app, recover the receipt, and sync the same sale after reconnecting. A connected simulator demonstrates QRIS recovery without a provider or real payment. Clerk adds an optional signed-in mode, and a later web admin reads that account’s synced demo receipts. The portfolio should show why the register behaves correctly under interruption, not just what the screens look like.

## Scope and interfaces

| Location | Responsibility |
| --- | --- |
| `apps/pos/` | Flutter Android app, device SQLite, cart, receipt history, outbox and optional Clerk sign-in |
| `services/api/` | TypeScript Effect application, versioned Fetch API and runtime/database adapters; numbered SQL migrations and Worker configuration |
| `apps/admin/` | Later: React SPA, Clerk sign-in and read-only views of the signed-in visitor's synced sandbox; no SSR server or direct database access |
| `fixtures/` | One versioned Coffeeshop catalog and illustrative history; mobile and API fixture parity is a test gate |
| `docs/` | Design, walkthrough, fault scenarios, local release gate and deployment runbook |

**Flutter owns cash checkout.** The device is the source of truth for the cart and the user’s recorded cash sale, including before and after process death. The API owns cloud sandbox membership, accepted sync acknowledgements and fake digital payment outcomes. The eventual admin reads cloud state only; it does not report unsynced local sales as missing or failed.

**Effect owns the use cases; Workers is an adapter.** Parse bounded HTTP input with Effect Schema at the Fetch boundary. Use Effect services and typed errors for sandbox creation, sale acceptance and simulation. Supply clock, identity verification, persistence, and request throttling through Effect layers. The Cloudflare entry point wires bindings and scheduled cleanup, then delegates to the same web-standard `Request`/`Response` handler the tests drive. No D1 types, Cloudflare-specific globals, scheduled events, or Clerk SDK objects in business logic. Use in-memory test layers for failure injection and local Wrangler with D1 for the real persistence contract. Porting requires a new Fetch host and SQL adapter and running the same contract tests; no second production adapter is built for this demo.

**Choose D1 initially.** It avoids running a database server or maintaining an extra service for an ephemeral, small dataset. SQLite-compatible SQL and numbered migrations make schema export straightforward; D1-specific batch calls remain in the adapter. Laptop/runner development uses Wrangler’s local D1. Keep one shared cloud database indexed by sandbox, with a prepared-statement adapter and a [transactional batch](https://developers.cloudflare.com/d1/worker-api/d1-database/#batch) where an outcome spans several writes. No Durable Objects, KV, Queues, replication, or Cloudflare-specific ORM in the core.

## Architecture diagrams

### 1. Context — what crosses the system boundary

```mermaid
flowchart TD
    Visitor[Guest or signed-in visitor] -->|Catalog choices and tender intent| POS[Coffeeshop POS system]
    POS -->|Receipt, sync and simulation states| Visitor
    Reviewer[Signed-in browser visitor] -->|Own-sandbox read request, later| POS
    POS -->|Synced demo receipts, later| Reviewer
    POS <-->|Optional login and issuer public keys| Clerk[Clerk identity service]
```

Clerk handles identity, not shop access or payments. There is deliberately no bank, wallet or payment network outside the boundary.

### 2. Containers — SQLite is on the cash path; the Worker is not

```mermaid
flowchart TD
    subgraph Phone[Android phone or tablet]
      App[Flutter + Rakit UI]
      Local[(Drift SQLite)]
      Safe[(Android secure storage)]
      App <-->|Cart, sale and outbox| Local
      App <-->|Visit credential| Safe
    end
    subgraph Host[Cloudflare runtime boundary]
      Wire[Workers Fetch adapter]
      Core[Portable Effect use cases]
      Cloud[(D1 SQLite)]
      Wire -->|Decoded request and runtime ports| Core
      Core <-->|Repository via D1 adapter| Cloud
    end
    App <-->|HTTPS: attach, sync and fake QRIS| Wire
    Web[React admin, later] -->|HTTPS: account-scoped reads| Wire
    App <-->|Optional Clerk sign-in| Clerk[Clerk]
    Web <-->|Clerk sign-in| Clerk
    Core -->|Verify using issuer JWKS| Clerk
```

### 3. DFD level 0 — data entering and leaving the POS

```mermaid
flowchart TD
    Person[Visitor] -->|Cart, tender and simulation intent| P0((0. Coffeeshop POS))
    P0 -->|Receipt, sync and payment state| Person
    Web[Browser visitor, later] -->|Authenticated history request| P0
    P0 -->|Own synced receipt projection| Web
    P0 -->|Authentication flow and public key request| IdP[Clerk]
    IdP -->|Session assertion and public keys| P0
```

### 4. DFD level 1 — the same boundary, decomposed

```mermaid
flowchart TD
    Visitor[Visitor] -->|Cart and cash tender| P1((1. Record cash))
    P1 -->|Receipt and local save state| Visitor
    Visitor -->|Simulation intent| P4((4. Simulate QRIS))
    P4 -->|Code and payment state| Visitor
    P2((2. Sync and attach)) -->|Sync state| Visitor
    P1 <-->|Catalog, cart, receipt and outbox| D1[(D1. Device SQLite)]
    P2 <-->|Pending sales and acknowledgements| D1
    P4 <-->|Attempt reference and receipt snapshot| D1
    P2 <-->|Scoped receipt writes and results| D2[(D2. Cloud D1)]
    P4 <-->|Attempt and paid receipt| D2
    P3((3. Establish access)) <-->|Login flow, assertion and public keys| Clerk[Clerk]
    P3 <-->|Sandbox owner and lifetime| D2
    P3 -->|Verified visit scope| P2
    P3 -->|Verified visit scope| P4
    P3 -->|Verified account scope| P5((5. Project history))
    Browser[Browser visitor, later] -->|Authenticated history request| P5
    P5 -->|Own synced receipt projection| Browser
    D2 -->|Scoped receipt data| P5
```

DFD store labels are logical names; “D1. Device SQLite” is not the Cloudflare D1 product. Catalog fixtures are bundled inputs, not visitor data or network prerequisites.

### 5. Cash checkout — visible success follows the local commit

```mermaid
flowchart TD
    Start([Confirm cash]) --> Valid{Valid cart and sufficient cash?}
    Valid -->|No| Edit[Keep cart and explain the problem]
    Valid -->|Yes| Tx[SQLite transaction: frozen sale, receipt and outbox]
    Tx --> Done{Commit succeeded?}
    Done -->|No| Edit
    Done -->|Yes| Receipt[Show saved receipt and allow next sale]
    Receipt --> Sync[Queue upload independently]
```

### 6. Offline sync — replay the sale, not the checkout

```mermaid
flowchart TD
    Event([Foreground, reconnect or manual retry]) --> Scope{Usable cloud visit and credential?}
    Scope -->|Not attached yet| Attach[Attach the existing local visit]
    Attach -->|Accepted| Send
    Attach -->|Temporary failure| Retry
    Attach -->|Expired or denied| Local
    Scope -->|Yes| Send[Send bounded batch with stable sale IDs]
    Scope -->|Expired or denied| Local[Keep local receipts; explain the issue]
    Send --> Result{Server result}
    Result -->|Accepted or exact replay| Current{Matches active visit and sale?}
    Current -->|Yes| Ack[Mark receipt synced]
    Current -->|No| Ignore[Ignore stale reply]
    Result -->|Timeout, 429 or unavailable| Retry[Keep queued; back off and reuse IDs]
    Result -->|Conflict, expired or denied| Local
```

### 7. Sign-in — a Clerk session is not a sandbox permission

```mermaid
sequenceDiagram
    actor V as Visitor
    participant A as Flutter
    participant C as Clerk
    participant P as POS API
    participant D as D1
    V->>A: Choose optional Sign in
    A->>C: Complete native sign-in
    C-->>A: Session token
    A->>P: Bootstrap with fresh bearer and device proof
    P->>C: Fetch configured issuer JWKS on cache miss
    C-->>P: Public keys
    P->>P: Verify signature, claims and client context
    P->>D: Open account visit scoped to verified subject
    D-->>P: Sandbox ID, writer status, expiry
    P-->>A: Restore only the matching account view
    Note over A,D: Guest history never moves into this sandbox
```

### 8. Fake QRIS — recover the original attempt after a lost reply

```mermaid
sequenceDiagram
    actor V as Visitor
    participant A as Flutter
    participant P as Simulator API
    participant D as D1
    V->>A: Select QRIS simulation
    A->>P: Create attempt for stable sale ID
    P->>D: Store frozen amount and awaiting status
    P-->>A: Attempt ID and non-payment QR data
    V->>A: Simulate payment
    A->>P: Settle this attempt
    P->>D: Conditionally set paid and create one receipt
    Note over A,P: Response is lost, so the UI shows unconfirmed
    V->>A: Check status
    A->>P: Read original attempt
    P->>D: Read scoped status and receipt
    D-->>P: Paid revision and existing receipt
    P-->>A: Confirmed simulation without a second payment
```

### 9. ER model — every sale belongs to one visit

```mermaid
erDiagram
    FIXTURE_VERSION ||--o{ SANDBOX : seeds
    SANDBOX ||--o{ SALE : owns
    SANDBOX ||--o{ PAYMENT_ATTEMPT : owns
    PAYMENT_ATTEMPT o|--o| SALE : settles
    DEVICE_VISIT ||--o{ LOCAL_SALE : owns
    LOCAL_SALE ||--o| OUTBOX_ITEM : queues
    SANDBOX o|--o| DEVICE_VISIT : attaches
    SANDBOX {
        string sandbox_id PK
        string owner_kind
        timestamp expires_at
    }
    SALE {
        string sandbox_id PK,FK
        string sale_id PK
        integer total_idr
    }
    PAYMENT_ATTEMPT {
        string sandbox_id PK,FK
        string attempt_id PK
        string target_sale_id
    }
```

Cloud and device relations are conceptual, not cross-database foreign keys. A target sale ID can exist on an attempt before the paid sale row exists. The account or guest ownership discriminator lives on the sandbox, not on the uploaded receipt.

## Pinned stack

These are proposed exact pins, checked against npm/pub.dev or the matching Flutter SDK. They are not a solved dependency lockfile or an executed integration. Check the solver and native build together at scaffold time; record any change to a pin with the reason.

| Area | Exact choice | Reason |
| --- | --- | --- |
| Android UI | Flutter **3.44.6**, bundled Dart **3.12.2**, [`rakit_ui` **0.10.0**](https://github.com/naufaldi/flutter_ui_payment/tree/v0.10.0) (git tag until it reaches pub.dev) | Matches the Rakit baseline; reuse IDR, navigation, collection, checkout and payment recovery patterns without forking the kit. Flutter SDK tools provide `flutter_test` and `integration_test`. |
| Local storage | `drift` **2.35.4**, `drift_flutter` **0.3.1**, `drift_dev` **2.35.3**, `build_runner` **2.15.1** (2.16.2 and later need Dart 3.13) | Typed SQLite, transactions, numbered schema versions and migration tests. SQLite runtime is resolved and pinned in the Dart lockfile; no separately installed system SQLite required. |
| Mobile HTTP and sync | `http` **1.6.0**, `connectivity_plus` **7.3.2**; app-owned Drift outbox | Small transport surface and explicit retry/persistence rules; no generic sync framework or correctness dependency on a background scheduler. `connectivity_plus` only triggers a retry when a network appears; the request result decides whether sync worked. |
| Android capability storage | `flutter_secure_storage` **11.2.0** | Store the guest cloud capability separately from synthetic receipt data; never persist secrets in normal SQLite. Clerk manages its own session lifecycle. |
| Fake QR drawing | `qr_flutter` **4.1.0** | Render a non-payment QR string with the demo label; no payment SDK. |
| JS tooling | Node **24.23.0** LTS, pnpm **12.26.0**, TypeScript **6.0.3** | Pin the toolchain and commit the pnpm lockfile. Node is for tools/tests, not a required production runtime API. |
| API | [`effect` **4.2.0**](https://www.npmjs.com/package/effect/v/4.2.0), built-in Effect Schema and layers, Web Fetch | Typed boundaries and injected services; no Effect 3 `@effect/platform` dependency. |
| Mobile sign-in | [`clerk_flutter` **0.0.18-beta**](https://pub.dev/packages/clerk_flutter), `clerk_auth` **0.0.18-beta** | Clerk’s community beta Flutter SDK, behind an app auth boundary. Enable the Native API in the dev instance and prove sign-in, bearer retrieval, resume and sign-out on Android before relying on it. |
| API identity verification | `jose` **6.2.19**, Clerk session JWT and issuer JWKS | Web Crypto compatible. Verify signatures and claims as documented by [Clerk](https://clerk.com/docs/guides/sessions/manual-jwt-verification); cloud authorization is still the backend’s job. |
| Database & deployment | Workers runtime, Wrangler **4.171.0**, `@cloudflare/workers-types` **5.20261201.1**, Workers `compatibility_date` **2026-12-04**; D1 SQLite with versioned plain SQL and Wrangler D1 migrations | Workers/D1 are managed runtimes, not separately version-pinned database or runtime binaries. Use the compatibility date, adapter tests and reviewed migrations as the contract. |
| Web admin — later | React / React DOM **19.3.1**, Vite **8.4.1**, `@vitejs/plugin-react` **6.0.1**, React Router **8.5.3** in SPA data mode, `@clerk/react` **6.20.1** | Static site with Clerk components, simple routes, and one API; no duplicate backend or SSR requirement. Serve static assets on Cloudflare at launch if needed. |
| Service & browser tests | Vitest **4.1.9**, `@cloudflare/vitest-pool-workers` **0.23.0**; later `@playwright/test` **1.65.2** for the admin | Run core tests with fake ports and persistence tests against local D1; use a real browser for the future auth/data boundary. The pool’s peer range is Vitest 4.1.x, not Vitest 5. |

## Trade-offs and rejected alternatives

| Choice | Advantage | Cost / alternative considered |
| --- | --- | --- |
| Flutter + Rakit UI | One Android UI and reusable payment/recovery components; proves Rakit outside its Gallery. | Larger mobile toolchain and no web register; native Kotlin would give deeper Android integration but would drop the intended Rakit adoption proof. |
| SQLite/Drift + explicit outbox | Atomic local commit and failure paths we can inspect; no network on checkout. | Own migrations, replay and recovery. A generic sync product adds another service and obscures which write wins; preferences cannot make a compound sale durable. |
| Effect with Fetch and small ports | Typed failures, deterministic tests and a clear runtime boundary. | More concepts and bundle work than a small Fetch-only service. Avoid a second framework until it removes visible routing complexity; measure CPU rather than assuming portability proves it will fit. |
| D1 behind a SQL adapter | Free-tier deployment without a separate database account and a local D1 integration path. | Free quotas and D1 batch semantics are real coupling. Hosted Postgres offers richer SQL/concurrency but adds connection and provisioning work; portable SQLite on a VM needs volume backups and an always-running host. Neither improves this bounded demo. |
| Clerk, with a guest capability for the instant demo | Real sign-in without inventing passwords or blocking offline onboarding. | Flutter SDK beta and production-domain prerequisites. Clerk-only onboarding blocks the core first-use proof; a shared guest account breaks isolation. For API token checks `jose` keeps the port portable, but claim verification and key rotation need tests; Clerk's backend SDK is an alternative if the adapter can stay portable. |
| React + Vite admin later | Static hosting and one API; lets the signed-in visitor see a second representation of synced data. | No SSR or web register. Next.js adds a server/data boundary without an SEO or server-rendering need. |

Research anchors: [Rakit’s host boundary](https://rakit-ui.netlify.app/concepts/host-owned/), [Blocks catalog](https://rakit-ui.netlify.app/blocks/), [payment-attempt semantics](https://rakit-ui.netlify.app/concepts/payment-attempt/), [Clerk Flutter community quickstart](https://docs.page/clerk-community/clerk-sdk-flutter/getting-started/quickstart) and [Clerk React quickstart](https://clerk.com/docs/react/getting-started/quickstart?manual=1). These support the contracts and SDK choices, not proof of this app's compatibility or performance.

## Two sign-in paths with different permissions

Guest-first and the temporary 24-hour account sandbox are confirmed. One device writes to an account sandbox; the later web admin only reads its synced state.

- **Coba Coffeeshop** works without Clerk and starts offline. Generate a local visit ID and a cryptographically random 256-bit guest capability; store the secret with Android secure storage and only its digest in D1. When first ready to attach to the cloud, persist a separate time-stamped bootstrap ID. Retry attachment with the same bootstrap ID, local visit, capability and fixture version. Match the scoped credential on every guest request and check cloud expiry and revocation before any read or write. A sandbox ID alone is not authority. No guest credential is accepted on admin endpoints.
- **Masuk dengan Clerk** is an online app option. Create or reopen the authenticated account’s current demo sandbox based on its verified Clerk subject; never accept an `ownerId` or role from the client. Bind writes to the original installation using a separate proof of device enrollment; a second installation can view cloud receipts but cannot join as a writer. Keep guest and account visits separate, with no automatic promotion or merging. Lock the account view on explicit sign-out or account change and retain pending synthetic data isolated locally. Return to a previously opened account visit offline only from the same locally active account context; do not treat a cached session as current cloud authority. Reacquire a fresh session to upload; never use a guest capability to upload account sales.
- **The web admin comes later.** Use the same Clerk instance per environment; require a valid account token and scope every read to that `sub`. First screen: current sandbox, server-synced receipts and fake payment status, all read-only. No global admin, self-assigned role, or access to other accounts. Flutter sends a fresh Clerk bearer from the SDK. Web sends a bearer only from the configured browser origin. Validate expected issuer, algorithm, signature, expiry, not-before and trusted client context; apply Clerk’s `azp` checks for browser tokens and explicitly verify the native claim shape in the SDK spike. No broad fallback for a malformed token or a native token on a browser-only route. Keep Clerk secret keys out of both clients; no Clerk secret is needed for JWKS verification.

The Flutter SDK is a beta dependency, not verified on this project. Before publishing a signed-in build, test the selected Clerk production instance and required domain/redirect configuration against a signed APK. [Clerk production instances require a production domain](https://clerk.com/docs/guides/development/managing-environments). A free `workers.dev` API does not establish Clerk production readiness; keep the guest demo independent, do not ship Clerk development credentials as a public auth environment, and seek approval before spending on a domain or plan. Clerk configuration and rollout can be deferred without changing the guest architecture.

## Data model and API contract

| Record | Scope and constraints |
| --- | --- |
| `catalog_fixture` | Immutable version with stable item IDs, names and positive integer IDR prices. Bundled once, no per-sandbox catalog clone; retain accepted published versions for live visits. |
| `sandbox` | ID, fixture version, creation/expiry/revocation times, and exactly one owner mode: guest capability digest or Clerk issuer and subject plus a digest for the enrolled writer. One current account sandbox; new visit after reset/expiry. |
| `sale` | `(sandbox_id, sale_id)` unique, tender and immutable whole-IDR line/price snapshot, total, cash/change or fake attempt ID, receipt number and server acknowledgement. Store bounded line snapshots with the sale; no independent receipt writer or inventory ledger in v1. |
| `payment_attempt` | `(sandbox_id, attempt_id)`, stable order/sale ID, amount, simulation status, revision and expiry; one active attempt for the sale and at most one paid sale. |
| `admission_day` | UTC day and counter for global demo admission. Scope storage reads and retention by indexed expiry, owner, or sandbox, not full scans. |
| Local `visit`, `cart`, `sale`, `outbox`, `attempt` | Each is keyed to one visit. SQLite transaction creates the sale/receipt and outbox together. Outbox tracks retry eligibility, next retry and a terminal issue; frozen sale content never changes after cash is recorded. |

Use JSON under `/v1`: `POST /sandboxes` for bootstrap, `DELETE /sandboxes/{id}` for reset, `POST /sandboxes/{id}/cash-sales:sync` for bounded cash upload, `POST /sandboxes/{id}/payment-attempts` to issue a simulated QR, `POST /sandboxes/{id}/payment-attempts/{attemptId}/simulate` to settle it, and `GET` on the same attempt to recover its outcome. Later: account-only bounded receipt reads for web admin. Derive ownership from verified credentials, not request IDs. Distinguish authentication failure, payload mismatch, sandbox expiry, throttling and unavailable service. Reject oversized bodies before JSON decoding.

## Offline and reconnect behavior

1. Use the packaged fixture and seed history immediately; never call the API from cart rendering. Keep checkout, receipt and sync status separate. A cash receipt can be saved while still **Tersimpan di perangkat**.
2. Allocate a stable sale ID before commit. In one local transaction persist the sale, frozen receipt data and an outbox row; show the receipt only after success. Double taps and process restarts reuse the same ID. Verify the stored quantity, amount and change using integer arithmetic. On disk failure keep the cart and show a visible error. No fake upload acknowledgement.
3. When connectivity returns, authenticate and attach the same visit if not already attached. Use bounded, serialized batches (start with up to 10 sales per request, each with at most 20 lines and an overall 32 KiB request cap). Validate IDR math and fixture prices on the server. Matching retries return the original acknowledgement; conflicting content under the same ID is rejected. Enforce quota, ownership and idempotency atomically with persistence; no check-then-write race. Accept only a matching visit, sale ID and response for the active generation before acknowledging locally.
4. Resume on foreground, connectivity recovery or manual retry, with capped exponential backoff and jitter for transient failures. No polling or indefinite background retries. Auth denial, expired sandbox or permanent validation failure is visible, not retried like a timeout. Local cash remains usable when cloud service is slow, unavailable or expired. Keep expired receipts local until explicit reset; never carry them to another sandbox or account.

## Fake QRIS cannot become a real payment

Only the simulator service can create or settle an attempt. The QR encodes a plain demo identifier (`COFFEESHOP-DEMO` prefix), not an EMV/QRIS payment payload, URL, merchant number, or wallet deep link. Label it **SIMULASI · BUKAN UNTUK PEMBAYARAN** and provide **Simulasikan pembayaran**. New attempts are created only online and tied to the frozen order and amount. The server transaction conditionally moves the original attempt from awaiting to simulated-paid and creates its single receipt; replay returns that outcome. If the app loses the response, restore the same attempt and read it. Do not infer payment from a scan, timeout or countdown; hide an expired code, and permit a fresh attempt or cash conversion only after an authoritative terminal unpaid outcome. Do not block unrelated cash sales. No providers, real callbacks, refunds or settlement.

## Sandbox expiry, abuse and cost

Cloud visits expire 24 hours after provisioning. This is cloud retention, not a local login lease. **Reset demo** confirms deletion of local synthetic data and pending receipts; revoke the old visit if online, otherwise let it expire. Late replies cannot mutate the new visit. Bind the guest bootstrap ID to its creation timestamp (for example, UUIDv7); admit first-time IDs only within a short server-bounded window. Preserve a revoked ID through that window, so replay after cleanup cannot reopen it. The client never bootstraps a previously acknowledged or expired visit again. If it cannot resolve a lost bootstrap reply within that window, keep the visit local rather than rotating the ID behind the visitor's back. Purge expired and revoked cloud rows in bounded batches via the runtime scheduler. No personal checkout fields, payment credentials, raw tokens, or Clerk profile copies in logs or sale data.

| Free-tier constraints | Budget and fallback |
| --- | --- |
| [Workers limits](https://developers.cloudflare.com/workers/platform/limits/): 100,000 requests/day/account, 10 ms CPU/request, 50 subrequests/request | Validate early, cap bodies, rate-limit before SQL, no polling, and measure Worker CPU from preview traffic. |
| [D1 pricing](https://developers.cloudflare.com/d1/platform/pricing/) and [limits](https://developers.cloudflare.com/d1/platform/limits/): 5 million rows read and 100,000 written/day/account; 500 MB per DB, 5 GB/account, 10 DBs/account and 50 D1 queries/invocation on Free | One DB, indexes on hot paths, bounded writes and cleanup; measure actual `rows_read` and `rows_written` including indexes and expiry deletes. |

Start at 100 new cloud sandboxes per UTC day and 30 new persisted sale/payment actions per sandbox lifetime; an exact replay consumes no new action allowance. Enforce hard caps in D1 transactionally and apply approximate per-location Worker rate limiting at the entry point for bursts, keyed by visit after authentication and with a coarse ingress throttle before bootstrap. One online reset is not an unlimited reallocation path. Reject cloud provisioning when limits are hit; show **Mode lokal · sinkronisasi tertunda** and continue cash locally. Daily Cloudflare quotas reset at 00:00 UTC / 07:00 WIB. Public traffic can exhaust requests despite the controls; no promise of uptime and no automated paid upgrade.

## Risks, security controls and tests

| Risk | Control | Evidence required before the affected release |
| --- | --- | --- |
| A successful save is lost in a process restart, or retries create a second sale. | Atomic SQLite sale/outbox transaction; stable IDs; idempotent D1 write and stored acknowledgement. | P2–P4: force stop after commit; drop HTTP response after cloud acceptance; query both stores and prove one receipt with the same total. |
| One visitor accesses another visit or reuses a revoked capability. | High-entropy capability/digest or verified Clerk subject and writer proof; scoped queries, bounded expiry and reset generation checks. Authorization is server-side; never use a UI guard as proof. | P5/P8/P9: use foreign IDs, wrong credential kind, wrong issuer, expired/revoked IDs and a late response after reset. Verify no state change in the other visit. |
| Retry budget or D1 quota fails under abuse. | [Approximate edge limits](https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/) plus transactional admission and action caps; bounded requests and scheduled expiry; pause cloud admission independently of the register. | Race the final allowance in local D1, replay an accepted action without charging it again, then inspect CPU and D1 row counts in a controlled preview. |
| A fake QR looks real or an unknown attempt is treated as failed. | Demonstration-only encoding and labels; same-attempt checks; atomic paid/receipt transition. | P7: inspect raw QR payload; simulate dropped reply and competing settlement/expiry; verify one paid demo receipt and no second tender while unresolved. |
| Clerk SDK or production instance cannot ship safely. | Keep guest path independent. Mobile adapter spike with signed APK; never ship development auth as public production; no public auth rollout until client settings are verified. | P8/P9: real dev sign-in/sign-out and resume plus wrong-origin/token cases; repeat the production smoke when an approved instance exists. |
| Migrations or mobile layouts regress after a release. | Numbered additive migrations; roll back Worker independently; explicit phone/tablet and large-text expectations. | Clean migration and previous-schema upgrade with pending outbox; inspect Android phone/tablet, keyboard, rotation and 200% text. |

**Test at the narrowest meaningful layer.** Dart unit tests cover integer totals, change and status mapping; widget tests cover local receipt/error visibility. Effect tests use a controlled clock and failing ports for retry, expiry and auth decisions. Local D1 integration proves constraints and transactional outcomes that fakes cannot. The Android run proves durable local behavior and usable presentation that server tests cannot. Later Playwright proves that Clerk guards and the API scope agree in a running browser.

**Operate without collecting checkout PII.** Log bounded error categories, aggregate CPU/row counts, and opaque diagnostic IDs only; redact bearer tokens, capabilities and raw payloads. Reject browse-by-ID without credentials; use exact allowed origins for the future browser API and do not rely on CORS as authorization. A missing hosted service is an observable local mode, not a reason to extend cloud retention or use a live payments fallback.

## Build order and CI-less release gate

1. **First slice:** app and service scaffolds, fixture parity, cold-start airplane-mode cash, receipt persistence, private guest bootstrap and retry-safe local Worker/D1 sync. Demonstrate commit-then-response-loss, exact replay, another visit's denied access, reset during upload, and quota/expiry fallback.
2. **Portfolio additions:** fake QRIS with original-attempt recovery; Android Clerk beta spike and optional signed-in mode. Prove invalid/expired/foreign token handling, guest/account separation, and no cross-account queue upload. Read-only Clerk web admin is later; it is not a precondition to ship the guest demo.
3. **Manual local gate on the exact release commit:** pinned installs and lockfile checks, Dart formatting and analyzer, Flutter unit/widget suite, TypeScript strict typecheck, Vitest core/local-D1 suite with migrations applied to a clean DB, Worker dry-run bundle and signed APK build. Execute the representative airplane-mode and reconnect paths on an entry-level Android phone and a landscape tablet; inspect 200% text, keyboard and rotation, and profile the local interaction with background sync active. Keep logs and a walkthrough clip as release evidence. Add the admin build and Playwright auth/isolation check when the admin exists. No GitHub Actions or hosted CI.
4. **Deploy manually after proofs:** use separate local/test and public D1 data; review pending migrations, run `wrangler` to apply them and deploy the Worker to `workers.dev` on Free, smoke-test the published endpoint, then publish the signed APK through GitHub Releases. Document the Worker rollback path and use additive migrations so the previous Worker can still run; public visitors should never lose the local cash path just because the API is unavailable. No real payment integration or public admin deployment by implication.

Out of scope: real merchant operations, real QRIS/e-wallets, customer data, inventory, staff, multi-register writes, billing, custom prices, chat ingestion and marketplace connectors. The design is the initial repository deliverable; runtime and native validation belong to the build.

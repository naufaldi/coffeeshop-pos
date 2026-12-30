# Coffeeshop POS technical requirements

**21 December 2026 · Android guest register and local sync service**

A cashier can save a cash sale or record an independently checked QR payment without reaching the POS backend. A receipt survives a restart. If sync is enabled, the server keeps one copy per sale and visit. A server acknowledgement means the record arrived, never that funds did.

The [system design](system-design.md) covers components, sequence, wire examples, schema upgrades and recovery. The [PRD](prd.md) describes the cashier's tasks. The [earlier proposal](https://github.com/naufaldi/coffeeshop-pos/blob/2b524111a262/docs/trd.md) describes longer-term options. Its online QRIS simulator, payment attempts and settlement endpoints are not part of this contract.

## Checkout

| Requirement | Acceptance |
| --- | --- |
| R1. Cold offline start | Guest access and the bundled v1 catalog work with no server, credentials or prior launch. Use whole rupiah. A cart survives rotation, not process death. |
| R2. Cash | Two Es Kopi Susu and one Roti Bakar Cokelat cost Rp48.000. Reject Rp40.000. Accept Rp50.000 and show Rp2.000 change at checkout and on the reopened receipt. |
| R3. Static QR | Display the shop's local code and the amount separately. The default code contains only `COFFEESHOP-DEMO` and says **Contoh • Bukan untuk pembayaran**. A missing, empty or unencodable code leaves QR unavailable and cash usable. Never upload QR contents. |
| R4. Cashier check | Keep Save disabled until the cashier explicitly checks that the amount arrived in the shop's own records. If those records are unavailable, leave the order open or go back. Display, scan, navigation, app resume, network changes and sync provide no proof. Changing tender or leaving checkout clears the check. Checking alone does not save. |
| R5. Local commit | One SQLite transaction assigns the receipt number, stores immutable sale lines and tender, and freezes one upload when sync is configured. Display a receipt only after commit. Rollback leaves the cart editable and writes no receipt or upload. Repeated taps cannot create multiple sales. |
| R6. History | Show **QR manual** and that the cashier recorded it without application verification. QR has no cash or change. Show local, syncing, synced or refused status separately. Never rewrite the receipt when a sync result arrives. |
| R7. Android layout | Keep tender selection, amount, check and Save reachable on phones and tablets at 100% and 200% text. Use Indonesian labels and at least 48 dp tap targets. A keyboard or a long order must not hide the path to Save. |

The demo records a cashier's assertion. It does not authenticate the cashier, inspect a bank account, initiate payment or guarantee settlement. A code supplied by a shop must be checked outside the app. Do not put real payment data into a demo build.

## Sync and ownership

- **Device:** Drift schema 3 owns receipt history and the durable outbox. Keep existing v1 and v2 cash amounts, lines, numbers and queued bytes. Local-only operation makes no sync claim. Starting the first sync visit can queue prior unsynced receipts.
- **Server:** TypeScript on Workers uses Effect Schema for request decoding, Effect services for clock, policy and persistence, and tagged failures for the HTTP boundary. D1 owns sandbox liveness and the first accepted copy. No endpoint may treat an ACK as a payment event.
- **Isolation:** Bind a random guest capability to a visit. Keep it in secure storage and only its digest in D1. Reject foreign credentials, wrong visits and expired or revoked sandboxes. Reset removes the local visit and queue atomically, invalidates late replies and attempts remote revocation. Never log bearer tokens or raw payloads.
- **Compatibility:** Accept existing cash bytes on both `cash-sales:sync` and `sales:sync`. The mixed route also accepts `method: "qr"` with `confirmation: "cashier"` and no cash fields. Reject ambiguous shapes. Verify catalog identity, prices, quantities, timestamp and totals before storage. Never trust a client-supplied payment status.
- **Idempotency:** A delivery can repeat. The first accepted `(sandbox_id, sale_id)` wins. An identical sale returns its original acknowledgement. Changed valid content conflicts, including a change of tender. Apply results only for the active generation and matching sandbox, visit and ordered sale IDs.
- **Partial failure:** A refused sale stays visible without blocking later sales. Split malformed or oversized batches to isolate bad rows. Retry temporary failures using frozen bytes. A permanent visit error stops uploads, not checkout. See [failure handling](system-design.md#failure-handling-and-operating-limits).

## Stack and trade-offs

| Boundary | Choice | Cost |
| --- | --- | --- |
| Register | Flutter 3.44.6, Dart 3.12.2, Rakit UI `52dbae2`, `qr_flutter` 4.1.0 | Rakit tabs, checkbox, form and receipt share Android interaction rules. The host owns eligibility. A bundled static code needs a rebuild to change. |
| Local state | Drift 2.35.4, SQLite, explicit upload queue | No network wait at the till. Schema upgrades and reconciliation are app responsibilities. |
| Test backend | Effect 4.2.0, TypeScript 6.0.3, Wrangler 4.171.0 and local D1 | One conditional D1 batch protects insert and read-back. The service has no public traffic controls or backup guarantee. |

The lockfiles are authoritative. [App setup](../apps/pos/README.md) and [API setup](../services/api/README.md) use local dependencies. There is no payment SDK, webhook, polling loop or payment API key.

## Build order and release gate

1. Migrate D1 before running the Worker, then update the app. Test fresh installs and upgrades with pending cash. Retain the old cash route. Never erase a queue to repair an upgrade.
2. Run Dart format, Flutter analysis and tests against local HTTP and D1. Run TypeScript typecheck, core and D1 tests and Worker dry-run bundling. Prove rollback, lost ACK, concurrent replay, foreign access, rejection and reset with [fault scenarios](fault-scenarios.md). GitHub Actions (`.github/workflows/checks.yml`) runs the same `tool/check.sh` on pull requests and `main`; the [release gate](release-gate.md) lists the full per-commit checklist, including the steps CI does not run.
3. Inspect Android phone and tablet flows, enlarged text, keyboard and rotation. Spot-check QR on a release build. Before public release, additionally verify a signed APK on target devices in airplane mode and on reconnect, profile with active sync, and retain a walkthrough. Local development checks alone do not authorize publication.
4. Public hosting is deferred. First enforce admission and action limits, rate limiting, expiry cleanup, separate test data and a rollback plan. Measure Worker CPU, D1 reads, writes and storage against the hosting plan. Require explicit approval for deployment and distribution.

Clerk sign-in, web admin, simulated payment attempts, staff permissions, inventory, custom prices, multi-register reconciliation, billing and real payment processing are outside this change.

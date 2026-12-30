# Coffeeshop POS system design

For one guest register, a sale is complete when SQLite commits. The Worker can acknowledge a copy later. Neither step moves money. See the [requirements](trd.md) and [cashier walkthrough](../apps/pos/README.md).

## Where state lives

```mermaid
flowchart LR
  Cashier -->|cart and tender| UI
  subgraph Android
    QR[Bundled shop QR] -->|display only| UI[Flutter and Rakit UI]
    UI -->|save| Register[RegisterController]
    Register --> Store[DriftSaleStore]
    Store <-->|one transaction| SQL[(SQLite receipts and outbox)]
    Sync[CloudSync] <--> Store
    Vault[Secure storage] -->|guest capability| Sync
  end
  Catalog[Catalog v1] --> Register
  Catalog --> Domain
  Sync <-->|HTTP in local tests| HTTP
  subgraph Worker
    HTTP[Fetch and Effect Schema] --> Domain[Effect sandbox and sale service]
    Domain --> D1Store[Store layer]
  end
  D1Store <-->|conditional batch| DB[(Local D1)]
```

The register owns the cart in memory. The cashier checks the exact amount in the shop's own records, outside this system. The app cannot validate a transfer or tell whether two manual entries describe one transfer. If the cashier cannot check, do not confirm. A static code cannot bind the order or prove settlement. The sample encodes only `COFFEESHOP-DEMO`.

SQLite owns receipt history, even after sync. D1 owns guest access, first acceptance and the replay decision. There is no read-back service, merge algorithm, cloud restore or shared cart. Losing the device can lose local history. Reset deliberately deletes it.

## Checkout during an outage

```mermaid
sequenceDiagram
  actor C as Cashier
  participant A as Register
  participant L as SQLite
  participant S as CloudSync
  participant W as Worker
  participant D as D1
  alt Cash
    C->>A: Enter tender covering total
  else QR
    A-->>C: Show local static code and total
    alt Cancel or no independent check
      C->>A: Back
      A-->>C: Keep cart, no sale
    else Independently checked
      C->>A: Check amount received
    end
  end
  opt Eligible tender and explicit Save
    A->>L: Commit ID, receipt, lines and frozen upload if enabled
    alt Write fails
      L-->>A: Roll back, keep cart
    else Committed
      L-->>A: Receipt available offline
      A-->>C: Show local status
      Note over A,L: Process restarts, read receipt from SQLite
      opt Test sync enabled and connected
        S->>W: Attach visit if needed
        W-->>S: Same sandbox for a bootstrap retry
        S->>L: Read oldest pending batch
        S->>W: Upload frozen sales
        W->>D: Insert absent IDs and read back in one batch
        W--xS: Reply lost after commit
        Note over L,S: Queue stays durable through timeout or restart
        S->>W: Retry with same IDs and bytes
        W->>D: Read first copies, no duplicate inserts
        W-->>S: Ordered results including replayed ACKs
        S->>L: Apply to current generation only
      end
    end
  end
```

`RegisterController` ignores overlapping saves. The transaction allocates the next `CS-…` number and returns an existing receipt for an already committed ID. A failed write retains the checkout ID until the cart changes. The cart clears only on success. A queued sale contains no QR payload, account details, customer data or provider reference.

## Records and upgrades

| Store | Identity | Contents and invariants |
| --- | --- | --- |
| SQLite `sales` | stable `id`, unique sequence and receipt number | UTC seconds, cash tender or NULL for manually confirmed QR, mutable sync state. Total is the sum of frozen lines. |
| SQLite `sale_lines` | sale ID + position | Item ID, name, quantity and unit rupiah at sale. Preserve order on replay. |
| SQLite `upload_queue` | sale ID | Frozen JSON and optional permanent issue. Only accepted entries leave the queue during sync. |
| SQLite `visits` | generation | Current visit, bootstrap ID, sandbox ID and stop reason. Secure storage holds the capability by visit. |
| D1 `sandbox` | sandbox ID, unique bootstrap ID | Visit, fixture, capability digest, creation, expiry and revocation times. |
| D1 `sale` | sandbox ID + sale ID | Receipt number, device time, lines JSON, total, `cash` with tender and change or `qr_manual` with both NULL, canonical digest, first ACK ID and acceptance time. |

Drift v3 rebuilds `sales` to allow NULL tender. A v1 database first gets the v2 visit and queue tables. Existing non-null amounts stay cash. No payload rewrite, sequence reset or invented ACK. Starting the first sync visit adopts unsynced local receipts. Without test sync, no upload is promised.

Apply D1 `0001` then `0002_manual_qr.sql` before starting the new Worker. The second migration copies legacy rows with method `cash`, preserving digests and ACKs. Allow space for both tables. Keep a database copy before upgrading non-disposable data. Old clients can use `cash-sales:sync`; new clients need `sales:sync`, so update the server first. Do not downgrade a device database containing QR receipts or roll back by discarding QR rows. Keep the mixed endpoint available while those uploads remain pending.

## Wire examples

Use `Authorization: Bearer <visit capability>` and JSON. The client generates 32 random bytes, encoded base64url without padding. It persists the bootstrap UUIDv7 before sending `POST /v1/sandboxes` with `{ "bootstrapId": "<fresh UUIDv7>", "visitId": "visit_example_01", "fixtureVersion": 1 }`. A new attachment returns 201; retrying the same attachment returns 200. Use its `sandboxId` for the following request.

`POST /v1/sandboxes/{sandboxId}/sales:sync`

```json
{
  "visitId": "visit_example_01",
  "sales": [
    {
      "saleId": "sale_example_001", "receiptNumber": "CS-0001",
      "createdAt": "2026-12-21T03:00:00.000Z",
      "lines": [{"itemId":"es-kopi-susu","name":"Es Kopi Susu","quantity":1,"unitPriceIdr":18000}],
      "totalIdr": 18000, "cashTenderedIdr": 20000, "changeIdr": 2000
    },
    {
      "saleId": "sale_example_002", "receiptNumber": "CS-0002",
      "createdAt": "2026-12-21T03:01:00.000Z",
      "lines": [{"itemId":"es-kopi-susu","name":"Es Kopi Susu","quantity":1,"unitPriceIdr":18000}],
      "totalIdr": 18000, "method": "qr", "confirmation": "cashier"
    }
  ]
}
```

Example 200 after the first sale was already accepted:

```json
{
  "sandboxId": "<attached sandboxId>", "visitId": "visit_example_01",
  "results": [
    {"saleId":"sale_example_001","status":"accepted","replayed":true,"receiptNumber":"CS-0001","totalIdr":18000,"acceptedAt":"2026-12-21T03:04:00.000Z"},
    {"saleId":"sale_example_002","status":"accepted","replayed":false,"receiptNumber":"CS-0002","totalIdr":18000,"acceptedAt":"2026-12-21T03:05:00.000Z"}
  ]
}
```

Effect Schema rejects excess fields and incomplete tenders. Missing `confirmation`, a provider claim or cash fields on QR fail the whole request. `syncSales` authenticates the live sandbox, verifies the visit and checks each sale against the fixture. It hashes a fixed-order tuple of ID, number, timestamp, ordered line tuples, total and tender fields. The last two entries remain integer tender and change for old cash; QR uses `"qr","cashier"`. JSON property order is irrelevant. A valid changed tender under a used ID conflicts.

The Effect `Store` service accepts validated writes. D1 checks ownership, visit and liveness at request time in each conditional insert, ignores existing keys and reads back the sandbox and rows in one transaction. The first ACK ID distinguishes new inserts from replays. Storage failure becomes typed `Unavailable`, not an acceptance. The in-memory adapter and manual clock support deterministic boundary tests.

## Failure handling and operating limits

| Outcome | Register action |
| --- | --- |
| No connectivity, timeout (10 s), lost or mismatched response, 429 or 5xx | Keep bytes. Respect `Retry-After` or use jittered backoff around a 60 s cap. Guest start, resume, reconnect, save and manual sync also trigger work. No background daemon. |
| 200 with `rejected` (e.g. `total_mismatch`) or `conflict` | Keep local receipt and mark its queue row for attention. Apply sibling ACKs. Never silently edit or resend a refused sale. |
| Malformed batch, duplicate IDs or 413 | Retry smaller groups to isolate a bad upload. Flag a failing singleton and continue. |
| 401, visit mismatch, expired or revoked sandbox | Stop the visit's sync. Keep selling locally. Reset requires confirmation, replaces the generation and attempts revocation. Ignore obsolete replies. |
| `bootstrap_expired` before the first attach | Stop and show it; never retry automatically. The cashier may tap **Sinkronkan sekarang** to mint a fresh bootstrap ID for the same visit (same visit ID, capability and generation). A visit with no sandbox ID has sent no sale, so renewal cannot duplicate one. |

Bootstrap: 1 KiB, first use within 10 minutes behind or 2 minutes ahead of server time. A sandbox expires after 24 hours. Sync: 32 KiB, 1–10 sales, 1–20 lines each, quantity 1–99, integer IDR up to 100,000,000. Admission is capped at 100 new sandboxes per UTC day (429 `throttled` with `Retry-After` to UTC midnight at the cap) and 30 new sales per sandbox lifetime (excess sales rejected per-sale with `quota_exceeded`); Workers rate-limit bindings throttle bootstrap ingress and per-sandbox sync; a scheduled handler purges expired and long-revoked sandboxes in bounded batches. Do not expose this local service publicly. See the [API reference](../services/api/README.md) for exact errors.

## Run and verify

From `services/api`, run `pnpm install --frozen-lockfile`, `pnpm db:migrate:local`, then `pnpm dev`. In `apps/pos`, run `flutter pub get` and `flutter run --dart-define=SYNC_API_URL=http://10.0.2.2:8787/v1` on an Android emulator. Omit the define for local-only use. Use the bundled non-payable example; [configuration](../apps/pos/README.md#manual-qr) needs no account or network.

With the Worker running, `flutter test --dart-define=LIVE_SYNC_API=http://127.0.0.1:8787/v1` includes the file-backed restart and lost-reply journey. Use the [fault scripts](fault-scenarios.md) to compare IDs and amounts in D1. In `services/api`, run `pnpm typecheck`, `pnpm lint:effect`, `pnpm test` and `pnpm deploy:dry-run`. No deployment is required.

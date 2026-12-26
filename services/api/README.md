# Coffeeshop POS API

Local Effect and TypeScript API for guest visits and retry-safe cash and manual QR uploads. The register owns checkout and history. This service keeps one copy per visit and sale. It does not process payments or verify transfers.

## Run it

Pinned toolchain: pnpm 12.26.0 (from `packageManager`) downloads Node 24.23.0 for every script (`devEngines.runtime`).

```sh
pnpm install
pnpm db:migrate:local   # numbered SQL in migrations/ into local D1 (.wrangler/state)
pnpm dev                # Worker on http://localhost:8787; the Android emulator reaches it at http://10.0.2.2:8787
pnpm typecheck
pnpm lint:effect        # Effect diagnostics tsc does not report, such as an Effect that is never yielded
pnpm lint               # Biome format and lint check; writes nothing
pnpm lint:fix           # applies Biome formatting and safe lint fixes
pnpm test               # core suite (in-memory store, manual clock) and local-D1 suite on a fresh database
pnpm deploy:dry-run     # bundles the Worker without deploying
```

Before a pull request, run `tool/check.sh api` from the repository root. It runs `lint`, `typecheck`, `lint:effect` and `test`, and fails if the Effect diagnostics checked fewer files than the project has. See [CONTRIBUTING.md](../../CONTRIBUTING.md).

Core code in `src/core/` is plain Fetch `Request`/`Response` plus Effect services (`Store`, `Throttle`, `WallClock`). `src/worker.ts` only wires the D1 binding into them.

## Contract (`/v1`, JSON)

Every request carries the visit's guest capability as `Authorization: Bearer <capability>`: 32 random bytes, base64url without padding (43 characters). The server stores only its SHA-256 digest. A sandbox ID alone grants nothing.

### `POST /v1/sandboxes` — attach a local visit

```json
{ "bootstrapId": "<UUIDv7>", "visitId": "<16–64 of A-Z a-z 0-9 _ ->", "fixtureVersion": 1 }
```

- `201` new sandbox, `200` the same sandbox again for a retried `bootstrapId` (any time while it is live). Body: `{ sandboxId, visitId, fixtureVersion, createdAt, expiresAt }`, times in ISO UTC.
- A first-time `bootstrapId` must embed a time no older than 10 minutes and no more than 2 minutes ahead of the server; otherwise `410 bootstrap_expired`. Persist the ID before the first attempt and reuse it on every retry.
- The sandbox expires 24 hours after it was created.

### `POST /v1/sandboxes/{sandboxId}/sales:sync` — upload a batch

The legacy `cash-sales:sync` endpoint continues to accept cash only. On `sales:sync`, use the same cash shape or replace both cash fields with `"method": "qr", "confirmation": "cashier"` for a manual QR sale. Extra fields, mixed tenders and missing confirmation fail with `400 invalid_body`. See the [mixed batch and acknowledgement](../../docs/system-design.md#wire-examples).

```json
{
  "visitId": "<the attached visitId>",
  "sales": [{
    "saleId": "<16–64 of A-Z a-z 0-9 _ ->",
    "receiptNumber": "CS-0001",
    "createdAt": "2026-12-14T03:04:05.123456Z",
    "lines": [{ "itemId": "es-kopi-susu", "name": "Es Kopi Susu", "quantity": 2, "unitPriceIdr": 18000 }],
    "totalIdr": 36000,
    "cashTenderedIdr": 40000,
    "changeIdr": 4000
  }]
}
```

- Limits: 1–10 sales, 1–20 lines per sale, quantity 1–99, 32 KiB body. `receiptNumber` is uppercase letters, digits and `-`, up to 32 characters. `createdAt` is UTC ISO-8601 with up to six fractional digits.
- The server checks each line's name and price against `fixtures/catalog.v1.json`, and checks `totalIdr` in integer rupiah. For cash it also checks `cashTenderedIdr ≥ totalIdr` and `changeIdr`.
- `200` returns one result per sale, in request order:
  - `{ saleId, status: "accepted", replayed, receiptNumber, totalIdr, acceptedAt }`. An exact replay returns the stored acknowledgement with `replayed: true`. Mark a sale synced only on this status, for the active `sandboxId` and `visitId`.
  - `{ saleId, status: "conflict" }`: different content is already stored under this sale ID. Nothing changed. Permanent.
  - `{ saleId, status: "rejected", reason }`, with `reason` one of `unknown_item`, `price_mismatch`, `total_mismatch`, `insufficient_cash`, `change_mismatch`, `invalid_timestamp`. Not stored. Permanent.
- Ownership, liveness and the insert-once rule are checked inside the same D1 batch as the write, so a reset racing an upload either stores and acknowledges the sale or stores nothing.

### `DELETE /v1/sandboxes/{sandboxId}` — reset

`204`, also when already revoked or expired. Afterwards uploads get `410 sandbox_revoked` and the old `bootstrapId` cannot reopen the sandbox.

### Errors

Whole-request failures return `{ "error": "<code>" }`:

| Status | Codes | Client action |
| --- | --- | --- |
| 400 | `malformed_json`, `invalid_body`, `duplicate_sale_id`, `unsupported_fixture_version` | Permanent; show it |
| 401 | `unauthorized`: missing or wrong capability, or not this visit's sandbox | Permanent; keep receipts local |
| 409 | `bootstrap_mismatch`, `visit_mismatch` | Permanent |
| 410 | `sandbox_expired`, `sandbox_revoked`, `bootstrap_expired` | Permanent; keep receipts local |
| 413 | `payload_too_large` | Send a smaller batch |
| 429 | `throttled`, with `Retry-After` | Back off and retry |
| 503 | `unavailable`, with `Retry-After` | Back off and retry |

Timeouts and dropped connections are also retryable with the same IDs and payload.

## Not in this service yet

Admission caps, rate limits and the expiry cleanup job are #7. That cleanup must keep revoked sandboxes for at least the 10-minute bootstrap window so a replayed bootstrap cannot reopen them. There are no admin routes.

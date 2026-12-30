import { Schema } from "effect"

/** Batch and body limits from the TRD (Offline and reconnect behavior, step 3). */
export const limits = {
  bootstrapBodyBytes: 1024,
  syncBodyBytes: 32 * 1024,
  salesPerBatch: 10,
  linesPerSale: 20,
  /** New sandboxes admitted per UTC day (#7). Replays cost nothing. */
  sandboxesPerUtcDay: 100,
  /** New persisted sales per sandbox lifetime (#7). Replays and conflicts cost nothing. */
  salesPerSandboxLifetime: 30,
  /** Rows deleted per scheduled cleanup batch, and batches per run. */
  purgeBatchSize: 500,
  purgeMaxBatches: 20
} as const

/** First-time bootstrap IDs are admitted only near the server's time. */
export const bootstrapWindow = { maxAgeMs: 10 * 60_000, maxSkewMs: 2 * 60_000 } as const
export const sandboxLifetimeMs = 24 * 60 * 60_000

/**
 * A revoked sandbox is kept until this long after its creation: its bootstrap
 * ID may embed a time 2 minutes ahead and is admitted for 10 minutes, so a
 * purged ID can no longer be admitted as new.
 */
export const revokedRetentionMs = bootstrapWindow.maxAgeMs + bootstrapWindow.maxSkewMs

/** 32 random bytes, base64url without padding. Sent as `Authorization: Bearer`. */
export const Capability = Schema.String.check(Schema.isPattern(/^[A-Za-z0-9_-]{43}$/))
const OpaqueId = Schema.String.check(Schema.isPattern(/^[A-Za-z0-9_-]{16,64}$/))
const Idr = Schema.Int.check(Schema.isBetween({ minimum: 0, maximum: 100_000_000 }))

export const BootstrapRequest = Schema.Struct({
  bootstrapId: Schema.String.check(Schema.isUUID(7)),
  visitId: OpaqueId,
  fixtureVersion: Schema.Int
})
export type BootstrapRequest = typeof BootstrapRequest.Type

export const SaleLine = Schema.Struct({
  itemId: Schema.String.check(Schema.isPattern(/^[a-z0-9-]{1,64}$/)),
  name: Schema.String.check(Schema.isMinLength(1), Schema.isMaxLength(80)),
  quantity: Schema.Int.check(Schema.isBetween({ minimum: 1, maximum: 99 })),
  unitPriceIdr: Idr
})

const receipt = {
  saleId: OpaqueId,
  receiptNumber: Schema.String.check(Schema.isPattern(/^[A-Z0-9][A-Z0-9-]{0,31}$/)),
  /** UTC ISO-8601 with up to microseconds, as Dart's `toUtc().toIso8601String()` writes. */
  createdAt: Schema.String.check(Schema.isPattern(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?Z$/)),
  lines: Schema.Array(SaleLine).check(Schema.isMinLength(1), Schema.isMaxLength(limits.linesPerSale)),
  totalIdr: Idr
}

export const CashSale = Schema.Struct({
  ...receipt,
  cashTenderedIdr: Idr,
  changeIdr: Idr
})
export type CashSale = typeof CashSale.Type

const ManualQrSale = Schema.Struct({
  ...receipt,
  method: Schema.Literal("qr"),
  confirmation: Schema.Literal("cashier")
})
const Sale = Schema.Union([CashSale, ManualQrSale])
export type Sale = typeof Sale.Type

export const CashSyncRequest = Schema.Struct({
  visitId: OpaqueId,
  sales: Schema.Array(CashSale).check(Schema.isMinLength(1), Schema.isMaxLength(limits.salesPerBatch))
})
export const SyncRequest = Schema.Struct({
  visitId: OpaqueId,
  sales: Schema.Array(Sale).check(Schema.isMinLength(1), Schema.isMaxLength(limits.salesPerBatch))
})
export type SyncRequest = typeof SyncRequest.Type

export type SaleRejection =
  | "unknown_item"
  | "price_mismatch"
  | "total_mismatch"
  | "insufficient_cash"
  | "change_mismatch"
  | "invalid_timestamp"
  | "quota_exceeded"

export type SaleResult =
  | {
      readonly saleId: string
      readonly status: "accepted"
      readonly replayed: boolean
      readonly receiptNumber: string
      readonly totalIdr: number
      readonly acceptedAt: string
    }
  | { readonly saleId: string; readonly status: "conflict" }
  | { readonly saleId: string; readonly status: "rejected"; readonly reason: SaleRejection }

export interface SandboxView {
  readonly sandboxId: string
  readonly visitId: string
  readonly fixtureVersion: number
  readonly createdAt: string
  readonly expiresAt: string
}

/** Request failures with a client-visible code. `Unavailable`/`Throttled` live in ports. */
export class InvalidRequest extends Schema.TaggedError<InvalidRequest>()("InvalidRequest", {
  code: Schema.Literals(["malformed_json", "invalid_body", "duplicate_sale_id", "unsupported_fixture_version"]),
  message: Schema.String
}) {}

export class PayloadTooLarge extends Schema.TaggedError<PayloadTooLarge>()("PayloadTooLarge", {
  limitBytes: Schema.Int
}) {}

/** Missing or wrong capability, or a sandbox ID the caller does not own. */
export class Unauthorized extends Schema.TaggedError<Unauthorized>()("Unauthorized", {}) {}

export class Mismatch extends Schema.TaggedError<Mismatch>()("Mismatch", {
  code: Schema.Literals(["bootstrap_mismatch", "visit_mismatch"])
}) {}

export class Expired extends Schema.TaggedError<Expired>()("Expired", {
  code: Schema.Literals(["sandbox_expired", "sandbox_revoked", "bootstrap_expired"])
}) {}

import { Effect } from "effect"
import { catalog } from "./catalog.ts"
import {
  bootstrapWindow,
  type BootstrapRequest,
  revokedRetentionMs,
  type Sale,
  Expired,
  InvalidRequest,
  Mismatch,
  type SaleRejection,
  type SaleResult,
  sandboxLifetimeMs,
  type SandboxView,
  type SyncRequest,
  Unauthorized
} from "./contract.ts"
import { type NewSale, type SandboxRecord, Store, Throttled, Throttle, WallClock } from "./ports.ts"

const sha256Hex = (text: string) =>
  Effect.promise(async () => {
    const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text))
    return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("")
  })

const view = (record: SandboxRecord): SandboxView => ({
  sandboxId: record.sandboxId,
  visitId: record.visitId,
  fixtureVersion: record.fixtureVersion,
  createdAt: new Date(record.createdAt).toISOString(),
  expiresAt: new Date(record.expiresAt).toISOString()
})

/** Rejects a revoked or expired sandbox; call only after the capability matched. */
const requireLive = (record: SandboxRecord, now: number) => {
  if (record.revokedAt !== null) return Effect.fail(new Expired({ code: "sandbox_revoked" }))
  if (now >= record.expiresAt) return Effect.fail(new Expired({ code: "sandbox_expired" }))
  return Effect.void
}

/** The sandbox this capability owns. An unknown ID and a wrong capability look the same. */
const authenticate = Effect.fnUntraced(function* (sandboxId: string, capability: string) {
  const store = yield* Store
  const digest = yield* sha256Hex(capability)
  const record = yield* store.getSandbox(sandboxId)
  if (record === undefined || record.capabilityDigest !== digest) return yield* new Unauthorized()
  return record
})

/** UUIDv7 keeps its creation time in the first 48 bits. */
const uuidV7Millis = (id: string) => Number.parseInt(id.replaceAll("-", "").slice(0, 12), 16)

/** Seconds until the next UTC midnight, at least 1: when the day cap lifts. */
const secondsToNextUtcMidnight = (now: number) => {
  const date = new Date(now)
  const midnight = Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate() + 1)
  return Math.max(1, Math.ceil((midnight - now) / 1000))
}

export const bootstrap = Effect.fn("bootstrap")(function* (
  request: BootstrapRequest,
  capability: string,
  ingressKey = "bootstrap"
) {
  // Coarse ingress budget before any SQL, so refused clients cost no queries.
  yield* (yield* Throttle).check(ingressKey)
  const store = yield* Store
  const now = yield* (yield* WallClock).now
  if (request.fixtureVersion !== catalog.version) {
    return yield* new InvalidRequest({
      code: "unsupported_fixture_version",
      message: `Only fixture version ${catalog.version} is accepted`
    })
  }
  const digest = yield* sha256Hex(capability)

  const resolve = (record: SandboxRecord) => {
    if (record.capabilityDigest !== digest) return Effect.fail(new Unauthorized())
    if (record.visitId !== request.visitId || record.fixtureVersion !== request.fixtureVersion) {
      return Effect.fail(new Mismatch({ code: "bootstrap_mismatch" }))
    }
    return requireLive(record, now)
  }

  const existing = yield* store.findSandboxByBootstrap(request.bootstrapId)
  if (existing !== undefined) {
    yield* resolve(existing)
    return { created: false, sandbox: view(existing) }
  }

  const issuedAt = uuidV7Millis(request.bootstrapId)
  if (now - issuedAt > bootstrapWindow.maxAgeMs || issuedAt - now > bootstrapWindow.maxSkewMs) {
    return yield* new Expired({ code: "bootstrap_expired" })
  }

  const sandboxId = crypto.randomUUID()
  const inserted = yield* store.insertSandbox({
    sandboxId,
    bootstrapId: request.bootstrapId,
    visitId: request.visitId,
    capabilityDigest: digest,
    fixtureVersion: request.fixtureVersion,
    createdAt: now,
    expiresAt: now + sandboxLifetimeMs,
    revokedAt: null
  })
  // The UTC-day admission cap refused this new sandbox. This is transient:
  // admission opens again at UTC midnight, unlike a permanent failure.
  if (inserted === undefined) {
    return yield* new Throttled({ retryAfterSeconds: secondsToNextUtcMidnight(now) })
  }
  const stored = inserted
  // A concurrent first attempt may have won the insert; answer as a replay of it.
  yield* resolve(stored)
  return { created: stored.sandboxId === sandboxId, sandbox: view(stored) }
})

/**
 * Reset: revokes a live sandbox. Repeating it after a successful reset also
 * succeeds without changing the first revocation time; an expired sandbox
 * that was never revoked is refused and left unchanged.
 */
export const revoke = Effect.fn("revoke")(function* (sandboxId: string, capability: string) {
  const record = yield* authenticate(sandboxId, capability)
  if (record.revokedAt !== null) return
  const now = yield* (yield* WallClock).now
  yield* requireLive(record, now)
  yield* (yield* Store).revokeSandbox(sandboxId, record.capabilityDigest, now)
})

const sum = (values: ReadonlyArray<number>) => values.reduce((total, value) => total + value, 0)

/** Re-checks a sale against the fixture with integer rupiah. */
const checkSale = (sale: Sale): SaleRejection | undefined => {
  for (const line of sale.lines) {
    const item = catalog.items.get(line.itemId)
    if (item === undefined) return "unknown_item"
    if (item.priceIdr !== line.unitPriceIdr || item.name !== line.name) return "price_mismatch"
  }
  if (Number.isNaN(Date.parse(sale.createdAt))) return "invalid_timestamp"
  if (sum(sale.lines.map((line) => line.quantity * line.unitPriceIdr)) !== sale.totalIdr) return "total_mismatch"
  if ("method" in sale) return undefined
  if (sale.cashTenderedIdr < sale.totalIdr) return "insufficient_cash"
  if (sale.cashTenderedIdr - sale.totalIdr !== sale.changeIdr) return "change_mismatch"
  return undefined
}

/** Canonical content of a sale. Equal digests mean an exact replay. */
const canonical = (sale: Sale) =>
  JSON.stringify([
    sale.saleId,
    sale.receiptNumber,
    sale.createdAt,
    sale.lines.map((line) => [line.itemId, line.name, line.quantity, line.unitPriceIdr]),
    sale.totalIdr,
    ...("method" in sale ? [sale.method, sale.confirmation] : [sale.cashTenderedIdr, sale.changeIdr])
  ])

export const syncSales = Effect.fn("syncSales")(function* (
  sandboxId: string,
  capability: string,
  request: SyncRequest
) {
  const record = yield* authenticate(sandboxId, capability)
  const now = yield* (yield* WallClock).now
  yield* requireLive(record, now)
  yield* (yield* Throttle).check(`sandbox:${sandboxId}`)
  if (request.visitId !== record.visitId) return yield* new Mismatch({ code: "visit_mismatch" })
  if (new Set(request.sales.map((sale) => sale.saleId)).size !== request.sales.length) {
    return yield* new InvalidRequest({ code: "duplicate_sale_id", message: "Each sale ID may appear once per batch" })
  }

  const rejected = new Map<string, SaleRejection>()
  const valid: Array<NewSale> = []
  for (const sale of request.sales) {
    const reason = checkSale(sale)
    if (reason !== undefined) {
      rejected.set(sale.saleId, reason)
      continue
    }
    valid.push({
      saleId: sale.saleId,
      payloadDigest: yield* sha256Hex(canonical(sale)),
      receiptNumber: sale.receiptNumber,
      createdAt: sale.createdAt,
      linesJson: JSON.stringify(sale.lines),
      totalIdr: sale.totalIdr,
      ...("method" in sale
        ? { cashTenderedIdr: null, changeIdr: null }
        : { cashTenderedIdr: sale.cashTenderedIdr, changeIdr: sale.changeIdr })
    })
  }

  const ackId = crypto.randomUUID()
  const written =
    valid.length === 0
      ? { sandbox: record, stored: [] }
      : yield* (yield* Store).writeSales({
          sandboxId,
          capabilityDigest: record.capabilityDigest,
          visitId: record.visitId,
          now,
          ackId,
          sales: valid
        })
  // The write was conditional on ownership and liveness in the same transaction;
  // a reset or expiry that raced this request wrote nothing and is reported here.
  if (written.sandbox === undefined || written.sandbox.capabilityDigest !== record.capabilityDigest) {
    return yield* new Unauthorized()
  }
  yield* requireLive(written.sandbox, now)

  const stored = new Map(written.stored.map((sale) => [sale.saleId, sale]))
  const digests = new Map(valid.map((sale) => [sale.saleId, sale.payloadDigest]))
  const results = request.sales.map((sale): SaleResult => {
    const reason = rejected.get(sale.saleId)
    if (reason !== undefined) return { saleId: sale.saleId, status: "rejected", reason }
    const copy = stored.get(sale.saleId)
    // The sandbox is live (checked above), so a valid sale with no stored copy
    // was refused by the lifetime cap inside the write, in request order.
    if (copy === undefined) {
      return { saleId: sale.saleId, status: "rejected", reason: "quota_exceeded" }
    }
    if (copy.payloadDigest !== digests.get(sale.saleId)) {
      return { saleId: sale.saleId, status: "conflict" }
    }
    return {
      saleId: sale.saleId,
      status: "accepted",
      replayed: copy.ackId !== ackId,
      receiptNumber: copy.receiptNumber,
      totalIdr: copy.totalIdr,
      acceptedAt: new Date(copy.acceptedAt).toISOString()
    }
  })
  return { sandboxId, visitId: record.visitId, results }
})

/**
 * Scheduled cleanup (#7): deletes expired sandboxes and revoked sandboxes
 * created more than the admission window ago, in bounded batches. Live and
 * recently created revoked sandboxes are never touched. Returns the total
 * deleted across at most `maxBatches` batches.
 */
export const cleanupSandboxes = Effect.fn("cleanupSandboxes")(function* (input: {
  readonly now: number
  readonly batchSize: number
  readonly maxBatches: number
}) {
  const store = yield* Store
  let deleted = 0
  for (let batch = 0; batch < input.maxBatches; batch++) {
    const count = yield* store.purgeSandboxes({
      now: input.now,
      revokedCreatedBefore: input.now - revokedRetentionMs,
      limit: input.batchSize
    })
    deleted += count
    if (count < input.batchSize) break
  }
  return deleted
})

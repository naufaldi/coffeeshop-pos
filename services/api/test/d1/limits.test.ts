import { Effect } from "effect"
import { env, exports } from "cloudflare:workers"
import { beforeEach, describe, expect, it } from "vitest"
import { d1Store } from "../../src/adapters/d1.ts"
import { Store } from "../../src/core/ports.ts"
import { client, newVisit, specSale, type Visit } from "../support.ts"

/** The real Worker entry on local D1. */
const worker = client((request) => exports.default.fetch(request))

const attach = async () => {
  const visit = newVisit(Date.now())
  const response = await worker.bootstrap(visit)
  expect(response.status).toBe(201)
  const { sandboxId } = (await response.json()) as { sandboxId: string }
  return { visit, sandboxId }
}

const syncMixed = (sandboxId: string, visit: Visit, sales: unknown[]) =>
  exports.default.fetch(
    new Request(`https://example.test/v1/sandboxes/${sandboxId}/sales:sync`, {
      method: "POST",
      headers: { authorization: `Bearer ${visit.capability}`, "content-type": "application/json" },
      body: JSON.stringify({ visitId: visit.visitId, sales })
    })
  )

const batchOf = (count: number, offset: number) =>
  Array.from({ length: count }, (_, i) => {
    const sale = specSale({ receiptNumber: `CS-${2000 + offset + i}` })
    if ((offset + i) % 2 === 1) {
      const { cashTenderedIdr, changeIdr, ...base } = sale
      return { ...base, method: "qr", confirmation: "cashier" }
    }
    return sale
  })

const saleCount = async (sandboxId: string) => {
  const row = await env.DB.prepare("SELECT COUNT(*) AS n FROM sale WHERE sandbox_id = ?")
    .bind(sandboxId)
    .first<{ n: number }>()
  return row!.n
}

type Results = Array<{ saleId: string; status: string; reason?: string; replayed?: boolean }>

/** Invokes the Worker's scheduled handler and awaits its waitUntil work. */
const invokeScheduled = async (now: number) => {
  const scheduled = (exports.default as { scheduled?: unknown }).scheduled
  expect(typeof scheduled).toBe("function")
  let pending: Promise<unknown> | undefined
  const ctx = {
    waitUntil: (p: Promise<unknown>) => {
      pending = p
    },
    passThroughOnException: () => {}
  }
  await (scheduled as (c: unknown, e: unknown, x: unknown) => Promise<void>)(
    { scheduledTime: now, cron: "*/15 * * * *" },
    env,
    ctx
  )
  await pending
}

/**
 * The test runtime invokes `scheduled` with its own context, so completion is
 * observed by polling with a deadline rather than by awaiting waitUntil.
 */
const until = async (check: () => Promise<boolean>) => {
  for (let attempt = 0; attempt < 50; attempt++) {
    if (await check()) return true
    await new Promise((resolve) => setTimeout(resolve, 100))
  }
  return check()
}

describe("local D1 limits", () => {
  // The UTC-day admission counter is global to the file's database; each test
  // starts from an empty store so boundaries stay exact.
  beforeEach(async () => {
    await env.DB.batch([
      env.DB.prepare("DELETE FROM sale"),
      env.DB.prepare("DELETE FROM sandbox"),
      env.DB.prepare("DELETE FROM admission_day")
    ])
  })

  it("admits 100 new sandboxes in the UTC day and throttles the 101st until UTC midnight", async () => {
    // A distinct client IP per bootstrap keeps the coarse ingress limiter out of
    // this test: the admission cap is global, the limiter is per client.
    for (let i = 0; i < 100; i++) {
      const visit = newVisit(Date.now())
      const response = await exports.default.fetch(
        new Request("https://example.test/v1/sandboxes", {
          method: "POST",
          headers: {
            authorization: `Bearer ${visit.capability}`,
            "content-type": "application/json",
            "cf-connecting-ip": `10.0.${Math.floor(i / 250)}.${i % 250}`
          },
          body: JSON.stringify({ bootstrapId: visit.bootstrapId, visitId: visit.visitId, fixtureVersion: 1 })
        })
      )
      expect(response.status).toBe(201)
    }
    const refusedVisit = newVisit(Date.now())
    const refused = await exports.default.fetch(
      new Request("https://example.test/v1/sandboxes", {
        method: "POST",
        headers: {
          authorization: `Bearer ${refusedVisit.capability}`,
          "content-type": "application/json",
          "cf-connecting-ip": "10.9.9.9"
        },
        body: JSON.stringify({
          bootstrapId: refusedVisit.bootstrapId,
          visitId: refusedVisit.visitId,
          fixtureVersion: 1
        })
      })
    )
    expect(refused.status).toBe(429)
    expect(await refused.json()).toEqual({ error: "throttled" })
    const retryAfter = Number(refused.headers.get("retry-after"))
    expect(retryAfter).toBeGreaterThan(0)
    expect(retryAfter).toBeLessThanOrEqual(86400)
    const row = await env.DB.prepare("SELECT COUNT(*) AS n FROM sandbox").first<{ n: number }>()
    expect(row!.n).toBe(100)
  })

  it("persists 30 mixed cash/QR sales, rejects excess per-sale in request order, and replays at the cap for free", async () => {
    const { visit, sandboxId } = await attach()
    const sold: Array<ReturnType<typeof specSale>> = []
    for (let round = 0; round < 2; round++) {
      const batch = batchOf(10, round * 10)
      sold.push(...(batch as Array<ReturnType<typeof specSale>>))
      expect((await syncMixed(sandboxId, visit, batch)).status).toBe(200)
    }
    expect((await syncMixed(sandboxId, visit, batchOf(9, 100))).status).toBe(200)
    expect(await saleCount(sandboxId)).toBe(29)

    const crossing = batchOf(2, 200)
    const crossingResponse = await syncMixed(sandboxId, visit, crossing)
    expect(crossingResponse.status).toBe(200)
    const crossingResults = ((await crossingResponse.json()) as { results: Results }).results
    expect(crossingResults).toEqual([
      expect.objectContaining({ status: "accepted" }),
      { saleId: crossing[1]!.saleId, status: "rejected", reason: "quota_exceeded" }
    ])
    expect(await saleCount(sandboxId)).toBe(30)

    const extra = specSale({ receiptNumber: "CS-2999" })
    const refused = await syncMixed(sandboxId, visit, [extra])
    expect(((await refused.json()) as { results: Results }).results).toEqual([
      { saleId: extra.saleId, status: "rejected", reason: "quota_exceeded" }
    ])
    expect(await saleCount(sandboxId)).toBe(30)

    const replay = await syncMixed(sandboxId, visit, [sold[0]!])
    expect(replay.status).toBe(200)
    expect(((await replay.json()) as { results: Results }).results).toMatchObject([
      { status: "accepted", replayed: true }
    ])
    expect(await saleCount(sandboxId)).toBe(30)
  })

  it("never persists more than 30 when concurrent batches race the final allowance", async () => {
    const { visit, sandboxId } = await attach()
    for (let round = 0; round < 2; round++) {
      expect((await syncMixed(sandboxId, visit, batchOf(10, 100 + round * 10))).status).toBe(200)
    }
    expect((await syncMixed(sandboxId, visit, batchOf(6, 200))).status).toBe(200)
    expect(await saleCount(sandboxId)).toBe(26)

    const batches = Array.from({ length: 4 }, (_, i) => batchOf(2, 300 + i * 2))
    const replies = await Promise.all(
      batches.map(async (batch) => {
        const response = await syncMixed(sandboxId, visit, batch)
        return (await response.json()) as { results: Results }
      })
    )
    expect(await saleCount(sandboxId)).toBe(30)
    const results = replies.flatMap((r) => r.results)
    expect(results.filter((r) => r.status === "accepted")).toHaveLength(4)
    expect(results.filter((r) => r.reason === "quota_exceeded")).toHaveLength(4)
  })

  it("the scheduled handler purges expired and long-created revoked sandboxes but keeps live and recently created ones", async () => {
    const scheduled = (exports.default as { scheduled?: unknown }).scheduled
    expect(typeof scheduled).toBe("function")

    const now = Date.now()
    const seed = async (suffix: string, createdAt: number, expiresAt: number, revokedAt: number | null) => {
      const sandboxId = `purge-${suffix}-${now}`
      await env.DB.prepare(
        `INSERT INTO sandbox (sandbox_id, bootstrap_id, visit_id, capability_digest, fixture_version,
                              created_at, expires_at, revoked_at)
         VALUES (?, ?, ?, ?, 1, ?, ?, ?)`
      )
        .bind(
          sandboxId,
          `purge-bootstrap-${suffix}-${now}`,
          `purge-visit-${suffix}`,
          "d".repeat(64),
          createdAt,
          expiresAt,
          revokedAt
        )
        .run()
      return sandboxId
    }
    const expired = await seed("expired", now - 48 * 3600_000, now - 1000, null)
    const revokedLongCreated = await seed("revoked-old", now - 2 * 3600_000, now + 3600_000, now - 60_000)
    const revokedBoundary = await seed("revoked-boundary", now - 12 * 60_000, now + 3600_000, now - 60_000)
    const revokedRecent = await seed("revoked-recent", now - 5 * 60_000, now + 3600_000, now - 60_000)
    const live = await seed("live", now - 5 * 60_000, now + 3600_000, null)
    await env.DB.prepare(
      `INSERT INTO sale (sandbox_id, sale_id, payload_digest, receipt_number, created_at, lines_json,
                         total_idr, cash_tendered_idr, change_idr, ack_id, accepted_at, method)
       VALUES (?, 'purge-sale-1', 'd', 'CS-9000', '2026-12-14T03:04:05Z', '[]', 1, 1, 0, 'ack', ?, 'cash')`
    )
      .bind(expired, now - 1000)
      .run()

    await invokeScheduled(now)

    const remaining = async (sandboxId: string) => {
      const row = await env.DB.prepare("SELECT sandbox_id FROM sandbox WHERE sandbox_id = ?").bind(sandboxId).first()
      return row !== null
    }
    expect(await until(async () => !(await remaining(expired)) && !(await remaining(revokedLongCreated)))).toBe(true)
    expect(await remaining(expired)).toBe(false)
    expect(await remaining(revokedLongCreated)).toBe(false)
    // Created exactly 12 minutes before the cleanup instant: still admissible
    // for a maximum-skew bootstrap ID, so it must be kept.
    expect(await remaining(revokedBoundary)).toBe(true)
    expect(await remaining(revokedRecent)).toBe(true)
    expect(await remaining(live)).toBe(true)
    expect(await saleCount(expired)).toBe(0)
  })

  it("a losing duplicate bootstrap across UTC midnight spends no admission on either day", async () => {
    const insert = (sandboxId: string, createdAt: number) =>
      Effect.runPromise(
        Effect.gen(function* () {
          const store = yield* Store
          return yield* store.insertSandbox({
            sandboxId,
            bootstrapId: "race-bootstrap-1",
            visitId: "visit-race",
            capabilityDigest: "d".repeat(64),
            fixtureVersion: 1,
            createdAt,
            expiresAt: createdAt + 24 * 3600_000,
            revokedAt: null
          })
        }).pipe(Effect.provide(d1Store(env.DB)))
      )

    const beforeMidnight = Date.parse("2026-12-14T23:59:59Z")
    const winner = await insert("race-sb-1", beforeMidnight)
    expect(winner?.sandboxId).toBe("race-sb-1")

    const afterMidnight = Date.parse("2026-12-15T00:00:01Z")
    const loser = await insert("race-sb-2", afterMidnight)
    expect(loser?.sandboxId).toBe("race-sb-1")

    const days = await env.DB.prepare("SELECT day, count FROM admission_day ORDER BY day").all<{
      day: string
      count: number
    }>()
    expect(days.results).toEqual([{ day: "2026-12-14", count: 1 }])
  })

  it("the scheduled handler deletes more expired rows than one batch holds", async () => {
    const scheduled = (exports.default as { scheduled?: unknown }).scheduled
    expect(typeof scheduled).toBe("function")

    const now = Date.now()
    const total = 505
    for (let start = 0; start < total; start += 100) {
      const chunk = Array.from({ length: Math.min(100, total - start) }, (_, i) => start + i)
      await env.DB.batch(
        chunk.map((i) =>
          env.DB.prepare(
            `INSERT INTO sandbox (sandbox_id, bootstrap_id, visit_id, capability_digest, fixture_version,
                                  created_at, expires_at, revoked_at)
             VALUES (?, ?, ?, ?, 1, ?, ?, NULL)`
          ).bind(
            `bulk-${i}-${now}`,
            `bulk-bootstrap-${i}-${now}`,
            `bulk-visit-${i}`,
            "d".repeat(64),
            now - 48 * 3600_000,
            now - 1000
          )
        )
      )
    }

    await invokeScheduled(now)

    const bulkCount = async () => {
      const row = await env.DB.prepare("SELECT COUNT(*) AS n FROM sandbox WHERE sandbox_id LIKE ?")
        .bind(`bulk-%-${now}`)
        .first<{ n: number }>()
      return row!.n
    }
    expect(await until(async () => (await bulkCount()) === 0)).toBe(true)
    expect(await bulkCount()).toBe(0)
  })
})

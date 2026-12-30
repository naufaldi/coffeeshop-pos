import { Effect, Layer } from "effect"
import { describe, expect, it, vi } from "vitest"
import { memoryStore } from "../../src/adapters/memory.ts"
import { Throttle } from "../../src/core/ports.ts"
import { cleanupSandboxes } from "../../src/core/sandboxes.ts"
import { newVisit, specSale, testHost } from "../support.ts"

const setup = () => {
  const store = memoryStore()
  const host = testHost(Layer.merge(store.layer, Throttle.unlimited))
  const attach = async () => {
    const visit = newVisit(host.clock.at)
    const response = await host.api.bootstrap(visit)
    expect(response.status).toBe(201)
    const { sandboxId } = (await response.json()) as { sandboxId: string }
    return { visit, sandboxId }
  }
  const sync = (sandboxId: string, capability: string, visitId: string, sales: unknown[]) =>
    host.api.sync(sandboxId, capability, { visitId, sales })
  return { ...host, store, attach, sync }
}

const batchOf = (count: number) =>
  Array.from({ length: count }, (_, i) => specSale({ receiptNumber: `CS-${1000 + i}` }))

type Results = Array<{ saleId: string; status: string; reason?: string; replayed?: boolean }>

describe("admission cap: 100 new sandboxes per UTC day", () => {
  it("admits the 100th new sandbox, throttles the 101st until UTC midnight, and admits again next day", async () => {
    const { api, clock, store } = setup()
    const first = newVisit(clock.at)
    expect((await api.bootstrap(first)).status).toBe(201)
    for (let day = 1; day < 100; day++) {
      expect((await api.bootstrap(newVisit(clock.at))).status).toBe(201)
    }
    expect(store.sandboxes.size).toBe(100)

    const refusedVisit = newVisit(clock.at)
    const refused = await api.bootstrap(refusedVisit)
    expect(refused.status).toBe(429)
    expect(await refused.json()).toEqual({ error: "throttled" })
    // The test clock starts at 2026-12-14T03:00:00Z: 21 hours to UTC midnight.
    expect(refused.headers.get("retry-after")).toBe("75600")
    expect(store.sandboxes.size).toBe(100)

    // Replaying an admitted bootstrap at the cap costs nothing.
    const replay = await api.bootstrap(first)
    expect(replay.status).toBe(200)
    expect(store.sandboxes.size).toBe(100)

    clock.at = Date.parse("2026-12-15T00:00:01Z")
    // Known limit (separate issue): the refused visit's bootstrap ID aged out of
    // the 10-minute admission window overnight.
    const staleRetry = await api.bootstrap(refusedVisit)
    expect(staleRetry.status).toBe(410)
    expect(await staleRetry.json()).toEqual({ error: "bootstrap_expired" })
    // A fresh visit the next UTC day is admitted again.
    expect((await api.bootstrap(newVisit(clock.at))).status).toBe(201)
  })
})

describe("sale lifetime cap: 30 new sales per sandbox", () => {
  it("persists 30 new sales, rejects the 31st per-sale with quota_exceeded, and keeps replays and conflicts free", async () => {
    const { store, attach, sync } = setup()
    const { visit, sandboxId } = await attach()
    const sold: Array<ReturnType<typeof specSale>> = []
    for (let round = 0; round < 3; round++) {
      const batch = batchOf(10)
      sold.push(...batch)
      const response = await sync(sandboxId, visit.capability, visit.visitId, batch)
      expect(response.status).toBe(200)
      const { results } = (await response.json()) as { results: Results }
      expect(results.every((r) => r.status === "accepted")).toBe(true)
    }
    expect(store.sales.size).toBe(30)

    const extra = specSale({ receiptNumber: "CS-2000" })
    const refused = await sync(sandboxId, visit.capability, visit.visitId, [extra])
    expect(refused.status).toBe(200)
    expect(((await refused.json()) as { results: Results }).results).toEqual([
      { saleId: extra.saleId, status: "rejected", reason: "quota_exceeded" }
    ])
    expect(store.sales.size).toBe(30)

    // An exact replay at the cap is acknowledged and costs nothing.
    const replay = await sync(sandboxId, visit.capability, visit.visitId, [sold[0]!])
    expect(((await replay.json()) as { results: Results }).results).toMatchObject([
      { status: "accepted", replayed: true }
    ])
    expect(store.sales.size).toBe(30)

    // A conflict at the cap keeps the stored copy and costs nothing.
    const conflict = await sync(sandboxId, visit.capability, visit.visitId, [
      { ...sold[0]!, cashTenderedIdr: 100000, changeIdr: 52000 }
    ])
    expect(((await conflict.json()) as { results: Results }).results).toEqual([
      { saleId: sold[0]!.saleId, status: "conflict" }
    ])
    expect(store.sales.size).toBe(30)
  })

  it("accepts in request order until full, and invalid sales consume no quota", async () => {
    const { store, attach, sync } = setup()
    const { visit, sandboxId } = await attach()
    await sync(sandboxId, visit.capability, visit.visitId, batchOf(10))
    await sync(sandboxId, visit.capability, visit.visitId, batchOf(10))
    await sync(sandboxId, visit.capability, visit.visitId, batchOf(9))
    expect(store.sales.size).toBe(29)

    const first = specSale({ receiptNumber: "CS-3000" })
    const second = specSale({ receiptNumber: "CS-3001" })
    const crossing = await sync(sandboxId, visit.capability, visit.visitId, [first, second])
    expect(((await crossing.json()) as { results: Results }).results).toEqual([
      expect.objectContaining({ saleId: first.saleId, status: "accepted" }),
      { saleId: second.saleId, status: "rejected", reason: "quota_exceeded" }
    ])
    expect(store.sales.size).toBe(30)

    const other = await attach()
    await sync(other.sandboxId, other.visit.capability, other.visit.visitId, batchOf(10))
    await sync(other.sandboxId, other.visit.capability, other.visit.visitId, batchOf(10))
    await sync(other.sandboxId, other.visit.capability, other.visit.visitId, batchOf(9))
    const cheap = specSale({
      receiptNumber: "CS-3002",
      lines: [{ itemId: "es-kopi-susu", name: "Es Kopi Susu", quantity: 1, unitPriceIdr: 1000 }],
      totalIdr: 1000,
      cashTenderedIdr: 1000,
      changeIdr: 0
    })
    const last = specSale({ receiptNumber: "CS-3003" })
    const boundary = await sync(other.sandboxId, other.visit.capability, other.visit.visitId, [cheap, last])
    expect(((await boundary.json()) as { results: Results }).results).toEqual([
      { saleId: cheap.saleId, status: "rejected", reason: "price_mismatch" },
      expect.objectContaining({ saleId: last.saleId, status: "accepted" })
    ])
    const storedForOther = [...store.sales.entries()].filter(([key]) => key.startsWith(other.sandboxId))
    expect(storedForOther).toHaveLength(30)
  })

  it("concurrent batches racing the final allowance never exceed 30 new sales", async () => {
    const { store, attach, sync } = setup()
    const { visit, sandboxId } = await attach()
    await sync(sandboxId, visit.capability, visit.visitId, batchOf(10))
    await sync(sandboxId, visit.capability, visit.visitId, batchOf(10))
    await sync(sandboxId, visit.capability, visit.visitId, batchOf(8))
    expect(store.sales.size).toBe(28)

    const batches = Array.from({ length: 4 }, () => batchOf(2))
    const replies = await Promise.all(
      batches.map(async (batch) => {
        const response = await sync(sandboxId, visit.capability, visit.visitId, batch)
        return (await response.json()) as { results: Results }
      })
    )
    expect(store.sales.size).toBe(30)
    const results = replies.flatMap((r) => r.results)
    expect(results.filter((r) => r.status === "accepted")).toHaveLength(2)
    expect(results.filter((r) => r.reason === "quota_exceeded")).toHaveLength(6)
  })
})

describe("scheduled cleanup (core)", () => {
  it("purges expired and long-created revoked sandboxes in bounded batches, keeping live and recently created ones", async () => {
    const { store } = setup()
    const now = Date.parse("2026-12-20T00:00:00Z")
    const seed = (id: string, createdAt: number, expiresAt: number, revokedAt: number | null) => {
      store.sandboxes.set(id, {
        sandboxId: id,
        bootstrapId: `boot-${id}`,
        visitId: `visit-${id}`,
        capabilityDigest: "d".repeat(64),
        fixtureVersion: 1,
        createdAt,
        expiresAt,
        revokedAt
      })
      store.sales.set(`${id}/sale-${id}`, {
        saleId: `sale-${id}`,
        payloadDigest: "d",
        receiptNumber: "CS-0001",
        totalIdr: 1,
        ackId: "ack",
        acceptedAt: createdAt
      })
    }
    seed("expired-a", now - 48 * 3600_000, now - 1000, null)
    seed("expired-b", now - 48 * 3600_000, now - 1000, null)
    seed("revoked-old", now - 2 * 3600_000, now + 3600_000, now - 60_000)
    // Exactly 12 minutes old: an ID issued 2 minutes ahead is still admissible
    // at this instant, so the sandbox must survive this cleanup run.
    seed("revoked-boundary", now - 12 * 60_000, now + 3600_000, now - 60_000)
    seed("revoked-recent", now - 5 * 60_000, now + 3600_000, now - 60_000)
    seed("live", now - 5 * 60_000, now + 3600_000, null)

    const run = Effect.runPromise(
      cleanupSandboxes({ now, batchSize: 2, maxBatches: 1 }).pipe(Effect.provide(store.layer))
    )
    await expect(run).resolves.toBe(2)
    expect([...store.sandboxes.keys()].sort()).toEqual(["live", "revoked-boundary", "revoked-old", "revoked-recent"])

    // At the same instant with room for every eligible row, only the
    // long-created revoked sandbox goes; the boundary one stays.
    const sameInstant = Effect.runPromise(
      cleanupSandboxes({ now, batchSize: 10, maxBatches: 1 }).pipe(Effect.provide(store.layer))
    )
    await expect(sameInstant).resolves.toBe(1)
    expect([...store.sandboxes.keys()].sort()).toEqual(["live", "revoked-boundary", "revoked-recent"])

    // One millisecond later the boundary ID's window has also passed.
    const later = Effect.runPromise(
      cleanupSandboxes({ now: now + 1, batchSize: 10, maxBatches: 1 }).pipe(Effect.provide(store.layer))
    )
    await expect(later).resolves.toBe(1)
    expect([...store.sandboxes.keys()].sort()).toEqual(["live", "revoked-recent"])
    expect([...store.sales.keys()].sort()).toEqual(["live/sale-live", "revoked-recent/sale-revoked-recent"])
  })
})

describe("error logging", () => {
  it("logs only the error category on a store failure, never the cause, capability or payload", async () => {
    const { store, attach, sync } = setup()
    const { visit, sandboxId } = await attach()
    const logged: Array<string> = []
    const collect = (...args: Array<unknown>) => {
      logged.push(args.map(String).join(" "))
    }
    const spies = [
      vi.spyOn(console, "log").mockImplementation(collect),
      vi.spyOn(console, "error").mockImplementation(collect)
    ]
    try {
      store.control.failNext = true
      const response = await sync(sandboxId, visit.capability, visit.visitId, [specSale()])
      expect(response.status).toBe(503)
    } finally {
      for (const spy of spies) spy.mockRestore()
    }
    const text = logged.join("\n")
    expect(text).toContain("store unavailable")
    expect(text).not.toContain("injected store failure")
    expect(text).not.toContain(visit.capability)
    expect(text).not.toContain("Es Kopi Susu")
  })
})

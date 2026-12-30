import { Effect, Layer } from "effect"
import { describe, expect, it } from "vitest"
import { memoryStore } from "../../src/adapters/memory.ts"
import { catalog, loadCatalog } from "../../src/core/catalog.ts"
import { Throttle, Throttled } from "../../src/core/ports.ts"
import fixture from "../../../../fixtures/catalog.v1.json" with { type: "json" }
import { newCapability, newVisit, specSale, testHost, uuidV7 } from "../support.ts"

const hour = 60 * 60_000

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
  return { ...host, store, attach }
}

const syncOne = (
  api: ReturnType<typeof setup>["api"],
  sandboxId: string,
  capability: string,
  visitId: string,
  sale = specSale()
) => api.sync(sandboxId, capability, { visitId, sales: [sale] })

describe("guest bootstrap", () => {
  it("retrying the same bootstrap returns the same sandbox and stores only the capability digest", async () => {
    const { api, clock, store } = setup()
    const visit = newVisit(clock.at)

    const first = await api.bootstrap(visit)
    expect(first.status).toBe(201)
    const created = (await first.json()) as { sandboxId: string; visitId: string; expiresAt: string }
    expect(created.visitId).toBe(visit.visitId)
    expect(Date.parse(created.expiresAt) - clock.at).toBe(24 * hour)

    // Lost reply: the tablet retries long after the admission window.
    clock.at += 2 * hour
    const retry = await api.bootstrap(visit)
    expect(retry.status).toBe(200)
    expect(await retry.json()).toEqual(created)

    expect(store.sandboxes.size).toBe(1)
    const row = [...store.sandboxes.values()][0]!
    expect(row.capabilityDigest).toMatch(/^[0-9a-f]{64}$/)
    expect(JSON.stringify(row)).not.toContain(visit.capability)
  })

  it("admits a first-time bootstrap ID only inside the server window", async () => {
    const { api, clock, store } = setup()
    const stale = { ...newVisit(clock.at), bootstrapId: uuidV7(clock.at - 11 * 60_000) }
    const future = { ...newVisit(clock.at), bootstrapId: uuidV7(clock.at + 3 * 60_000) }
    const recent = { ...newVisit(clock.at), bootstrapId: uuidV7(clock.at - 9 * 60_000) }

    expect((await api.bootstrap(stale)).status).toBe(410)
    expect(await (await api.bootstrap(stale)).json()).toEqual({ error: "bootstrap_expired" })
    expect((await api.bootstrap(future)).status).toBe(410)
    expect(store.sandboxes.size).toBe(0)
    expect((await api.bootstrap(recent)).status).toBe(201)
  })

  it("rejects a known bootstrap ID with another capability or visit", async () => {
    const { api, clock, store } = setup()
    const visit = newVisit(clock.at)
    await api.bootstrap(visit)

    expect((await api.bootstrap({ ...visit, capability: newCapability() })).status).toBe(401)
    const otherVisit = await api.bootstrap({ ...visit, visitId: newVisit(clock.at).visitId })
    expect(otherVisit.status).toBe(409)
    expect(await otherVisit.json()).toEqual({ error: "bootstrap_mismatch" })
    expect(store.sandboxes.size).toBe(1)
  })

  it("a revoked bootstrap ID cannot reopen its sandbox", async () => {
    const { api, attach } = setup()
    const { visit, sandboxId } = await attach()

    expect((await api.revoke(sandboxId, visit.capability)).status).toBe(204)
    expect((await api.revoke(sandboxId, visit.capability)).status).toBe(204)
    const reopen = await api.bootstrap(visit)
    expect(reopen.status).toBe(410)
    expect(await reopen.json()).toEqual({ error: "sandbox_revoked" })
  })

  it("rejects an unsupported fixture version and a malformed capability", async () => {
    const { api, clock } = setup()
    const visit = newVisit(clock.at)
    const wrongFixture = await api.bootstrap(visit, { fixtureVersion: 2 })
    expect(wrongFixture.status).toBe(400)
    expect(((await wrongFixture.json()) as { error: string }).error).toBe("unsupported_fixture_version")
    expect((await api.bootstrap({ ...visit, capability: "short" })).status).toBe(401)
  })
})

describe("guest authorization", () => {
  it("denies foreign, wrong, missing, expired and revoked credentials without changing state", async () => {
    const { api, clock, store, attach, send } = setup()
    const a = await attach()
    const b = await attach()
    const revoked = await attach()
    await api.revoke(revoked.sandboxId, revoked.visit.capability)

    const denied = [
      // B's capability against A's sandbox ID.
      await syncOne(api, a.sandboxId, b.visit.capability, a.visit.visitId),
      await syncOne(api, a.sandboxId, newCapability(), a.visit.visitId),
      await syncOne(api, crypto.randomUUID(), a.visit.capability, a.visit.visitId),
      await send(
        new Request(`http://api.test/v1/sandboxes/${a.sandboxId}/cash-sales:sync`, {
          method: "POST",
          body: JSON.stringify({ visitId: a.visit.visitId, sales: [specSale()] })
        })
      ),
      await api.revoke(a.sandboxId, b.visit.capability),
      await syncOne(api, revoked.sandboxId, revoked.visit.capability, revoked.visit.visitId)
    ]
    expect(denied.map((r) => r.status)).toEqual([401, 401, 401, 401, 401, 410])
    expect(await denied[5]!.json()).toEqual({ error: "sandbox_revoked" })

    clock.at += 24 * hour
    const expired = await syncOne(api, b.sandboxId, b.visit.capability, b.visit.visitId)
    expect(expired.status).toBe(410)
    expect(await expired.json()).toEqual({ error: "sandbox_expired" })

    expect(store.sales.size).toBe(0)
    expect([...store.sandboxes.values()].filter((row) => row.revokedAt !== null)).toHaveLength(1)
  })

  it("keeps a sandbox writable until the last millisecond of its 24 hours", async () => {
    const { api, clock, attach } = setup()
    const { visit, sandboxId } = await attach()
    clock.at += 24 * hour - 1
    expect((await syncOne(api, sandboxId, visit.capability, visit.visitId)).status).toBe(200)
  })

  it("resetting an expired sandbox returns 410 and changes nothing; the last live millisecond still revokes", async () => {
    const { api, clock, store, attach } = setup()
    const live = await attach()
    const expired = await attach()
    const other = await attach()
    const sale = specSale()
    expect((await syncOne(api, expired.sandboxId, expired.visit.capability, expired.visit.visitId, sale)).status).toBe(
      200
    )
    const expiredRow = { ...store.sandboxes.get(expired.sandboxId)! }
    const storedSale = [...store.sales.values()][0]

    // One millisecond before expiry the reset still revokes.
    clock.at += 24 * hour - 1
    expect((await api.revoke(live.sandboxId, live.visit.capability)).status).toBe(204)
    expect(store.sandboxes.get(live.sandboxId)?.revokedAt).toBe(clock.at)

    // At exactly 24 hours the sandbox is expired: a foreign credential is
    // still 401, the owner's reset is 410, and no row changes.
    clock.at += 1
    const foreign = await api.revoke(expired.sandboxId, other.visit.capability)
    expect(foreign.status).toBe(401)
    expect(await foreign.json()).toEqual({ error: "unauthorized" })
    const refused = await api.revoke(expired.sandboxId, expired.visit.capability)
    expect(refused.status).toBe(410)
    expect(await refused.json()).toEqual({ error: "sandbox_expired" })
    expect(store.sandboxes.get(expired.sandboxId)).toEqual(expiredRow)
    expect([...store.sales.values()]).toEqual([storedSale])

    // Repeating the reset after expiry also changes nothing.
    clock.at += hour
    expect((await api.revoke(expired.sandboxId, expired.visit.capability)).status).toBe(410)
    expect(store.sandboxes.get(expired.sandboxId)).toEqual(expiredRow)

    // Repeating an earlier valid reset stays 204 and keeps its first time.
    expect((await api.revoke(live.sandboxId, live.visit.capability)).status).toBe(204)
    expect(store.sandboxes.get(live.sandboxId)?.revokedAt).toBe(expiredRow.expiresAt - 1)
  })

  it("replaying the bootstrap of an expired sandbox returns 410 sandbox_expired and changes nothing", async () => {
    const { api, clock, store, attach } = setup()
    const { visit, sandboxId } = await attach()
    const row = { ...store.sandboxes.get(sandboxId)! }
    clock.at += 24 * hour
    const replay = await api.bootstrap(visit)
    expect(replay.status).toBe(410)
    expect(await replay.json()).toEqual({ error: "sandbox_expired" })
    expect(store.sandboxes.get(sandboxId)).toEqual(row)
  })

  it("does not accept a guest capability on admin routes", async () => {
    const { send, attach } = setup()
    const { visit } = await attach()
    const response = await send(
      new Request("http://api.test/v1/admin/sandboxes", {
        headers: { authorization: `Bearer ${visit.capability}` }
      })
    )
    expect(response.status).toBe(404)
  })
})

describe("cash-sale sync", () => {
  it("accepts a sale once; an exact replay returns the stored acknowledgement", async () => {
    const { api, clock, store, attach } = setup()
    const { visit, sandboxId } = await attach()
    const sale = specSale()

    const first = await syncOne(api, sandboxId, visit.capability, visit.visitId, sale)
    expect(first.status).toBe(200)
    const accepted = (await first.json()) as {
      sandboxId: string
      visitId: string
      results: Array<Record<string, unknown>>
    }
    expect(accepted).toEqual({
      sandboxId,
      visitId: visit.visitId,
      results: [
        {
          saleId: sale.saleId,
          status: "accepted",
          replayed: false,
          receiptNumber: "CS-0001",
          totalIdr: 48000,
          acceptedAt: new Date(clock.at).toISOString()
        }
      ]
    })

    clock.at += 60_000
    const replay = await syncOne(api, sandboxId, visit.capability, visit.visitId, sale)
    expect(((await replay.json()) as typeof accepted).results).toEqual([{ ...accepted.results[0], replayed: true }])
    expect(store.sales.size).toBe(1)
  })

  it("rejects different content under a stored sale ID and keeps the original", async () => {
    const { api, store, attach } = setup()
    const { visit, sandboxId } = await attach()
    const sale = specSale()
    await syncOne(api, sandboxId, visit.capability, visit.visitId, sale)
    const original = [...store.sales.values()][0]

    const changed = specSale({ saleId: sale.saleId, cashTenderedIdr: 100000, changeIdr: 52000 })
    const response = await syncOne(api, sandboxId, visit.capability, visit.visitId, changed)
    expect(((await response.json()) as { results: unknown }).results).toEqual([
      { saleId: sale.saleId, status: "conflict" }
    ])
    expect([...store.sales.values()]).toEqual([original])
  })

  it("re-checks fixture prices and integer totals per sale and stores only valid sales", async () => {
    const { api, store, attach } = setup()
    const { visit, sandboxId } = await attach()
    const good = specSale()
    const cheap = specSale({
      lines: [{ itemId: "es-kopi-susu", name: "Es Kopi Susu", quantity: 2, unitPriceIdr: 1000 }],
      totalIdr: 2000,
      cashTenderedIdr: 2000,
      changeIdr: 0
    })
    const wrongTotal = specSale({ totalIdr: 47000, changeIdr: 3000 })
    const short = specSale({ cashTenderedIdr: 40000, changeIdr: 0 })
    const wrongChange = specSale({ changeIdr: 1000 })
    const unknown = specSale({
      lines: [{ itemId: "nasi-goreng", name: "Nasi Goreng", quantity: 1, unitPriceIdr: 20000 }],
      totalIdr: 20000,
      cashTenderedIdr: 20000,
      changeIdr: 0
    })
    const renamed = specSale({
      lines: [{ itemId: "es-kopi-susu", name: "Kopi Gratis", quantity: 1, unitPriceIdr: 18000 }],
      totalIdr: 18000,
      cashTenderedIdr: 18000,
      changeIdr: 0
    })

    const response = await api.sync(sandboxId, visit.capability, {
      visitId: visit.visitId,
      sales: [good, cheap, wrongTotal, short, wrongChange, unknown, renamed]
    })
    const { results } = (await response.json()) as { results: Array<{ status: string; reason?: string }> }
    expect(results.map((r) => r.reason ?? r.status)).toEqual([
      "accepted",
      "price_mismatch",
      "total_mismatch",
      "insufficient_cash",
      "change_mismatch",
      "unknown_item",
      "price_mismatch"
    ])
    expect([...store.sales.values()].map((s) => s.saleId)).toEqual([good.saleId])
  })

  it("bounds the batch: 10 sales, 20 lines, 32 KiB, unique sale IDs", async () => {
    const { api, attach } = setup()
    const { visit, sandboxId } = await attach()
    const sync = (body: unknown) => api.sync(sandboxId, visit.capability, body)
    const line = { itemId: "kopi-tubruk", name: "Kopi Tubruk", quantity: 1, unitPriceIdr: 10000 }
    const twentyLines = specSale({
      lines: Array(20).fill(line),
      totalIdr: 200000,
      cashTenderedIdr: 200000,
      changeIdr: 0
    })
    const sale = specSale()

    expect((await sync({ visitId: visit.visitId, sales: Array.from({ length: 10 }, () => specSale()) })).status).toBe(
      200
    )
    expect((await sync({ visitId: visit.visitId, sales: Array.from({ length: 11 }, () => specSale()) })).status).toBe(
      400
    )
    expect((await sync({ visitId: visit.visitId, sales: [twentyLines] })).status).toBe(200)
    expect(
      (
        await sync({
          visitId: visit.visitId,
          sales: [{ ...twentyLines, saleId: specSale().saleId, lines: [...twentyLines.lines, line] }]
        })
      ).status
    ).toBe(400)
    const duplicate = await sync({ visitId: visit.visitId, sales: [sale, sale] })
    expect(await duplicate.json()).toMatchObject({ error: "duplicate_sale_id" })

    // Over the cap and not JSON: rejected for size, so it was never parsed.
    const oversized = await sync("x".repeat(32 * 1024 + 1))
    expect(oversized.status).toBe(413)
    expect((await sync("{not json")).status).toBe(400)
  })

  it("rejects an upload for another visit of the same sandbox", async () => {
    const { api, store, attach } = setup()
    const { visit, sandboxId } = await attach()
    const response = await syncOne(api, sandboxId, visit.capability, newVisit(0).visitId)
    expect(response.status).toBe(409)
    expect(await response.json()).toEqual({ error: "visit_mismatch" })
    expect(store.sales.size).toBe(0)
  })

  it("maps an unavailable store to 503 and throttling to 429", async () => {
    const { api, store, attach } = setup()
    const { visit, sandboxId } = await attach()
    store.control.failNext = true
    const unavailable = await syncOne(api, sandboxId, visit.capability, visit.visitId)
    expect(unavailable.status).toBe(503)
    expect(store.sales.size).toBe(0)

    const throttled = testHost(
      Layer.merge(
        store.layer,
        Layer.succeed(Throttle, Throttle.of({ check: () => Effect.fail(new Throttled({ retryAfterSeconds: 30 })) }))
      )
    )
    const response = await syncOne(throttled.api, sandboxId, visit.capability, visit.visitId)
    expect(response.status).toBe(429)
    expect(response.headers.get("retry-after")).toBe("30")
  })
})

describe("catalog fixture parity", () => {
  it("serves fixtures/catalog.v1.json with the spec prices", () => {
    expect(catalog.version).toBe(fixture.version)
    expect(catalog.items.size).toBe(fixture.items.length)
    expect(catalog.items.get("es-kopi-susu")).toEqual({ name: "Es Kopi Susu", priceIdr: 18000 })
    expect(catalog.items.get("roti-bakar-cokelat")).toEqual({ name: "Roti Bakar Cokelat", priceIdr: 12000 })
  })

  it("accepts every fixture item at its fixture price", async () => {
    const { api, attach } = setup()
    const { visit, sandboxId } = await attach()
    const sales = fixture.items.map((item) =>
      specSale({
        lines: [{ itemId: item.id, name: item.name, quantity: 1, unitPriceIdr: item.priceIdr }],
        totalIdr: item.priceIdr,
        cashTenderedIdr: item.priceIdr,
        changeIdr: 0
      })
    )
    for (let i = 0; i < sales.length; i += 10) {
      const response = await api.sync(sandboxId, visit.capability, {
        visitId: visit.visitId,
        sales: sales.slice(i, i + 10)
      })
      const { results } = (await response.json()) as { results: Array<{ status: string }> }
      expect(results.every((r) => r.status === "accepted")).toBe(true)
    }
  })

  it("refuses a fixture with a non-positive price or duplicate item IDs", () => {
    const item = { id: "kopi", name: "Kopi", priceIdr: 10000 }
    expect(() => loadCatalog({ version: 1, currency: "IDR", items: [{ ...item, priceIdr: 0 }] })).toThrow()
    expect(() => loadCatalog({ version: 1, currency: "IDR", items: [item, item] })).toThrow(/duplicate/)
  })
})

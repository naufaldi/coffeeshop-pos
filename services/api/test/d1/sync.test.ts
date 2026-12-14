import { Effect, Layer } from "effect"
import { env, exports } from "cloudflare:workers"
import { describe, expect, it } from "vitest"
import { d1Store } from "../../src/adapters/d1.ts"
import { Store, Throttle } from "../../src/core/ports.ts"
import { client, newVisit, specSale, testHost } from "../support.ts"

/** The real Worker entry on local D1. */
const worker = client((request) => exports.default.fetch(request))

const attach = async () => {
  const visit = newVisit(Date.now())
  const response = await worker.bootstrap(visit)
  expect(response.status).toBe(201)
  const { sandboxId } = (await response.json()) as { sandboxId: string }
  return { visit, sandboxId }
}

const saleRows = (sandboxId: string) =>
  env.DB.prepare("SELECT sale_id, total_idr, cash_tendered_idr, change_idr, accepted_at FROM sale WHERE sandbox_id = ?")
    .bind(sandboxId).all<{ sale_id: string; total_idr: number; cash_tendered_idr: number; change_idr: number; accepted_at: number }>()
    .then((r) => r.results)

type SyncBody = { results: Array<{ status: string; replayed?: boolean; acceptedAt?: string }> }

describe("local D1", () => {
  it("bootstrap retries keep one sandbox row holding only the capability digest", async () => {
    const visit = newVisit(Date.now())
    const first = await (await worker.bootstrap(visit)).json()
    const retry = await worker.bootstrap(visit)
    expect(retry.status).toBe(200)
    expect(await retry.json()).toEqual(first)

    const rows = await env.DB.prepare("SELECT * FROM sandbox WHERE bootstrap_id = ?").bind(visit.bootstrapId).all()
    expect(rows.results).toHaveLength(1)
    expect(JSON.stringify(rows.results)).not.toContain(visit.capability)
  })

  it("server commits, the response is lost, the retry yields one row with the same total", async () => {
    const { visit, sandboxId } = await attach()
    const sale = specSale()
    const body = { visitId: visit.visitId, sales: [sale] }

    // The tablet never reads this reply.
    await worker.sync(sandboxId, visit.capability, body)
    const committed = await saleRows(sandboxId)
    expect(committed).toHaveLength(1)

    const retry = await worker.sync(sandboxId, visit.capability, body)
    expect(retry.status).toBe(200)
    const { results } = (await retry.json()) as SyncBody
    expect(results).toMatchObject([{ status: "accepted", replayed: true, totalIdr: 48000, receiptNumber: "CS-0001" }])
    expect(results[0]!.acceptedAt).toBe(new Date(committed[0]!.accepted_at).toISOString())
    expect(await saleRows(sandboxId)).toEqual(committed)
    expect(committed[0]).toMatchObject({ sale_id: sale.saleId, total_idr: 48000, cash_tendered_idr: 50000, change_idr: 2000 })
  })

  it("concurrent identical uploads store one row and report one first acceptance", async () => {
    const { visit, sandboxId } = await attach()
    const body = { visitId: visit.visitId, sales: [specSale(), specSale({ receiptNumber: "CS-0002" })] }
    const replies = await Promise.all(Array.from({ length: 4 }, () => worker.sync(sandboxId, visit.capability, body)))
    const bodies = (await Promise.all(replies.map((r) => r.json()))) as Array<SyncBody>

    expect(await saleRows(sandboxId)).toHaveLength(2)
    expect(bodies.flatMap((b) => b.results).every((r) => r.status === "accepted")).toBe(true)
    expect(bodies.filter((b) => b.results.some((r) => r.replayed === false))).toHaveLength(1)
  })

  it("a conflicting payload leaves the stored sale unchanged", async () => {
    const { visit, sandboxId } = await attach()
    const sale = specSale()
    await worker.sync(sandboxId, visit.capability, { visitId: visit.visitId, sales: [sale] })
    const before = await saleRows(sandboxId)

    const conflict = await worker.sync(sandboxId, visit.capability, {
      visitId: visit.visitId,
      sales: [{ ...sale, receiptNumber: "CS-0099" }]
    })
    expect(((await conflict.json()) as SyncBody).results).toEqual([{ saleId: sale.saleId, status: "conflict" }])
    expect(await saleRows(sandboxId)).toEqual(before)
  })

  it("another visit's credential is denied and writes nothing", async () => {
    const a = await attach()
    const b = await attach()
    const response = await worker.sync(a.sandboxId, b.visit.capability, { visitId: a.visit.visitId, sales: [specSale()] })
    expect(response.status).toBe(401)
    expect((await worker.revoke(a.sandboxId, b.visit.capability)).status).toBe(401)
    expect(await saleRows(a.sandboxId)).toEqual([])
    const row = await env.DB.prepare("SELECT revoked_at FROM sandbox WHERE sandbox_id = ?").bind(a.sandboxId).first()
    expect(row).toEqual({ revoked_at: null })
  })

  it("after reset, a late upload of the old visit is refused and stores nothing", async () => {
    const { visit, sandboxId } = await attach()
    expect((await worker.revoke(sandboxId, visit.capability)).status).toBe(204)
    const late = await worker.sync(sandboxId, visit.capability, { visitId: visit.visitId, sales: [specSale()] })
    expect(late.status).toBe(410)
    expect(await late.json()).toEqual({ error: "sandbox_revoked" })
    expect(await saleRows(sandboxId)).toEqual([])
  })

  it("a reset racing an upload never leaves an acknowledged sale missing or an unacknowledged one stored", async () => {
    for (let round = 0; round < 5; round++) {
      const { visit, sandboxId } = await attach()
      const sale = specSale()
      const [upload] = await Promise.all([
        worker.sync(sandboxId, visit.capability, { visitId: visit.visitId, sales: [sale] }),
        worker.revoke(sandboxId, visit.capability)
      ])
      const rows = await saleRows(sandboxId)
      if (upload.status === 200) expect(rows.map((r) => r.sale_id)).toEqual([sale.saleId])
      else {
        expect(upload.status).toBe(410)
        expect(rows).toEqual([])
      }
    }
  })

  it("the write itself refuses a sandbox that is revoked, expired, foreign or for another visit", async () => {
    const live = await attach()
    const revoked = await attach()
    await worker.revoke(revoked.sandboxId, revoked.visit.capability)
    const record = (id: string) =>
      env.DB.prepare("SELECT capability_digest, visit_id, expires_at FROM sandbox WHERE sandbox_id = ?").bind(id)
        .first<{ capability_digest: string; visit_id: string; expires_at: number }>()
    const liveRow = (await record(live.sandboxId))!
    const revokedRow = (await record(revoked.sandboxId))!

    const sale = {
      saleId: specSale().saleId,
      payloadDigest: "d",
      receiptNumber: "CS-0001",
      createdAt: "2026-12-14T03:04:05Z",
      linesJson: "[]",
      totalIdr: 48000,
      cashTenderedIdr: 50000,
      changeIdr: 2000
    }
    const write = (sandboxId: string, capabilityDigest: string, visitId: string, now: number) =>
      Effect.runPromise(
        Effect.gen(function*() {
          const store = yield* Store
          return yield* store.writeSales({ sandboxId, capabilityDigest, visitId, now, ackId: "ack", sales: [sale] })
        }).pipe(Effect.provide(d1Store(env.DB)))
      )

    const attempts = [
      await write(revoked.sandboxId, revokedRow.capability_digest, revokedRow.visit_id, Date.now()),
      await write(live.sandboxId, liveRow.capability_digest, liveRow.visit_id, liveRow.expires_at),
      await write(live.sandboxId, revokedRow.capability_digest, liveRow.visit_id, Date.now()),
      await write(live.sandboxId, liveRow.capability_digest, revokedRow.visit_id, Date.now())
    ]
    expect(attempts.map((a) => a.stored)).toEqual([[], [], [], []])
    expect(await saleRows(live.sandboxId)).toEqual([])

    const ok = await write(live.sandboxId, liveRow.capability_digest, liveRow.visit_id, liveRow.expires_at - 1)
    expect(ok.stored).toHaveLength(1)
  })

  it("expires the sandbox 24 hours after provisioning on D1", async () => {
    const host = testHost(Layer.merge(d1Store(env.DB), Throttle.unlimited), Date.now())
    const visit = newVisit(host.clock.at)
    const { sandboxId } = (await (await host.api.bootstrap(visit)).json()) as { sandboxId: string }
    host.clock.at += 24 * 60 * 60_000
    const response = await host.api.sync(sandboxId, visit.capability, { visitId: visit.visitId, sales: [specSale()] })
    expect(response.status).toBe(410)
    expect(await response.json()).toEqual({ error: "sandbox_expired" })
    expect(await saleRows(sandboxId)).toEqual([])
  })
})

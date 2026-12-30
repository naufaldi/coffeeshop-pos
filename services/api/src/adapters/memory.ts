import { Effect, Layer } from "effect"
import { limits } from "../core/contract.ts"
import { type SandboxRecord, Store, type StoredSale, Unavailable } from "../core/ports.ts"

/**
 * In-memory `Store` for core tests. `failNext` makes the next call fail as
 * unavailable, before it touches state.
 */
export const memoryStore = () => {
  const sandboxes = new Map<string, SandboxRecord>()
  const sales = new Map<string, StoredSale>()
  const admissionDay = new Map<string, number>()
  const control = { failNext: false }

  const step = <A>(run: () => A) =>
    Effect.suspend(() => {
      if (control.failNext) {
        control.failNext = false
        return Effect.fail(new Unavailable({ cause: new Error("injected store failure") }))
      }
      return Effect.succeed(run())
    })

  const byBootstrap = (bootstrapId: string) => [...sandboxes.values()].find((row) => row.bootstrapId === bootstrapId)

  const layer = Layer.succeed(
    Store,
    Store.of({
      findSandboxByBootstrap: (bootstrapId) => step(() => byBootstrap(bootstrapId)),
      getSandbox: (sandboxId) => step(() => sandboxes.get(sandboxId)),
      insertSandbox: (record) =>
        step(() => {
          const existing = byBootstrap(record.bootstrapId)
          if (existing !== undefined) return existing
          const day = new Date(record.createdAt).toISOString().slice(0, 10)
          const admitted = admissionDay.get(day) ?? 0
          if (admitted >= limits.sandboxesPerUtcDay) return undefined
          admissionDay.set(day, admitted + 1)
          sandboxes.set(record.sandboxId, record)
          return record
        }),
      purgeSandboxes: (input) =>
        step(() => {
          const eligible = [...sandboxes.values()]
            .filter(
              (row) =>
                row.expiresAt <= input.now || (row.revokedAt !== null && row.createdAt < input.revokedCreatedBefore)
            )
            .sort(
              (a, b) => a.expiresAt - b.expiresAt || a.createdAt - b.createdAt || a.sandboxId.localeCompare(b.sandboxId)
            )
            .slice(0, input.limit)
          for (const row of eligible) {
            sandboxes.delete(row.sandboxId)
            for (const key of [...sales.keys()]) {
              if (key.startsWith(`${row.sandboxId}/`)) sales.delete(key)
            }
          }
          return eligible.length
        }),
      revokeSandbox: (sandboxId, capabilityDigest, now) =>
        step(() => {
          const row = sandboxes.get(sandboxId)
          if (
            row !== undefined &&
            row.capabilityDigest === capabilityDigest &&
            row.revokedAt === null &&
            now < row.expiresAt
          ) {
            sandboxes.set(sandboxId, { ...row, revokedAt: now })
          }
        }),
      writeSales: (input) =>
        step(() => {
          const sandbox = sandboxes.get(input.sandboxId)
          const owned =
            sandbox !== undefined &&
            sandbox.capabilityDigest === input.capabilityDigest &&
            sandbox.visitId === input.visitId &&
            sandbox.revokedAt === null &&
            input.now < sandbox.expiresAt
          const key = (saleId: string) => `${input.sandboxId}/${saleId}`
          if (owned) {
            let storedCount = [...sales.keys()].filter((k) => k.startsWith(`${input.sandboxId}/`)).length
            for (const sale of input.sales) {
              if (sales.has(key(sale.saleId))) continue
              if (storedCount >= limits.salesPerSandboxLifetime) continue
              storedCount++
              sales.set(key(sale.saleId), {
                saleId: sale.saleId,
                payloadDigest: sale.payloadDigest,
                receiptNumber: sale.receiptNumber,
                totalIdr: sale.totalIdr,
                ackId: input.ackId,
                acceptedAt: input.now
              })
            }
          }
          const stored = input.sales.flatMap((sale) => sales.get(key(sale.saleId)) ?? [])
          return { sandbox, stored }
        })
    })
  )

  return { layer, sandboxes, sales, control }
}

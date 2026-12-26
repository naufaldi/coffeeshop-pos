import { Effect, Layer } from "effect"
import type { CashSale } from "../src/core/contract.ts"
import { handle } from "../src/core/http.ts"
import type { Store, Throttle } from "../src/core/ports.ts"
import { WallClock } from "../src/core/ports.ts"

export const base = "http://api.test/v1"

/** A UUIDv7 whose embedded time is `millis`. */
export const uuidV7 = (millis: number) => {
  const time = millis.toString(16).padStart(12, "0")
  const random = Array.from(crypto.getRandomValues(new Uint8Array(9)), (b) => b.toString(16).padStart(2, "0")).join("")
  return `${time.slice(0, 8)}-${time.slice(8)}-7${random.slice(0, 3)}-8${random.slice(3, 6)}-${random.slice(6, 18)}`
}

const base64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "")

export const newCapability = () => base64url(crypto.getRandomValues(new Uint8Array(32)))
export const newId = () => base64url(crypto.getRandomValues(new Uint8Array(16)))

/** The spec's sale: 2× Es Kopi Susu and 1× Roti Bakar Cokelat, Rp48.000, paid Rp50.000. */
export const specSale = (overrides: Partial<CashSale> = {}): CashSale => ({
  saleId: newId(),
  receiptNumber: "CS-0001",
  createdAt: "2026-12-14T03:04:05.123456Z",
  lines: [
    { itemId: "es-kopi-susu", name: "Es Kopi Susu", quantity: 2, unitPriceIdr: 18000 },
    { itemId: "roti-bakar-cokelat", name: "Roti Bakar Cokelat", quantity: 1, unitPriceIdr: 12000 }
  ],
  totalIdr: 48000,
  cashTenderedIdr: 50000,
  changeIdr: 2000,
  ...overrides
})

export interface Visit {
  readonly capability: string
  readonly visitId: string
  readonly bootstrapId: string
}

export const newVisit = (now: number): Visit => ({
  capability: newCapability(),
  visitId: newId(),
  bootstrapId: uuidV7(now)
})

type Send = (request: Request) => Promise<Response>

/** Thin client for the three guest routes, over any host. */
export const client = (send: Send) => ({
  bootstrap: (visit: Visit, overrides: Record<string, unknown> = {}) =>
    send(
      new Request(`${base}/sandboxes`, {
        method: "POST",
        headers: { authorization: `Bearer ${visit.capability}`, "content-type": "application/json" },
        body: JSON.stringify({
          bootstrapId: visit.bootstrapId,
          visitId: visit.visitId,
          fixtureVersion: 1,
          ...overrides
        })
      })
    ),
  revoke: (sandboxId: string, capability: string) =>
    send(
      new Request(`${base}/sandboxes/${sandboxId}`, {
        method: "DELETE",
        headers: { authorization: `Bearer ${capability}` }
      })
    ),
  sync: (sandboxId: string, capability: string, body: unknown) =>
    send(
      new Request(`${base}/sandboxes/${sandboxId}/cash-sales:sync`, {
        method: "POST",
        headers: { authorization: `Bearer ${capability}`, "content-type": "application/json" },
        body: typeof body === "string" ? body : JSON.stringify(body)
      })
    )
})

/** Runs the portable handler with the given store and throttle and a manual clock. */
export const testHost = (layers: Layer.Layer<Store | Throttle>, start = Date.parse("2026-12-14T03:00:00Z")) => {
  const { clock, layer } = WallClock.manual(start)
  const send: Send = (request) => Effect.runPromise(handle(request).pipe(Effect.provide(Layer.merge(layers, layer))))
  return { clock, send, api: client(send) }
}

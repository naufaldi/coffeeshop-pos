import { Context, Effect, Layer, Schema } from "effect"

/** Persistence or another runtime dependency failed; the client may retry. */
export class Unavailable extends Schema.TaggedError<Unavailable>()("Unavailable", {
  cause: Schema.Defect()
}) {}

/** The caller exceeded a request budget; the client backs off and retries. */
export class Throttled extends Schema.TaggedError<Throttled>()("Throttled", {
  retryAfterSeconds: Schema.Int
}) {}

/** Wall-clock time in Unix milliseconds. Tests replace it to move time. */
export class WallClock extends Context.Service<
  WallClock,
  {
    readonly now: Effect.Effect<number>
  }
>()("coffeeshop-api/core/ports/WallClock") {
  static readonly system = Layer.succeed(WallClock, WallClock.of({ now: Effect.sync(() => Date.now()) }))

  /** A clock the caller moves by assigning `at`. */
  static readonly manual = (start: number) => {
    const clock = { at: start }
    return { clock, layer: Layer.succeed(WallClock, WallClock.of({ now: Effect.sync(() => clock.at) })) }
  }
}

/**
 * Request budget. The bootstrap ingress check runs before any SQL, keyed by
 * client; the sync check runs per sandbox after authentication.
 */
export class Throttle extends Context.Service<
  Throttle,
  {
    readonly check: (key: string) => Effect.Effect<void, Throttled>
  }
>()("coffeeshop-api/core/ports/Throttle") {
  static readonly unlimited = Layer.succeed(Throttle, Throttle.of({ check: () => Effect.void }))
}

export interface SandboxRecord {
  readonly sandboxId: string
  readonly bootstrapId: string
  readonly visitId: string
  readonly capabilityDigest: string
  readonly fixtureVersion: number
  readonly createdAt: number
  readonly expiresAt: number
  readonly revokedAt: number | null
}

/** A validated sale ready to persist. `linesJson` is the frozen line snapshot. */
export type NewSale = {
  readonly saleId: string
  readonly payloadDigest: string
  readonly receiptNumber: string
  readonly createdAt: string
  readonly linesJson: string
  readonly totalIdr: number
} & (
  | { readonly cashTenderedIdr: number; readonly changeIdr: number }
  | { readonly cashTenderedIdr: null; readonly changeIdr: null }
)

/** The acknowledgement stored with the first accepted copy of a sale. */
export interface StoredSale {
  readonly saleId: string
  readonly payloadDigest: string
  readonly receiptNumber: string
  readonly totalIdr: number
  readonly ackId: string
  readonly acceptedAt: number
}

export interface WriteSales {
  readonly sandboxId: string
  readonly capabilityDigest: string
  readonly visitId: string
  readonly now: number
  readonly ackId: string
  readonly sales: ReadonlyArray<NewSale>
}

/**
 * Sandbox and sale persistence. Each method is one atomic step, so the
 * in-memory and D1 adapters must give the same answers under races.
 */
export class Store extends Context.Service<
  Store,
  {
    readonly findSandboxByBootstrap: (bootstrapId: string) => Effect.Effect<SandboxRecord | undefined, Unavailable>
    readonly getSandbox: (sandboxId: string) => Effect.Effect<SandboxRecord | undefined, Unavailable>
    /**
     * Inserts unless the bootstrap ID exists; returns the row now stored for
     * it. Returns `undefined` when the UTC-day admission cap refuses a new
     * sandbox (an existing bootstrap ID still returns its row, cost free).
     */
    readonly insertSandbox: (record: SandboxRecord) => Effect.Effect<SandboxRecord | undefined, Unavailable>
    /**
     * Deletes up to `limit` sandboxes that are expired at `now` or revoked and
     * created strictly before `revokedCreatedBefore`, with their sales. The
     * strict cutoff matters: at the exact retention instant a maximum-skew
     * bootstrap ID is still admissible. Returns how many sandboxes were
     * deleted. Live sandboxes never match.
     */
    readonly purgeSandboxes: (input: {
      readonly now: number
      readonly revokedCreatedBefore: number
      readonly limit: number
    }) => Effect.Effect<number, Unavailable>
    /** Sets `revokedAt` once when the digest matches and the sandbox is still live at `now`. */
    readonly revokeSandbox: (
      sandboxId: string,
      capabilityDigest: string,
      now: number
    ) => Effect.Effect<void, Unavailable>
    /**
     * In one transaction: inserts each sale that is not stored yet, but only
     * while the sandbox is owned by this capability and visit and is live at
     * `now` and below the lifetime new-sale cap; then reads back the sandbox
     * and the stored copy of every sale ID. A new sale the cap refuses is
     * simply absent from the read-back; stored replays and conflicts are not.
     */
    readonly writeSales: (input: WriteSales) => Effect.Effect<
      {
        readonly sandbox: SandboxRecord | undefined
        readonly stored: ReadonlyArray<StoredSale>
      },
      Unavailable
    >
  }
>()("coffeeshop-api/core/ports/Store") {}

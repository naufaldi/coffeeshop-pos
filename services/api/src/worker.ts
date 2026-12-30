import { Effect, Layer } from "effect"
import { d1Store } from "./adapters/d1.ts"
import { limits } from "./core/contract.ts"
import { handle } from "./core/http.ts"
import { cleanupSandboxes } from "./core/sandboxes.ts"
import { Throttle, Throttled, WallClock } from "./core/ports.ts"

interface Env {
  readonly DB: D1Database
  readonly BOOTSTRAP_RATE_LIMITER: RateLimit
  readonly VISIT_RATE_LIMITER: RateLimit
}

/** Binding period in seconds: a refusal asks the client to wait one period. */
const rateLimitRetryAfterSeconds = 60

/**
 * `Throttle` on the Workers rate-limit bindings: coarse bootstrap ingress by
 * client key, then per sandbox after authentication. A limiter that errors
 * fails closed as a throttle; the cause is never logged or returned.
 */
const bindingThrottle = (env: Env) =>
  Layer.succeed(
    Throttle,
    Throttle.of({
      check: (key) => {
        const limiter = key.startsWith("sandbox:") ? env.VISIT_RATE_LIMITER : env.BOOTSTRAP_RATE_LIMITER
        return Effect.tryPromise({
          try: () => limiter.limit({ key }),
          catch: () => new Throttled({ retryAfterSeconds: rateLimitRetryAfterSeconds })
        }).pipe(
          Effect.flatMap((outcome) =>
            outcome.success
              ? Effect.void
              : Effect.fail(new Throttled({ retryAfterSeconds: rateLimitRetryAfterSeconds }))
          )
        )
      }
    })
  )

/** Cloudflare host: wires bindings into the portable handler and nothing else. */
export default {
  fetch: (request, env) =>
    Effect.runPromise(
      handle(request).pipe(Effect.provide(Layer.mergeAll(d1Store(env.DB), bindingThrottle(env), WallClock.system)))
    ),

  scheduled: (controller, env, ctx) => {
    // Counts only in the log: categories and aggregates, never IDs or causes.
    const run = cleanupSandboxes({
      now: controller.scheduledTime,
      batchSize: limits.purgeBatchSize,
      maxBatches: limits.purgeMaxBatches
    }).pipe(
      Effect.provide(d1Store(env.DB)),
      Effect.tap((deleted) => Effect.logInfo(`scheduled cleanup deleted ${deleted} sandboxes`)),
      Effect.catchCause(() => Effect.logError("scheduled cleanup failed"))
    )
    ctx.waitUntil(Effect.runPromise(run))
  }
} satisfies ExportedHandler<Env>

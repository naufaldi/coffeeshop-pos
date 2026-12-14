import { Effect, Layer } from "effect"
import { d1Store } from "./adapters/d1.ts"
import { handle } from "./core/http.ts"
import { Throttle, WallClock } from "./core/ports.ts"

interface Env {
  readonly DB: D1Database
}

/** Cloudflare host: wires bindings into the portable handler and nothing else. */
export default {
  fetch: (request, env) =>
    Effect.runPromise(
      handle(request).pipe(Effect.provide(Layer.mergeAll(d1Store(env.DB), Throttle.unlimited, WallClock.system)))
    )
} satisfies ExportedHandler<Env>

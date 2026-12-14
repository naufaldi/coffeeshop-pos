import { applyD1Migrations } from "cloudflare:test"
import { env } from "cloudflare:workers"

declare global {
  namespace Cloudflare {
    interface Env {
      DB: D1Database
      TEST_MIGRATIONS: Array<{ name: string; queries: Array<string> }>
    }
    interface GlobalProps {
      mainModule: typeof import("../../src/worker.ts")
    }
  }
}

await applyD1Migrations(env.DB, env.TEST_MIGRATIONS)

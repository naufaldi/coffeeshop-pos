import { cloudflareTest, readD1Migrations } from "@cloudflare/vitest-plugin"
import { defineConfig } from "vitest/config"

export default defineConfig({
  test: {
    projects: [
      { test: { name: "core", environment: "node", include: ["test/core/**/*.test.ts"] } },
      {
        plugins: [
          cloudflareTest(async () => ({
            wrangler: { configPath: "./wrangler.jsonc" },
            miniflare: { bindings: { TEST_MIGRATIONS: await readD1Migrations("./migrations") } }
          }))
        ],
        test: { name: "d1", include: ["test/d1/**/*.test.ts"], setupFiles: ["test/d1/apply-migrations.ts"] }
      }
    ]
  }
})

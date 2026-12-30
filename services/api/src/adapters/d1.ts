import { Effect, Layer } from "effect"
import { limits } from "../core/contract.ts"
import { type SandboxRecord, Store, type StoredSale, Unavailable } from "../core/ports.ts"

interface SandboxRow {
  sandbox_id: string
  bootstrap_id: string
  visit_id: string
  capability_digest: string
  fixture_version: number
  created_at: number
  expires_at: number
  revoked_at: number | null
}

interface SaleRow {
  sale_id: string
  payload_digest: string
  receipt_number: string
  total_idr: number
  ack_id: string
  accepted_at: number
}

const toSandbox = (row: SandboxRow): SandboxRecord => ({
  sandboxId: row.sandbox_id,
  bootstrapId: row.bootstrap_id,
  visitId: row.visit_id,
  capabilityDigest: row.capability_digest,
  fixtureVersion: row.fixture_version,
  createdAt: row.created_at,
  expiresAt: row.expires_at,
  revokedAt: row.revoked_at
})

const toSale = (row: SaleRow): StoredSale => ({
  saleId: row.sale_id,
  payloadDigest: row.payload_digest,
  receiptNumber: row.receipt_number,
  totalIdr: row.total_idr,
  ackId: row.ack_id,
  acceptedAt: row.accepted_at
})

const run = <A>(query: () => Promise<A>) =>
  Effect.tryPromise({ try: query, catch: (cause) => new Unavailable({ cause }) })

const sandboxColumns =
  "sandbox_id, bootstrap_id, visit_id, capability_digest, fixture_version, created_at, expires_at, revoked_at"

/** `Store` on D1. Multi-statement steps use one `batch`, which D1 runs as a transaction. */
export const d1Store = (db: D1Database) =>
  Layer.succeed(
    Store,
    Store.of({
      findSandboxByBootstrap: (bootstrapId) =>
        run(() =>
          db
            .prepare(`SELECT ${sandboxColumns} FROM sandbox WHERE bootstrap_id = ?`)
            .bind(bootstrapId)
            .first<SandboxRow>()
        ).pipe(Effect.map((row) => (row === null ? undefined : toSandbox(row)))),

      getSandbox: (sandboxId) =>
        run(() =>
          db.prepare(`SELECT ${sandboxColumns} FROM sandbox WHERE sandbox_id = ?`).bind(sandboxId).first<SandboxRow>()
        ).pipe(Effect.map((row) => (row === null ? undefined : toSandbox(row)))),

      insertSandbox: (record) => {
        // One transaction: insert the sandbox only while the UTC-day counter is
        // below the cap, then increment the counter only if this sandbox ID
        // was actually inserted (a replay or a lost race increments nothing).
        // The read-back is empty exactly when the cap refused admission.
        const day = new Date(record.createdAt).toISOString().slice(0, 10)
        return run(() =>
          db.batch<SandboxRow>([
            db
              .prepare(
                `INSERT INTO sandbox (${sandboxColumns})
             SELECT ?, ?, ?, ?, ?, ?, ?, ?
             WHERE COALESCE((SELECT count FROM admission_day WHERE day = ?), 0) < ?
             ON CONFLICT (bootstrap_id) DO NOTHING`
              )
              .bind(
                record.sandboxId,
                record.bootstrapId,
                record.visitId,
                record.capabilityDigest,
                record.fixtureVersion,
                record.createdAt,
                record.expiresAt,
                record.revokedAt,
                day,
                limits.sandboxesPerUtcDay
              ),
            db
              .prepare(
                `INSERT INTO admission_day (day, count)
             SELECT ?, 1 WHERE EXISTS (SELECT 1 FROM sandbox WHERE sandbox_id = ?)
             ON CONFLICT (day) DO UPDATE SET count = count + 1
             WHERE EXISTS (SELECT 1 FROM sandbox WHERE sandbox_id = ?)`
              )
              .bind(day, record.sandboxId, record.sandboxId),
            db.prepare(`SELECT ${sandboxColumns} FROM sandbox WHERE bootstrap_id = ?`).bind(record.bootstrapId)
          ])
        ).pipe(
          Effect.map(([, , select]) => {
            const row = select!.results[0]
            return row === undefined ? undefined : toSandbox(row)
          })
        )
      },

      purgeSandboxes: (input) => {
        // One bounded batch: two separate indexed candidate searches (expiry
        // index, then revoked-created index), unioned and capped, so each
        // branch seeks its range instead of scanning on an OR. Sales go first
        // so the sandbox delete never depends on FK cascade enforcement.
        const select = `SELECT sandbox_id FROM (
          SELECT sandbox_id, expires_at, created_at FROM (
            SELECT sandbox_id, expires_at, created_at FROM sandbox
            WHERE expires_at <= ?1
            ORDER BY expires_at ASC, created_at ASC, sandbox_id ASC LIMIT ?3
          )
          UNION
          SELECT sandbox_id, expires_at, created_at FROM (
            SELECT sandbox_id, expires_at, created_at FROM sandbox
            WHERE revoked_at IS NOT NULL AND created_at < ?2
            ORDER BY revoked_at ASC, created_at ASC, sandbox_id ASC LIMIT ?3
          )
        ) ORDER BY expires_at ASC, created_at ASC, sandbox_id ASC LIMIT ?3`
        const bind = (stmt: D1PreparedStatement) => stmt.bind(input.now, input.revokedCreatedBefore, input.limit)
        return run(() =>
          db.batch<{ n: number }>([
            bind(db.prepare(`SELECT COUNT(*) AS n FROM (${select})`)),
            bind(db.prepare(`DELETE FROM sale WHERE sandbox_id IN (${select})`)),
            bind(db.prepare(`DELETE FROM sandbox WHERE sandbox_id IN (${select})`))
          ])
        ).pipe(Effect.map(([count]) => count!.results[0]!.n))
      },

      revokeSandbox: (sandboxId, capabilityDigest, now) =>
        run(() =>
          db
            .prepare(
              `UPDATE sandbox SET revoked_at = ?
           WHERE sandbox_id = ? AND capability_digest = ? AND revoked_at IS NULL AND expires_at > ?`
            )
            .bind(now, sandboxId, capabilityDigest, now)
            .run()
        ).pipe(Effect.asVoid),

      writeSales: (input) => {
        // Each insert carries the ownership, liveness and lifetime-cap checks
        // itself, so a reset, expiry or a concurrent batch that filled the cap
        // between authentication and this batch stores nothing it should not.
        // A stored sale (exact replay or conflict) passes the cap check and
        // costs nothing; a new sale is stored only below the cap, in the
        // order statements run inside this batch's transaction.
        const insert = db.prepare(
          `INSERT INTO sale (sandbox_id, sale_id, payload_digest, receipt_number, created_at, lines_json,
                           total_idr, cash_tendered_idr, change_idr, ack_id, accepted_at, method)
         SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?14
         WHERE EXISTS (
           SELECT 1 FROM sandbox
           WHERE sandbox_id = ?1 AND capability_digest = ?12 AND visit_id = ?13
             AND revoked_at IS NULL AND expires_at > ?11
         )
         AND (
           EXISTS (SELECT 1 FROM sale WHERE sandbox_id = ?1 AND sale_id = ?2)
           OR (SELECT COUNT(*) FROM sale WHERE sandbox_id = ?1) < ?15
         )
         ON CONFLICT (sandbox_id, sale_id) DO NOTHING`
        )
        const saleIds = JSON.stringify(input.sales.map((sale) => sale.saleId))
        return run(() =>
          db.batch<unknown>([
            ...input.sales.map((sale) =>
              insert.bind(
                input.sandboxId,
                sale.saleId,
                sale.payloadDigest,
                sale.receiptNumber,
                sale.createdAt,
                sale.linesJson,
                sale.totalIdr,
                sale.cashTenderedIdr,
                sale.changeIdr,
                input.ackId,
                input.now,
                input.capabilityDigest,
                input.visitId,
                sale.cashTenderedIdr === null ? "qr_manual" : "cash",
                limits.salesPerSandboxLifetime
              )
            ),
            db.prepare(`SELECT ${sandboxColumns} FROM sandbox WHERE sandbox_id = ?`).bind(input.sandboxId),
            db
              .prepare(
                `SELECT sale_id, payload_digest, receipt_number, total_idr, ack_id, accepted_at FROM sale
             WHERE sandbox_id = ? AND sale_id IN (SELECT value FROM json_each(?))`
              )
              .bind(input.sandboxId, saleIds)
          ])
        ).pipe(
          Effect.map((results) => {
            const [sandbox, sales] = results.slice(-2) as [D1Result<SandboxRow>, D1Result<SaleRow>]
            const row = sandbox.results[0]
            return {
              sandbox: row === undefined ? undefined : toSandbox(row),
              stored: sales.results.map(toSale)
            }
          })
        )
      }
    })
  )

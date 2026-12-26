import { Effect, Layer } from "effect"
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

      insertSandbox: (record) =>
        run(() =>
          db.batch<SandboxRow>([
            db
              .prepare(
                `INSERT INTO sandbox (${sandboxColumns}) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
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
                record.revokedAt
              ),
            db.prepare(`SELECT ${sandboxColumns} FROM sandbox WHERE bootstrap_id = ?`).bind(record.bootstrapId)
          ])
        ).pipe(Effect.map(([, select]) => toSandbox(select!.results[0]!))),

      revokeSandbox: (sandboxId, capabilityDigest, now) =>
        run(() =>
          db
            .prepare(
              `UPDATE sandbox SET revoked_at = ?
           WHERE sandbox_id = ? AND capability_digest = ? AND revoked_at IS NULL`
            )
            .bind(now, sandboxId, capabilityDigest)
            .run()
        ).pipe(Effect.asVoid),

      writeSales: (input) => {
        // Each insert carries the ownership and liveness check itself, so a reset
        // or expiry between authentication and this batch stores nothing.
        const insert = db.prepare(
          `INSERT INTO sale (sandbox_id, sale_id, payload_digest, receipt_number, created_at, lines_json,
                           total_idr, cash_tendered_idr, change_idr, ack_id, accepted_at, method)
         SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?14
         WHERE EXISTS (
           SELECT 1 FROM sandbox
           WHERE sandbox_id = ?1 AND capability_digest = ?12 AND visit_id = ?13
             AND revoked_at IS NULL AND expires_at > ?11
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
                sale.cashTenderedIdr === null ? "qr_manual" : "cash"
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

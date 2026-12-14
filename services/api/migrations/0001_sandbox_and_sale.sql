-- Guest sandboxes (#5) and their uploaded cash sales (#6).
-- Times are Unix milliseconds except sale.created_at, the device's ISO timestamp.

CREATE TABLE sandbox (
  sandbox_id TEXT PRIMARY KEY,
  bootstrap_id TEXT NOT NULL UNIQUE,
  visit_id TEXT NOT NULL,
  -- SHA-256 hex of the guest capability; the capability itself is never stored.
  capability_digest TEXT NOT NULL,
  fixture_version INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  revoked_at INTEGER
) STRICT;

CREATE INDEX sandbox_by_expiry ON sandbox (expires_at);

CREATE TABLE sale (
  sandbox_id TEXT NOT NULL REFERENCES sandbox (sandbox_id) ON DELETE CASCADE,
  sale_id TEXT NOT NULL,
  -- SHA-256 of the canonical sale; equal digests mean an exact replay.
  payload_digest TEXT NOT NULL,
  receipt_number TEXT NOT NULL,
  created_at TEXT NOT NULL,
  lines_json TEXT NOT NULL,
  total_idr INTEGER NOT NULL CHECK (total_idr > 0),
  cash_tendered_idr INTEGER NOT NULL CHECK (cash_tendered_idr >= total_idr),
  change_idr INTEGER NOT NULL CHECK (change_idr = cash_tendered_idr - total_idr),
  -- Identifies the request that stored this copy, so replays can be told apart.
  ack_id TEXT NOT NULL,
  accepted_at INTEGER NOT NULL,
  PRIMARY KEY (sandbox_id, sale_id)
) STRICT;

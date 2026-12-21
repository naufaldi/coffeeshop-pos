CREATE TABLE sale_next (
  sandbox_id TEXT NOT NULL REFERENCES sandbox (sandbox_id) ON DELETE CASCADE,
  sale_id TEXT NOT NULL,
  payload_digest TEXT NOT NULL,
  receipt_number TEXT NOT NULL,
  created_at TEXT NOT NULL,
  lines_json TEXT NOT NULL,
  total_idr INTEGER NOT NULL CHECK (total_idr > 0),
  cash_tendered_idr INTEGER,
  change_idr INTEGER,
  ack_id TEXT NOT NULL,
  accepted_at INTEGER NOT NULL,
  method TEXT NOT NULL DEFAULT 'cash',
  CHECK (
    (method = 'cash' AND cash_tendered_idr IS NOT NULL AND change_idr IS NOT NULL
      AND cash_tendered_idr >= total_idr AND change_idr = cash_tendered_idr - total_idr)
    OR (method = 'qr_manual' AND cash_tendered_idr IS NULL AND change_idr IS NULL)
  ),
  PRIMARY KEY (sandbox_id, sale_id)
) STRICT;

INSERT INTO sale_next
SELECT sandbox_id, sale_id, payload_digest, receipt_number, created_at, lines_json,
       total_idr, cash_tendered_idr, change_idr, ack_id, accepted_at, 'cash'
FROM sale;
DROP TABLE sale;
ALTER TABLE sale_next RENAME TO sale;

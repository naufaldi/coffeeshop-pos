-- Admission caps and expired-sandbox cleanup (#7).
-- admission_day counts new sandboxes per UTC day; cleanup can delete sandbox
-- rows created the same day, so the cap cannot count sandbox rows.
CREATE TABLE admission_day (
  day TEXT PRIMARY KEY,
  count INTEGER NOT NULL CHECK (count > 0)
) STRICT;

-- Scheduled purge selects revoked rows whose creation is past the bootstrap
-- admission window; expiry already has sandbox_by_expiry.
CREATE INDEX sandbox_by_revoked_created ON sandbox (revoked_at, created_at);

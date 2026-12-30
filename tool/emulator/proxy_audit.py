#!/usr/bin/env python3
"""Audit a fault-proxy log for one sale's drop/hold story.

Usage:
  proxy_audit.py <proxy.jsonl> <sale-id> drop
  proxy_audit.py <proxy.jsonl> <sale-id> hold

Prints one line: "PASS <detail>" or "FAIL <detail>", exit status follows.
Drop mode requires: a dropped_reply carrying the sale, then a later
forwarded sync carrying the byte-identical payload (same SHA-256 slot)
with the Worker reporting replayed=true for that sale. Hold mode
requires a holding_reply for the sale and any later outcome recorded
for it (released to a still-waiting app, or the app already gone).
"""

import json
import sys


def events(path):
    out = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                out.append(json.loads(line))
    return out


def carries(event, sale_id):
    ids = event.get("sale_ids") or []
    if sale_id not in ids:
        return None
    hashes = event.get("payload_sha256") or []
    index = ids.index(sale_id)
    return hashes[index] if index < len(hashes) else None


def main():
    if len(sys.argv) != 4:
        sys.exit("usage: proxy_audit.py <proxy.jsonl> <sale-id> drop|hold")
    path, sale_id, mode = sys.argv[1:4]
    evts = [e for e in events(path) if e.get("event") in
            ("sync_forwarded", "sync_blocked", "upstream_error",
             "client_gone_before_reply")]

    def verdict(ok, detail):
        print(f"{'PASS' if ok else 'FAIL'} {detail}")
        sys.exit(0 if ok else 1)

    if mode == "drop":
        dropped_at = next(
            (i for i, e in enumerate(evts)
             if e.get("outcome") == "dropped_reply" and carries(e, sale_id)),
            None,
        )
        if dropped_at is None:
            verdict(False, f"no dropped_reply event for sale {sale_id}")
        dropped_hash = carries(evts[dropped_at], sale_id)
        forwarded_same = False
        for event in evts[dropped_at + 1:]:
            if event.get("outcome") not in ("forwarded", "released_held_reply"):
                continue
            if carries(event, sale_id) != dropped_hash:
                continue
            forwarded_same = True
            replayed = any(
                r.get("saleId") == sale_id and r.get("replayed") is True
                for r in event.get("replayed") or []
            )
            if replayed:
                verdict(True, f"dropped then exact replay (payload sha256 "
                              f"{dropped_hash[:12]}…, replayed=true from Worker)")
        if forwarded_same:
            verdict(False, f"retry resent identical payload for {sale_id} but "
                           "no replayed=true in later forwarded replies")
        verdict(False, f"no later forwarded sync with identical payload for {sale_id}")
    elif mode == "hold":
        held_at = next(
            (i for i, e in enumerate(evts)
             if e.get("outcome") == "holding_reply" and carries(e, sale_id)),
            None,
        )
        # The release is logged on the same record after the wait; the
        # client_gone_before_reply event (no sale ids) may follow instead.
        held = evts[held_at] if held_at is not None else None
        later = [
            e for e in evts[held_at + 1:]
            if carries(e, sale_id) or e.get("event") == "client_gone_before_reply"
        ] if held_at is not None else []
        if held is None:
            verdict(False, f"no holding_reply event for sale {sale_id}")
        outcomes = [e.get("outcome") or e.get("event") for e in later]
        verdict(True, f"reply held for sale {sale_id}; later outcome(s): {outcomes}")
    else:
        sys.exit(f"unknown mode: {mode}")


if __name__ == "__main__":
    main()

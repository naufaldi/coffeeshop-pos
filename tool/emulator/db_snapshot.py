#!/usr/bin/env python3
"""Sanitized snapshot of the app's on-device SQLite database.

Usage:
  db_snapshot.py snapshot <db-file> <out.json>
  db_snapshot.py compare <before.json> <after.json>

The snapshot records sale identity (sale ID, receipt number, lines, totals,
tender, sync state), the upload queue (sale ID, SHA-256 of the frozen
payload, refusal issue) and visit identity (generation, visit ID, a hash
of the bootstrap ID, sandbox ID, issue). Payloads themselves and any
secret are never printed: the capability lives in Android secure storage,
not in this database. Comparing two snapshots proves a sale and its
queued payload survived a process restart unchanged.
"""

import hashlib
import json
import sqlite3
import sys


def sha256_hex(text: str) -> str:
    return hashlib.sha256(text.encode()).hexdigest()


def snapshot(db_path: str) -> dict:
    conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    try:
        tables = {
            row[0]
            for row in conn.execute(
                "select name from sqlite_master where type = 'table'"
            )
        }
        out = {"tables": sorted(tables), "sales": [], "queue": [], "visits": []}
        if "sales" not in tables:
            return out
        lines_by_sale = {}
        if "sale_lines" in tables:
            for sale_id, position, item_id, name, price, qty in conn.execute(
                "select sale_id, position, item_id, name, unit_price_idr, quantity"
                " from sale_lines order by sale_id, position"
            ):
                lines_by_sale.setdefault(sale_id, []).append(
                    {
                        "itemId": item_id,
                        "name": name,
                        "unitPriceIdr": price,
                        "quantity": qty,
                    }
                )
        issues = {}
        if "upload_queue" in tables:
            for sale_id, payload, issue in conn.execute(
                "select sale_id, payload, issue from upload_queue order by sale_id"
            ):
                issues[sale_id] = issue
                out["queue"].append(
                    {
                        "saleId": sale_id,
                        "payloadSha256": sha256_hex(payload),
                        "issue": issue,
                    }
                )
        for row in conn.execute(
            "select id, receipt_number, cash_tendered_idr, sync_state from sales"
            " order by receipt_seq"
        ):
            sale_id, receipt_number, tendered, sync_state = row
            lines = lines_by_sale.get(sale_id, [])
            out["sales"].append(
                {
                    "saleId": sale_id,
                    "receiptNumber": receipt_number,
                    "totalIdr": sum(
                        line["unitPriceIdr"] * line["quantity"] for line in lines
                    ),
                    "cashTenderedIdr": tendered,
                    "syncState": sync_state,
                    "queuedIssue": issues.get(sale_id),
                    "lines": lines,
                }
            )
        if "visits" in tables:
            for generation, visit_id, bootstrap, sandbox, issue in conn.execute(
                "select generation, visit_id, bootstrap_id, sandbox_id, issue"
                " from visits order by generation"
            ):
                out["visits"].append(
                    {
                        "generation": generation,
                        "visitId": visit_id,
                        "bootstrapSha256": (
                            sha256_hex(bootstrap) if bootstrap else None
                        ),
                        "sandboxId": sandbox,
                        "issue": issue,
                    }
                )
        return out
    finally:
        conn.close()


def sale_identity(sale):
    return {
        "saleId": sale["saleId"],
        "receiptNumber": sale["receiptNumber"],
        "totalIdr": sale["totalIdr"],
        "cashTenderedIdr": sale["cashTenderedIdr"],
        "lines": sale["lines"],
    }


def compare(before: dict, after: dict) -> list:
    problems = []
    before_sales = {s["saleId"]: s for s in before["sales"]}
    after_sales = {s["saleId"]: s for s in after["sales"]}
    if set(before_sales) != set(after_sales):
        problems.append(
            f"sale IDs differ: before={sorted(before_sales)} after={sorted(after_sales)}"
        )
    for sale_id in sorted(set(before_sales) & set(after_sales)):
        if sale_identity(before_sales[sale_id]) != sale_identity(after_sales[sale_id]):
            problems.append(f"sale {sale_id} identity changed across restart")
    before_queue = {q["saleId"]: q["payloadSha256"] for q in before["queue"]}
    after_queue = {q["saleId"]: q["payloadSha256"] for q in after["queue"]}
    if before_queue != after_queue:
        problems.append(
            "queue differs across restart: "
            f"before={ {k: v[:12] for k, v in sorted(before_queue.items())} }"
            f" after={ {k: v[:12] for k, v in sorted(after_queue.items())} }"
        )
    return problems


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__.strip().splitlines()[0])
    command = sys.argv[1]
    if command == "snapshot":
        data = snapshot(sys.argv[2])
        with open(sys.argv[3], "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2, sort_keys=True)
            f.write("\n")
        print(
            f"snapshot: {len(data['sales'])} sale(s), {len(data['queue'])} queued,"
            f" {len(data['visits'])} visit(s) -> {sys.argv[3]}"
        )
    elif command == "compare":
        with open(sys.argv[2], encoding="utf-8") as f:
            before = json.load(f)
        with open(sys.argv[3], encoding="utf-8") as f:
            after = json.load(f)
        problems = compare(before, after)
        if problems:
            for problem in problems:
                print(f"DIFF: {problem}")
            sys.exit(1)
        print(
            "compare: sale identities and queued payload hashes identical "
            f"({len(before['sales'])} sale(s), {len(before['queue'])} queued)"
        )
    else:
        sys.exit(f"unknown command: {command}")


if __name__ == "__main__":
    main()

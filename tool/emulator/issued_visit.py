#!/usr/bin/env python3
"""Issue a second guest visit and build its sync payloads for session.sh.

Modes:
  issued_visit.py bootstrap <worker-v1-base-url> <scratch-dir>
      Creates a genuinely issued visit through the Worker bootstrap route
      (random capability, visit ID and UUIDv7 bootstrap ID). Writes the
      capability to <scratch-dir>/capability.txt (mode 0600, deleted with
      the scratch dir; session.sh pushes a brief copy into the emulator's
      /sdcard scratch for device_http.sh and deletes both copies after
      the phase) and visit B's public IDs to visit-b.json. Prints
      only the HTTP status, sandbox ID and a capability hash prefix: the
      capability value is never printed or stored anywhere else.
  issued_visit.py sale <body-file> <meta-file> <visit-id> <receipt-number>
      Writes one synthetic cash-sale sync body for <visit-id> plus a meta
      file recording its sale ID and receipt number (public, recorded in
      evidence summaries exactly like the app's own sale IDs).
  issued_visit.py response <status-file> <body-file>
      Prints one sanitized line "<http-status> <detail>" from a sync
      attempt's recorded status and response body (an error code, or the
      first result's status/replayed flag). Prints nothing else.

device_http.sh performs the actual HTTP requests from inside the
emulator; this helper only issues the visit and prepares payloads, so
the same payloads can be exercised against a local Worker before a
device run.
"""

import base64
import hashlib
import json
import os
import secrets
import sys
import time
import urllib.error
import urllib.request


def b64u(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def uuid_v7_now() -> str:
    millis = int(time.time() * 1000)
    timestamp = f"{millis:012x}"
    random = secrets.token_hex(9)
    return (
        f"{timestamp[:8]}-{timestamp[8:12]}-7{random[:3]}"
        f"-8{random[3:6]}-{random[6:18]}"
    )


def bootstrap(base_url: str, scratch: str) -> int:
    capability = b64u(secrets.token_bytes(32))
    visit_id = b64u(secrets.token_bytes(16))
    bootstrap_id = uuid_v7_now()
    body = json.dumps(
        {"bootstrapId": bootstrap_id, "visitId": visit_id, "fixtureVersion": 1}
    ).encode()
    req = urllib.request.Request(
        base_url.rstrip("/") + "/sandboxes",
        data=body,
        headers={
            "authorization": f"Bearer {capability}",
            "content-type": "application/json",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            status, payload = resp.status, json.loads(resp.read())
    except urllib.error.HTTPError as exc:
        detail = json.loads(exc.read() or b"{}").get("error", "unknown")
        print(f"bootstrap failed: HTTP {exc.code} error={detail}")
        return 1
    if status not in (200, 201) or not payload.get("sandboxId"):
        print(f"bootstrap failed: HTTP {status} without a sandboxId")
        return 1
    os.makedirs(scratch, exist_ok=True)
    cap_path = os.path.join(scratch, "capability.txt")
    fd = os.open(cap_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(capability)
    meta = {
        "visitId": visit_id,
        "sandboxId": payload["sandboxId"],
        "bootstrapId": bootstrap_id,
        "capabilitySha256Prefix": hashlib.sha256(capability.encode()).hexdigest()[:12],
    }
    with open(os.path.join(scratch, "visit-b.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2, sort_keys=True)
        f.write("\n")
    print(
        f"visit B issued: HTTP {status} sandbox={meta['sandboxId']} "
        f"visit={visit_id} capability_sha256_prefix={meta['capabilitySha256Prefix']}"
    )
    return 0


def sale(body_path: str, meta_path: str, visit_id: str, receipt: str) -> int:
    sale_id = b64u(secrets.token_bytes(16))
    now = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    payload = {
        "visitId": visit_id,
        "sales": [
            {
                "saleId": sale_id,
                "receiptNumber": receipt,
                "createdAt": now,
                "lines": [
                    {
                        "itemId": "es-kopi-susu",
                        "name": "Es Kopi Susu",
                        "quantity": 1,
                        "unitPriceIdr": 18000,
                    }
                ],
                "totalIdr": 18000,
                "cashTenderedIdr": 20000,
                "changeIdr": 2000,
            }
        ],
    }
    with open(body_path, "w", encoding="utf-8") as f:
        json.dump(payload, f)
    with open(meta_path, "w", encoding="utf-8") as f:
        json.dump({"saleId": sale_id, "receiptNumber": receipt}, f, sort_keys=True)
        f.write("\n")
    print(f"sale prepared: receipt={receipt} sale={sale_id}")
    return 0


def response(status_path: str, body_path: str) -> int:
    try:
        with open(status_path, encoding="utf-8", errors="replace") as f:
            code = f.read().strip()
    except OSError:
        code = ""
    detail = "no-response"
    try:
        with open(body_path, encoding="utf-8", errors="replace") as f:
            payload = json.load(f)
    except (OSError, ValueError):
        payload = {}
    error = payload.get("error") if isinstance(payload, dict) else None
    results = payload.get("results") if isinstance(payload, dict) else None
    if isinstance(error, str) and error.replace("_", "").isalnum():
        detail = error
    elif isinstance(results, list) and results and isinstance(results[0], dict):
        first = results[0]
        detail = f"{first.get('status', 'unknown')}"
        if "replayed" in first:
            detail += f" replayed={str(first['replayed']).lower()}"
    print(f"{code or '000'} {detail}")
    return 0


def main() -> int:
    if len(sys.argv) >= 2 and sys.argv[1] == "bootstrap" and len(sys.argv) == 4:
        return bootstrap(sys.argv[2], sys.argv[3])
    if len(sys.argv) >= 2 and sys.argv[1] == "sale" and len(sys.argv) == 6:
        return sale(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5])
    if len(sys.argv) >= 2 and sys.argv[1] == "response" and len(sys.argv) == 4:
        return response(sys.argv[2], sys.argv[3])
    sys.exit(__doc__.strip().splitlines()[0])


if __name__ == "__main__":
    sys.exit(main())

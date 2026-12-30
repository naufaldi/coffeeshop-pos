#!/usr/bin/env python3
"""Loopback fault proxy between the emulator and the local Worker.

The app talks to http://10.0.2.2:<listen-port>/v1 which reaches this proxy
on the host's loopback; the proxy forwards to the local Worker on loopback.
A small control server (also loopback only) lets the session script:

  POST /mode        {"mode": "block"|"forward"}  block answers 503 locally
  POST /drop-next   destroy the next sales:sync reply after the Worker answered
  POST /drop-all    {"on": bool} destroy every sync reply (auto-retry proof)
  POST /hold-next   hold the next sales:sync reply until /release
  POST /hold-all    {"on": bool} hold every sync reply until /release
  POST /release     let a held reply go
  POST /reset       clear counters and the last-request record
  GET  /status      counters plus a sanitized record of the last sync

Logs and /status never carry the Authorization header or request bodies:
for a sync they carry sale IDs and SHA-256 hashes of the exact sale
payloads, which is what an exact-replay check needs. Both servers refuse
to bind a non-loopback address.
"""

import argparse
import gzip
import hashlib
import http.client
import ipaddress
import json
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def sha256_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class State:
    def __init__(self):
        self.lock = threading.Lock()
        self.mode = "forward"
        self.drop_next = False
        self.drop_all = False
        self.hold_next = False
        self.hold_all = False
        self.hold_event = threading.Event()
        self.hold_event.set()
        self.held = 0
        self.held_since = None
        self.sync_requests = 0
        self.attach_requests = 0
        self.last_sync = {}
        self.log_path = None
        self.log_lock = threading.Lock()

    def log(self, record):
        record["ts"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
        line = json.dumps(record, sort_keys=True)
        print(line, flush=True)
        if self.log_path:
            with self.log_lock, open(self.log_path, "a", encoding="utf-8") as f:
                f.write(line + "\n")

    def status(self):
        with self.lock:
            return {
                "mode": self.mode,
                "drop_next": self.drop_next,
                "drop_all": self.drop_all,
                "hold_next": self.hold_next,
                "hold_all": self.hold_all,
                "held": self.held,
                "held_since": self.held_since,
                "sync_requests": self.sync_requests,
                "attach_requests": self.attach_requests,
                "last_sync": self.last_sync,
            }

    def reset(self):
        with self.lock:
            self.drop_next = False
            self.drop_all = False
            self.hold_next = False
            self.hold_all = False
            self.held = 0
            self.held_since = None
            self.sync_requests = 0
            self.attach_requests = 0
            self.last_sync = {}
        self.hold_event.set()


STATE = State()


def sale_info(body: bytes):
    """Sale IDs and raw-payload hashes from a sales:sync body; nothing else.

    Hashes cover each sale object's exact bytes in the request, so two
    requests with equal hashes sent byte-identical sale payloads (the app
    joins its frozen queue payloads verbatim). Falls back to a canonical
    re-encoding when the raw objects cannot be split.
    """
    text = body.decode("utf-8", "replace")
    ids, hashes = [], []
    marker = text.find('"sales"')
    bracket = text.find("[", marker) if marker >= 0 else -1
    if bracket >= 0:
        decoder = json.JSONDecoder()
        index, end = bracket + 1, len(text)
        while index < end:
            while index < end and text[index] in " \t\r\n,":
                index += 1
            if index >= end or text[index] == "]":
                break
            try:
                sale, stop = decoder.raw_decode(text, index)
            except ValueError:
                break
            raw = text[index:stop]
            if isinstance(sale, dict) and isinstance(sale.get("saleId"), str):
                ids.append(sale["saleId"])
                hashes.append(sha256_hex(raw.encode()))
            index = stop
        if ids:
            return ids, hashes
    try:
        decoded = json.loads(body)
    except (ValueError, UnicodeDecodeError):
        return [], []
    sales = decoded.get("sales") if isinstance(decoded, dict) else None
    if not isinstance(sales, list):
        return [], []
    for sale in sales:
        if isinstance(sale, dict) and isinstance(sale.get("saleId"), str):
            ids.append(sale["saleId"])
            hashes.append(sha256_hex(json.dumps(sale, sort_keys=True).encode()))
    return ids, hashes


def replay_flags(body: bytes, headers=()):
    # The app's HTTP client advertises gzip and the Worker gzips replies;
    # decompress a copy for parsing (the bytes forwarded stay untouched).
    if any("gzip" in v.lower() for k, v in headers if k.lower() == "content-encoding"):
        try:
            body = gzip.decompress(body)
        except OSError:
            return []
    try:
        decoded = json.loads(body)
    except (ValueError, UnicodeDecodeError):
        return []
    results = decoded.get("results") if isinstance(decoded, dict) else None
    if not isinstance(results, list):
        return []
    return [
        {"saleId": r.get("saleId"), "replayed": r.get("replayed")}
        for r in results
        if isinstance(r, dict)
    ]


class ProxyHandler(BaseHTTPRequestHandler):
    upstream_host = "127.0.0.1"
    upstream_port = 8787
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):  # keep stdout for the JSONL record
        pass

    def _send_json(self, status, obj):
        body = json.dumps(obj).encode()
        try:
            self.send_response(status)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def _handle(self):
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else b""
        path = self.path
        if not path.startswith("/v1/"):
            self._send_json(404, {"error": "proxy_not_found"})
            return

        is_attach = path == "/v1/sandboxes" and self.command == "POST"
        is_sync = path.endswith("/sales:sync")

        with STATE.lock:
            mode = STATE.mode
        if mode == "block":
            if is_sync:
                ids, hashes = sale_info(body)
                with STATE.lock:
                    STATE.sync_requests += 1
                    STATE.last_sync = {
                        "sale_ids": ids,
                        "payload_sha256": hashes,
                        "status": 503,
                        "outcome": "blocked_by_proxy",
                    }
                STATE.log({
                    "event": "sync_blocked",
                    "sale_ids": ids,
                    "payload_sha256": hashes,
                })
            elif is_attach:
                try:
                    bootstrap = json.loads(body).get("bootstrapId", "")
                except (ValueError, UnicodeDecodeError, AttributeError):
                    bootstrap = ""
                with STATE.lock:
                    STATE.attach_requests += 1
                STATE.log({
                    "event": "attach_blocked",
                    "bootstrap_sha256_16": sha256_hex(str(bootstrap).encode())[:16],
                })
            self._send_json(503, {"error": "proxy_blocked"})
            return

        conn = http.client.HTTPConnection(
            self.upstream_host, self.upstream_port, timeout=120
        )
        headers = {
            k: v
            for k, v in self.headers.items()
            if k.lower() not in ("host", "content-length")
        }
        try:
            conn.request(self.command, path, body=body or None, headers=headers)
            reply = conn.getresponse()
            reply_body = reply.read()
            reply_status = reply.status
            reply_headers = reply.getheaders()
        except (OSError, http.client.HTTPException) as exc:
            STATE.log({"event": "upstream_error", "path_kind": "sync" if is_sync else "other",
                       "error": type(exc).__name__})
            self._send_json(502, {"error": "proxy_upstream_error"})
            return
        finally:
            conn.close()

        if is_attach:
            with STATE.lock:
                STATE.attach_requests += 1
            try:
                bootstrap = json.loads(body).get("bootstrapId", "")
            except (ValueError, UnicodeDecodeError, AttributeError):
                bootstrap = ""
            STATE.log({
                "event": "attach_forwarded",
                "status": reply_status,
                "bootstrap_sha256_16": sha256_hex(str(bootstrap).encode())[:16],
            })

        if is_sync:
            ids, hashes = sale_info(body)
            flags = replay_flags(reply_body, reply_headers)
            with STATE.lock:
                STATE.sync_requests += 1
                drop = STATE.drop_all or STATE.drop_next
                if not STATE.drop_all:
                    STATE.drop_next = False
                hold = STATE.hold_all or STATE.hold_next
                if not STATE.hold_all:
                    STATE.hold_next = False
                if hold:
                    STATE.hold_event.clear()
                    STATE.held += 1
                    STATE.held_since = time.time()
            client_ip = self.client_address[0]
            client_kind = (
                "loopback"
                if ipaddress.ip_address(client_ip).is_loopback
                else "emulator"
                if client_ip.startswith("10.0.2.")
                else "other"
            )
            record = {
                "event": "sync_forwarded",
                "status": reply_status,
                "sale_ids": ids,
                "payload_sha256": hashes,
                "replayed": flags,
                "client_kind": client_kind,
            }
            if hold:
                STATE.log({**record, "outcome": "holding_reply"})
                STATE.hold_event.wait(timeout=180)
                with STATE.lock:
                    STATE.held = max(0, STATE.held - 1)
                    STATE.held_since = None
                record["outcome"] = "released_held_reply"
            elif drop:
                record["outcome"] = "dropped_reply"
                with STATE.lock:
                    STATE.last_sync = {**record}
                STATE.log(record)
                # The Worker committed; the app never hears it.
                try:
                    self.connection.shutdown(2)
                except OSError:
                    pass
                self.close_connection = True
                return
            else:
                record["outcome"] = "forwarded"
            with STATE.lock:
                STATE.last_sync = {**record}
            STATE.log(record)

        try:
            self.send_response(reply_status)
            for name, value in reply_headers:
                if name.lower() in ("transfer-encoding", "content-length"):
                    continue
                self.send_header(name, value)
            self.send_header("content-length", str(len(reply_body)))
            self.end_headers()
            self.wfile.write(reply_body)
        except (BrokenPipeError, ConnectionResetError):
            with STATE.lock:
                if is_sync:
                    STATE.last_sync = {**STATE.last_sync, "outcome": "client_gone_before_reply"}
            STATE.log({"event": "client_gone_before_reply", "sync": is_sync})

    do_GET = _handle
    do_POST = _handle
    do_DELETE = _handle
    do_PUT = _handle


class ControlHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def _reply(self, status, obj):
        body = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/status":
            self._reply(200, STATE.status())
        else:
            self._reply(404, {"error": "not_found"})

    def do_POST(self):
        length = int(self.headers.get("content-length") or 0)
        raw = self.rfile.read(length) if length else b"{}"
        try:
            payload = json.loads(raw)
        except ValueError:
            payload = {}
        if self.path == "/mode":
            mode = payload.get("mode")
            if mode not in ("block", "forward"):
                self._reply(400, {"error": "mode must be block or forward"})
                return
            with STATE.lock:
                STATE.mode = mode
            STATE.log({"event": "mode", "mode": mode})
            self._reply(200, STATE.status())
        elif self.path == "/drop-next":
            with STATE.lock:
                STATE.drop_next = True
            self._reply(200, STATE.status())
        elif self.path == "/drop-all":
            with STATE.lock:
                STATE.drop_all = bool(payload.get("on"))
            self._reply(200, STATE.status())
        elif self.path == "/hold-next":
            with STATE.lock:
                STATE.hold_next = True
                STATE.hold_event.clear()
            self._reply(200, STATE.status())
        elif self.path == "/hold-all":
            with STATE.lock:
                STATE.hold_all = bool(payload.get("on"))
                if STATE.hold_all:
                    STATE.hold_event.clear()
            self._reply(200, STATE.status())
        elif self.path == "/release":
            STATE.hold_event.set()
            self._reply(200, STATE.status())
        elif self.path == "/reset":
            STATE.reset()
            self._reply(200, STATE.status())
        else:
            self._reply(404, {"error": "not_found"})


def require_loopback(host):
    if not ipaddress.ip_address(host).is_loopback:
        sys.exit(f"refusing to bind non-loopback address: {host}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--listen-host", default="127.0.0.1")
    parser.add_argument("--listen-port", type=int, default=8788)
    parser.add_argument("--upstream", default="127.0.0.1:8787")
    parser.add_argument("--control-port", type=int, default=8789)
    parser.add_argument("--log", default="")
    args = parser.parse_args()

    require_loopback(args.listen_host)
    upstream_host, _, upstream_port = args.upstream.rpartition(":")
    require_loopback(upstream_host)
    ProxyHandler.upstream_host = upstream_host
    ProxyHandler.upstream_port = int(upstream_port)
    if args.log:
        STATE.log_path = args.log

    control = ThreadingHTTPServer(("127.0.0.1", args.control_port), ControlHandler)
    threading.Thread(target=control.serve_forever, daemon=True).start()
    proxy = ThreadingHTTPServer((args.listen_host, args.listen_port), ProxyHandler)
    STATE.log({
        "event": "proxy_start",
        "listen": f"{args.listen_host}:{args.listen_port}",
        "upstream": args.upstream,
        "control_port": args.control_port,
    })
    proxy.serve_forever()


if __name__ == "__main__":
    main()

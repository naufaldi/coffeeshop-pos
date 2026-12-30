# Emulator evidence tooling

One bounded Android emulator session for issues #3, #9, #23 and #25 (and the
shared device runs for #14), run on a standard GitHub-hosted Linux runner.
The emulator and the local Worker/D1 share the runner's loopback: the app is
built with `SYNC_API_URL=http://10.0.2.2:8788/v1`, where 8788 is the fault
proxy in this directory and 8787 is the local Worker. Nothing is exposed
beyond loopback, no secrets are used, and nothing is deployed, signed for
publication or uploaded as a release.

| File | Role |
| --- | --- |
| `boot.sh` | GitHub-runner AVD setup: KVM, system image, tablet/phone boot, size/density verdict. |
| `pilot.sh` | Tablet boot mechanics: install, launch, guest entry, `am force-stop`, relaunch. A pilot pass is not product evidence. |
| `session.sh` | The full fault + checkout session (tablet and phone): rotation, 200% text keyboard flow, restart payload identity (local snapshot + D1 expected-local-only count), lost/held replies, issued-second-visit denial presented from the emulator, reset, quota, expiry, delayed attach, D1 comparisons after every leg. The phone runs its core phase, then the same fault chain. |
| `issued_visit.py` | Issues a genuine second visit (visit B) through the Worker bootstrap route and prepares its sync payloads; the capability is held in `mktemp` scratch outside the upload root (capability file mode 0600; `device_http.sh` gets a brief emulator copy, deleted after the phase) and is never printed (only a SHA-256 prefix is recorded). |
| `device_http.sh` | One HTTP POST from inside the emulator (`adb shell`, curl preferred, `nc` fallback) presenting visit B's credential through the loopback proxy; the request is never printed. |
| `proxy.py` | Loopback fault proxy: forward, block (503), drop or hold the next `sales:sync` reply. Logs sale IDs, payload hashes and a client-kind bucket only, never credentials. |
| `db_snapshot.py` | Sanitized on-device SQLite snapshot (sale identity + payload SHA-256 + visit IDs) and before/after comparison across a restart. |
| `find_node.py` | Picks a uiautomator node's tap centre by text/content-desc. |
| `lib.sh` | Shared adb helpers: screenshots, UI dump/tap/wait, DB pull after force-stop, verdict summary. |

## Running it locally

The session script drives any adb-visible emulator (Android Studio AVD,
`emulator` from the SDK, or a runner booted by `boot.sh`) and also works from
Git Bash on Windows, so evidence can be reproduced without GitHub Actions:

```sh
cd services/api && pnpm install && pnpm db:migrate:local && pnpm dev &   # 127.0.0.1:8787
python3 tool/emulator/proxy.py --listen-port 8788 --upstream 127.0.0.1:8787 \
  --control-port 8789 --log emulator-artifacts/proxy.jsonl &
# build the APK once with --dart-define=SYNC_API_URL=http://10.0.2.2:8788/v1
tool/emulator/boot.sh tablet        # runner/Linux; skip when an AVD is already up
DEVICE_LABEL=tablet tool/emulator/pilot.sh apps/pos/build/release-apk/app-release.apk
```

Each run writes one `summary.tsv`, screenshots and hierarchy dumps under
`emulator-artifacts/` (named by device). A failed boot is an infrastructure
failure, not a product result; unproven criteria stay open.

Safety rules the scripts keep: loopback binds only (the proxy refuses a
non-loopback address), read-only repository permissions in CI, synthetic
sales only, and no guest capability, Authorization header, secure-storage
value or raw payload is ever printed — database evidence is payload hashes
plus sale/visit/sandbox IDs, exactly as the live sync tests already print.

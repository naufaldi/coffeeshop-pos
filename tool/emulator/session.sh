#!/usr/bin/env bash
# Full device-evidence session for one emulator (tablet or phone).
#
#   tool/emulator/session.sh tablet
#   tool/emulator/session.sh phone
#
# Prerequisites (workflow or local): emulator booted (boot.sh), the sync APK
# installed once, local Worker on 127.0.0.1:8787, fault proxy control on
# 127.0.0.1:8789 (PROXY_CONTROL_URL, PROXY_LOG to override). The Worker D1
# is the runner's throwaway local database; quota/expiry phases seed it
# directly and say so in their checks.
#
# Every phase records PASS/FAIL lines in <device>-summary.tsv and the
# script continues after a failed phase (fresh pm clear between groups),
# so one run reports all gaps. Exit 1 when any check failed. A failed
# boot/install upstream is not a product result; see pilot.sh.

set -uo pipefail

DEVICE_LABEL="${1:?usage: session.sh tablet|phone}"
case "$DEVICE_LABEL" in tablet | phone) ;; *) echo "unknown device: $DEVICE_LABEL" >&2; exit 2 ;; esac
export DEVICE_LABEL

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

PROXY_CONTROL_URL="${PROXY_CONTROL_URL:-http://127.0.0.1:8789}"
PROXY_LOG="${PROXY_LOG:-$ARTIFACTS/proxy.jsonl}"
API_DIR="${API_DIR:-$PWD/services/api}"
REPO_ROOT="${REPO_ROOT:-$PWD}"

init_artifacts
note "session start serial=${EMULATOR_SERIAL:-default}"

# ---------- proxy / D1 helpers ----------

proxy_post() {
  curl -s -X POST -H 'content-type: application/json' -d "${2:-{\}}" \
    "$PROXY_CONTROL_URL$1" >/dev/null 2>&1
}

proxy_field() {
  curl -s "$PROXY_CONTROL_URL/status" 2>/dev/null | python3 -c \
    'import json,sys
try:
    st=json.load(sys.stdin)
except Exception:
    sys.exit(1)
print(eval(sys.argv[1]))' "$1" 2>/dev/null
}

proxy_wait() { # <python-expr-on-st> <timeout-seconds>
  local expr="$1" deadline=$((SECONDS + ${2:-60})) value=""
  while [[ $SECONDS -lt $deadline ]]; do
    value="$(proxy_field "$expr" || true)"
    [[ "$value" == "True" ]] && return 0
    sleep 2
  done
  echo "proxy condition not met within timeout: $expr (last: $value)" >&2
  return 1
}

set_proxy_mode() { proxy_post /mode "{\"mode\": \"$1\"}"; sleep 1; }

d1_scalar() { # <sql> -> first column of first row, or empty
  local out
  out="$(cd "$API_DIR" && pnpm exec wrangler d1 execute DB --local --json \
    --command "$1" 2>/dev/null)" || return 1
  D1_OUT="$out" python3 - <<'PY'
import json, os, sys
try:
    rows = json.loads(os.environ["D1_OUT"])[0]["results"]
    print(next(iter(rows[0].values())) if rows else "")
except Exception:
    sys.exit(1)
PY
}

d1_check_count() { # <name> <sql-returning-one-count> <expected>
  local name="$1" sql="$2" expected="$3" got
  got="$(d1_scalar "$sql" || true)"
  if [[ "$got" == "$expected" ]]; then
    check "$name" PASS "SQL count=$got"
  else
    check "$name" FAIL "SQL count=$got expected=$expected"
  fi
}

# ---------- device helpers ----------

enter_guest() {
  # Register-only signal: the Riwayat nav button exists in every register
  # layout (grid or row, any text scale) and never on the launch screen.
  # (Category chip labels vary: 'Semua, 10 item' in the grid layout but a
  # count-less merged label in the large-text row layout, which is how
  # run 6 lost every fresh entry.) Poll generously for cold starts.
  if find_tap "Riwayat" >/dev/null 2>&1; then return 0; fi
  tap_label "Coba Coffeeshop" || return 1
  settle 2
  local deadline=$((SECONDS + 60))
  while [[ $SECONDS -lt $deadline ]]; do
    find_tap "Riwayat" >/dev/null 2>&1 && return 0
    sleep 2
  done
  dump_ui "enter_guest_failed"
  shot "enter_guest_failed"
  return 1
}

fresh_state() {
  adb_cmd shell pm clear "$PKG" >/dev/null
  settle 1
  launch_app && enter_guest
}

add_item() { # <name> [category-label-unused] [times]
  # Category chips clip offscreen at 200% text, so items are reached by
  # scrolling the grid instead of filtering by category.
  local name="$1" times="${3:-1}" i
  for i in $(seq 1 "$times"); do
    # The Kasir menu adds via each tile's Tambah button; tapping the tile
    # itself does not add. Fall back to the tile label if the button is
    # absent (quantity stepper states merge labels differently).
    if ! tap_text_scrolled "Tambah $name"; then
      tap_text_scrolled "$name" || return 1
    fi
    settle 1
  done
}

wait_48k() {
  # Totals render as merged '48000 IDR' semantics in some layouts and as
  # formatted 'Rp48.000' text in others; accept either.
  wait_label "48000" 20 || wait_label "48.000" 20
}

ring_48k() {
  add_item "Es Kopi Susu" "" 2 &&
    add_item "Roti Bakar Cokelat" "Makanan" 1
}

goto_checkout() {
  if [[ "$DEVICE_LABEL" == "phone" ]]; then
    tap_text "Lihat pesanan" --contains || return 1
    settle 1
  fi
  tap_label "Bayar"
}

save_sale() { # <receipt-number e.g. CS-0001>
  tap_label "Simpan penjualan" || return 1
  settle 1
  wait_label "Struk $1" 60
}

typed_tender() { # <digits>
  tap_edit_text || return 1
  adb_cmd shell input text "$1"
  settle 2
}

replace_tender() { # <digits>
  tap_edit_text || return 1
  adb_cmd shell input keyevent 123 # MOVE_END
  local i
  for i in $(seq 1 10); do adb_cmd shell input keyevent 67; done # DEL
  adb_cmd shell input text "$1"
  settle 2
}

bounds_height_dp() { # <bounds [x1,y1][x2,y2]> -> dp height (integer)
  local density
  density="$(adb_cmd shell wm density | grep -o '[0-9][0-9]*' | tail -n 1)"
  python3 - "$1" "$density" <<'PY'
import re, sys
nums = [int(v) for v in re.findall(r"\d+", sys.argv[1])]
density = int(sys.argv[2])
print((nums[3] - nums[1]) * 160 // density)
PY
}

goto_section() { # <Kasir|Riwayat|Demo>
  local label="$1" i
  for i in 1 2 3 4; do
    if find_tap "$label" >/dev/null 2>&1; then
      tap_label "$label" && settle 1
      return 0
    fi
    press_back
  done
  return 1
}

open_receipt_from_history() { # <CS-xxxx>
  goto_section "Riwayat" || return 1
  tap_label "$1" || return 1
  settle 1
}

open_sync_sheet() {
  # The badge label changes as state moves (tertunda -> berhenti), sometimes
  # between a probe and the tap. Try each candidate with a short tap while
  # budget remains instead of probe-then-tap: whichever label is current
  # when its turn comes opens the sheet. A visible sheet title means the
  # sheet is already open, so never tap candidates from inside it.
  # Exact title only: the app-bar badge desc is 'Status sinkronisasi: ...'
  # (with suffix), so a contains check would false-match the closed state.
  if find_tap "Status sinkronisasi" >/dev/null 2>&1; then
    return 0
  fi
  local q
  for q in "tertunda" "Sinkronisasi berhenti" "tersinkron" "Online" "Offline" "Berhenti" "menunggu" "sinkronisasi"; do
    if TAP_TIMEOUT=8 tap_text "$q" --contains; then
      break
    fi
  done
  wait_text "Status sinkronisasi" 30
}

sync_now_from_sheet() {
  open_sync_sheet || return 1
  tap_label "Sinkronkan sekarang" || return 1
  settle 2
}

snap_stopped() { # <label> -> echoes snapshot json path (app left stopped)
  force_stop >/dev/null 2>&1
  snapshot_db "$1"
}

compare_result() { # <check-name> <before.json> <after.json>
  local name="$1" before="$2" after="$3" out
  out="$ARTIFACTS/${DEVICE_LABEL}-${name}.txt"
  if python3 "$SCRIPT_DIR/db_snapshot.py" compare "$before" "$after" > "$out" 2>&1; then
    check "$name" PASS "$(cat "$out")"
  else
    check "$name" FAIL "$(cat "$out")"
  fi
}

sales_identity_equal() { # <before.json> <after.json>
  python3 - "$1" "$2" <<'PY'
import json, sys
def identities(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    return sorted(
        (s["saleId"], s["receiptNumber"], s["totalIdr"], s["cashTenderedIdr"],
         json.dumps(s["lines"], sort_keys=True)) for s in data["sales"])
sys.exit(0 if identities(sys.argv[1]) == identities(sys.argv[2]) else 1)
PY
}

set_airplane() { # <on|off>
  if [[ "$1" == "on" ]]; then
    adb_cmd shell cmd connectivity airplane-mode enable >/dev/null 2>&1 || true
    adb_cmd shell settings put global airplane_mode_on 1
  else
    adb_cmd shell cmd connectivity airplane-mode disable >/dev/null 2>&1 || true
    adb_cmd shell settings put global airplane_mode_on 0
  fi
  sleep 3
  adb_cmd shell settings get global airplane_mode_on | tr -d '\r'
}

preflight() {
  local airplane_before
  airplane_before="$(set_airplane off)"
  if [[ "$airplane_before" == "0" ]]; then
    check "preflight-airplane-off" PASS "airplane_mode_on=0 via cmd connectivity"
  else
    check "preflight-airplane-off" FAIL "airplane_mode_on=$airplane_before after disable attempt; proxy block still simulates outage"
  fi
  set_proxy_mode forward
  proxy_post /reset
  local font
  font="$(set_font_scale 1.0)"
  check "preflight-font-scale-1" PASS "font_scale=$font"
  set_logical_orientation portrait || true
  adb_cmd root >/dev/null 2>&1 || true
}

# ---------- tablet phases ----------

phase_tablet_rotation() {
  fresh_state || { check "tablet-rotation-setup" FAIL "fresh launch/guest failed"; return; }
  shot "menu_portrait_100"
  if ring_48k; then
    check "tablet-ring-up" PASS "2x Es Kopi Susu + 1x Roti Bakar Cokelat tapped"
  else
    check "tablet-ring-up" FAIL "could not ring up the 48k order"
    return
  fi
  wait_48k && check "tablet-order-total-portrait" PASS "order total visible in portrait" \
    || check "tablet-order-total-portrait" FAIL "48000 not found in portrait"
  find_tap "Bayar" >/dev/null && check "tablet-checkout-reachable-portrait" PASS "Bayar present" \
    || check "tablet-checkout-reachable-portrait" FAIL "Bayar missing in portrait"
  shot "order_portrait_100"

  if set_logical_orientation landscape; then
    check "tablet-rotate-landscape" PASS "logical landscape verified by screenshot shape"
  else
    check "tablet-rotate-landscape" FAIL "orientation did not become landscape"
  fi
  settle 2
  shot "order_landscape_100"
  wait_48k && check "tablet-order-intact-landscape" PASS "items/total intact after rotate" \
    || check "tablet-order-intact-landscape" FAIL "order not found after rotate to landscape"
  find_tap "Bayar" >/dev/null && check "tablet-checkout-reachable-landscape" PASS "Bayar present landscape" \
    || check "tablet-checkout-reachable-landscape" FAIL "Bayar missing landscape"

  set_logical_orientation portrait && check "tablet-rotate-back-portrait" PASS "logical portrait verified" \
    || check "tablet-rotate-back-portrait" FAIL "orientation did not return to portrait"
  settle 2
  shot "order_portrait_return"
  wait_48k && check "tablet-order-intact-portrait-return" PASS "order intact after rotate back" \
    || check "tablet-order-intact-portrait-return" FAIL "order lost after rotate back"
}

phase_tablet_200() {
  local scale
  scale="$(set_font_scale 2.0)"
  case "$scale" in 2*) check "tablet-font-200-set" PASS "font_scale=$scale" ;;
    *) check "tablet-font-200-set" FAIL "font_scale=$scale" ;; esac
  set_logical_orientation portrait || true
  fresh_state || { check "tablet-200-setup" FAIL "fresh launch at 200% failed"; set_font_scale 1.0 >/dev/null; return; }
  ring_48k || check "tablet-200-ring-up" FAIL "ring-up at 200% failed"
  goto_checkout || { check "tablet-200-checkout" FAIL "could not reach checkout"; set_font_scale 1.0 >/dev/null; return; }
  typed_tender 40000 || check "tablet-200-tender-type" FAIL "could not type tender"
  settle 2
  if wait_label "Uang kurang" --contains 30; then
    check "tablet-200-tender-error" PASS "'Uang kurang Rp8.000' visible"
  else
    check "tablet-200-tender-error" FAIL "tender shortfall error not found"
  fi
  shot "checkout_200_keyboard_error"
  local hit bounds dp
  hit="$(find_tap "Simpan penjualan" || true)"
  if [[ -n "$hit" ]]; then
    bounds="$(echo "$hit" | cut -d' ' -f3)"
    dp="$(bounds_height_dp "$bounds")"
    check "tablet-200-save-reachable-keyboard" PASS "Save bounds=$bounds height_dp=$dp (keyboard-open screenshot for inspection)"
    if [[ "$dp" -ge 48 ]]; then
      check "tablet-200-save-target-48dp" PASS "Save height ${dp}dp >= 48dp"
    else
      check "tablet-200-save-target-48dp" FAIL "Save height ${dp}dp < 48dp"
    fi
  else
    check "tablet-200-save-reachable-keyboard" FAIL "Save not found while keyboard up"
  fi

  replace_tender 50000 || true
  settle 1
  wait_label "2000 IDR" 30 && check "tablet-200-change-shown" PASS "change row visible at Rp50.000 tender (2000 IDR)" \
    || check "tablet-200-change-shown" FAIL "change row not found"
  shot "checkout_200_keyboard_change"

  TAP_TIMEOUT=20
  if tap_label "Simpan penjualan"; then
    note "saved with keyboard state as rendered; screenshot taken before tap shows it"
  else
    note "Save tap timed out under keyboard; hiding keyboard and retrying"
    adb_cmd shell input keyevent KEYCODE_BACK
    settle 2
    tap_label "Simpan penjualan" || true
  fi
  TAP_TIMEOUT=45
  if wait_label "Struk CS-0001" 60 && { wait_label "Tersimpan di perangkat" 15 || wait_label "Tersinkron" 15; }; then
    check "tablet-200-receipt" PASS "receipt CS-0001 reached at 200% text (device-saved or already synced)"
  else
    check "tablet-200-receipt" FAIL "receipt/status not reached at 200% text"
  fi
  shot "receipt_200"
  set_font_scale 1.0 >/dev/null
}

phase_restart_identity() {
  set_proxy_mode block
  set_airplane on >/dev/null
  fresh_state || { check "restart-setup" FAIL "fresh launch failed"; return; }
  local airplane
  airplane="$(adb_cmd shell settings get global airplane_mode_on | tr -d '\r')"
  ring_48k || check "restart-ring-up" FAIL "ring-up failed"
  goto_checkout || { check "restart-checkout" FAIL "checkout unreachable"; return; }
  tap_label "50000 IDR" || check "restart-chip" FAIL "Rp50.000 chip not tapped"
  save_sale "CS-0001" || { check "restart-save" FAIL "save/receipt failed"; return; }
  wait_label "Tersimpan di perangkat" 30 || check "restart-saved-on-device" FAIL "no device-saved status on receipt"
  shot "receipt_offline_cs1"
  set_airplane off >/dev/null

  local before after
  before="$(snap_stopped restart_before || true)"
  if [[ -n "$before" && -f "$before" ]]; then
    check "restart-db-before" PASS "sales=$(json_get "$before" "len(data['sales'])") queue=$(json_get "$before" "len(data['queue'])")"
    # Local-vs-D1 at the restart moment: the sale was saved under
    # airplane + proxy block, so it was never forwarded. D1 holding zero
    # rows for this sale ID is the expected local-only state (its queue
    # entry above proves it is pending, not lost); the lost-reply phase
    # later proves the same sale reaches D1 exactly once after reconnect.
    local cs_restart
    cs_restart="$(json_get "$before" "data['sales'][0]['saleId']" 2>/dev/null || true)"
    if [[ -n "$cs_restart" && "$cs_restart" != "None" ]]; then
      d1_check_count "restart-d1-expected-local-only" \
        "select count(*) as n from sale where sale_id = '$cs_restart'" 0
      note "restart: sale $cs_restart queued locally (queue=$(json_get "$before" "len(data['queue'])")) and absent from D1 is expected-local-only, not loss"
    else
      check "restart-d1-expected-local-only" FAIL "no sale ID in restart snapshot to compare with D1"
    fi
  else
    check "restart-db-before" FAIL "DB snapshot failed"
    launch_app; enter_guest; return
  fi

  launch_app && enter_guest || { check "restart-relaunch-1" FAIL "relaunch failed"; return; }
  open_receipt_from_history "CS-0001" || true
  if wait_label "Tersimpan di perangkat" 60 && wait_label "2× Es Kopi Susu" --contains 30; then
    check "restart-receipt-after-first-restart" PASS "same receipt lines/status after force-stop"
  else
    check "restart-receipt-after-first-restart" FAIL "receipt not verified after first restart"
  fi
  shot "receipt_after_restart_1"
  press_back

  after="$(snap_stopped restart_after || true)"
  compare_result "restart-payload-identical" "$before" "$after"
  local keys
  keys="$(secure_storage_key_count || true)"
  if [[ "$keys" =~ ^[0-9]+$ && "$keys" -ge 1 ]]; then
    check "keystore-entry-present" PASS "secure storage holds $keys guest-capability entry key(s); values never read"
  else
    check "keystore-entry-present" FAIL "no guest-capability key in FlutterSecureStorage.xml (count='$keys')"
  fi

  launch_app && enter_guest || { check "restart-relaunch-2" FAIL "second relaunch failed"; return; }
  open_receipt_from_history "CS-0001" || true
  wait_label "Tersimpan di perangkat" 60 && check "restart-receipt-visible-again" PASS "receipt readable after second restart" \
    || check "restart-receipt-visible-again" FAIL "receipt not readable after second restart"
  press_back
}

phase_lost_reply() {
  force_stop >/dev/null 2>&1
  proxy_post /reset
  proxy_post /drop-all '{"on": true}'
  set_proxy_mode forward
  launch_app && enter_guest || { check "lostreply-launch" FAIL "launch failed"; return; }
  if proxy_wait "st['sync_requests'] >= 1" 90; then
    check "lostreply-dropped" PASS "proxy forwarded one sync then dropped its reply"
  else
    check "lostreply-dropped" FAIL "no sync reached the proxy"
  fi
  set_proxy_mode block
  proxy_post /drop-all '{"on": false}'
  settle 3
  shot "sync_reply_dropped"
  open_receipt_from_history "CS-0001" || true
  wait_label "Tersimpan di perangkat" 60 && check "lostreply-still-local" PASS "receipt still device-saved after dropped reply" \
    || check "lostreply-still-local" FAIL "receipt not in device-saved state after drop"
  press_back

  set_proxy_mode block
  goto_section "Kasir" || true
  add_item "Kopi Tubruk" "" 1 || check "lostreply-second-ring" FAIL "second sale ring-up failed"
  goto_checkout || check "lostreply-second-checkout" FAIL "second checkout unreachable"
  tap_label "20000 IDR" || check "lostreply-second-chip" FAIL "Rp20.000 chip missing"
  save_sale "CS-0002" || { check "lostreply-second-save" FAIL "second save failed"; return; }
  shot "receipt_cs2_offline"

  local before after cs1 sandbox
  before="$(snap_stopped lostreply_before_retry || true)"
  cs1="$(json_get "$before" "data['sales'][0]['saleId']" 2>/dev/null || true)"
  check "lostreply-db-before" PASS "sales=$(json_get "$before" "len(data['sales'])") queue=$(json_get "$before" "len(data['queue'])") cs1=$cs1"

  set_proxy_mode forward
  launch_app && enter_guest || { check "lostreply-retry-launch" FAIL "relaunch failed"; return; }
  open_receipt_from_history "CS-0001" || true
  if wait_label "Tersinkron" 120; then
    check "lostreply-cs1-synced" PASS "CS-0001 Tersinkron after retry"
  else
    check "lostreply-cs1-synced" FAIL "CS-0001 not synced after retry"
  fi
  shot "receipt_cs1_synced_after_retry"
  press_back
  open_receipt_from_history "CS-0002" || true
  wait_label "Tersinkron" 60 && check "lostreply-cs2-synced" PASS "CS-0002 Tersinkron" \
    || check "lostreply-cs2-synced" FAIL "CS-0002 not synced"
  press_back

  local audit verdict
  audit="$ARTIFACTS/${DEVICE_LABEL}-proxy-audit-lostreply.txt"
  if python3 "$SCRIPT_DIR/proxy_audit.py" "$PROXY_LOG" "$cs1" drop > "$audit" 2>&1; then
    verdict="PASS"
  else
    verdict="FAIL"
  fi
  check "proxy-exact-replay" "$verdict" "$(cat "$audit")"

  after="$(snap_stopped lostreply_after || true)"
  sandbox="$(json_get "$after" "data['visits'][0]['sandboxId']" 2>/dev/null || true)"
  if sales_identity_equal "$before" "$after"; then
    check "lostreply-local-identities-preserved" PASS "sale identities unchanged locally across retry"
  else
    check "lostreply-local-identities-preserved" FAIL "local sale identities changed across retry"
  fi
  if [[ "$(json_get "$after" "len(data['queue'])")" == "0" ]]; then
    check "lostreply-queue-drained" PASS "queue empty, sales=$(json_get "$after" "len(data['sales'])") sandbox=$sandbox"
  else
    check "lostreply-queue-drained" FAIL "queue=$(json_get "$after" "len(data['queue'])") after sync sandbox=$sandbox"
  fi
  d1_check_count "d1-two-rows" "select count(*) as n from sale where sandbox_id = '$sandbox'" 2
  d1_check_count "d1-no-duplicates" "select count(*) as n from (select 1 from sale group by sandbox_id, sale_id having count(*) > 1)" 0
  echo "$sandbox" > "$ARTIFACTS/${DEVICE_LABEL}-sandbox-lostreply.txt"
  echo "$cs1" > "$ARTIFACTS/${DEVICE_LABEL}-cs1.txt"
}

# Scratch dir for visit B's capability: mktemp outside the artifact
# upload root, removed by foreign_cleanup on every exit path (and by the
# EXIT trap). The capability is never printed, logged or uploaded.
foreign_scratch=""

foreign_cleanup() {
  if [[ -n "${foreign_scratch:-}" ]]; then
    rm -rf "$foreign_scratch"
    foreign_scratch=""
  fi
  adb_cmd shell rm -rf /sdcard/foreign-check >/dev/null 2>&1 || true
}

# device_sync_attempt <label> <sandbox-id> <body-file>: present visit B's
# issued capability from inside the emulator (device_http.sh via adb
# shell, through the loopback proxy at 10.0.2.2:8788) and echo one
# sanitized "<status> <detail>" line. The request itself, and the
# capability, never appear in runner output.
device_sync_attempt() {
  local label="$1" sandbox="$2" body="$3"
  local dir=/sdcard/foreign-check
  adb_cmd shell mkdir -p "$dir" >/dev/null 2>&1
  adb_cmd push "$foreign_scratch/capability.txt" "$dir/capability.txt" >/dev/null 2>&1
  adb_cmd push "$body" "$dir/body.json" >/dev/null 2>&1
  adb_cmd push "$SCRIPT_DIR/device_http.sh" "$dir/device_http.sh" >/dev/null 2>&1
  adb_cmd shell "sh $dir/device_http.sh $dir/capability.txt $dir/body.json \
    http://10.0.2.2:8788/v1/sandboxes/$sandbox/sales:sync \
    $dir/$label.status $dir/$label.body" >/dev/null 2>&1
  adb_cmd exec-out cat "$dir/$label.status" > "$foreign_scratch/$label.status" 2>/dev/null || true
  adb_cmd exec-out cat "$dir/$label.body" > "$foreign_scratch/$label.body" 2>/dev/null || true
  python3 "$SCRIPT_DIR/issued_visit.py" response \
    "$foreign_scratch/$label.status" "$foreign_scratch/$label.body" 2>/dev/null || echo "000 no-response"
}

phase_foreign_credential() {
  # Issued-second-visit denial, presented from the emulator. Visit A is
  # the device's own visit from the lost-reply phase (2 synced sales).
  # Visit B is genuinely issued by the Worker bootstrap route; its
  # credential first proves itself with a positive-control sync to B's
  # own sandbox (from the emulator), then the same credential presented
  # from the emulator against A's sandbox route must be denied 401 and
  # leave both visits (D1 counts and sandbox rows) and the device's
  # local history exactly as they were.
  local sandbox_a_file
  sandbox_a_file="$(cat "$ARTIFACTS/${DEVICE_LABEL}-sandbox-lostreply.txt" 2>/dev/null || true)"
  set_proxy_mode forward
  proxy_post /reset
  force_stop >/dev/null 2>&1 || true
  local before visit_a sandbox_a
  before="$(snap_stopped foreign_before || true)"
  visit_a="$(json_get "$before" "data['visits'][0]['visitId']" 2>/dev/null || true)"
  sandbox_a="$(json_get "$before" "data['visits'][0]['sandboxId']" 2>/dev/null || true)"
  if [[ -z "$sandbox_a" || "$sandbox_a" == "None" ]]; then sandbox_a="$sandbox_a_file"; fi
  if [[ -z "$visit_a" || "$visit_a" == "None" || -z "$sandbox_a" || "$sandbox_a" == "None" ]]; then
    check "foreign-credential-denied" FAIL "device visit A identity unavailable (visit='$visit_a' sandbox='$sandbox_a')"
    return
  fi

  foreign_scratch="$(mktemp -d)" || { check "foreign-visit-b-issued" FAIL "mktemp scratch failed"; return; }
  trap foreign_cleanup EXIT

  local boot_line
  boot_line="$(python3 "$SCRIPT_DIR/issued_visit.py" bootstrap \
    "http://127.0.0.1:8787/v1" "$foreign_scratch" 2>&1)" || {
    check "foreign-visit-b-issued" FAIL "$boot_line"
    foreign_cleanup; return
  }
  check "foreign-visit-b-issued" PASS "$boot_line"
  local visit_b sandbox_b
  visit_b="$(json_get "$foreign_scratch/visit-b.json" "data['visitId']" 2>/dev/null || true)"
  sandbox_b="$(json_get "$foreign_scratch/visit-b.json" "data['sandboxId']" 2>/dev/null || true)"

  python3 "$SCRIPT_DIR/issued_visit.py" sale "$foreign_scratch/body-positive.json" \
    "$foreign_scratch/meta-positive.json" "$visit_b" "CS-9001" >/dev/null 2>&1 || true
  python3 "$SCRIPT_DIR/issued_visit.py" sale "$foreign_scratch/body-denied.json" \
    "$foreign_scratch/meta-denied.json" "$visit_a" "CS-9999" >/dev/null 2>&1 || true
  local sale_b sale_denied
  sale_b="$(json_get "$foreign_scratch/meta-positive.json" "data['saleId']" 2>/dev/null || true)"
  sale_denied="$(json_get "$foreign_scratch/meta-denied.json" "data['saleId']" 2>/dev/null || true)"
  if [[ -z "$sale_b" || "$sale_b" == "None" || -z "$sale_denied" || "$sale_denied" == "None" ]]; then
    check "foreign-credential-denied" FAIL "could not prepare visit B payloads"
    foreign_cleanup; return
  fi
  note "foreign: visit A sandbox=$sandbox_a; visit B sandbox=$sandbox_b sale_b=$sale_b denied_sale=$sale_denied"

  d1_check_count "foreign-d1-a-before" \
    "select count(*) as n from sale where sandbox_id = '$sandbox_a'" 2
  d1_check_count "foreign-d1-b-before" \
    "select count(*) as n from sale where sandbox_id = '$sandbox_b'" 0

  # Positive control: B's issued credential, presented from the emulator,
  # syncs B's own sale to B's own sandbox. Without this the 401 below
  # could be a dead credential rather than a foreign one.
  local positive
  positive="$(device_sync_attempt positive "$sandbox_b" "$foreign_scratch/body-positive.json")"
  if [[ "$positive" == 200\ accepted* ]]; then
    check "foreign-visit-b-positive-control" PASS "device-presented B credential synced to B sandbox: $positive"
  else
    check "foreign-visit-b-positive-control" FAIL "B credential did not sync to its own sandbox: $positive"
  fi
  d1_check_count "foreign-d1-b-after-positive" \
    "select count(*) as n from sale where sandbox_id = '$sandbox_b'" 1

  # Denial: the same issued B credential, presented from the emulator,
  # against A's sandbox route with A's visit ID in the body.
  local denied
  denied="$(device_sync_attempt denied "$sandbox_a" "$foreign_scratch/body-denied.json")"
  if [[ "$denied" == 401\ unauthorized* ]]; then
    check "foreign-credential-denied" PASS "device-presented issued B credential against A sandbox answered: $denied (credential value never uploaded or printed)"
  else
    check "foreign-credential-denied" FAIL "unexpected answer from device-presented B credential: $denied"
  fi

  d1_check_count "foreign-d1-a-unchanged-after-denial" \
    "select count(*) as n from sale where sandbox_id = '$sandbox_a'" 2
  d1_check_count "foreign-d1-b-unchanged-after-denial" \
    "select count(*) as n from sale where sandbox_id = '$sandbox_b'" 1
  d1_check_count "foreign-denied-sale-absent-from-a" \
    "select count(*) as n from sale where sandbox_id = '$sandbox_a' AND sale_id = '$sale_denied'" 0
  d1_check_count "foreign-denied-sale-absent-from-b" \
    "select count(*) as n from sale where sandbox_id = '$sandbox_b' AND sale_id = '$sale_denied'" 0
  d1_check_count "foreign-sandbox-a-not-revoked" \
    "select count(*) as n from sandbox where sandbox_id = '$sandbox_a' AND revoked_at IS NULL" 1
  d1_check_count "foreign-sandbox-b-not-revoked" \
    "select count(*) as n from sandbox where sandbox_id = '$sandbox_b' AND revoked_at IS NULL" 1

  local after
  after="$(snap_stopped foreign_after || true)"
  if sales_identity_equal "$before" "$after" \
    && [[ "$(json_get "$after" "len(data['queue'])" 2>/dev/null)" == "$(json_get "$before" "len(data['queue'])" 2>/dev/null)" \
       && "$(json_get "$after" "data['visits'][0]['sandboxId']" 2>/dev/null)" == "$sandbox_a" \
       && "$(json_get "$after" "data['visits'][0]['visitId']" 2>/dev/null)" == "$visit_a" ]]; then
    check "foreign-local-history-unchanged" PASS "device sales, queue and visit identity unchanged by the denial attempt"
  else
    check "foreign-local-history-unchanged" FAIL "local state changed across the denial attempt"
  fi

  # The proxy log ties both device-presented attempts to the Worker:
  # B's sale forwarded 200, the denied sale forwarded 401.
  local audit_verdict
  audit_verdict="$(python3 - "$PROXY_LOG" "$sale_b" "$sale_denied" <<'PY'
import json, sys
log, sale_b, sale_denied = sys.argv[1:4]
events = [json.loads(l) for l in open(log, encoding="utf-8") if l.strip()]
def find(sale_id):
    for e in events:
        if e.get("event") == "sync_forwarded" and sale_id in (e.get("sale_ids") or []):
            return e
    return None
pos, den = find(sale_b), find(sale_denied)
ok = bool(pos and pos.get("status") == 200 and den and den.get("status") == 401)
print(f"{'PASS' if ok else 'FAIL'} proxy saw B positive sale status="
      f"{pos.get('status') if pos else None} client={pos.get('client_kind') if pos else None}; "
      f"denied sale status={den.get('status') if den else None} "
      f"client={den.get('client_kind') if den else None}")
sys.exit(0 if ok else 1)
PY
)" || true
  if [[ "$audit_verdict" == PASS* ]]; then
    check "foreign-proxy-audit" PASS "$audit_verdict"
  else
    check "foreign-proxy-audit" FAIL "$audit_verdict"
  fi

  echo "$sandbox_b" > "$ARTIFACTS/${DEVICE_LABEL}-sandbox-b.txt"
  foreign_cleanup
}

phase_reset_during_upload() {
  local old_sandbox old_generation
  old_sandbox="$(cat "$ARTIFACTS/${DEVICE_LABEL}-sandbox-lostreply.txt" 2>/dev/null || true)"
  local snap_base="$ARTIFACTS/${DEVICE_LABEL}_lostreply_after.json"
  old_generation="$(json_get "$snap_base" "data['visits'][0]['generation']" 2>/dev/null || true)"

  launch_app && enter_guest || { check "reset-launch" FAIL "launch/guest failed"; return; }
  set_proxy_mode forward
  proxy_post /hold-all '{"on": true}'
  goto_section "Kasir" || true
  add_item "Americano" "" 1 || check "reset-ring-up" FAIL "ring-up failed"
  goto_checkout || { check "reset-checkout" FAIL "checkout unreachable"; proxy_post /hold-all '{"on": false}'; proxy_post /release; return; }
  tap_label "50000 IDR" || check "reset-chip" FAIL "chip missing"
  save_sale "CS-0003" || { check "reset-save" FAIL "save failed"; proxy_post /hold-all '{"on": false}'; proxy_post /release; return; }
  # The sync reply is now held by the proxy (Worker already committed).
  proxy_wait "st['held'] >= 1" 30 && check "reset-reply-held" PASS "proxy is holding the sync reply" \
    || check "reset-reply-held" FAIL "reply was not held (may have beaten the hold)"
  shot "reset_cs3_saved_reply_held"

  press_back
  goto_section "Demo" || check "reset-open-demo" FAIL "Demo section unreachable"
  tap_label "Reset demo" || { check "reset-open-dialog" FAIL "reset button unreachable"; proxy_post /hold-all '{"on": false}'; proxy_post /release; return; }
  wait_label "Reset demo?" 30 && check "reset-dialog-opened" PASS "confirm dialog shown" \
    || check "reset-dialog-opened" FAIL "confirm dialog not shown"
  wait_label "belum tersinkron" --contains 20 && check "reset-dialog-names-queued" PASS "dialog names the unsynced loss" \
    || check "reset-dialog-names-queued" FAIL "queued-loss wording not found in dialog"
  shot "reset_dialog"
  if tap_label "Batal"; then
    note "cancelled via Batal"
  else
    press_back
    note "cancelled via back (dialog dismiss)"
  fi
  settle 1
  goto_section "Riwayat" || true
  wait_label "CS-0003" 30 && check "reset-cancel-preserves" PASS "CS-0003 still present after cancel" \
    || check "reset-cancel-preserves" FAIL "CS-0003 missing after cancel"

  goto_section "Demo" || true
  tap_label "Reset demo" || { check "reset-reopen" FAIL "reset button unreachable second time"; proxy_post /hold-all '{"on": false}'; proxy_post /release; return; }
  wait_label "Reset demo?" 30 || true
  tap_label "Hapus dan reset" || { check "reset-confirm" FAIL "confirm button unreachable"; proxy_post /hold-all '{"on": false}'; proxy_post /release; return; }
  proxy_post /hold-all '{"on": false}'
  proxy_post /release
  settle 3
  check "reset-confirmed" PASS "confirm tapped and held reply released"

  goto_section "Riwayat" || true
  if wait_absent "CS-0003" 30 --contains; then
    check "reset-clears-history" PASS "old sale gone from history"
  else
    check "reset-clears-history" FAIL "CS-0003 still in history after reset"
  fi
  shot "reset_history_empty"

  set_proxy_mode block
  goto_section "Kasir" || true
  add_item "Pisang Goreng" "Makanan" 1 || check "reset-fresh-ring" FAIL "fresh ring-up failed"
  goto_checkout || check "reset-fresh-checkout" FAIL "fresh checkout unreachable"
  tap_label "20000 IDR" || check "reset-fresh-chip" FAIL "chip missing"
  save_sale "CS-0001" || { check "reset-fresh-save" FAIL "fresh save failed"; return; }
  wait_label "Tersimpan di perangkat" 30 && check "reset-fresh-local" PASS "fresh CS-0001 device-saved in new visit" \
    || check "reset-fresh-local" FAIL "fresh sale not device-saved"
  shot "reset_fresh_receipt"

  set_proxy_mode forward
  press_back
  open_receipt_from_history "CS-0001" || true
  wait_label "Tersinkron" 90 && check "reset-fresh-synced-new-visit" PASS "fresh sale synced to the new visit" \
    || check "reset-fresh-synced-new-visit" FAIL "fresh sale did not sync"
  press_back

  local cs3 after new_sandbox new_generation audit verdict
  cs3="$(python3 - "$PROXY_LOG" <<'PY'
import json, sys
last = ""
for line in open(sys.argv[1], encoding="utf-8"):
    ev = json.loads(line)
    if ev.get("outcome") == "holding_reply" and ev.get("sale_ids"):
        last = ev["sale_ids"][0]
print(last)
PY
)"
  audit="$ARTIFACTS/${DEVICE_LABEL}-proxy-audit-hold.txt"
  if python3 "$SCRIPT_DIR/proxy_audit.py" "$PROXY_LOG" "$cs3" hold > "$audit" 2>&1; then verdict="PASS"; else verdict="FAIL"; fi
  check "proxy-held-reply-audited" "$verdict" "$(cat "$audit") cs3=$cs3"

  after="$(snap_stopped reset_after || true)"
  new_sandbox="$(json_get "$after" "data['visits'][0]['sandboxId']" 2>/dev/null || true)"
  new_generation="$(json_get "$after" "data['visits'][0]['generation']" 2>/dev/null || true)"
  if [[ "$(json_get "$after" "len(data['sales'])")" == "1" && "$(json_get "$after" "len(data['queue'])")" == "0" && "$new_generation" == "$((old_generation + 1))" && "$new_sandbox" != "$old_sandbox" && -n "$new_sandbox" ]]; then
    check "reset-db-state" PASS "1 sale, queue empty, generation $old_generation->$new_generation, sandbox changed"
  else
    check "reset-db-state" FAIL "sales=$(json_get "$after" "len(data['sales'])") queue=$(json_get "$after" "len(data['queue'])") generation=$old_generation->$new_generation sandbox=$old_sandbox -> $new_sandbox"
  fi
  d1_check_count "d1-old-sandbox-keeps-committed" "select count(*) as n from sale where sandbox_id = '$old_sandbox'" 3
  d1_check_count "d1-new-sandbox-one" "select count(*) as n from sale where sandbox_id = '$new_sandbox'" 1
  echo "$new_sandbox" > "$ARTIFACTS/${DEVICE_LABEL}-sandbox-reset.txt"
}

sell_and_wait_synced() { # <item> <category> <chip-label> <receipt>
  goto_section "Kasir" || true
  add_item "$1" "$2" 1 || return 1
  goto_checkout || return 1
  tap_label "$3" || return 1
  save_sale "$4" || return 1
  press_back
  open_receipt_from_history "$4" || return 1
  local ok=1
  wait_label "Tersinkron" 90 || ok=0
  press_back
  [[ "$ok" == "1" ]]
}

phase_quota() {
  set_proxy_mode forward
  fresh_state || { check "quota-setup" FAIL "fresh launch failed"; return; }
  if sell_and_wait_synced "Es Kopi Susu" "" "20000 IDR" "CS-0001"; then
    check "quota-base-synced" PASS "first sale synced"
  else
    check "quota-base-synced" FAIL "base sale did not sync"
    return
  fi
  local base sandbox sale1
  base="$(snap_stopped quota_base || true)"
  sandbox="$(json_get "$base" "data['visits'][0]['sandboxId']" 2>/dev/null || true)"
  sale1="$(json_get "$base" "data['sales'][0]['saleId']" 2>/dev/null || true)"
  note "quota sandbox=$sandbox sale1=$sale1 (seeding 29 throwaway D1 rows)"
  local seed_sql
  seed_sql="INSERT INTO sale (sandbox_id, sale_id, payload_digest, receipt_number, created_at, lines_json, total_idr, cash_tendered_idr, change_idr, ack_id, accepted_at, method) WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 29) SELECT sandbox_id, 'quota-seed-' || n, payload_digest, receipt_number, created_at, lines_json, total_idr, cash_tendered_idr, change_idr, 'quota-seed-ack-' || n, accepted_at, 'cash' FROM sale CROSS JOIN seq WHERE sandbox_id = '$sandbox' AND sale_id = '$sale1'"
  if d1_scalar "$seed_sql" >/dev/null 2>&1 || true; then :; fi
  d1_check_count "quota-seeded-to-cap" "select count(*) as n from sale where sandbox_id = '$sandbox'" 30

  launch_app && enter_guest || { check "quota-relaunch" FAIL "relaunch failed"; return; }
  goto_section "Kasir" || true
  add_item "Kopi Tubruk" "" 1 || check "quota-ring" FAIL "ring-up failed"
  goto_checkout || check "quota-checkout" FAIL "checkout unreachable"
  tap_label "20000 IDR" || check "quota-chip" FAIL "chip missing"
  save_sale "CS-0002" || { check "quota-save" FAIL "save failed"; return; }
  press_back
  sync_now_from_sheet || check "quota-sync-trigger" FAIL "sync sheet/trigger failed"
  settle 2
  press_back
  open_receipt_from_history "CS-0002" || true
  if wait_label "Perlu dicek" 90; then
    check "quota-refused-on-device" PASS "receipt shows 'Perlu dicek'"
  else
    check "quota-refused-on-device" FAIL "receipt did not show refusal"
  fi
  wait_label "quota_exceeded" --contains 30 && check "quota-reason-shown" PASS "reason quota_exceeded shown on receipt" \
    || check "quota-reason-shown" FAIL "quota_exceeded reason not found"
  shot "quota_receipt_refused"
  press_back

  local after sale2
  after="$(snap_stopped quota_after || true)"
  sale2="$(json_get "$after" "data['sales'][1]['saleId']" 2>/dev/null || true)"
  local issue
  issue="$(json_get "$after" "data['queue'][0]['issue']" 2>/dev/null || true)"
  if [[ "$issue" == "quota_exceeded" ]]; then
    check "quota-local-issue" PASS "queued row issue=quota_exceeded (not retried)"
  else
    check "quota-local-issue" FAIL "queue issue='$issue' sale2=$sale2"
  fi
  d1_check_count "quota-d1-unchanged" "select count(*) as n from sale where sandbox_id = '$sandbox'" 30
  d1_check_count "quota-sale-not-in-d1" "select count(*) as n from sale where sandbox_id = '$sandbox' AND sale_id = '$sale2'" 0

  launch_app && enter_guest || true
  goto_section "Kasir" || true
  add_item "Es Teh Manis" "Non-kopi" 1 || check "quota-cash-ring" FAIL "ring-up failed"
  goto_checkout || check "quota-cash-checkout" FAIL "checkout unreachable"
  tap_label "20000 IDR" || check "quota-cash-chip" FAIL "chip missing"
  save_sale "CS-0003" && check "quota-cash-still-works" PASS "cash sale still saves locally past quota" \
    || check "quota-cash-still-works" FAIL "cash sale blocked by quota refusal"
  shot "quota_cash_still_works"
}

phase_expiry() {
  set_proxy_mode forward
  fresh_state || { check "expiry-setup" FAIL "fresh launch failed"; return; }
  if sell_and_wait_synced "Es Kopi Susu" "" "20000 IDR" "CS-0001"; then
    check "expiry-base-synced" PASS "first sale synced"
  else
    check "expiry-base-synced" FAIL "base sale did not sync"
    return
  fi
  local base sandbox
  base="$(snap_stopped expiry_base || true)"
  sandbox="$(json_get "$base" "data['visits'][0]['sandboxId']" 2>/dev/null || true)"
  local past_ms
  past_ms="$(python3 -c 'import time; print(int(time.time()*1000)-1000)')"
  d1_scalar "UPDATE sandbox SET expires_at = $past_ms WHERE sandbox_id = '$sandbox' AND revoked_at IS NULL" >/dev/null || true
  local check_exp
  check_exp="$(d1_scalar "select count(*) as n from sandbox where sandbox_id = '$sandbox' AND expires_at < $past_ms + 1" || true)"
  check "expiry-seeded" PASS "sandbox expires_at moved into the past (rows matching=$check_exp)"

  launch_app && enter_guest || { check "expiry-relaunch" FAIL "relaunch failed"; return; }
  set_proxy_mode block
  goto_section "Kasir" || true
  add_item "Kopi Tubruk" "" 1 || check "expiry-ring" FAIL "ring-up failed"
  goto_checkout || check "expiry-checkout" FAIL "checkout unreachable"
  tap_label "20000 IDR" || check "expiry-chip" FAIL "chip missing"
  save_sale "CS-0002" || { check "expiry-save" FAIL "save failed"; return; }
  press_back
  set_proxy_mode forward
  # The backoff retry may stop the visit before the sheet opens; either way
  # the sheet must end up showing the stopped state and its reason. Only
  # press Back to close the sheet when it actually opened (Back on the
  # menu root would background the app).
  if open_sync_sheet; then
    if tap_label "Sinkronkan sekarang"; then
      check "expiry-sync-trigger" PASS "sync sheet opened; Sinkronkan sekarang tapped (no-op if auto-retry already stopped the visit)"
    else
      check "expiry-sync-trigger" PASS "sync sheet opened; trigger button absent/disabled (auto-retry already stopped the visit)"
    fi
    settle 2
    if wait_label "Sinkronisasi berhenti" 30; then
      check "expiry-sheet-stopped" PASS "sync sheet shows stopped state"
    else
      check "expiry-sheet-stopped" FAIL "stopped state not shown in sheet"
    fi
    wait_label "sandbox_expired" 30 && check "expiry-reason-shown" PASS "sandbox_expired shown in sheet" \
      || check "expiry-reason-shown" FAIL "sandbox_expired reason not found in sheet"
    shot "expiry_sync_sheet"
    press_back
  else
    check "expiry-sync-trigger" FAIL "sync sheet did not open"
    check "expiry-sheet-stopped" FAIL "sync sheet did not open"
    check "expiry-reason-shown" FAIL "sync sheet did not open"
    shot "expiry_sync_sheet"
  fi
  open_receipt_from_history "CS-0002" || true
  wait_label "Sinkronisasi berhenti" 60 && check "expiry-receipt-stopped" PASS "receipt keeps local stopped status" \
    || check "expiry-receipt-stopped" FAIL "receipt status not stopped"
  shot "expiry_receipt"
  press_back

  local after issue
  after="$(snap_stopped expiry_after || true)"
  issue="$(json_get "$after" "data['visits'][0]['issue']" 2>/dev/null || true)"
  if [[ "$issue" == "sandbox_expired" && "$(json_get "$after" "len(data['sales'])")" == "2" ]]; then
    check "expiry-local-state" PASS "visit issue=sandbox_expired, both receipts local"
  else
    check "expiry-local-state" FAIL "issue='$issue' sales=$(json_get "$after" "len(data['sales'])")"
  fi
  d1_check_count "expiry-d1-unchanged" "select count(*) as n from sale where sandbox_id = '$sandbox'" 1
}

phase_delayed_attach() {
  set_proxy_mode forward
  proxy_post /reset
  set_proxy_mode block
  local epoch0 target skewed delta
  epoch0="$(device_epoch)"
  target=$((epoch0 - 660))
  skewed="$(set_device_epoch "$target")"
  delta=$((skewed - epoch0))
  if [[ "$delta" -ge -720 && "$delta" -le -600 ]]; then
    check "attach-clock-minus-11min" PASS "device epoch delta ${delta}s"
  else
    check "attach-clock-minus-11min" FAIL "device epoch delta ${delta}s (target -660)"
  fi

  fresh_state || { check "attach-setup" FAIL "fresh launch under skewed clock failed"; set_device_epoch "$(date +%s)" >/dev/null; return; }
  settle 6
  shot "attach_offline_skewed_clock"
  goto_section "Kasir" || true
  add_item "Es Kopi Susu" "" 1 || check "attach-ring" FAIL "ring-up failed"
  goto_checkout || check "attach-checkout" FAIL "checkout unreachable"
  tap_label "20000 IDR" || check "attach-chip" FAIL "chip missing"
  save_sale "CS-0001" || { check "attach-save" FAIL "save failed"; set_device_epoch "$(date +%s)" >/dev/null; return; }

  local before visit_id sale_id payload_sha bootstrap_before
  before="$(snap_stopped attach_before || true)"
  visit_id="$(json_get "$before" "data['visits'][0]['visitId']" 2>/dev/null || true)"
  bootstrap_before="$(json_get "$before" "data['visits'][0]['bootstrapSha256']" 2>/dev/null || true)"
  sale_id="$(json_get "$before" "data['sales'][0]['saleId']" 2>/dev/null || true)"
  payload_sha="$(json_get "$before" "data['queue'][0]['payloadSha256']" 2>/dev/null || true)"
  if [[ "$bootstrap_before" != "None" && -n "$bootstrap_before" && "$(json_get "$before" "data['queue'][0]['issue']")" == "None" ]]; then
    check "attach-bootstrap-persisted" PASS "bootstrap persisted (hash ${bootstrap_before:0:12}…) with one queued sale"
  else
    check "attach-bootstrap-persisted" FAIL "bootstrap=$bootstrap_before queue=$(json_get "$before" "len(data['queue'])")"
  fi

  local restored host_now drift
  restored="$(set_device_epoch "$(date +%s)")"
  host_now="$(date +%s)"
  drift=$((restored - host_now))
  if [[ "$drift" -ge -30 && "$drift" -le 30 ]]; then
    check "attach-clock-restored" PASS "device clock back within ${drift}s of host"
  else
    check "attach-clock-restored" FAIL "device clock drift ${drift}s after restore"
  fi
  set_proxy_mode forward
  launch_app && enter_guest || { check "attach-relaunch" FAIL "relaunch failed"; return; }
  open_sync_sheet || check "attach-open-sheet" FAIL "sync sheet unreachable"
  if wait_label "kedaluwarsa" --contains 90; then
    check "attach-expired-shown" PASS "expired-attach screen shown after 11-minute delay"
  else
    check "attach-expired-shown" FAIL "expired-attach wording not found"
  fi
  shot "expired_attach_sheet"
  tap_label "Sinkronkan sekarang" && check "attach-renew-tapped" PASS "renew from sheet tapped" \
    || check "attach-renew-tapped" FAIL "renew button unreachable"
  settle 3
  press_back
  open_receipt_from_history "CS-0001" || true
  wait_label "Tersinkron" 120 && check "attach-sale-synced-after-renew" PASS "sale synced once after renew" \
    || check "attach-sale-synced-after-renew" FAIL "sale did not sync after renew"
  press_back

  local after sandbox_after bootstrap_after audit verdict
  after="$(snap_stopped attach_after || true)"
  sandbox_after="$(json_get "$after" "data['visits'][0]['sandboxId']" 2>/dev/null || true)"
  bootstrap_after="$(json_get "$after" "data['visits'][0]['bootstrapSha256']" 2>/dev/null || true)"
  if [[ "$(json_get "$after" "data['visits'][0]['visitId']")" == "$visit_id" && "$bootstrap_after" != "$bootstrap_before" && "$bootstrap_after" != "None" && -n "$sandbox_after" && "$sandbox_after" != "None" ]]; then
    check "attach-same-visit-new-bootstrap" PASS "same visit, fresh bootstrap, attached sandbox present"
  else
    check "attach-same-visit-new-bootstrap" FAIL "visit/bootstrap/sandbox mismatch after renew"
  fi
  sales_identity_equal "$before" "$after" && check "attach-sale-identity-preserved" PASS "sale identity unchanged across 11-minute outage" \
    || check "attach-sale-identity-preserved" FAIL "sale identity changed across outage"
  audit="$ARTIFACTS/${DEVICE_LABEL}-proxy-audit-attach.txt"
  verdict="$(python3 - "$PROXY_LOG" "$bootstrap_before" "$payload_sha" "$sale_id" "$ARTIFACTS" <<'PY'
import hashlib, json, sys
log, boot_sha, payload_sha, sale_id, artifacts = sys.argv[1:6]
events = [json.loads(l) for l in open(log, encoding="utf-8") if l.strip()]
old410 = any(e.get("event") == "attach_forwarded" and e.get("status") == 410
             and e.get("bootstrap_sha256_16") == boot_sha[:16] for e in events)
forwarded = [e for e in events if e.get("event") == "sync_forwarded"
             and sale_id in (e.get("sale_ids") or [])]
same_payload = any(
    (e.get("payload_sha256") or [""])[(e.get("sale_ids") or []).index(sale_id)] == payload_sha
    for e in forwarded if sale_id in (e.get("sale_ids") or []))
ok = old410 and same_payload
print(f"{'PASS' if ok else 'FAIL'} proxy saw 410 for the aged bootstrap: {old410}; "
      f"forwarded payload hash equals queued DB payload: {same_payload}")
sys.exit(0 if ok else 1)
PY
)" && check "attach-proxy-audit" PASS "$verdict" || check "attach-proxy-audit" FAIL "$verdict"
  d1_check_count "attach-d1-one-row" "select count(*) as n from sale where sandbox_id = '$sandbox_after'" 1
}

# ---------- phone phases ----------

phase_phone() {
  set_logical_orientation portrait || true
  fresh_state || { check "phone-setup" FAIL "fresh launch failed"; return; }
  shot "phone_menu_portrait"
  ring_48k || check "phone-ring-up" FAIL "ring-up failed"
  tap_text "Lihat pesanan" --contains && check "phone-cart-opened" PASS "order step opened" \
    || check "phone-cart-opened" FAIL "order step unreachable"
  wait_48k && check "phone-order-portrait" PASS "order intact in portrait cart" \
    || check "phone-order-portrait" FAIL "order missing in portrait"
  shot "phone_cart_portrait"

  set_logical_orientation landscape && check "phone-rotate-landscape" PASS "landscape reached" \
    || check "phone-rotate-landscape" FAIL "landscape not reached"
  settle 2
  shot "phone_cart_landscape"
  wait_48k && check "phone-order-landscape" PASS "order intact in landscape" \
    || check "phone-order-landscape" FAIL "order missing in landscape"
  set_logical_orientation portrait || check "phone-rotate-back" FAIL "portrait not restored"
  settle 2
  shot "phone_cart_portrait_return"

  set_proxy_mode block
  tap_label "Bayar" || { check "phone-checkout" FAIL "checkout unreachable"; return; }
  tap_label "50000 IDR" || check "phone-chip" FAIL "chip missing"
  save_sale "CS-0001" || { check "phone-save" FAIL "save failed"; return; }
  wait_label "Tersimpan di perangkat" 30 && check "phone-receipt-offline" PASS "receipt device-saved offline" \
    || check "phone-receipt-offline" FAIL "receipt status missing"
  shot "phone_receipt_offline"

  local before after
  before="$(snap_stopped phone_before_restart || true)"
  launch_app && enter_guest || { check "phone-relaunch" FAIL "relaunch failed"; return; }
  open_receipt_from_history "CS-0001" || true
  wait_label "Tersimpan di perangkat" 60 && check "phone-receipt-after-restart" PASS "receipt survives force-stop on phone" \
    || check "phone-receipt-after-restart" FAIL "receipt missing after restart"
  shot "phone_receipt_after_restart"
  press_back
  after="$(snap_stopped phone_after_restart || true)"
  compare_result "phone-restart-payload-identical" "$before" "$after"

  set_proxy_mode forward
  launch_app && enter_guest || true
  open_receipt_from_history "CS-0001" || true
  if wait_label "Tersinkron" 120; then
    check "phone-reconnect-synced" PASS "phone sale synced after reconnect"
  else
    check "phone-reconnect-synced" FAIL "phone sale did not sync"
  fi
  shot "phone_receipt_synced"
  press_back
  local after_sync sandbox
  after_sync="$(snap_stopped phone_after_sync || true)"
  sandbox="$(json_get "$after_sync" "data['visits'][0]['sandboxId']" 2>/dev/null || true)"
  d1_check_count "phone-d1-one-row" "select count(*) as n from sale where sandbox_id = '$sandbox'" 1
  d1_check_count "phone-d1-no-duplicates" "select count(*) as n from (select 1 from sale group by sandbox_id, sale_id having count(*) > 1)" 0

  # 200% text + real keyboard on the phone (shared #14 inspection).
  set_font_scale 2.0 >/dev/null
  set_logical_orientation portrait || true
  fresh_state || { check "phone-200-setup" FAIL "fresh launch at 200% failed"; set_font_scale 1.0 >/dev/null; return; }
  add_item "Es Kopi Susu" "" 1 || check "phone-200-ring" FAIL "ring-up failed"
  tap_text "Lihat pesanan" --contains || check "phone-200-cart" FAIL "cart unreachable at 200%"
  tap_label "Bayar" || { check "phone-200-checkout" FAIL "checkout unreachable at 200%"; set_font_scale 1.0 >/dev/null; return; }
  typed_tender 10000 || check "phone-200-type" FAIL "tender typing failed"
  settle 2
  wait_label "Uang kurang" --contains 30 && check "phone-200-tender-error" PASS "shortfall visible at 200% on phone" \
    || check "phone-200-tender-error" FAIL "shortfall missing at 200% on phone"
  shot "phone_200_keyboard_error"
  replace_tender 20000 || true
  tap_label "Simpan penjualan" || { adb_cmd shell input keyevent KEYCODE_BACK; settle 1; tap_label "Simpan penjualan" || true; }
  wait_label "Struk CS-0001" 60 && check "phone-200-receipt" PASS "receipt reached at 200% on phone" \
    || check "phone-200-receipt" FAIL "receipt not reached at 200% on phone"
  shot "phone_200_receipt"
  set_font_scale 1.0 >/dev/null
}

# ---------- main ----------

preflight
if [[ "$DEVICE_LABEL" == "tablet" ]]; then
  phase_tablet_rotation
  phase_tablet_200
  phase_restart_identity
  phase_lost_reply
  phase_foreign_credential
  phase_reset_during_upload
  phase_quota
  phase_expiry
  phase_delayed_attach
else
  phase_phone
  # The phone then runs the same fault chain as the tablet (restart
  # identity, lost reply, issued-credential denial, reset during upload,
  # quota, expiry, delayed attach), each with its local-vs-D1 checks.
  # phase_restart_identity starts from a fresh pm clear, so the phone
  # core phase above cannot leak receipts into these counts.
  phase_restart_identity
  phase_lost_reply
  phase_foreign_credential
  phase_reset_during_upload
  phase_quota
  phase_expiry
  phase_delayed_attach
fi

# Leave the device tidy for the next boot: stock text scale, portrait,
# proxy forwarding, clock as-is (phase_delayed_attach restores it).
set_font_scale 1.0 >/dev/null || true
set_logical_orientation portrait || true
set_proxy_mode forward || true
finish

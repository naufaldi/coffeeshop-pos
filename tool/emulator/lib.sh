#!/usr/bin/env bash
# Shared helpers for the emulator session scripts (pilot.sh, session.sh).
# Sourced, not executed. Works against any adb-visible emulator: the local
# GitHub runner, Android Studio, or the owner's Windows PC (Git Bash).
#
# Environment:
#   EMULATOR_SERIAL   adb serial (default: the one booted device)
#   EMULATOR_ARTIFACTS  where screenshots/summaries go (default emulator-artifacts)
#   DEVICE_LABEL      tablet|phone, prefixes artifact files (default: device)
#   PKG               application id (default: the POS app)
#
# Safety invariants: nothing here prints a guest capability, an
# Authorization header, a secure-storage value or a full sale payload.
# Database snapshots carry payload SHA-256 hashes, not payloads.

PKG="${PKG:-dev.naufaldi.coffeeshop.coffeeshop_pos}"
ACTIVITY="${ACTIVITY:-$PKG/dev.naufaldi.coffeeshop.coffeeshop_pos.MainActivity}"
ARTIFACTS="${EMULATOR_ARTIFACTS:-$PWD/emulator-artifacts}"
DEVICE_LABEL="${DEVICE_LABEL:-device}"
SUMMARY="$ARTIFACTS/$DEVICE_LABEL-summary.tsv"
HIERARCHY_DIR="$ARTIFACTS/hierarchy"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILS=0
CHECKS=0

adb_cmd() {
  if [[ -n "${EMULATOR_SERIAL:-}" ]]; then
    adb -s "$EMULATOR_SERIAL" "$@"
  else
    adb "$@"
  fi
}

init_artifacts() {
  mkdir -p "$ARTIFACTS" "$HIERARCHY_DIR"
  printf 'check\tverdict\tdetail\n' > "$SUMMARY"
}

# check <name> <PASS|FAIL> [detail...]
check() {
  local name="$1" verdict="$2"
  shift 2
  CHECKS=$((CHECKS + 1))
  if [[ "$verdict" != "PASS" ]]; then
    FAILS=$((FAILS + 1))
  fi
  printf '%s\t%s\t%s\n' "$name" "$verdict" "$*" >> "$SUMMARY"
  echo "[$DEVICE_LABEL] $verdict: $name $*"
}

note() { echo "[$DEVICE_LABEL] $*"; }

finish() {
  echo "[$DEVICE_LABEL] checks=$CHECKS fails=$FAILS summary=$SUMMARY"
  [[ "$FAILS" -eq 0 ]]
}

shot() {
  local name="$1"
  local out="$ARTIFACTS/${DEVICE_LABEL}_${name}.png"
  if adb_cmd exec-out screencap -p > "$out" 2>/dev/null && [[ -s "$out" ]]; then
    note "screenshot $out ($(stat -c%s "$out" 2>/dev/null || stat -f%z "$out") bytes)"
  else
    note "WARN: screenshot failed: $name"
    check "screenshot-$name" FAIL "screencap produced no file"
  fi
}

# dump_ui <name>: fresh uiautomator dump into $HIERARCHY_DIR/<device>_<name>.xml
dump_ui() {
  local name="$1"
  local out="$HIERARCHY_DIR/${DEVICE_LABEL}_${name}.xml"
  adb_cmd shell uiautomator dump /sdcard/window_dump.xml >/dev/null 2>&1
  adb_cmd exec-out cat /sdcard/window_dump.xml > "$out" 2>/dev/null
  [[ -s "$out" ]]
}

# find_tap <query> [extra find_node flags...]: dump, then print "cx cy bounds"
find_tap() {
  local query="$1"
  shift
  local dump="$HIERARCHY_DIR/${DEVICE_LABEL}_probe.xml"
  dump_ui probe || return 1
  python3 "$SCRIPT_DIR/find_node.py" "$dump" "$query" "$@" 2>/dev/null
}

# tap_text <query> [flags]: retry the dump until the node appears, then tap it.
tap_text() {
  local query="$1"
  shift
  local timeout="${TAP_TIMEOUT:-45}"
  local deadline=$((SECONDS + timeout))
  local hit=""
  while [[ $SECONDS -lt $deadline ]]; do
    if hit="$(find_tap "$query" "$@")"; then
      local cx cy
      cx="$(echo "$hit" | cut -d' ' -f1)"
      cy="$(echo "$hit" | cut -d' ' -f2)"
      note "tap '$query' at $cx,$cy"
      adb_cmd shell input tap "$cx" "$cy"
      sleep 1
      return 0
    fi
    sleep 2
  done
  dump_ui "missing_${query//[^A-Za-z0-9]/_}"
  echo "timeout waiting for UI text: $query" >&2
  return 1
}

# wait_text <query> [timeout-seconds] [flags...]: flags and the timeout
# may be given in either order. Returns 0 when the node appears.
wait_text() {
  local query="$1"
  shift
  local timeout=45 flags=()
  local arg
  for arg in "$@"; do
    if [[ "$arg" =~ ^[0-9]+$ ]]; then timeout="$arg"; else flags+=("$arg"); fi
  done
  local deadline=$((SECONDS + timeout))
  while [[ $SECONDS -lt $deadline ]]; do
    if find_tap "$query" ${flags[@]+"${flags[@]}"} >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  dump_ui "wait_missing_${query//[^A-Za-z0-9]/_}"
  return 1
}

launch_app() {
  adb_cmd shell am force-stop "$PKG" >/dev/null 2>&1 || true
  adb_cmd shell am start -W -n "$ACTIVITY" >/dev/null 2>&1
  local deadline=$((SECONDS + 30))
  while [[ $SECONDS -lt $deadline ]]; do
    if [[ -n "$(adb_cmd shell pidof "$PKG" 2>/dev/null)" ]]; then
      sleep 2
      return 0
    fi
    sleep 1
  done
  return 1
}

force_stop() {
  adb_cmd shell am force-stop "$PKG"
  sleep 1
  [[ -z "$(adb_cmd shell pidof "$PKG" 2>/dev/null)" ]]
}

# app_pid: echoes the pid or nothing.
app_pid() { adb_cmd shell pidof "$PKG" 2>/dev/null; }

settle() { sleep "${1:-2}"; }

# db_file: locate the app database on device (first *.sqlite under the app
# data dir). Needs adb root on emulator images.
db_file() {
  adb_cmd shell "find /data/data/$PKG -name '*.sqlite' 2>/dev/null | head -n 1" \
    | tr -d '\r'
}

# pull_db <destdir>: copy db (+wal/shm) out while the app process is stopped.
pull_db() {
  local dest="$1"
  mkdir -p "$dest"
  local db
  db="$(db_file)"
  [[ -n "$db" ]] || { echo "no .sqlite db found under /data/data/$PKG" >&2; return 1; }
  local base
  base="$(basename "$db")"
  rm -f "$dest/$base" "$dest/$base-wal" "$dest/$base-shm"
  adb_cmd exec-out cat "$db" > "$dest/$base" || return 1
  adb_cmd exec-out cat "$db-wal" > "$dest/$base-wal" 2>/dev/null || true
  adb_cmd exec-out cat "$db-shm" > "$dest/$base-shm" 2>/dev/null || true
  [[ -s "$dest/$base" ]] && echo "$dest/$base"
}

# snapshot_db <label>: pull + sanitize; leaves $ARTIFACTS/<device>_<label>.json
# and echoes the json path. Call with the app stopped for a consistent copy.
# The raw pull lives in mktemp scratch OUTSIDE $ARTIFACTS (the upload root)
# and is deleted as soon as the sanitized snapshot exists: raw payloads
# must never reach an uploaded artifact.
snapshot_db() {
  local label="$1"
  local rawdir
  rawdir="$(mktemp -d)" || return 1
  local db
  db="$(pull_db "$rawdir")" || { rm -rf "$rawdir"; return 1; }
  local out="$ARTIFACTS/${DEVICE_LABEL}_${label}.json"
  if ! python3 "$SCRIPT_DIR/db_snapshot.py" snapshot "$db" "$out" >/dev/null; then
    rm -rf "$rawdir"
    return 1
  fi
  rm -rf "$rawdir"
  echo "$out"
}

# json_get <file> <python-expression-on-data>: helper for session checks.
json_get() {
  python3 - "$1" "$2" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
print(eval(sys.argv[2], {"data": data}))
PY
}

# secure_storage_key_present: 1 when the encrypted vault file holds a
# guest-capability entry for some visit. Prints only the entry count and
# key names (visit IDs are not secrets); never values.
secure_storage_key_count() {
  adb_cmd shell \
    "grep -o 'guest-capability\\.[A-Za-z0-9]*' /data/data/$PKG/shared_prefs/FlutterSecureStorage.xml 2>/dev/null | wc -l" \
    | tr -d '\r '
}

press_back() { adb_cmd shell input keyevent KEYCODE_BACK; sleep 1; }

# wait_absent <query> [timeout] [flags...] (flags may precede the timeout)
wait_absent() {
  local query="$1"
  shift
  local timeout=30 flags=()
  local arg
  for arg in "$@"; do
    if [[ "$arg" =~ ^[0-9]+$ ]]; then timeout="$arg"; else flags+=("$arg"); fi
  done
  local deadline=$((SECONDS + timeout))
  while [[ $SECONDS -lt $deadline ]]; do
    if ! find_tap "$query" ${flags[@]+"${flags[@]}"} >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  return 1
}

# tap_first <query...>: tap the first text that appears (exact matches).
tap_first() {
  local q
  for q in "$@"; do
    if find_tap "$q" >/dev/null 2>&1; then
      tap_text "$q"
      return 0
    fi
  done
  echo "none of the candidate labels appeared: $*" >&2
  return 1
}

# tap_edit_text: tap the (first) text field; real IME opens on device.
tap_edit_text() {
  local hit=""
  local deadline=$((SECONDS + ${TAP_TIMEOUT:-45}))
  while [[ $SECONDS -lt $deadline ]]; do
    if hit="$(find_tap "" --class-required android.widget.EditText --any)"; then
      local cx cy
      cx="$(echo "$hit" | cut -d' ' -f1)"
      cy="$(echo "$hit" | cut -d' ' -f2)"
      note "tap text field at $cx,$cy"
      adb_cmd shell input tap "$cx" "$cy"
      sleep 2
      return 0
    fi
    sleep 2
  done
  return 1
}

screen_px() {
  adb_cmd shell wm size | tr -d '\r' | tail -n 1 | sed 's/.*: \([0-9]*\)x\([0-9]*\).*/\1 \2/'
}

swipe_up() {
  local xy x y
  xy="$(screen_px)"
  x="$(echo "$xy" | cut -d' ' -f1)"
  y="$(echo "$xy" | cut -d' ' -f2)"
  # Swipe in the left-center of the screen: the catalog on tablet split
  # layouts, the full-width menu on phones.
  adb_cmd shell input swipe $((x / 4)) $((y * 3 / 4)) $((x / 4)) $((y / 3)) 350
  sleep 1
}

# tap_label <query>: exact label first (short wait), then contains. Some
# widgets fold counts or suffixes into their semantics label, so the
# exact form is not always what the device reports.
tap_label() {
  local query="$1"
  if TAP_TIMEOUT=12 tap_text "$query"; then
    return 0
  fi
  tap_text "$query" --contains
}

# tap_text_scrolled <query>: find by swiping the menu up until it appears.
tap_text_scrolled() {
  local query="$1"
  local tries="${2:-8}"
  local i
  for i in $(seq 1 "$tries"); do
    if find_tap "$query" >/dev/null 2>&1; then
      tap_text "$query"
      return 0
    fi
    if find_tap "$query" --contains >/dev/null 2>&1; then
      tap_text "$query" --contains
      return 0
    fi
    swipe_up
  done
  if find_tap "$query" >/dev/null 2>&1; then
    tap_text "$query"
    return 0
  fi
  find_tap "$query" --contains >/dev/null 2>&1 && tap_text "$query" --contains
}

# wait_label <query> [timeout]: exact label first for a short phase, then
# contains for the remainder. Flutter merges some semantics nodes
# (amounts render as '48000 IDR' inside 'Total\n48000 IDR'), so exact
# waits miss text that is visibly on screen.
wait_label() {
  local query="$1"
  shift
  local timeout=45 arg
  for arg in "$@"; do
    if [[ "$arg" =~ ^[0-9]+$ ]]; then timeout="$arg"; fi
  done
  local exact=12
  [[ "$timeout" -lt "$exact" ]] && exact="$timeout"
  if wait_text "$query" "$exact"; then
    return 0
  fi
  wait_text "$query" --contains $((timeout - exact))
}

# Rotation through Android settings, verified by the logical orientation
# of the uiautomator root bounds. Tablets are landscape-native and phones
# portrait-native, so user_rotation degrees alone do not say which way is
# up: try 0 then 1, polling after each (activity recreation under a
# software renderer can take several seconds).
logical_orientation() {
  dump_ui orientation >/dev/null 2>&1 || return 1
  python3 - "$HIERARCHY_DIR/${DEVICE_LABEL}_orientation.xml" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r'bounds="\[0,0\]\[(\d+),(\d+)\]"', text)
if not m:
    sys.exit(1)
width, height = int(m.group(1)), int(m.group(2))
print("landscape" if width > height else "portrait")
PY
}

set_logical_orientation() { # <portrait|landscape>
  local want="$1" degrees deadline
  adb_cmd shell settings put system accelerometer_rotation 0
  for degrees in 0 1; do
    adb_cmd shell settings put system user_rotation "$degrees"
    deadline=$((SECONDS + 20))
    while [[ $SECONDS -lt $deadline ]]; do
      if [[ "$(logical_orientation)" == "$want" ]]; then
        return 0
      fi
      sleep 1
    done
  done
  return 1
}

set_font_scale() {
  adb_cmd shell settings put system font_scale "$1"
  sleep 2
  adb_cmd shell settings get system font_scale | tr -d '\r'
}

# Device clock by epoch seconds (root on emulator images). Formatting goes
# through the device's own timezone so the setting lands on the right
# wall-clock reading.
device_epoch() {
  adb_cmd shell date +%s | tr -d '\r '
}

set_device_epoch() {
  local epoch="$1"
  local stamp
  stamp="$(python3 - "$epoch" <<'PY'
import subprocess, sys, datetime
from zoneinfo import ZoneInfo
import os
cmd = ["adb"]
if os.environ.get("EMULATOR_SERIAL"):
    cmd += ["-s", os.environ["EMULATOR_SERIAL"]]
cmd += ["shell", "settings", "get", "system", "time_zone"]
tz = subprocess.run(cmd, capture_output=True, text=True).stdout.strip() or "UTC"
try:
    zone = ZoneInfo(tz)
except Exception:
    zone = datetime.timezone.utc
dt = datetime.datetime.fromtimestamp(int(sys.argv[1]), zone)
print(dt.strftime("%m%d%H%M%Y.%S"))
PY
)"
  adb_cmd shell settings put global auto_time 0
  adb_cmd root >/dev/null 2>&1 || true
  adb_cmd shell "date $stamp" >/dev/null 2>&1
  sleep 1
  device_epoch
}

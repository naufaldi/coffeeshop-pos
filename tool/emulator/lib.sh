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

# wait_text <query> [timeout-seconds] [flags]: PASS when the node appears.
wait_text() {
  local query="$1"
  local timeout="${2:-45}"
  shift 2 || true
  local deadline=$((SECONDS + timeout))
  while [[ $SECONDS -lt $deadline ]]; do
    if find_tap "$query" "$@" >/dev/null 2>&1; then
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
snapshot_db() {
  local label="$1"
  local dir="$ARTIFACTS/db-$DEVICE_LABEL-$label"
  local db
  db="$(pull_db "$dir")" || return 1
  local out="$ARTIFACTS/${DEVICE_LABEL}_${label}.json"
  python3 "$SCRIPT_DIR/db_snapshot.py" snapshot "$db" "$out" >/dev/null || return 1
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

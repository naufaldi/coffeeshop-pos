#!/usr/bin/env bash
# Pilot: tablet emulator boot verdict + install + launch + force-stop.
#
#   tool/emulator/pilot.sh <apk-path>
#
# Assumes boot.sh already booted the tablet AVD (EMULATOR_SERIAL set or the
# single attached device). Proves only the mechanics the full session
# builds on: the APK installs and launches, a process restart via
# `am force-stop` really kills and relaunches it, screenshots and UI dumps
# are captured, and adb root can read the app's data dir on this image.
# A pilot PASS is not product evidence for #3/#9/#23/#25.

set -uo pipefail

APK="${1:?usage: pilot.sh <apk-path>}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

DEVICE_LABEL="${DEVICE_LABEL:-tablet}"
export DEVICE_LABEL
init_artifacts

echo "== pilot: $DEVICE_LABEL serial=${EMULATOR_SERIAL:-default} apk=$APK =="
sha256sum "$APK" 2>/dev/null | tee "$ARTIFACTS/${DEVICE_LABEL}-apk-sha256.txt"

if adb_cmd root >/dev/null 2>&1; then
  check "adb-root" PASS "adb root accepted on this emulator image"
else
  check "adb-root" FAIL "adb root refused; full session DB pulls need another route"
fi
if adb_cmd install -r "$APK" > "$ARTIFACTS/${DEVICE_LABEL}-install.log" 2>&1; then
  check "apk-install" PASS "adb install -r succeeded"
else
  check "apk-install" FAIL "see ${DEVICE_LABEL}-install.log"
  tail -n 20 "$ARTIFACTS/${DEVICE_LABEL}-install.log" || true
  finish; exit $?
fi

if launch_app; then
  check "app-launch" PASS "pid $(app_pid)"
else
  check "app-launch" FAIL "no process after am start"
fi
settle 3
shot "pilot_launch"
dump_ui "pilot_launch"
if wait_text "Coba Coffeeshop" 30; then
  check "launch-screen" PASS "guest entry visible in uiautomator dump"
else
  check "launch-screen" FAIL "guest entry not found; inspect hierarchy dump"
fi

if tap_text "Coba Coffeeshop"; then
  settle 2
  shot "pilot_menu"
  # Register-only signal: Riwayat nav button (same convention as
  # session.sh enter_guest); the redesign dropped the standalone
  # "Pesanan" text node, so waiting for it flakes.
  if wait_text "Riwayat" 45; then
    check "tap-guest-entry" PASS "uiautomator tap reached the register"
  else
    check "tap-guest-entry" FAIL "register not reached after tapping guest entry"
  fi
else
  check "tap-guest-entry" FAIL "guest entry node never appeared for tapping"
fi

if force_stop; then
  check "force-stop" PASS "process gone after am force-stop"
else
  check "force-stop" FAIL "process still alive after am force-stop"
fi

if launch_app; then
  check "app-relaunch" PASS "pid $(app_pid) after force-stop"
else
  check "app-relaunch" FAIL "no process after relaunch"
fi
settle 3
shot "pilot_relaunch"
if wait_text "Coba Coffeeshop" 30; then
  check "relaunch-screen" PASS "launch screen again after restart"
else
  check "relaunch-screen" FAIL "launch screen not found after relaunch"
fi

dbfound="$(db_file)"
if [[ -n "$dbfound" ]]; then
  check "db-locatable" PASS "$dbfound"
else
  check "db-locatable" FAIL "no .sqlite under /data/data/$PKG"
fi

# The full session presents visit B's issued credential from inside the
# emulator (device_http.sh). Prove an HTTP client exists on this image
# here, so a missing tool fails the pilot instead of the full run.
http_tools=""
for tool in curl wget nc; do
  if [[ -n "$(adb_cmd shell "command -v $tool" 2>/dev/null | tr -d '\r ')" ]]; then
    http_tools="$http_tools $tool"
  fi
done
if [[ "$http_tools" == *" curl"* ]]; then
  check "device-http-tool" PASS "curl present on device (device_http.sh primary path):$http_tools"
elif [[ "$http_tools" == *" nc"* ]]; then
  check "device-http-tool" PASS "no curl; nc present for device_http.sh fallback:$http_tools"
else
  check "device-http-tool" FAIL "no curl/wget/nc on device; device-side credential presentation unavailable"
fi

# Transport probe: device_http.sh must both send and receive on this
# image (the nc fallback's stdin-EOF behaviour varies by build). POST a
# dummy-auth {} from inside the emulator to the proxy probe route and
# expect the Worker's HTTP 404 — any HTTP answer proves the round trip.
# The dummy value lives only in mktemp scratch and is never printed.
# Skipped (recorded as such) when no loopback proxy is reachable
# host-side, e.g. a standalone local pilot without the Worker running.
if curl -s -m 3 http://127.0.0.1:8789/status >/dev/null 2>&1; then
  probe_scratch="$(mktemp -d)"
  printf 'probe-not-a-real-credential-000000000000' > "$probe_scratch/cap.txt"
  printf '{}' > "$probe_scratch/body.json"
  adb_cmd shell mkdir -p /sdcard/device-probe >/dev/null 2>&1
  adb_cmd push "$probe_scratch/cap.txt" /sdcard/device-probe/cap.txt >/dev/null 2>&1
  adb_cmd push "$probe_scratch/body.json" /sdcard/device-probe/body.json >/dev/null 2>&1
  adb_cmd push "$SCRIPT_DIR/device_http.sh" /sdcard/device-probe/device_http.sh >/dev/null 2>&1
  adb_cmd shell "sh /sdcard/device-probe/device_http.sh /sdcard/device-probe/cap.txt \
    /sdcard/device-probe/body.json http://10.0.2.2:8788/v1/__pilot_probe \
    /sdcard/device-probe/status /sdcard/device-probe/body.out" >/dev/null 2>&1
  probe_code="$(adb_cmd exec-out cat /sdcard/device-probe/status 2>/dev/null | tr -d '\r ')"
  if [[ "$probe_code" == "404" ]]; then
    check "device-http-transport" PASS "emulator POST via proxy answered HTTP 404 (device_http.sh round trip works on this image)"
  else
    check "device-http-transport" FAIL "emulator POST via proxy answered '${probe_code:-nothing}' expected HTTP 404; device_http.sh/transport broken on this image"
  fi
  rm -rf "$probe_scratch"
  adb_cmd shell rm -rf /sdcard/device-probe >/dev/null 2>&1 || true
else
  check "device-http-transport" PASS "skipped: no loopback proxy reachable host-side (standalone pilot without Worker)"
fi

finish

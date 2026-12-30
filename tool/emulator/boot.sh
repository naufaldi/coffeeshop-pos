#!/usr/bin/env bash
# Boot one Android emulator on a standard GitHub-hosted Linux runner.
#
#   tool/emulator/boot.sh tablet
#   tool/emulator/boot.sh phone
#
# Installs the pinned system image, creates the AVD (Pixel Tablet / Pixel 7
# hardware profile, falling back to a resized default AVD when the profile
# is not offered by the installed cmdline-tools), boots it headless with
# KVM, waits for boot completion and records the size/density verdict.
# The emulator process is nohup'd so later workflow steps can drive it.
#
# Tunables: API_LEVEL (35), SYSTEM_IMAGE_TAG (google_apis), BOOT_TIMEOUT (600).

set -uo pipefail

kind="${1:?usage: boot.sh tablet|phone}"
case "$kind" in
  tablet) profile="pixel_tablet"; lcd_w=2560; lcd_h=1600; lcd_d=320; want_min_dp=600 ;;
  phone)  profile="pixel_7";     lcd_w=1080; lcd_h=2400; lcd_d=420; want_min_dp=320 ;;
  *) echo "unknown kind: $kind" >&2; exit 2 ;;
esac

API_LEVEL="${API_LEVEL:-35}"
SYSTEM_IMAGE_TAG="${SYSTEM_IMAGE_TAG:-google_apis}"
SYSTEM_IMAGE="system-images;android-${API_LEVEL};${SYSTEM_IMAGE_TAG};x86_64"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-600}"
AVD_NAME="${AVD_NAME:-pos-$kind}"
ARTIFACTS="${EMULATOR_ARTIFACTS:-$PWD/emulator-artifacts}"
mkdir -p "$ARTIFACTS"

sdk_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
export PATH="$sdk_root/platform-tools:$sdk_root/emulator:$sdk_root/cmdline-tools/latest/bin:$PATH"

echo "== KVM =="
ls -l /dev/kvm || true
if [[ -w /dev/kvm ]]; then
  echo "kvm already writable"
else
  echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' \
    | sudo tee /etc/udev/rules.d/99-kvm4all.rules >/dev/null
  sudo udevadm control --reload-rules || true
  sudo udevadm trigger --name-match=kvm || true
  sleep 2
  ls -l /dev/kvm || true
fi
[[ -w /dev/kvm ]] && echo "kvm writable: yes" || echo "kvm writable: NO (emulator will be slow or fail)"

echo "== SDK packages =="
if [[ -d /usr/lib/jvm/java-17-openjdk-amd64 ]]; then
  export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
  export PATH="$JAVA_HOME/bin:$PATH"
fi
java -version 2>&1 | head -n 2 || true
yes | sdkmanager --licenses >/dev/null 2>&1 || true
sdkmanager "platforms;android-${API_LEVEL}" emulator platform-tools \
  "$SYSTEM_IMAGE" | tail -n 5
echo "emulator: $(emulator -version 2>/dev/null | head -n 1)"
adb --version | head -n 1

echo "== AVD: $AVD_NAME ($profile) =="
if ! avdmanager create avd --force --name "$AVD_NAME" \
      --package "$SYSTEM_IMAGE" --device "$profile" </dev/null \
      > "$ARTIFACTS/${kind}-avdmgmt.log" 2>&1; then
  echo "hardware profile $profile unavailable; creating a default AVD and resizing it"
  avdmanager create avd --force --name "$AVD_NAME" \
    --package "$SYSTEM_IMAGE" </dev/null \
    >> "$ARTIFACTS/${kind}-avdmgmt.log" 2>&1
  config="$HOME/.android/avd/${AVD_NAME}.avd/config.ini"
  for kv in "hw.lcd.width=$lcd_w" "hw.lcd.height=$lcd_h" "hw.lcd.density=$lcd_d" \
            "hw.keyboard=yes" "showDeviceFrame=no"; do
    key="${kv%%=*}"
    if grep -q "^$key=" "$config"; then
      sed -i "s|^$key=.*|$kv|" "$config"
    else
      echo "$kv" >> "$config"
    fi
  done
  echo "resized $config to ${lcd_w}x${lcd_h}@$lcd_d"
fi
grep -E '^(hw.lcd|hw.keyboard)' \
  "$HOME/.android/avd/${AVD_NAME}.avd/config.ini" || true

echo "== Boot =="
adb kill-server >/dev/null 2>&1 || true
nohup emulator -avd "$AVD_NAME" -no-window -no-audio -no-snapshot \
  -wipe-data -gpu swiftshader_indirect \
  > "$ARTIFACTS/${kind}-emulator.log" 2>&1 &
echo $! > "$ARTIFACTS/${kind}-emulator.pid"
echo "emulator pid $(cat "$ARTIFACTS/${kind}-emulator.pid")"

adb wait-for-device || true
serial=""
for _ in $(seq 1 60); do
  serial="$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')"
  [[ -n "$serial" ]] && break
  sleep 2
done
echo "serial: ${serial:-none yet}"
export EMULATOR_SERIAL="$serial"

deadline=$((SECONDS + BOOT_TIMEOUT))
booted=""
while [[ $SECONDS -lt $deadline ]]; do
  state="$(adb -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')"
  anim="$(adb -s "$serial" shell getprop init.svc.bootanim 2>/dev/null | tr -d '\r')"
  if [[ "$state" == "1" && "$anim" == "stopped" ]]; then
    booted=1
    break
  fi
  sleep 5
done
if [[ -z "$booted" ]]; then
  echo "BOOT FAILED after ${BOOT_TIMEOUT}s (last boot_completed=$state bootanim=$anim)" >&2
  tail -n 50 "$ARTIFACTS/${kind}-emulator.log" >&2 || true
  exit 1
fi
echo "boot completed; serial=$serial"

adb -s "$serial" shell settings put global window_animation_scale 0
adb -s "$serial" shell settings put global transition_animation_scale 0
adb -s "$serial" shell settings put global animator_duration_scale 0
adb -s "$serial" shell settings put secure show_ime_with_hardware 1

size="$(adb -s "$serial" shell wm size | tr -d '\r' | tail -n 1)"
density="$(adb -s "$serial" shell wm density | tr -d '\r' | tail -n 1)"
echo "wm: $size / $density"
python3 - "$kind" "$size" "$density" "$lcd_w" "$lcd_h" "$lcd_d" "$want_min_dp" \
  "$ARTIFACTS" <<'PY'
import re, sys
kind, size, density, lcd_w, lcd_h, lcd_d, want, artifacts = sys.argv[1:9]
want = int(want)
m = re.search(r"(\d+)x(\d+)", size)
phys_w, phys_h = (int(m.group(1)), int(m.group(2))) if m else (int(lcd_w), int(lcd_h))
d = re.search(r"(\d+)", density)
dpi = int(d.group(1)) if d else int(lcd_d)
landscape_dp = max(phys_w, phys_h) * 160 // dpi
portrait_dp = min(phys_w, phys_h) * 160 // dpi
ok = portrait_dp >= want if kind == "tablet" else portrait_dp < 600
line = f"{kind}\t{'PASS' if ok else 'FAIL'}\t{phys_w}x{phys_h}@{dpi} landscape_dp={landscape_dp} portrait_dp={portrait_dp} want_min_dp={want}\n"
with open(f"{artifacts}/{kind}-boot.tsv", "w", encoding="utf-8") as f:
    f.write("check\tverdict\tdetail\n")
    f.write(line)
print(line.strip().replace("\t", " "))
sys.exit(0 if ok else 1)
PY
echo "EMULATOR_SERIAL=$serial" >> "$ARTIFACTS/${kind}-boot.env"

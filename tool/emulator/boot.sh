#!/usr/bin/env bash
# Boot one Android emulator on a standard GitHub-hosted Linux runner.
#
#   tool/emulator/boot.sh tablet
#   tool/emulator/boot.sh phone
#
# Installs the pinned system image, creates the AVD (Pixel Tablet / Pixel 7
# hardware profile, then a resized default AVD, then directly written AVD
# files — every attempt verified via `emulator -list-avds` because
# avdmanager exit codes are not portable across cmdline-tools versions),
# boots it headless with KVM, waits (bounded, with emulator-process
# checks) for boot completion and records the size/density verdict.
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
echo "cmdline-tools (preinstalled): $(sdkmanager --version 2>/dev/null | head -n 1)"
# The runner's bundled cmdline-tools can be older than the emulator it
# installs (observed: avdmanager exiting 0 without creating the AVD).
# Align them best-effort; creation below verifies the result regardless.
sdkmanager "cmdline-tools;latest" > "$ARTIFACTS/${kind}-cmdline-tools.log" 2>&1 || true
hash -r
# sdkmanager installs a newer cmdline-tools beside the old one
# (cmdline-tools/latest-2, cmdline-tools/<version>, ...) rather than
# replacing the directory its own binary came from; prefer the newest.
newest_tools="$(ls -dt "$sdk_root"/cmdline-tools/*/bin 2>/dev/null | head -n 1)"
if [[ -n "$newest_tools" && -x "$newest_tools/sdkmanager" ]]; then
  export PATH="$newest_tools:$PATH"
  hash -r
  echo "cmdline-tools bin (newest): $newest_tools"
fi
echo "cmdline-tools (after update attempt): $(sdkmanager --version 2>/dev/null | head -n 1)"
sdkmanager "platforms;android-${API_LEVEL}" emulator platform-tools \
  "$SYSTEM_IMAGE" | tail -n 5
echo "emulator: $(emulator -version 2>/dev/null | head -n 1)"
adb --version | head -n 1

echo "== AVD: $AVD_NAME ($profile) =="
# avdmanager exit codes are not trustworthy across cmdline-tools versions
# (an older bundled copy exited 0 after the custom-profile prompt without
# creating anything). Every attempt is verified with `emulator -list-avds`
# before moving on, and the stdin answer 'no' keeps the custom-profile
# prompt from ever blocking on EOF.
avdmgmt_log="$ARTIFACTS/${kind}-avdmgmt.log"
: > "$avdmgmt_log"
avd_listed() { emulator -list-avds 2>/dev/null | grep -qx "$AVD_NAME"; }

printf 'no\n' | avdmanager create avd --force --name "$AVD_NAME" \
  --package "$SYSTEM_IMAGE" --device "$profile" \
  >> "$avdmgmt_log" 2>&1 || true
if avd_listed; then
  echo "attempt 1: hardware profile $profile created the AVD"
else
  echo "attempt 1 ($profile) did not create a listed AVD; trying a default AVD"
  printf 'no\n' | avdmanager create avd --force --name "$AVD_NAME" \
    --package "$SYSTEM_IMAGE" --tag "$SYSTEM_IMAGE_TAG" --abi x86_64 \
    >> "$avdmgmt_log" 2>&1 || true
fi
if ! avd_listed; then
  echo "attempt 2 (default AVD) also missing; writing the AVD files directly"
  avd_home_dir="${ANDROID_AVD_HOME:-$HOME/.android/avd}"
  mkdir -p "$avd_home_dir/${AVD_NAME}.avd"
  cat > "$avd_home_dir/${AVD_NAME}.ini" <<EOF
avd.ini.encoding=UTF-8
path=$avd_home_dir/${AVD_NAME}.avd
path.rel=avd/${AVD_NAME}.avd
target=android-${API_LEVEL}
EOF
  sysdir="${SYSTEM_IMAGE//;/\/}"
  cat > "$avd_home_dir/${AVD_NAME}.avd/config.ini" <<EOF
abi.type=x86_64
avd.id=$AVD_NAME
avd.name=$AVD_NAME
disk.cachePartition.size=66MB
disk.dataPartition.size=6G
hw.cpu.arch=x86_64
hw.cpu.ncore=4
hw.keyboard=yes
hw.lcd.density=$lcd_d
hw.lcd.height=$lcd_h
hw.lcd.width=$lcd_w
hw.ramSize=4G
hw.screen=multi-touch
image.sysdir.1=$sysdir/
kernel.newDeviceNaming=autodetect
kernel.supportsYaffs2=autodetect
runtime.network.latency=none
runtime.network.speed=full
sdcard.size=512 MB
showDeviceFrame=no
tag.display=Google APIs
tag.id=$SYSTEM_IMAGE_TAG
userdata.useQcow2=no
EOF
fi
if ! avd_listed; then
  echo "AVD CREATION FAILED: $AVD_NAME is not listed by the emulator" >&2
  echo "listed: $(emulator -list-avds 2>/dev/null | tr '\n' ' ')" >&2
  find "${ANDROID_AVD_HOME:-}" "$HOME/.android/avd" "${ANDROID_SDK_HOME:-}/avd" \
    -maxdepth 2 -name "${AVD_NAME}.ini" 2>/dev/null >&2 || true
  tail -n 30 "$avdmgmt_log" >&2 || true
  exit 1
fi
echo "AVD listed: $(emulator -list-avds 2>/dev/null | tr '\n' ' ')"

ini_path="$(find "${ANDROID_AVD_HOME:-}" "$HOME/.android/avd" "${ANDROID_SDK_HOME:-}/avd" \
  -maxdepth 2 -name "${AVD_NAME}.ini" 2>/dev/null | head -n 1)"
config="$(dirname "$ini_path")/${AVD_NAME}.avd/config.ini"
if [[ ! -f "$config" ]]; then
  config="$(find "${ANDROID_AVD_HOME:-}" "$HOME/.android/avd" "${ANDROID_SDK_HOME:-}/avd" \
    -path "*${AVD_NAME}.avd/config.ini" 2>/dev/null | head -n 1)"
fi
echo "AVD config: $config"
for kv in "hw.lcd.width=$lcd_w" "hw.lcd.height=$lcd_h" "hw.lcd.density=$lcd_d" \
          "hw.keyboard=yes" "showDeviceFrame=no"; do
  key="${kv%%=*}"
  if grep -q "^$key=" "$config"; then
    sed -i "s|^$key=.*|$kv|" "$config"
  else
    echo "$kv" >> "$config"
  fi
done
grep -E '^(hw.lcd|hw.keyboard)' "$config" || true

echo "== Boot =="
adb kill-server >/dev/null 2>&1 || true
nohup emulator -avd "$AVD_NAME" -no-window -no-audio -no-snapshot \
  -wipe-data -no-metrics -gpu swiftshader_indirect \
  > "$ARTIFACTS/${kind}-emulator.log" 2>&1 &
emu_pid=$!
echo "$emu_pid" > "$ARTIFACTS/${kind}-emulator.pid"
echo "emulator pid $emu_pid"

# One bounded loop owns every wait: no unbounded `adb wait-for-device`
# (it hangs forever when the emulator already exited). A dead emulator
# process fails fast with its log tail instead of burning the timeout.
deadline=$((SECONDS + BOOT_TIMEOUT))
serial=""
booted=""
state=""
anim=""
while [[ $SECONDS -lt $deadline ]]; do
  if ! kill -0 "$emu_pid" 2>/dev/null; then
    echo "BOOT FAILED: emulator process $emu_pid exited before boot completed" >&2
    tail -n 60 "$ARTIFACTS/${kind}-emulator.log" >&2 || true
    exit 1
  fi
  if [[ -z "$serial" ]]; then
    serial="$(adb devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1; exit}')"
  fi
  if [[ -n "$serial" ]]; then
    state="$(timeout 10 adb -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')"
    anim="$(timeout 10 adb -s "$serial" shell getprop init.svc.bootanim 2>/dev/null | tr -d '\r')"
    if [[ "$state" == "1" && "$anim" == "stopped" ]]; then
      booted=1
      break
    fi
  fi
  sleep 5
done
if [[ -z "$booted" ]]; then
  echo "BOOT FAILED after ${BOOT_TIMEOUT}s (serial='${serial:-none}' boot_completed=$state bootanim=$anim)" >&2
  adb devices >&2 || true
  tail -n 60 "$ARTIFACTS/${kind}-emulator.log" >&2 || true
  exit 1
fi
export EMULATOR_SERIAL="$serial"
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

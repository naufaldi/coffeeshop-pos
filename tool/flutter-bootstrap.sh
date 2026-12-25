#!/usr/bin/env bash
# Installs the pinned Flutter SDK into a per-user cache and fetches the POS
# packages from pubspec.lock. Prints the SDK's bin directory on stdout:
#
#   export PATH="$(tool/flutter-bootstrap.sh):$PATH"
#
# See tool/README.md for options, cache layout and measurements.
set -euo pipefail

FLUTTER_VERSION=3.44.6
FLUTTER_REVISION=ee80f08bbf97172ec030b8751ceab557177a34a6
FLUTTER_SHA256=a6320fd72e9a2690c08e2a6a70874a30cb120dee7c78f49d2c628bd7c9e20525
FLUTTER_URL="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"

usage() {
  echo "usage: tool/flutter-bootstrap.sh [--sdk-only]" >&2
  echo "  --sdk-only  install or check the SDK; skip flutter pub get" >&2
}

sdk_only=false
for arg in "$@"; do
  case "$arg" in
    --sdk-only) sdk_only=true ;;
    -h|--help) usage; exit 0 ;;
    *) usage; exit 2 ;;
  esac
done

log() { echo "flutter-bootstrap: $*" >&2; }

case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) ;;
  *) log "only Linux x86_64 is supported; install Flutter $FLUTTER_VERSION yourself"; exit 1 ;;
esac

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cache_root="${COFFEESHOP_FLUTTER_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/coffeeshop-pos/flutter}"
sdk_key="${FLUTTER_VERSION}-${FLUTTER_SHA256:0:12}"
sdk_dir="$cache_root/$sdk_key"
marker="$sdk_dir/.coffeeshop-bootstrap"
flutter_bin="$sdk_dir/flutter/bin"

mkdir -p "$cache_root"
exec 9>"$cache_root/.lock"
flock 9

sdk_ready() {
  [[ -f "$marker" && "$(cat "$marker")" == "$FLUTTER_SHA256" && -x "$flutter_bin/flutter" ]] || return 1
  [[ "$(git -C "$sdk_dir/flutter" rev-parse HEAD 2>/dev/null)" == "$FLUTTER_REVISION" ]]
}

work=""
cleanup() {
  pkill -P $$ 2>/dev/null || true
  [[ -z "$work" ]] || rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

install_sdk() {
  rm -rf "$cache_root"/.partial-* "$sdk_dir"
  work="$(mktemp -d "$cache_root/.partial-XXXXXX")"
  mkdir "$work/extract"
  mkfifo "$work/stream"
  log "downloading and extracting Flutter $FLUTTER_VERSION"
  sha256sum <"$work/stream" >"$work/sha256" 9>&- &
  local hasher=$!
  curl -fsSL --retry 3 "$FLUTTER_URL" 9>&- | tee "$work/stream" 9>&- | tar -xJ -C "$work/extract" 9>&- &
  if ! wait $!; then
    log "download or extraction failed"
    return 1
  fi
  wait "$hasher"
  local actual
  actual="$(cut -d' ' -f1 "$work/sha256")"
  if [[ "$actual" != "$FLUTTER_SHA256" ]]; then
    log "checksum mismatch: expected $FLUTTER_SHA256, got $actual"
    return 1
  fi
  echo "$FLUTTER_SHA256" >"$work/extract/.coffeeshop-bootstrap"
  mv "$work/extract" "$sdk_dir"
  rm -rf "$work"
  work=""
}

if sdk_ready; then
  log "Flutter $FLUTTER_VERSION already installed in $sdk_dir"
else
  install_sdk
  sdk_ready || { log "installed SDK failed validation"; exit 1; }
fi

version_output="$("$flutter_bin/flutter" --version --suppress-analytics 2>/dev/null)"
reported="${version_output%%$'\n'*}"
if [[ "$reported" != "Flutter $FLUTTER_VERSION "* ]]; then
  log "unexpected SDK version: $reported"
  exit 1
fi

if ! $sdk_only; then
  log "flutter pub get --enforce-lockfile in apps/pos"
  (cd "$repo_root/apps/pos" && "$flutter_bin/flutter" pub get --enforce-lockfile --suppress-analytics >&2)
fi

echo "$flutter_bin"

#!/usr/bin/env bash
# Build the POS release APK, or reuse one this machine already built from
# identical inputs. See tool/release_apk.md.
set -euo pipefail

app_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script_path="$app_dir/tool/release_apk.sh"
cache_root="${POS_APK_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/coffeeshop-pos/release-apk}"
out="$app_dir/build/release-apk/app-release.apk"
flutter_bin="${FLUTTER:-flutter}"
use_cache=1

usage() {
  echo "usage: tool/release_apk.sh [--out PATH] [--no-cache] [-- flutter build apk args]" >&2
  echo "cacheable args: --target-platform=X, --dart-define=K=V, -t/--target=lib/..., --build-name=X, --build-number=N" >&2
}

build_args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --out) out="$2"; shift 2 ;;
    --out=*) out="${1#--out=}"; shift ;;
    --no-cache) use_cache=0; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; build_args+=("$@"); break ;;
    *) build_args+=("$1"); shift ;;
  esac
done
case "$out" in /*) ;; *) out="$PWD/$out" ;; esac

sha() { sha256sum | cut -d' ' -f1; }
file_sha() { sha256sum "$1" | cut -d' ' -f1; }
log() { echo "release_apk: $*" >&2; }

cacheable_args() {
  local i=0 a
  while [ $i -lt ${#build_args[@]} ]; do
    a="${build_args[$i]}"
    case "$a" in
      --target-platform=*|--dart-define=*|--build-name=*|--build-number=*) ;;
      --target-platform|--dart-define|--build-name|--build-number) i=$((i + 1)) ;;
      -t|--target) i=$((i + 1)); target_inside "${build_args[$i]:-}" || return 1 ;;
      --target=*) target_inside "${a#--target=}" || return 1 ;;
      *) log "argument $a may read inputs outside the key"; return 1 ;;
    esac
    i=$((i + 1))
  done
}

target_inside() {
  case "$1" in ''|/*|*..*) log "target $1 is outside the app"; return 1 ;; esac
}

# Every dependency must come from the pub cache (hosted or a pinned git
# commit recorded in pubspec.lock). A path dependency or override can change
# without changing anything this key hashes, so it disables reuse.
deps_pinned() {
  local config="$app_dir/.dart_tool/package_config.json" uri
  [ -f "$config" ] || { log "no package_config.json; run flutter pub get"; return 1; }
  while IFS= read -r uri; do
    case "$uri" in
      ../|'../') ;;
      file://*/.pub-cache/hosted/*|file://*/.pub-cache/git/*|file://*/Pub/Cache/hosted/*|file://*/Pub/Cache/git/*) ;;
      file://"$flutter_root"/*) ;;
      *) log "dependency at $uri is not pinned by pubspec.lock"; return 1 ;;
    esac
  done < <(sed -n 's/.*"rootUri": *"\([^"]*\)".*/\1/p' "$config")
}

source_digest() {
  (
    cd "$app_dir"
    find . \
      \( -path ./build -o -path ./.dart_tool -o -path ./android/.gradle -o -path ./android/.kotlin \
         -o -path ./android/app/.cxx -o -path ./.idea \) -prune -o \
      -type f ! -name local.properties ! -name .flutter-plugins-dependencies ! -name '*.iml' \
      ! -name GeneratedPluginRegistrant.java ! -name gradlew ! -name gradlew.bat ! -name gradle-wrapper.jar \
      -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
  ) | sha
}

toolchain_digest() {
  {
    echo "flutter $("$flutter_bin" --version --machine 2>/dev/null | tr -d ' \n')"
    echo "flutter-tree $(git -C "$flutter_root" rev-parse HEAD 2>/dev/null) $(git -C "$flutter_root" status --porcelain 2>/dev/null | sha)"
    find "$flutter_root/bin/cache/artifacts/engine" -maxdepth 2 -path '*android*' -printf '%P %y %s %l\n' 2>/dev/null | LC_ALL=C sort || true
    echo "java $(java -version 2>&1 | tr '\n' ' ')"
    sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
    if [ -n "$sdk" ]; then
      for d in platforms build-tools ndk cmake; do
        if [ -d "$sdk/$d" ]; then echo "android $d $(ls "$sdk/$d" | tr '\n' ' ')"; fi
      done
    else
      echo "android sdk unset"
    fi
    for f in "$HOME/.android/debug.keystore" "$HOME/.gradle/gradle.properties" "$HOME/.gradle/init.gradle"; do
      if [ -f "$f" ]; then echo "$f $(file_sha "$f")"; else echo "$f absent"; fi
    done
    env | grep -E '^(ORG_GRADLE_PROJECT_|GRADLE_OPTS=|JAVA_TOOL_OPTIONS=|_JAVA_OPTIONS=|FLUTTER_)' | LC_ALL=C sort || true
  } | sha
}

cache_key() {
  {
    echo "mode release"
    printf 'arg %s\n' "${build_args[@]+"${build_args[@]}"}"
    echo "script $(file_sha "$script_path")"
    echo "source $(source_digest)"
    echo "toolchain $(toolchain_digest)"
  } | sha
}

deliver() {
  mkdir -p "$(dirname "$out")"
  cp "$1" "$out.tmp.$$" && mv -f "$out.tmp.$$" "$out"
  echo "$out"
}

flutter_root="$(cd "$(dirname "$(command -v "$flutter_bin")")/.." && pwd -P)"
built="$app_dir/build/app/outputs/flutter-apk/app-release.apk"
cd "$app_dir"
rm -f "$out"

if [ "$use_cache" = 1 ] && ! cacheable_args; then use_cache=0; fi
if [ "$use_cache" = 1 ]; then
  "$flutter_bin" pub get --enforce-lockfile >/dev/null
  deps_pinned || use_cache=0
fi

if [ "$use_cache" = 1 ]; then
  key="$(cache_key)"
  entry="$cache_root/$key"
  if [ -f "$entry/app-release.apk" ] && [ -f "$entry/manifest" ]; then
    if grep -qx "key $key" "$entry/manifest" &&
      grep -qx "apk $(file_sha "$entry/app-release.apk")" "$entry/manifest"; then
      log "hit $key"
      deliver "$entry/app-release.apk"
      exit 0
    fi
    log "entry $key failed verification; discarding it"
    rm -rf "$entry"
  fi
  log "miss $key"
else
  log "cache bypassed"
fi

rm -f "$built"
"$flutter_bin" build apk --release "${build_args[@]+"${build_args[@]}"}"
[ -f "$built" ] || { log "flutter did not produce $built"; exit 1; }

if [ "$use_cache" = 1 ]; then
  if [ "$(cache_key)" != "$key" ]; then
    log "inputs changed during the build; not storing it"
  else
    staging="$(mktemp -d "${cache_root%/}.tmp.XXXXXX" 2>/dev/null || { mkdir -p "$cache_root" && mktemp -d "$cache_root/.tmp.XXXXXX"; })"
    cp "$built" "$staging/app-release.apk"
    printf 'key %s\napk %s\n' "$key" "$(file_sha "$staging/app-release.apk")" >"$staging/manifest"
    mkdir -p "$cache_root"
    rm -rf "$entry"
    mv "$staging" "$entry" || rm -rf "$staging"
    log "stored $key"
  fi
fi
deliver "$built"

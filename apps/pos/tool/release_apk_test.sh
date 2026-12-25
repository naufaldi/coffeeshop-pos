#!/usr/bin/env bash
# Exercises tool/release_apk.sh against a stub flutter, so cache hits, misses,
# invalidation and fallbacks are checked in seconds without an Android build.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

app="$work/app"
mkdir -p "$app/tool" "$app/lib" "$work/flutter/bin" "$work/home"
cp "$here/release_apk.sh" "$app/tool/release_apk.sh"
echo "void main() {}" >"$app/lib/main.dart"
echo "packages: {}" >"$app/pubspec.lock"

cat >"$work/flutter/bin/flutter" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  --version) echo "{\"frameworkVersion\":\"${STUB_VERSION:-1.0.0}\"}" ;;
  pub)
    mkdir -p .dart_tool
    extra=""
    [ -n "${STUB_PATH_DEP:-}" ] && extra=",{\"name\":\"local\",\"rootUri\":\"file://${STUB_PATH_DEP}\"}"
    printf '{"packages":[{"name":"app","rootUri":"../"},{"name":"http","rootUri":"file://%s/.pub-cache/hosted/pub.dev/http-1.6.0"}%s]}\n' "$HOME" "$extra" >.dart_tool/package_config.json
    ;;
  build)
    echo build >>"$STUB_BUILDS"
    [ -n "${STUB_FAIL:-}" ] && exit 1
    mkdir -p build/app/outputs/flutter-apk
    { echo "apk"; shift 3; echo "args $*"; cat lib/main.dart; echo "nonce $RANDOM$RANDOM"; } >build/app/outputs/flutter-apk/app-release.apk
    ;;
  *) echo "unexpected flutter $*" >&2; exit 2 ;;
esac
STUB
chmod +x "$work/flutter/bin/flutter"

export HOME="$work/home" FLUTTER="$work/flutter/bin/flutter" STUB_BUILDS="$work/builds"
export POS_APK_CACHE_DIR="$work/cache"
unset ANDROID_HOME ANDROID_SDK_ROOT STUB_VERSION STUB_PATH_DEP STUB_FAIL
: >"$STUB_BUILDS"
out="$work/out.apk"
failures=0

builds() { wc -l <"$STUB_BUILDS" | tr -d ' '; }
run() { "$app/tool/release_apk.sh" --out "$out" "$@" 2>"$work/log"; }
check() {
  local name="$1" expected_builds="$2" expected_word="$3"
  if [ "$(builds)" = "$expected_builds" ] && grep -q "$expected_word" "$work/log"; then
    echo "ok   $name"
  else
    echo "FAIL $name: builds=$(builds) (want $expected_builds), log: $(tr '\n' ' ' <"$work/log")"
    failures=$((failures + 1))
  fi
}
same() { cmp -s "$1" "$2"; }

run; check "cold run builds and stores" 1 "stored"
cp "$out" "$work/first.apk"

run; check "identical inputs reuse the stored APK" 1 "hit"
same "$out" "$work/first.apk" || { echo "FAIL hit returned different bytes"; failures=$((failures + 1)); }

echo "void main() { print(1); }" >"$app/lib/main.dart"
run; check "a changed source file misses" 2 "miss"
grep -q "print(1)" "$out" || { echo "FAIL changed source returned a stale APK"; failures=$((failures + 1)); }

run --dart-define=SYNC_API_URL=http://10.0.2.2:8787/v1; check "a changed dart-define misses" 3 "miss"
grep -q "SYNC_API_URL" "$out" || { echo "FAIL changed define returned a stale APK"; failures=$((failures + 1)); }

STUB_VERSION=2.0.0 run; check "a changed Flutter version misses" 4 "miss"

mkdir -p "$HOME/.android" && echo key-a >"$HOME/.android/debug.keystore"
run; check "a changed signing keystore misses" 5 "miss"

run; check "the new inputs hit again" 5 "hit"
cp "$out" "$work/good.apk"
entry="$(dirname "$(grep -l . "$POS_APK_CACHE_DIR"/*/manifest | xargs grep -l "$(sha256sum "$work/good.apk" | cut -d' ' -f1)")")"
echo corrupted >>"$entry/app-release.apk"
run; check "a corrupt entry is discarded and rebuilt" 6 "failed verification"
grep -q corrupted "$out" && { echo "FAIL corrupt entry was delivered"; failures=$((failures + 1)); }
run; check "the rebuilt entry hits" 6 "hit"

STUB_PATH_DEP="$work/elsewhere" run; check "a path dependency bypasses reuse" 7 "bypassed"
STUB_PATH_DEP="$work/elsewhere" run; check "a path dependency never hits" 8 "bypassed"

run --dart-define-from-file=env.json; check "an unhashed argument bypasses reuse" 9 "bypassed"

run --no-cache; check "--no-cache always builds" 10 "bypassed"

echo "void main() { print(2); }" >"$app/lib/main.dart"
if STUB_FAIL=1 run; then
  echo "FAIL a failed build exited 0"; failures=$((failures + 1))
else
  check "a failed build exits non-zero" 11 "miss"
fi
[ -e "$out" ] && { echo "FAIL a failed build left an APK at --out"; failures=$((failures + 1)); }
run; check "a failed build stored nothing" 12 "stored"

[ "$failures" = 0 ] && echo "all release_apk checks passed" || { echo "$failures release_apk checks failed"; exit 1; }

#!/usr/bin/env bash
# Runs the contributor checks for the POS app and the API without writing to
# the working tree. The GitHub Actions workflow calls this same script.
#
#   tool/check.sh          # both
#   tool/check.sh pos api  # pick one or both
#
# See CONTRIBUTING.md for prerequisites and how to fix each failure.
set -uo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pos_dir="$repo_root/apps/pos"
api_dir="$repo_root/services/api"

usage() { echo "usage: tool/check.sh [pos] [api]" >&2; }

targets=()
for arg in "$@"; do
  case "$arg" in
    pos | api) targets+=("$arg") ;;
    -h | --help) usage; exit 0 ;;
    *) usage; exit 2 ;;
  esac
done
[[ ${#targets[@]} -gt 0 ]] || targets=(pos api)

failures=()

# step <name> <fix hint> <command...>: runs one check and records a failure
# with its fix hint, so one run reports every failing check. Returns the
# check's status for steps that later checks depend on.
step() {
  local name="$1" hint="$2"
  shift 2
  echo
  echo "==> $name"
  local start=$SECONDS
  if "$@"; then
    echo "--> ok: $name ($((SECONDS - start)) s)"
  else
    echo "--> FAILED: $name ($((SECONDS - start)) s)"
    echo "    fix: $hint"
    failures+=("$name: $hint")
    return 1
  fi
}

in_pos() { (cd "$pos_dir" && "$@"); }

# Prints a command's output only when it fails.
quiet() {
  local output
  output="$("$@" 2>&1)" || { echo "$output"; return 1; }
}

fail() {
  echo "check: $*" >&2
  return 1
}

require_flutter() {
  local pinned version_line
  pinned="$(sed -n 's/^FLUTTER_VERSION=//p' "$repo_root/tool/flutter-bootstrap.sh")"
  command -v flutter >/dev/null || fail "flutter is not on PATH" || return 1
  version_line="$(flutter --version --suppress-analytics 2>/dev/null | head -n 1)"
  [[ "$version_line" == "Flutter $pinned "* ]] || fail "need Flutter $pinned, found: ${version_line:-none}"
}

# Maintained Dart sources only. Generated files are covered by the
# generated-code check, so a formatter update cannot fail them on its own.
dart_format_check() {
  local files=() file
  while IFS= read -r file; do
    [[ -f "$pos_dir/$file" ]] && files+=("$file")
  done < <(cd "$pos_dir" && git ls-files -co --exclude-standard -- lib test integration_test test_driver |
    grep '\.dart$' | grep -v -e '\.g\.dart$' -e '^test/generated_migrations/')
  [[ ${#files[@]} -gt 0 ]] || fail "no Dart files found to format-check" || return 1
  (cd "$pos_dir" && dart format --output=none --set-exit-if-changed "${files[@]}")
}

# Regenerates Drift code and schemas in a scratch copy of apps/pos and fails
# if any file differs, so the working tree is never rewritten. Every command
# is chained explicitly: step runs checks inside `if`, where set -e is off.
generated_code_check() {
  local scratch status
  scratch="$(mktemp -d)"
  (
    (cd "$pos_dir" && git ls-files -co --exclude-standard -z) | tar -cf - -C "$pos_dir" --ignore-failed-read --null -T - | tar -xf - -C "$scratch" &&
      cd "$scratch" &&
      git init -q &&
      git add -A &&
      quiet flutter pub get --offline --enforce-lockfile --suppress-analytics &&
      quiet dart run build_runner build --delete-conflicting-outputs &&
      quiet dart run drift_dev schema dump lib/services/local_store.dart drift_schemas/ &&
      quiet dart run drift_dev schema generate --data-classes --companions drift_schemas/ test/generated_migrations/ ||
      exit 1
    local changed
    changed="$(git diff --name-status && git ls-files -o --exclude-standard | sed 's/^/new\t/')" || exit 1
    if [[ -n "$changed" ]]; then
      echo "generated files differ from a fresh generation (paths under apps/pos):"
      echo "$changed"
      exit 1
    fi
  )
  status=$?
  rm -rf "$scratch"
  return $status
}

# The Effect CLI exits 0 when it checks no files, for example when the
# @effect/language-service plugin is missing from tsconfig.json. Require that
# every project file was checked, not just a zero exit status.
effect_diagnostics() {
  local output checked total
  output="$(cd "$api_dir" && pnpm --silent lint:effect 2>&1)" || { echo "$output"; return 1; }
  echo "$output"
  if [[ "$output" =~ Checked\ ([0-9]+)\ files\ out\ of\ ([0-9]+)\ files ]]; then
    checked="${BASH_REMATCH[1]}"
    total="${BASH_REMATCH[2]}"
    [[ "$checked" -gt 0 && "$checked" -eq "$total" ]] ||
      fail "Effect diagnostics checked $checked of $total files"
  else
    fail "Effect diagnostics printed no file count"
  fi
}

check_pos() {
  if ! step "pos: Flutter SDK" "run: export PATH=\"\$(tool/flutter-bootstrap.sh --sdk-only):\$PATH\" (Linux x86_64), or install the version pinned in tool/flutter-bootstrap.sh" require_flutter; then
    return
  fi
  if ! step "pos: flutter pub get" "if pubspec.lock is out of date, run flutter pub get in apps/pos and commit it; otherwise see the error above" \
    quiet in_pos flutter pub get --enforce-lockfile --suppress-analytics; then
    return
  fi
  step "pos: dart format" "run dart format on the files listed above (from apps/pos)" dart_format_check
  step "pos: flutter analyze" "fix each reported issue; see CONTRIBUTING.md before adding an ignore" \
    in_pos flutter analyze --no-pub
  step "pos: generated code" "regenerate with the commands under Checks in apps/pos/README.md and commit the result" generated_code_check
  step "pos: flutter test" "fix the failing tests listed above" \
    in_pos flutter test --no-pub
}

check_api() {
  if ! step "api: pnpm" "install pnpm 10 or later; it switches to the version in services/api/package.json" \
    command -v pnpm; then
    return
  fi
  if ! step "api: pnpm install" "if pnpm-lock.yaml is out of date, run pnpm install in services/api and commit it; otherwise see the error above" \
    pnpm --dir "$api_dir" install --frozen-lockfile; then
    return
  fi
  step "api: biome" "run: pnpm --dir services/api lint:fix, then fix what remains by hand" pnpm --dir "$api_dir" lint
  step "api: tsc" "fix each reported type error; do not relax tsconfig.json" pnpm --dir "$api_dir" typecheck
  step "api: effect diagnostics" "yield or run each reported Effect; keep the @effect/language-service plugin in tsconfig.json" effect_diagnostics
  step "api: vitest" "fix the failing tests listed above" pnpm --dir "$api_dir" test
}

for target in "${targets[@]}"; do
  "check_$target"
done

echo
if [[ ${#failures[@]} -gt 0 ]]; then
  echo "check: ${#failures[@]} failed"
  printf '  - %s\n' "${failures[@]}"
  exit 1
fi
echo "check: all passed (${targets[*]})"

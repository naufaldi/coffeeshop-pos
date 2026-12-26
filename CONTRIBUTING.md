# Contributing

Run one command before you open a pull request:

```sh
tool/check.sh          # POS app and API
tool/check.sh pos      # only apps/pos
tool/check.sh api      # only services/api
```

The [Checks workflow](.github/workflows/checks.yml) runs the same script on every pull request and on `main`, one job per package. A green local run means a green PR run, apart from the runner itself. The script reports every failing check with a fix line and exits non-zero. It never rewrites your files.

## Prerequisites

| Package | You need | How |
| --- | --- | --- |
| `apps/pos` | Flutter 3.44.6 (Dart 3.12.2) on `PATH` | Linux x86_64: `export PATH="$(tool/flutter-bootstrap.sh --sdk-only):$PATH"` ([tool/README.md](tool/README.md)). Elsewhere install that version yourself. The script stops with the pinned version if `flutter` is missing or different. |
| `services/api` | pnpm 10 or later | pnpm switches itself to the `packageManager` version in `services/api/package.json`, which downloads the pinned Node for every script. |

Dependencies install from the lockfiles (`flutter pub get --enforce-lockfile`, `pnpm install --frozen-lockfile`). If a lockfile no longer matches its manifest, the check fails instead of updating it.

## What runs

| Check | Command | Fix |
| --- | --- | --- |
| Dart format | `dart format --output=none --set-exit-if-changed` on maintained `.dart` files in `lib`, `test`, `integration_test`, `test_driver` | `dart format <file>` for each file listed |
| Dart analysis | `flutter analyze`: `flutter_lints`, strict casts, inference and raw types, plus the async and dynamic-call rules in [analysis_options.yaml](apps/pos/analysis_options.yaml) | Fix the code; see the review rules below before adding an `ignore` |
| Generated code | Regenerates Drift code (`*.g.dart`), `drift_schemas/` and `test/generated_migrations/` in a scratch copy and fails on any difference | Run the commands under Checks in [apps/pos/README.md](apps/pos/README.md#checks) and commit the result |
| Flutter tests | `flutter test` | Fix the failing test or code |
| Biome | `pnpm --dir services/api lint` (`biome ci`, warnings fail) | `pnpm --dir services/api lint:fix`, then fix what remains |
| TypeScript | `pnpm --dir services/api typecheck` (strict; see [tsconfig.json](services/api/tsconfig.json)) | Fix the type error; do not relax compiler options |
| Effect diagnostics | `pnpm --dir services/api lint:effect`, and the script also requires the reported file count to equal the project's | Yield or run each reported Effect; keep the `@effect/language-service` plugin in `tsconfig.json` |
| API tests | `pnpm --dir services/api test` (core and local D1) | Fix the failing test or code |

Two checks need more than an exit code:

- **Effect diagnostics.** The Effect CLI exits 0 having checked nothing when the plugin entry is missing from `tsconfig.json` (`Checked 0 files out of 13 files`). The script fails unless every file was checked.
- **Generated code.** Generated files are not format-checked, so a formatter release cannot fail them on its own. The generated-code check regenerates them instead. It adds about a minute, because `build_runner` compiles its build script in a fresh copy each time.

Not in `tool/check.sh`, run them when your change touches them:

- `flutter drive` screenshot flow (`integration_test/`): needs an emulator. See [apps/pos/README.md](apps/pos/README.md#checks).
- `test/live_sync_test.dart` against a real Worker: skipped unless `--dart-define=LIVE_SYNC_API=...` is set.
- `apps/pos/tool/release_apk_test.sh`: release tooling, kept self-contained ([release_apk.md](apps/pos/tool/release_apk.md)).

## Rules tools enforce, and rules reviewers judge

Tools own formatting, unchecked casts, dynamic calls, discarded Futures and Effects, unused code, implicit returns, switch fallthrough, generated-code freshness and lockfiles. Do not argue these in review: change the code until the check passes. Do not add `// ignore:`, `biome-ignore` or a looser compiler option to get green unless a reviewer agrees the rule is wrong for that line, and say why in the comment.

Reviewers judge the rest. Each rule comes with a real example from this repository.

### Keep it simple

Add a function, class or layer only when it hides something callers would otherwise repeat. If deleting it would just move its body back into one caller, it should not exist yet. Do not add an interface or port for a second implementation nobody needs today.

### Parse once at the boundary

Turn JSON, HTTP bodies and database rows into typed values in one place, then trust them. [fixture.dart](apps/pos/lib/services/fixture.dart) repeated the same cast for every nested array:

```dart
for (final item in data['items'] as List<dynamic>)
...
(data['exampleHistory'] as List<dynamic>).cast<Map<String, dynamic>>(),
```

It now reads each array through one helper, so the shape is checked in one place:

```dart
List<Map<String, dynamic>> _objects(Object? json) =>
    (json as List<dynamic>).cast<Map<String, dynamic>>();
```

### Repeat on purpose, not by accident

DRY is about one owner per rule, not identical-looking code. [checkout_screen.dart](apps/pos/lib/ui/checkout_screen.dart) and [receipt_screen.dart](apps/pos/lib/ui/receipt_screen.dart) both wrap their content in `Center` → `ConstrainedBox(maxWidth: tablet ? 1040 : 560)` → `Column`. That layout is coincidental: the screens can change independently, so leave it. Extract shared UI when a third copy appears or the copies must change together.

Business rules are different. The same limit in two places must change together, so it needs a single owner or a test that ties the copies:

| Rule | Dart | TypeScript | Tied by a test? |
| --- | --- | --- | --- |
| Quantity per line, 1–99 | `maxLineQuantity = 99` in [models.dart](apps/pos/lib/domain/models.dart) | `maximum: 99` in [contract.ts](services/api/src/core/contract.ts) | No |
| Sales per upload, 10 | `batchSize = 10` in [sync_client.dart](apps/pos/lib/services/sync_client.dart) | `salesPerBatch: 10` in [contract.ts](services/api/src/core/contract.ts) | No |

No check catches a change to only one side. Reviewers: when a diff touches either number, ask for both sides to change in the same PR. The catalog already has such a test ([catalog_fixture_test.dart](apps/pos/test/catalog_fixture_test.dart)); a limits fixture with a test per side would close this gap.

### Name things for what they hold

Use domain words the rest of the code uses (`sale`, `receiptNumber`, `visitId`, `priceIdr`) and put the unit in money and time names (`totalIdr`, `maxAgeMs`). Avoid `data`, `info`, `handle` and `manager` for anything that outlives a few lines.

### Handle errors where you can act on them

- Catch a specific failure when you can (`on SyncFailure catch (failure)` in [sync_client.dart](apps/pos/lib/services/sync_client.dart)). A catch-all `catch (_)` is for best-effort recovery only, with a comment that says why it is safe, as in [register_controller.dart](apps/pos/lib/register/register_controller.dart):

  ```dart
  // The sale is committed; history catches up on the next read if this
  // one fails.
  try {
    await _reloadSales();
  } catch (_) {
    sales = [sale, ...sales];
  }
  ```

- Fire-and-forget work is written `unawaited(...)`, never by dropping the Future; the analyzer enforces this.
- In the API, model expected failures in the Effect error channel and yield every Effect you create; the Effect diagnostics enforce the second part.
- Non-null assertions (`!` in TypeScript and Dart) are allowed by the tools (Biome's `noNonNullAssertion` is off) but still need review: each one should follow from something the code just checked, like the row read back in the same D1 batch in [d1.ts](services/api/src/adapters/d1.ts). Prefer handling the missing case when it can happen.

## Commits

Use [Conventional Commits](https://www.conventionalcommits.org/): `type(scope): imperative description`, for example `fix(sync): retry failed price fetch`.

# Flutter bootstrap

`flutter-bootstrap.sh` installs the pinned Flutter SDK (3.44.6, Dart 3.12.2) into a per-user cache, checks it, and runs `flutter pub get --enforce-lockfile` in `apps/pos`. It prints the SDK's `bin` directory, so one line sets up a shell:

```sh
export PATH="$(tool/flutter-bootstrap.sh):$PATH"
cd apps/pos && flutter analyze && flutter test
```

Run it from any directory. Linux x86_64 only; on other hosts install Flutter 3.44.6 yourself. `--sdk-only` skips `pub get`. Progress goes to stderr.

## What it reuses and when it starts over

| Input | Reused when | Otherwise |
| --- | --- | --- |
| SDK | `$XDG_CACHE_HOME/coffeeshop-pos/flutter/<version>-<sha256 prefix>` (default `~/.cache/...`, override with `COFFEESHOP_FLUTTER_CACHE`) has a completion marker with the pinned archive checksum and its git `HEAD` is the pinned revision | Deletes it and any partial install, then downloads the official archive again |
| Download | Never cached; the archive is streamed into `tar` while `sha256sum` hashes the same bytes | A checksum mismatch discards the extraction and exits 1 |
| Packages | `pub get` itself decides; it is always run, with `--enforce-lockfile` | A content-hash mismatch or a `pubspec.yaml` the lock cannot satisfy fails (exit 65) and leaves `pubspec.lock` untouched |

The install happens in a fresh `.partial-*` directory and is renamed into place only after the checksum passes, so an interrupted run never looks complete. A file lock serialises concurrent runs. Changing the pin (version, revision and checksum at the top of the script) changes the cache key, so the old SDK is never reused. After the SDK check it runs `flutter --version` and fails unless it reports the pinned version.

## Measurements

Capy cloud medium VM (2 vCPU, 7 GiB), Dec 2026. Each run used a fresh clone of the repo and an empty `PUB_CACHE`; baseline and script runs alternated. "Normal setup" is what agents did before: download the archive, `tar -xJf`, first `flutter` run, `flutter pub get`.

Four matched pairs, alternating normal setup and this script. The VM slowed between pairs 2 and 3 (xz extraction went from ~40 s to ~60 s for both arms), so compare within a pair:

| Pair | Normal setup: total (download, extract, first run, pub get) | This script: total (SDK, pub get) | Difference |
| --- | --- | --- | --- |
| 1 | 80.9 s (9.6, 39.8, 0.9, 30.6) | 58.2 s | −22.7 s |
| 2 | 67.2 s (9.8, 40.9, 0.1, 16.3) | 56.9 s | −10.3 s |
| 3 | 103.1 s (9.5, 62.6, 0.2, 30.8) | 93.8 s (71.0, 22.9) | −9.3 s |
| 4 | 89.7 s (8.4, 58.7, 0.3, 22.4) | 90.1 s (69.6, 20.5) | +0.4 s |

A clean install is at best a modest gain (median about 10 s) and sometimes none. The repeat is where the cache pays off:

| Case | Normal setup | This script |
| --- | --- | --- |
| Unchanged repeat, same machine | repeating the steps above: 67–103 s; `flutter pub get` alone, if you know where the SDK is: 0.6 s | 0.6–2.7 s (6 runs) |
| `.dart_tool` deleted | — | 1.1 s |
| Marker tampered (forces reinstall) | — | 54.5 s |
| Killed after 15 s, then rerun | — | no orphaned processes; rerun 50.9 s |

The archive is one 1.47 GiB xz block, and single-threaded decompression alone takes 37.5 s, so a clean install cannot get much faster from the official archive; streaming hides the ~10 s download behind it. A shallow `git clone --branch 3.44.6` plus the first `flutter` run took 36.6 s, but it reports channel `[user-branch]` and lacks the Android engine artifacts until the first APK build, so it is not used.

## Fresh machines

A new cloud machine starts with an empty cache, so per thread this script saves at most the clean-setup difference above, not the repeat. To carry the SDK and package cache across machines, a project Setup snapshot can run the same script, which is idempotent and cheap when nothing changed:

- `initialize`: `tool/flutter-bootstrap.sh`
- `refresh`: `tool/flutter-bootstrap.sh`

That Setup is not part of this repository; the project owner decides whether to save it and enable snapshots. Snapshot restore time has not been measured.

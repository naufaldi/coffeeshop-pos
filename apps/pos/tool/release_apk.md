# Reusing release APKs

`tool/release_apk.sh` builds the release APK with `flutter build apk --release`, or returns one this machine already built from identical inputs. It is opt-in: the normal Flutter commands are unchanged, and nothing here skips a test, the analyzer or the release spot check on a device.

```sh
cd apps/pos
tool/release_apk.sh                                  # prints the APK path
tool/release_apk.sh -- --target-platform=android-x64 # args after -- go to flutter build apk
tool/release_apk.sh --no-cache                       # always build
```

The APK is copied to `build/release-apk/app-release.apk` (`--out` changes it). On a Capy cloud machine, hand it to a phone with `mobile.build` and an `artifact` source instead of a remote workspace build.

## What makes two builds identical

The cache key is a SHA-256 over:

- the release mode and every build argument;
- the contents of every file under `apps/pos`, tracked or not, except build outputs and generated tool files (`build/`, `.dart_tool/`, `android/.gradle`, `local.properties`, the Gradle wrapper jar and scripts, `GeneratedPluginRegistrant.java`);
- `pubspec.lock` (it is one of those files), after `flutter pub get --enforce-lockfile`;
- the Flutter framework, engine and Dart versions, local changes in the Flutter checkout, and the Android engine artifacts;
- the Java version and the installed Android platforms, build tools, NDK and CMake;
- the debug keystore that signs release builds, `~/.gradle/gradle.properties` and `init.gradle`, and Gradle, Java and Flutter environment variables;
- this script itself.

Anything else disables reuse for that run and builds normally (`cache bypassed`): an argument outside `--target-platform`, `--dart-define`, `-t/--target` inside the app, `--build-name` and `--build-number`, or a dependency that is not resolved from the pub cache (a `path:` dependency or override).

A hit is used only when its manifest names the same key and the stored APK still has the recorded SHA-256. Otherwise the entry is deleted and the APK is rebuilt. A failed build exits non-zero and leaves nothing at `--out`. If the inputs change while Flutter is building, the result is delivered but not stored.

The cache lives in `$POS_APK_CACHE_DIR`, default `~/.cache/coffeeshop-pos/release-apk`. It is per machine and per user: entries are never shared between machines, and no signing secret is stored, only the APK and its digest.

## When it helps

Alternating between a baseline and a change (before/after screenshots, matched benchmarks): each switch otherwise recompiles the release APK. Measured on a Capy medium cloud machine (2 vCPU), Flutter 3.44.6, alternating twice:

| Step | Plain `flutter build apk --release` | `tool/release_apk.sh` |
| --- | --- | --- |
| Switch back to an already built source (4 samples) | 42.9-46.3 s | 0.98-1.05 s (hit) |
| Repeat with nothing changed | 3.7 s | 1.2 s (hit) |
| First build of a new source (miss) | 44-46 s | 49.5 s (about 4 s of hashing and storing) |

A release build is byte-for-byte reproducible on one machine, so a hit is the same APK a rebuild would produce: the stored APK and a rebuild two switches later had the same SHA-256.

## Rollback

Delete `tool/release_apk.sh`, `tool/release_apk_test.sh` and this file, and `rm -rf ~/.cache/coffeeshop-pos/release-apk`. Nothing else reads them.

## Checks

`tool/release_apk_test.sh` runs the script against a stub `flutter` in about two seconds: cold build, hit, changed source, define, Flutter version and keystore, corrupt entry, path dependency, unhashed argument, `--no-cache` and a failed build.

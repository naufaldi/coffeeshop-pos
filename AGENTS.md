# Coffeeshop POS

## Device and emulator runs

Android builds, installs and emulator trials are slow, so plan device runs to do the fewest of each that answer the question. Required checks, such as the full local suite and the release spot check, still run.

- Build once per distinct code, configuration and build mode, then reuse that APK. Rebuild or reinstall only when those inputs change or the scenario needs a fresh install, such as a first-launch or upgrade test.
- Per install, batch every compatible test and fixture size into one run. Between samples, restore only the test data the next sample depends on.
- For a benchmark, start with a small matched comparison (same fixtures, same device, baseline and change alternating) in one representative mode, usually debug or profile. Expand sizes, modes or sample counts only when that result is unclear or close to a decision threshold.
- Check release with one spot check of the affected scenario. Run a full release matrix only when asked or when the spot check disagrees with the other mode.
- In reports, count builds, installs and trials separately, and say which build each result came from.

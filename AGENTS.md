# Coffeeshop POS

## Device and emulator runs

Android builds, installs and emulator trials are slow, so plan device runs to do the fewest of each that answer the question. Required checks, such as the full local suite and the release spot check, still run.

- Build once per distinct code, configuration and build mode, then reuse that APK. Rebuild or reinstall only when those inputs change or the scenario needs a fresh install, such as a first-launch or upgrade test.
- Per install, batch every compatible test and fixture size into one run. Between samples, restore only the test data the next sample depends on.
- For a benchmark, start with a small matched comparison (same fixtures, same device, baseline and change alternating) in one representative mode, usually debug or profile. Expand sizes, modes or sample counts only when that result is unclear or close to a decision threshold.
- Check release with one spot check of the affected scenario. Run a full release matrix only when asked or when the spot check disagrees with the other mode.
- In reports, count builds, installs and trials separately, and say which build each result came from.

## Waiting on builds and uploading evidence

Remote Android builds are the largest single source of agent wait time in this repo, so block only where the next step needs a result.

- After starting a remote Android build, wait on its completion signal (the operation wait or event your tooling offers) instead of polling its status. Do independent work first, such as local tests, analysis or the PR body. Check status by hand only when the completion signal fails or times out.
- Run steps in sequence only when one consumes another's output: build, install, device trial, evidence capture. Run independent steps, such as local tests and a remote build, at the same time.
- Upload PR evidence only after you have opened every image and confirmed it is public-safe: no secrets, tokens, personal or customer data, or private URLs. This repository is public. Then upload the batch concurrently in one step, at most 4 at a time, instead of one call per image.
- Keep each before/after pair together: label every upload with its screen and side, and place the returned links in pair order. Report each failed upload by name, retry only that file once, and never publish one side of a pair without the other.
- Upload each image once and reuse its link. Never re-upload to measure timing or refresh a link.

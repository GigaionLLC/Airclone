# Airclone 1.3.1 screenshot refresh

**Status:** In progress · **Release:** 1.3.1 · **Date:** 2026-12-25

- [x] Capture the affected guide images with the [headless lab](../headless-lab.md) and the Web UI with Chromium.
- [x] Review each candidate against the current picture, then regenerate the corresponding website WebPs.
- [ ] Prepare the Windows Store capture workflow on its own branch using the release build's Windows artifact.
- [ ] Try the browser-and-phone composites and use them if both themes match the existing subject and framing.

Use isolated instances with invented data. Check dimensions, file size, and window state before replacing pictures. Run the Python checks from [CI](../../.github/workflows/ci.yml) and build the website locally.

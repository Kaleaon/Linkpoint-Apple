# Session 1645 — visionOS vtool platform names (xros / xrsimulator)

CI verdicts read this session:

- `aaed2adf` (s1644): guardrails FAILURE confirmed from the job
  log as exactly the 3 queued outfit-copy symbols (unwired 1874
  vs ceiling 1871; localization lint PASSED). Simulator, macOS,
  visionOS, and device builds were still in progress at audit;
  lint/strict/ShellCheck FAILURE (known debt).
- `3cbaabb1` (s1643): macOS + device SUCCESS; simulator FAILURE
  was the s1644-fixed PrivacyShield scope error; guardrails,
  lint, strict, ShellCheck FAILURE; visionOS FAILURE root
  cause below.
- Android head unchanged at `31194639` — no new delta to mirror.
  Queued surfaces re-audited and still absent on iOS: the five
  Android 744f3da9 plurals (cache purged, manual-scene,
  scene-snapshot, mesh-scanner summary, save-result saved
  reports — no catalog keys, no call sites), the 48008e5e
  capture-dialog / mic-recorder / local-texture keys (no iOS
  capture dialogs), and the Privacy Shield spoken seam (labels
  landed c819/s1644; no shield setting or spoken-readout surface
  to wire without faking a caller).

## Fix

The visionOS job dies in `scripts/build-linkpoint-base-xcframework.sh`
after a successful Kotlin/Native build:

    error: unknown platform: visionossimulator

`synthesize_xros_framework` was called with vtool platform names
`visionossimulator` / `visionos`. vtool takes the SDK platform
names `xrsimulator` / `xros` (the same names the workflows
already use for SDK checks, and `scripts/verify-device-app.sh`
expects `XROS` in vtool output). Both call sites fixed, with a
comment at the vtool invocation so the names are not "corrected"
back. The release workflow's visionOS device slice uses the
same script and is fixed by the same change.

Verified locally: `bash -n` clean on the edited script; the two
replacements are the only textual changes besides the comment.
UNVERIFIED-ON-APPLE: no Xcode here; the visionOS CI job on this
commit is the proof.

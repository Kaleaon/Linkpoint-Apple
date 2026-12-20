# Session 1659 — AO test argument-order compile fix

CI on baffc1eb (mirror c830) and 855beeec (s1658) failed every build
job (simulator SwiftPM tests, macOS build+test, device
build-for-testing, visionOS, guardrails). The simulator job log
root-causes the build failures to two compile errors in the c829
24-slot AO tests (4cf8dfd3), repeated across targets:

- `ClientAoTests.swift:1115`: argument `up` must precede argument
  `isPreJumping`
- `ClientAoTests.swift:1117`: argument `isLanding` must precede
  argument `isSoftLanding`

Swift memberwise-initializer arguments must follow declaration
order. This session reorders exactly those two call sites
(`up: 1, isPreJumping: true` and `isLanding: true,
isSoftLanding: true`); the asserted slots (.preJump, .softLand)
and all other tests are unchanged. No production code changes.

Android head b5e0d8df unchanged this session (no delta since
c831). Queued mirror slices remain: graphics backend/shadow
(540193f7, GLES summaries need Metal translation; shadow options
apply), local-grid status (fa17743b remainder), SharedMedia,
grid-console share-sheet form.

Verification: swift_balance via vectors.py import, exact-replace
assertions (each old line unique), fresh-head assert before ref
PATCH, compare + readback. UNVERIFIED-ON-APPLE — CI on this commit
is the proof.

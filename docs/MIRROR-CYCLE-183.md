# Mirror cycle 183 (iOS): signer-match gate — platform equivalent

**Target:** Android commit `76a562ab`
(`76a562ab0df46ced4bb3e2e26dba1c6e054aac75`, Kaleaon/Linkpoint-Android,
2026-12-05T17:00:01Z, parent exactly `24c0ee3d`, tree `acd53acc`,
+204/-1, 3 files; ancestor of Android remote head `591704cf`):
"feat(update): signer-match gate before install (TeleFlip parity)".
Verified from the remote commit object via `gh.py` (STATUS 200),
not from the brief alone; `UpdateSigner.kt` and `UpdateSignerTest.kt`
re-read from the remote commit the same way.

**What Android does:** its self-updater verified size + SHA-256 of the
downloaded APK but handed it straight to the system installer.
TeleFlip gates install on an explicit signer match, so Android added
one: `UpdateSigner.kt` (new, +98) — `sha256Hex` (lower-case hex
SHA-256); `signaturesMatch(installed, apk)`: true only when both sides
are non-empty AND the SETS of SHA-256 digests of raw signature bytes
are equal (order-insensitive; subset/superset never match; duplicates
collapse); `apkMatchesInstalledSigner`: fail-closed, never throws —
any failure returns false. API split: `GET_SIGNING_CERTIFICATES`
(API 28+); `GET_SIGNATURES` fallback for API 26/27.
`UpdateController.kt` (+15/-1): the gate runs right after download,
before install; a mismatch deletes the file and surfaces a
plain-language `Failed` state ("The downloaded update isn't signed
with Linkpoint's key, so it wasn't installed."). `UpdateSignerTest.kt`
(new, +91): 7 tests — SHA-256 known vectors (empty
`e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`,
"abc"
`ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`);
identical matches; different does not; order-insensitive multi-signer;
subset/superset does not; empty side never matches; duplicates collapse.

**iOS repo state at cycle start (verified, not assumed):**
- Remote Apple head `b37f8b72` (full
  `b37f8b7201d745407ea6a56701d86f1e748cbd81`), tree `b9415650`,
  message "Mirror cycle 182 (iOS): README live release badge +
  LATEST-RELEASE marker anchor" — fresh `heads.py` read.
- Local HEAD `574eba8` (cycle 182), tree `b9415650` == remote tree:
  push gate passes, no stale head.
- Apple loop session 672 COMPLETE ~15:20 CST; session 673 (Appetize
  run-150 verdict) not started — lock clear, full leg (not spec-only).
- Disk 58 GB free, above the 55 GB floor. No downloads this cycle.
- Base-seed untouched (U-67 in flight; flag-blocked).

## Platform-equivalent statement (the honest translation)

iOS enforces code signing in the OS — App Store / TestFlight /
Appetize installs cannot be replaced by an in-app self-install, and
this shell has NO self-updater and NO download-install flow (cycle
76, docs/SELF-UPDATE-IOS.md: the iOS update flow is a version check
+ an "Open App Store" hand-off, with no Downloading /
NeedsInstallPermission states by design). There is therefore no
install step for a gate to sit in front of today. Copying the APK
gate or inventing an updater would be fake parity. The mirror lands
the parts that are real on iOS:

1. **The portable pure comparison** as a testable Swift unit —
   `Linkpoint/SignerGate.swift`: `sha256Hex` (via the in-tree
   `AutoBugReporter.sha256Bytes` — CryptoKit where available, the
   pure-Swift portable fallback otherwise, the same delegation
   `StreamingCache.hashedFileName` uses) and
   `signaturesMatch(installed:candidate:)` with exactly Android's
   rule: both sides non-empty, digest sets equal.
2. **The guard** — `SignerGate.selfInstallPathExists = false`,
   pinned by test: no in-app install path exists today that could
   bypass the OS signer check. Any future in-app downloaded-code
   path MUST pass `signaturesMatch` before install and flip this
   pin with the gate wired in. The pin is a spec lock, not a
   runtime proof; the real enforcement is iOS code signing itself.
   Android's plain-language mismatch wording is carried verbatim
   as `SignerGate.signerMismatchMessage` for that future path.
3. **Tests** — `LinkpointTests/SignerGateTests.swift`: the 7 Android
   vectors mirrored exactly (same seeds, same two SHA-256 known
   vectors) plus an 8th iOS-only test pinning the no-self-install-path
   guard.
4. **Xcode project** — both new files added to
   `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (refs
   `A1B2C3D4E5F6029C`–`A1B2C3D4E5F6029F`, following the cycle-181
   Aurora pattern); no `Package.swift` change needed — the SwiftPM
   target auto-discovers new files under `Linkpoint/`, and neither
   new file imports UIKit/SwiftUI/`linkpoint_base`, so both compile
   in `LinkpointCore`.

## What landed this cycle

- `Linkpoint/SignerGate.swift` (new)
- `LinkpointTests/SignerGateTests.swift` (new, 8 tests)
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (+8 lines: 2 file
  refs, 2 build files, 2 group entries, 2 Sources entries)
- `docs/MIRROR-CYCLE-183.md` (this file)

## Verification actually run (this leg)

- Android target pinned from the remote commit object + both new
  Android files re-read from remote commit `76a562ab` via `gh.py`.
- SHA-256 known vectors independently confirmed with Python
  `hashlib` (empty → `e3b0c442…`, "abc" → `ba7816bf…`) — the same
  digests the Swift tests assert.
- `vectors.py` `swift_balance` on both new files: BALANCED
  (the R61i targeted tree-mode check is cycle-178-specific and not
  applicable to this cycle's files; its balance function is the
  applicable part).
- Push gate: local parent tree `b9415650` == remote head tree
  `b9415650` before pushing; remote head re-read fresh via
  `heads.py` immediately before the push.

## Pending (not this leg's to prove)

- **Appetize run 151** (the Apple loop's read, not this leg's):
  step 7 should read 118/0, step 13 119/0 — 110/111 baseline +
  the 8 new SignerGateTests in both harnesses; warning census 15
  sites + any new SignerGate warnings. No Xcode compile exists on
  this VM — Apple proof pending, as always.
- **No self-install path to gate:** if Joe ever wants an in-app
  downloaded-code path, it must be built with the gate wired in
  from the start (`signaturesMatch` before install, fail-closed,
  `signerMismatchMessage` on mismatch) — the pin and the message
  are waiting for it. Until then this leg is complete.
- Pre-existing untracked files untouched: `Linkpoint/PhotoTools.swift`,
  `Linkpoint/PhotoToolsView.swift`, `Linkpoint/Poser.swift`,
  `Linkpoint/PoserView.swift`, `docs/MIRROR-CYCLE-53.md`,
  `docs/PHOTO-STUDIO-IOS.md` (staged backlog pieces, not leg output).

## Push record

- Local commit: `0011232` (tree `27d4f741`)
- Remote sha: `16a0d99c84c40b1ca1d45281e18c3ee9e7b37d33` (tree `27d4f741`,
  parent exactly `b37f8b72`, readback verified: sha/tree/parent/
  message/4 files)
- Remote head before push: `b37f8b72`, tree `b9415650`
- Local parent: `574eba8`, tree `b9415650`
- Record-fill: this commit (local only until pushed; remote sha
  filled in after its own push)

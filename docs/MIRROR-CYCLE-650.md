# Mirror cycle 650 (iOS): linkpoint-base pin bump + staged-patch rebase

Pin moved `ecf69357d190d94d24cbc16c231bab4e18df9759` ->
`4fa5741c99785fde89741d8a34b2ceb9ee607fae` (92 commits ahead, 126
files), so the XCFramework CI builds now include base PR #33
session recovery (`ViewerSession.recoveryState` /
`retryRecovery()`), the s1352 inventory verbs, and everything
between. The cycle-648 dynamic probe should now find the base
surface instead of no-oping; the cycle-646 shell feed remains the
fallback when the surface is absent. Nothing is fabricated either
way.

## Why the patches had to move with the pin

`scripts/build-linkpoint-base-xcframework.sh` applies the staged
`docs/linkpoint-base-*.patch` files under `set -eu`, each guarded
by a grep for its marker symbol. Re-validated against the new pin
before bumping (touched files fetched at both pins, patches
applied in script order):

- inventory-verbs: guard `fun giveInventoryItem(` now present
  upstream (s1352) — the script correctly skips it. Patch file
  kept; it is inert while the guard holds.
- wearables-and-verbs, live-verbs, movement-and-sit-pause:
  guards absent and `git apply --check` FAILED at the new pin
  (context drift from the inventory/recovery landings). A pin
  bump alone would have broken every XCFramework job.
- voice-parity / voice-signaling: applied, but only in the old
  sequence context; rebased with the rest for a proven order.
- visionos-targets: failed — upstream split the Apple framework
  list into ios (XCFramework-registered) and macos lists.

All six live patches were rebased by 3-way merge (old pin +
patch vs new pin), resolving both-sides additions in favour of
keeping both: upstream task-inventory verbs beside the staged
purge/rez/gesture verbs, upstream `isLink` + optimized
`children`/`findItem`/`trashFolderId`/`subtreeFolderIds` beside
the staged wearable/link helpers, upstream
`ConnectionState.RECOVERING` + `RecoveryPhase`/
`SessionRecoveryState` beside `OwnAvatarSitStatus` (the movement
patch's `ConnectionState.RECONNECTING` references now use the
upstream `RECOVERING` name), and xros framework binaries added
in the upstream split-list structure.

## Verification (this VM, no Xcode)

- Rebased patches apply cleanly in script order to a pristine
  touched-file tree at the new pin; every guard symbol is absent
  before its patch and present after; the resulting tree matches
  the 3-way-merge tree exactly.
- No duplicate `ConnectionState` / `isLink` / `WornWearable` /
  `TaskInventoryItem` / `SessionRecoveryState` definitions;
  `swift_balance` clean on all 22 touched Kotlin files.
- Appetize on the previous head (fed7a926) was still queued and
  Swift Lint & Format failing before this change; the verdict
  that matters now is Appetize/SwiftLint on this commit, which
  is also the first real compile of the shell against the new
  base surface. UNVERIFIED-ON-APPLE until that lands.

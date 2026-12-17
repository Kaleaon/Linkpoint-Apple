# Mirror cycle 694 — iOS leg

Android `3bbd333c..ed7937bb` (PR #1354, 8 commits, 4
files): staged-sound deletion is awaitable and awaited by
default from `clearStagedSounds`, runs inline when the
caller already is the IO worker, clears the
pending-clear generation on rejection /
interruption-or-cancellation before start / execution
failure, leaves it to the started task after start, and
the host's duplicate clear calls were removed. Apple
`bba72220..17995ec6` is the s1421 SwiftLint `for_where`
fix, already iOS.

iOS translation: new pure-Foundation
`StagedSoundClearPolicy` (execution selection, await
defaults, pending-generation resolution rules, tracker
with duplicate coalescing) + 6 XCTest, wired into
`InWorldSoundCoordinator.clearCache()` as the single
clear owner. No staged-file deletion host exists on iOS
yet; when it lands it submits through this policy with
the host reporting IO-worker identity — none is invented
here. UNVERIFIED-ON-APPLE (no Xcode in this sandbox).

Catch-up: G-694-1 staged-file deletion host on this
policy; G-693-1 renderer host wiring; G-692-1 teleport
sheet/host + catalog; G-689-1 inline transcript.

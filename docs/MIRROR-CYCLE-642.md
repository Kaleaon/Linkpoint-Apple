# Mirror cycle 642 — iOS leg

Target: newest Apple landing `46409616..829cad70` (1 commit,
s1345 `fix(ios): split Docked toolbar + AssetBlacklist body for
type-checker`, 2 files +147/-96). Verified from the compare API:
Docked area-search close label/visibility/min-height/action
precomputed with else-if precedence preserved; AssetBlacklist
body split into filter/rows/row/omnifilter/toolbar subviews with
keys, accessibility ids and the EmptyView footer pin unchanged.
Apple-internal compile fix, already complete — no defect found,
nothing to mirror from it. Appetize `49687764538` +
SwiftLint `49687764392` on `829cad70` were still pending/queued
at leg start, so no verdict to handle yet.

Queued parity advanced instead: the staged optional-material
non-fatal half of Android #856 (`fa32f3cc`) against
`StagedMaterialPreloadPolicy` (cycle 640/641 catch-up).
`StagedOptionalMaterialRunner` now implements the runner
contract a live iOS Filament/Metal material loader wires into
(no live loader exists yet, cycle 471 header — no call site is
faked): per-material prepare/attach/warm-up failures skip that
material, report a phased `StagedOptionalFailure`, and keep
staging the rest; an attach decline skips warm-up with no
failure record; a warm-up failure keeps the material attached;
cancellation (scenePhase .background, backend/window teardown)
is checked before each prepare and attach and always
propagates, never becoming a per-material failure. Attach and
warm-up run on the main actor; prepare must not touch the
Filament Engine. Tests mirror Android
`optionalMaterialFailureDoesNotAbortStaging` plus
decline/warm/cancellation isolation.

Catch-up: wire the runner when a live iOS optional-material
loader lands; G-638-1 remainder (`copyTaskInventoryToFolder`
base verb, SwiftLint layer); Appetize/SwiftLint verdicts on
`829cad70` and this landing; on-device proof.
UNVERIFIED-ON-APPLE (no Xcode on this VM; swift_balance +
replica only).

# Mirror cycle 829 — iOS leg (origin)

Target delta `9ae3f83f..d6d0d497` (s1656) is CI-only, no
user-facing contract: `@MainActor` on the two AO store
tests that lacked it (`testStoreAoDrawerOptionsAndSlotConfig`,
`testStoreRenameSetAndMoveAnimation`), and
`PickerFilterGenerationPolicy.swift` recorded in the
reachability allowlist as `ui_wiring_pending`
(wave-3-inventory-appearance, ceiling 17 -> 18) because the
picker still filters synchronously — no fake call site.
Other shells: nothing to mirror from that delta.

Queued parity advanced instead: the 11 missing AO slots.
iOS now has the trunk's 24 `ClientAoSlot` cases in trunk
order (adding FLY_SLOW, PRE_JUMP, FALL, LAND, SOFT_LAND,
CROUCH_WALK, SWIM_IDLE, SWIM_FORWARD, SWIM_UP, SWIM_DOWN,
TYPING) with trunk labels, trunk `detectSlot` precedence,
trunk fallback chain, and the trunk ZHAO token map. The
settings picker iterates `allCases`, so the new slots are
assignable with no sheet change; codec/profile/ZHAO import
round-trip them through the existing `fromKey` path.

Honest limit: no iOS session source exists for the new
locomotion flags (falling/jumping/crouching/pre-jump/
landing/soft-landing/flying-slow/swimming/typing) or for
HUD/mouselook, so they default false and cannot fire live
yet — nothing is faked. Typing alone never selects a slot,
matching the trunk.

Defect flagged (pre-existing, not fixed here): the AO
codec `set|` field order differs cross-platform — Android
writes `...|yieldToHudAo|sitMode|mouselookStandDisable`,
iOS writes `...|yieldToHudAo|mouselookStandDisable|sitMode`.
Each side is self-consistent; a profile carried across
platforms would swap smart-sit and mouselook-disable.

UNVERIFIED-ON-APPLE (no Xcode on this VM).

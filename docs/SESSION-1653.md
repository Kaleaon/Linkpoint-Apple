# Session 1653 — AO controller per-slot facet

CI at audit: 0315f064 builds in progress, guardrails/lint/strict/ShellCheck
failure (known debt); 02d10712 all builds failure (s1652-addressed Int64 +
AO round-trip causes). Android head 60d6af71 unchanged, no delta.

Ported the Android `ClientAoController` facet (`PresenceAndAo.kt`) that
s1650's model/codec queued: per-slot indices and switch times,
`selectSlotIndex`/`selectedIndexForSlot`, transport stepping
(`ClientAoStepDirection` next/previous, shuffle-aware next), explicit
select, per-slot cycle config in selection (cycle-off holds, interval
from `slotConfigFor` of the fallback-resolved slot), HUD-AO yield,
mouselook stand disable (`isMouselook` on locomotion, default false —
no iOS source yet), three-mode sit override (off/smart/always via
`resolvedSitOverrideMode`; legacy sets keep off/always behaviour),
runtime conflict/yield/mouselook/furniture fields, and
`invalidateSimulatorState`/`clearPlayingAsset`/`remainingSlotCycleMs`.
Adapter `evaluate` passes the new signals through with false/nil
defaults — no conflict/seat/mouselook source is faked.

Queued: drawer/settings UI for transport + slot configs + sit-mode
selector and its strings, rename UI, the 11 Android slots iOS lacks
(fly-slow/pre-jump/fall/land/soft-land/crouch-walk/swim x4/typing),
and live sources for HUD conflict / seat animation / mouselook.

UNVERIFIED-ON-APPLE: no Xcode on this VM; swift_balance + replica only.

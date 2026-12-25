# Session 1913: constrained-tier VRAM ceiling

Android a180a783 ("Enforce DeviceTier.CONSTRAINED VRAM
ceiling in memory budget calculations") capped a
constrained device's effective VRAM budget at
`CONSTRAINED_TIER_VRAM_CEILING_MB` (256) regardless of
physical RAM, preserving tighter RAM/heap caps and the
full standard/high-end ceilings, and threaded the tier
through `MemoryBudgetProfile` and the shared pool.

iOS audit at 1075f92c (c1033 notification tone): the
40%-of-memory-budget `effectiveVramBudgetMb` and the
pool `updateVramBudgetMb` overloads exist, but no tier
parameter and no constrained ceiling anywhere
(vramCeiling / constrainedVram searches empty), so a
constrained iPhone with a large caller-supplied budget
could resolve the full 1024 MiB.

Landed: `RenderMemoryBudget.constrainedTierVramCeilingMb`
(256) and a tier-aware `effectiveVramBudgetMb` overload
in RendererCrashSafetyPolicy.swift (ceiling applied
after the 40% cap, tighter caps and the 64 MiB floor
preserved, standard/high-end unchanged, two-argument
form untouched), the matching tier-aware
`updateVramBudgetMb` pool overload in
SharedRenderResourcePool.swift, and XCTest rows
translated from Android's test (512/768/1024 requests
cap at 256; 102 MiB tighter cap, 64 floor, and
standard/high-end 512/1024 preserved). Host wiring —
passing the current `DeviceTier` at the budget call
sites — is owed. UNVERIFIED-ON-APPLE (no Xcode here).

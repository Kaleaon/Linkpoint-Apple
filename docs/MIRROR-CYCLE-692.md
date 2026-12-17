# Mirror cycle 692 — iOS

Origin delta Apple 31e4790f..e7457824 is s1418's G-690-1
menu-item adoption, already iOS (s1419 then landed the icon
active-container remainder fa6c7153 mid-leg; this leg
re-chained onto it). Advanced queued parity instead:
teleport region-health pre-check + error recovery, from
design 819fb6ad via the Windows c691 spec T953-T962,
translated to iOS parameters (touch, single window, one
sheet state, VoiceOver icon + label, never colour alone).

Landed: TeleportRecoveryPolicy (pure Foundation) —
held-data-only health verdicts (unknown/stale ages to
UNKNOWN and the teleport proceeds, never blocked on a
fabricated offline/full verdict), pre-check decisions
(client-offline blocks dispatch, coordinate-only jump stays
in-simulator, proven offline/full blocks), typed recovery
codes with catalog title/reason keys and SF Symbol icons,
sheet state (attempt label from #2, target coords exactly
as dispatched, never defaulted), and the recovery
controller (retry same target attempt + 1 with pre-check
re-run, exactly once per tap, in-flight taps do not stack,
no auto-retry; Teleport Home only for a named home and
never into a dead session, client-offline offers reconnect;
dismiss shell-local; newer attempt supersedes at dispatch)
plus 6 XCTest. Existing TeleportFailurePolicy (c612)
classification is untouched and complementary.

Catch-up G-692-1: sheet presentation + host wiring
(pre-check at dispatch sites, badge rows on landmark/map
surfaces, catalog entries for teleport.recovery.* /
teleport.region.health.* keys); G-689-1 inline transcript
host; Android burst remainder queued.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).

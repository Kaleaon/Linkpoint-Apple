# Mirror cycle 507 — iOS: disconnect ordering (Android PR #380)

PR #380 merge b90f15c1, feature 0255b38f, base 44013776,
8f +678/-93, PAT-read exactly (gh.py, GH_LIMIT=1000000).
Credited cycle-426 BackgroundSessionPolicy + BackgroundGraceReconnect;
gaps were kick ordering/stops-reconnect, timeout cleanup action,
local-secret gate, retained remember (426 hardcodes true),
explicit notification clearing, refcounted reasons.

Landed DisconnectOrderingPolicy.swift + 8 XCTest + pbxproj C507
+ this doc. Semantics: kick notice before teardown/DISCONNECTED
(blank reason exact default, voice preserved); kick gate exactly
once/generation, order-independent; tick connected > MFA abort >
failed-cleanly > 45s cleanup (generation-guarded cancel login +
session + UI idle); credentials gate exact; retained remember
cleared logout/switch; notification omit-preserves/clear-clears,
single sync clears stale Reconnecting; refcounted reasons.

iOS translation: no FGS/wake-lock/ongoing notification — stop
ends finite background task + clears local-notification fields.
Base untouched (U-67). Defects not copied: tryEmit notice drop,
unconditional loginJob cancel race, poll overshoot, clear+value
ambiguity (clear wins), grid/region no-clear asymmetry pinned.
swift_balance ([],0)x2, python mirror PASS. UNVERIFIED-ON-APPLE,
Appetize owed. Catch-up: live SessionBridge/ContentView wiring.

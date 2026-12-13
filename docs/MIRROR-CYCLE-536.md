# Mirror cycle 536 — iOS leg (PR #382 bake/wearables slice)

Target: the appearance slice bundled into Android PR #382
(merge `fea8865c`), split out unmirrored in cycle 512:
legacy-bake mutex serialisation with cancellation re-check,
once-only `AgentWearablesRequest` CAS in the unsynced outfit
paths, and immediate legacy sync cancelling the pending
debounced bake while merging rebake flag + forced indices.

Prior iOS coverage credited: `AppearanceWire148Policy`
(cycle 488 once-only predicate, cached-texture merge),
`WearablesController.requestWearablesIfNeeded`,
`SsaShapeSyncCoordinator`. Genuine gap: no bake scheduler
contract at all (no `AppearanceBakeCoordinator` twin, no
debounce/immediate coalescing, no serialisation token).

Landed: `AppearanceBakeCasPolicy` + 8 XCTest. iOS translation:
@MainActor generation token instead of a coroutine mutex
(only the current generation publishes bake state),
background scene holds dispatch until activation (iOS
suspension would strand the handshake), activation flushes
one coalesced dispatch. Defects not copied: CAS flag never
reset on reconnect (here login/disconnect/handover reset it);
queued bakes serialising instead of coalescing (here pending
work coalesces, indices union, rebake ORs).

Apple head before this leg: `ed0f8d70` = Apple-loop s1189
record-fill (docs only, cycle-534 Appetize verdict, parent
`c7a0aa01`) — not a feature landing, nothing to mirror.

Landed on main as `79262d6e85be1c8edac0cf49905e7d9fc1239f6a`;
Appetize run 49128214206 completed/SUCCESS, steps 1-16
(step 8 SwiftPM, step 12 zip, step 14 LinkpointTests
15:42-15:51Z, steps 15/16 upload) — G-536-2 closed,
compile+simulator-test verified. Owed: live wiring into
WearablesController / legacy bake dispatch (G-536-1) and
on-device proof.

# Session 1939 - stale legacy-bake commit guard

Android delta since 6fb3ea91: 16a08e9e ahead 3, wave-24
Publish #727 guardrail/harness churn plus a chat benchmark
move; no new iOS contract. Taken instead the owed Android
d1d5f561: a legacy bake snapshots persisted visual params,
fetches wearables asynchronously, then committed
snapshot-derived params unconditionally, rolling back
clean-slot bytes of any authoritative AvatarAppearance
that landed mid-fetch (SKIN 66 -> 172 in the origin bug).

iOS audit at a5900c58: no commitPersistedVisualParams /
persistedVisualParams / appearanceVersion seam (code
search 0); AppearanceBakeCasPolicy owns bake scheduling
generations, not commit versioning.

Landed LegacyBakeCommitGuardPolicy in
AppearanceBakeCasPolicy.swift: expectedVersions(snapshot:)
(-1/-1 when no appearance existed at bake start), and
plan(persistedCount:previewCount:stored:expected:)
returning commit / dropStaleSnapshot / ignoreEmpty with
per-field replace flags (empty array keeps the stored
field) and revision bumps only on a real commit. Both-
empty is ignored before the version guard, matching the
Android early return; no expectation (wearable-save
caller) and no stored state (commit creates the base)
never trip. The live store must apply the decision
atomically inside its @MainActor mutation and bump
nothing on a drop; host wiring into the appearance store
is owed. XCTest x3. UNVERIFIED-ON-APPLE.

Mirror catch-up: macOS legacy-bake commit guard owed at
the mac gate; Android is the origin. Pie highContrast
host wiring (Android 8f1755eb) and group-perm host wiring
remain queued.

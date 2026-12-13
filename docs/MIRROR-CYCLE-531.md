# Mirror cycle 531 — iOS leg

Origin: Android PR #379 "Unify shape editor state, wearable load
safety, and reactive PBR BoM layers" (merge 531c9dc7, head
6a5890a4, base 5486102b; 15 files +1069/-298). Queue #381/#373/
#370 not needed. Android head aaf71c41, Apple head e44d2cc0
(cycle 530), base ecf69357 untouched.

Semantics: one editor state across BodyShapeStudio / sliders tab /
appearance editor; explicit WearableLoadState (Loading / Loaded /
LoadFailed) with no createDefault fallback — failure shows banner
+ Retry, blocks in-place Save, keeps Save-As-Copy; appearance
revision hydration only into a clean editor; sex-filtered sliders
keyed by (slot, category, query, isMale) with caption; Hover
(id 11001, index 248, -2..+2 m) live preview preserved across
unrelated slider edits; dirty clears only on authoritative
AppearanceSyncState.Succeeded (Uploading/Baking progress, Failed
keeps edits + Retry); SceneStore.structuralRevision +
CapabilityAssetCache/MaterialFetcher.completionRevision make the
BoM card recompose on attachment/override/PBR-material changes
without pure-motion bumps; hidden classic slots resolve glTF
BASE_COLOR + material overrides; stacked wearable layers take
off per itemId.

Credited iOS coverage: BodyShapeEditorPolicy + ShapeSliderCatalog
(cycle 487), WearableCodecPolicy CanonicalWearable /
WearableSliderSpec (cycle 530), HoverHeightSyncPolicy. Missing:
unified load-state machine, sex filter (ShapeSliderSpec has no sex
tag — supplied as input from the base avatar_lad table, U-67),
hover preview resolver, sync-gated dirty, revision counters, BoM
resolver precedence, per-item worn dedupe.

Landed: `Linkpoint/UnifiedShapeEditorPolicy.swift` +
`LinkpointTests/UnifiedShapeEditorPolicyTests.swift` (15 XCTest)
+ pbxproj C531 IDs + this doc. API-only landing (local checkout
untouched, cycle-530 execution-risk precedent).

iOS translation: pure value-type policy for the single-window
touch shell — host owns the 44pt sheet, safe-area banner, Retry
button, scene preview application, and lifecycle re-read of
revisions on foreground. No Android/macOS shell copied.

Origin defects recorded, not copied: onWearableLoaded rebases
baseline while dirty (Revert target moves); onWearableLoadFailed
deletes saved wearable (last-known-good lost);
onWearableSaved rebases global baseline absorbing other slots'
edits; isMale reads unhydrated defaults (wrong-sex flash);
unconditional structuralRevision bumps on some paths;
completionRevision written non-atomically (can move backwards
under racing completions); BoM override-without-BASE_COLOR falls
through to material texture (mixed sources); worn-chip dedupe
covers only the inventory loop; preview sends empty texture-entry
bytes + version-1 defaults without a previous appearance; Hover
127/128 dead zone kept as landed wire semantics, pinned.

Shared-core candidate (base untouched, U-67): editor state,
sex tags, hover, BoM resolver belong in linkpoint-base commonMain
once U-67 lands; this shell policy is the iOS contract until then.

Catch-up: G-531-1 live wiring (SwiftUI sheet/banner/Retry, scene
preview + hover application, structural/material revision
observation, BoM card + per-item take-off, sync state feed);
G-531-2 Xcode/Appetize verdict. UNVERIFIED-ON-APPLE.

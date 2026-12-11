# Scene dirty scans / motion split — iOS (mirror cycle 443, STAGED)

Target: Android PR66 `43b637ee46a85ad5c50da21acb7c89cdeb6f6890`
(15 files, +835/-57; core SceneStore/ViewerSession/WaterPrim +
BackgroundAssetCache, shell WorldRenderer/GlesWorldRenderer/
GlesSceneDiagnostics/BackgroundFramePrepWorker/OutfitBomDialogs,
5 test files). Evidence: `android-43b637ee-commit.txt` (PAT
gh.py, STATUS 200, GH_LIMIT=1000000). PR77 delta (cycle 435) NOT
re-mirrored.

Staged: `SceneDirtyMotionPolicy.swift` (version split, bounded
2,048 motion queues per consumer, depth-8 linkset expansion,
media/water dirty recording, killed set, media/water action
gates, Filament/GLES frame gates, patch-kind/LOD/transparency
decisions), `SceneDirtyMotionPolicyTests.swift` (8 XCTest),
`SceneDirtyMotionVectors.py`.

iOS honesty: no SceneStore and no Metal world-renderer wiring
exist in Linkpoint-Apple (head 22510a82); BackgroundFramePrepWorker
keys on SceneCullIndex.version. Policy is UNWIRED — the FILAMENT
queue is the future Metal renderer's drain; GLES is contract-name
only, never drained on iOS. Core half is a linkpoint-base
candidate; base untouched (U-67). No macOS files touched; iOS
parameters (touch/single-window/safe areas/lifecycle) do not
alter the policy. Apple proof pending (no Xcode).

Catch-up:
- G-443-1: s896 landing (queue …442 -> 443), Joe's go-ahead.
- G-443-2: wire into a real iOS SceneStore + Metal renderer
  (structuralVersion consumers: prep worker, asset cache, BoM
  attachments view) once those surfaces exist.
- G-443-3: XCTest/device proof; 10k-object <0.50 ms/packet and
  200-motion cache-hit goldens are Android-side until then.
- G-443-4: base commonMain claim for SceneStore split (U-67).

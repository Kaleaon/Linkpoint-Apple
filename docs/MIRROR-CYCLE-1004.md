# Mirror cycle 1004 — iOS leg (iOS leg)

Target: Apple da0c55c3..a8fa5a0d (iOS origin, verified:
ahead 1/behind 0, s1875 sentinel task-asset masking/refusal,
Android 27ad84c5 — already landed, not duplicated) +
Android ce2a16c0..4e1a8ef9 (ahead 25, mostly Stitch merges;
genuine contract is head 4e1a8ef9 "Refuse sentinel script
asset ids in editor load mode and LSL include resolver").

Android 4e1a8ef9: `LslScriptEditorLogic.isMaskedOrMissingAssetId`
widened null-only -> null/blank/invisible/transparent/BoM, so
`resolveLoadMode` routes a sentinel task script to
TASK_TRANSFER and a sentinel inventory script to
MISSING_ASSET_ERROR; `InventoryLslIncludeResolver` refuses a
sentinel asset id with `Inventory script "<name>" has no
readable asset ID` without fetching or caching under the
sentinel key.

iOS audit at a8fa5a0d: no LSL script editor, no include
resolver; `CapabilityAssetSentinelPolicy.readableAssetId`
(s1875, StreamingCache.swift) already nils the full sentinel
set, so the masked check is exactly `readableAssetId == nil`
and the seams cannot disagree.

Landed after s1876 completed cb6caa0b during the leg
(staged under its lock first):
`ScriptAssetSentinel1004.swift` (extension form for staging;
at landing either add as a file + pbxproj entry or append the
members inside `CapabilityAssetSentinelPolicy` in
StreamingCache.swift and drop the extension wrapper) +
`ScriptAssetSentinel1004Tests.swift` (append beside
Session1875TaskAssetTests in EepSettingsPolicyTests.swift).

Seam: `isMaskedOrMissingScriptAssetId`,
`ScriptEditorLoadMode` (viewerAsset carries the readable id),
`scriptEditorLoadMode` (Android precedence verbatim),
`lslIncludeRefusal` (verbatim message; caller must not fetch
or cache under a sentinel key).

iOS parameters: single-window touch sheet editor, load mode
resolved once at presentation, no polling/background fetch,
safe-area sheet, refusal surfaced in-sheet. Not macOS
parameters; no mac shell copied.

UNVERIFIED-ON-APPLE (no Xcode). Disk 49 GB, below 55 GB
floor, source-only.

Landing recipe (next free cycle): re-verify head (abort if
moved past a8fa5a0d without re-audit), land via heads.py
land() with fresh-head assert, add docs/MIRROR-CYCLE-1004.md
from this file, readback compare, CI check. Catch-up after:
editor sheet + include resolver consumers, diagnostics caller
feed (s1876), hop dispatch/panel, deselect base-first, scene
hooks, on-device.

# Mirror cycle 487 (iOS) — shape editor + categorized visual params

Android PR #192 merge `48c5234575c85df9d58439e7ae7fe68b035681f6`
(14 files +2301/-13): LLWearable v22 shape persistence,
categorized visual params, Body Shape editor. Linux landed
this target cycle 486; Windows/macOS remain. Exact semantics
read via PAT API (`BodyShapeEditorLogic.kt`,
`BodyShapeEditorTest.kt`, `VisualParams.kt`, `ViewerSession.kt`
shape-save section at the merge sha).

iOS bounded chunk: `BodyShapeEditorPolicy.swift` pure contract
+ 11 XCTest + pbxproj C487 ids. Covers: 9 pinned categories
(Body/Torso/Legs/Head/Eyes/Ears/Nose/Mouth/Chin),
`SLIDER_CATEGORIES` alias, >=80 slider floor (comment 83),
unique id/paramIndex in [0,249), valueMax > valueMin,
`IDX_EGG_HEAD = 102` (id 646), wearableParamId default = id,
valueMin/valueMax missing -> 0/1, normalized<->lad float
conversion (clamp, negative ranges, degenerate/non-finite ->
defaultNormalized), dirty = editable bytes only (OOB -1),
canSaveInPlace / shouldHighlightSaveAs, defaultSaveAsName
(trim/blank->"Custom Shape"/56+" Copy"), sanitizeSaveAsName
(trim/63/blank->nil), description 127, tab-switch prompt only
leaving shape tab while dirty, pending leave completes on
success / cancels on failure, RLVa triple gate first
(canModifyOutfit && canAddOutfit("shape") &&
canRemoveOutfit("shape")) then worn-item then modify bit with
Android's exact reason strings, Save-As Body Parts folder +
AT_BODYPART (13/18) create->upload->equip->COF->sync order,
UpdateAgentInventory two-step preferred, legacy UDP fallback
AssetUploadRequest Low 333 / AssetUploadComplete Low 334 /
UpdateInventoryItem Low 266 (4 s waiter), cache key
`wearable_<assetId>`, ViewerAsset `bodypart_id` query.

Credited, not duplicated: cycle 479 SsaShapeSaveBakePolicy
(v22 codec, SSA routing, canModify owner∩base), cycle 422 COF
sync, cycle 456 RLVa, cycle 476 wearable link fetch. The
83-row avatar_lad.xml table and live save verbs are
linkpoint-base (U-67); specs arrive as input here.

iOS translation: single-window touch sheet, category chips,
44pt floor, safe areas, VoiceOver slider labels, backgrounding
resolves pending leave as cancel. No macOS/Android copy.

Defects not copied: PR-body 70 sliders / 11 categories vs
pinned 9 / >=80; unknown-category label fallback to Body
(nil here); shouldHighlightSaveAs vs screen divergence;
triple RLVa gate also on Save-As (flagged for base review);
synthetic worn item on lookup miss; missing new_asset ->
fabricated UUID (error here); FIFO upload waiter + tx-id
fallback (key by transaction, NULL errors); fetch failure ->
silent default asset discarding unedited params (explicit
confirm, cf. cycle 479).

UNVERIFIED-ON-APPLE: no Xcode on VM; Appetize verdict owed.
Catch-up: Body Shape Studio sheet wiring in
AppearanceViews/OutfitsView, base slider table + save verbs
(U-67), xcstrings category labels, Xcode/Appetize run.

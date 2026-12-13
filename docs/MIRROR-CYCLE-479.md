# Mirror cycle 479 (iOS) — SSA shape-save / live bake status

Android PR #304 merge `259a70ea` (11f +1831/-81, HEAD `5bdff57c`
form PAT-read): `UpdateAgentInventory` cap, `LLWearable` shape
serializer preserving version/permissions/sale_info/textures/
unedited params, `AppearanceSyncState` (Idle/Uploading/Baking/
Succeeded/Failed{requiresSaveAsNew,retryable}), `saveAndSyncShape`
(no-modify refusal, in-place two-step upload, save-as-new create+
wear+COF, legacy `AgentSetAppearance`, await SSA bake), live
banner/Rebake/chip UI.

iOS bounded chunk: `SsaShapeSaveBakePolicy.swift` pure contract +
8 XCTest. Edited sliders are an input map (base `VisualParams`
table absent on iOS); live session/caps/COF verbs are base U-67.
Touch floor 44pt (not 48dp); sheet, not ModalBottomSheet.

Defects not copied: owner-only canModify, unknown-item in-place
update, silent metadata clobber on fetch failure, stranded Baking,
4xx bake retryable. See policy header.

UNVERIFIED-ON-APPLE: no Xcode on VM; Appetize verdict owed.
Owed: base saveAndSyncShape/appearanceSyncState verb, Body Shape
Studio + BoM card wiring, first-Xcode/Appetize run.

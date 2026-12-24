# Session 1908 -- default-avatar refused as script text asset id

Android d4599db8 (in 103ab259..669b4460): isSentinelTextAssetId
already refused IMG_DEFAULT_AVATAR, but BulkScriptRecompiler,
InventoryLslIncludeResolver, and LslScriptEditorLogic omitted it,
so a default-avatar script asset id would be ViewerAsset-fetched
instead of task-transferred / fail-closed. Android added it to all
three predicates and extended the editor and include-resolver
sentinel test lists with c228d1cf-4b5d-4ba8-84f4-899a0796aa97.
Texture and thumbnail paths keep default-avatar as a real texture.

iOS audit at 6c046805: no separate script-text predicate.
isMaskedOrMissingScriptAssetId is exactly readableAssetId == nil,
which delegates to isSentinelId -> isSentinelMaterialId, widened
in session 1904 to include imgDefaultAvatar. So the editor load
mode (taskTransfer / missingAssetError), the LSL include refusal,
and the bulk-recompiler readable-id seam already refuse
default-avatar; the refusal was unpinned at the script seam and
the cycle-1004 comments still listed the pre-default set.

Landed: default-avatar added to the Mirror1004 script sentinel
test list (masked, task-transfer, missing-asset, and include
refusal all pinned), and the StreamingCache comments name
default-avatar plus the inheritance route. No behaviour change.

Other Android delta 103ab259..669b4460 (ahead 19) owed as own
slices: tier-scaled upload ingestion caps / single-asset trim
(3fd3e5a3), Press rail chrome budget (0b551307), group-notice
digest localization (21a54954/b2f92a99), plus poser/companion/
water/subsurface/LRU/icon remainder from earlier ranges.

Mac script default-avatar seam owed at the staged gate
(staged-only). UNVERIFIED-ON-APPLE (no Xcode here).

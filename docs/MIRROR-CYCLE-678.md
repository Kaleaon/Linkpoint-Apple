# Mirror cycle 678 (iOS)

Origin: Android 400e4663..9319d16e (75 commits, PRs
#1094-#1191 burst). Genuine user-facing delta taken:
PR #1149 (aaa7cce2) inline per-item actions and overflow
menu for expanded saved outfits — the pure
`resolveSavedOutfitItemActions` half. Rest of the burst
(renderer/GLES/PBR terrain, cellular saver, calendar
reminders, cache/media, RLVa COF sync, mesh/animesh
size-cull exemption #1191 — iOS culler has no adaptive
size culling yet) stays queued; G-677-1 IM/friend share
entries, G-676-1 CI/Appetize verdicts and Places remain
catch-up.

iOS translation (touch, single-window): extended the
existing `OutfitActionPolicy` (no new files) with
`SavedOutfitItemPrimaryAction`,
`SavedOutfitItemActionState`,
`resolveSavedOutfitItemActions`, `isItemAttached`
(worn-id set + Current Outfit link scan), and
`outfitContentLabel`/`assetTypeLabel` (slot label wins,
AT_LINK unwrapped). Layering follows Android
`WearableType.allowsMultipleLayers` (false for mandatory
body parts and Physics slot 15). `canTakeOffOrDetach`
gates the take-off/detach primary so mandatory parts
stay worn. Primary-action message keys are stable for
localization; no hardcoded UI copy added.

Catch-up: expanded-outfit touch UI binding (inline
button + overflow menu in OutfitsView/lookbook, 48pt
rows, wear/take-off/remove execution verbs), G-677-1,
G-676-1, Places drawer, size-cull exemption once iOS
gains adaptive size culling, Xcode/on-device proof.

UNVERIFIED-ON-APPLE (no Xcode on this VM).

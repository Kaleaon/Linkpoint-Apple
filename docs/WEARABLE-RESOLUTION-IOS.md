# Wearable resolution — iOS contract (cycle 420, STAGED)

Source: Android `d963979582da3db4f4eee7eecc40802a5ce8138e`
(parent `5959400e`), `core/ViewerSession.kt` +174/−46, **plus
`d5c1e82bdc7207393cae339f0ab0c719db3843a9` reconciliation delta
(PR #78 merge, ViewerSession.kt +19/−7, Models.kt −1 blank line;
applied s1015 — cycle-421 catch-up item 1, iOS staged side)**,
helpers in
`core/model/Models.kt` (that file's own diff only deletes a
duplicate `WornWearable`). Texture uploads
(`FilamentTextureUploads.kt`, `GpuTextures.kt`,
`OutfitsAppearanceScreen.kt`) and the teleport-history hunks in
the same commit are excluded this cycle.

## Contract (exact order)

- Slots 0–16: Shape, Skin, Hair, Eyes (body parts), Shirt,
  Pants, Shoes, Socks, Jacket, Gloves, Undershirt, Underpants,
  Skirt, Alpha Mask, Tattoo, Physics, Universal BoM.
  `isBomLayer` = Alpha/Tattoo/Universal. Code = `flags & 0xFF`.
- `resolveItem`: follow AT_LINK (24) chain while target loaded,
  visited-set cycle guard; missing target stops at the link.
  `linkTargetId`: same walk, but missing target still returns
  its id; no `assetId` returns own id.
- `effectiveAssetType`: resolved non-link type; unresolved link
  by invType: 0/15→0, 1→1, 2→2, 3→3, 6/17→6, 7→7, 10→10,
  18→13 only if code is a body part and ≠0 else 5, 19→20,
  20→21, 22→49, 25→56, 26→57, else 24.
- `InventoryState.resolveWearableType`: resolved item's
  unguarded type (asset 5/13 only), else unresolved wearable
  link (invType 18) code 1–16 (0 excluded).
- Session resolver (d5c form): full chain `resolveItem`, then
  guarded: asset 13 non-body/invalid → SHAPE; asset 5
  body/invalid (incl. flags 0) → SHIRT; still-unresolved
  AT_LINK → state resolver (code 1–16), else worn entry matching
  link-target id, else nil.
- NEW `resolveWearableSlot`: (1) first live worn entry matching
  item id or link-target id; (2) state resolver above;
  (3) guarded fallback, plus unresolved AT_LINK invType 18 →
  `fromCode` unguarded/unranged (0→SHAPE, >16→nil).
- `isWearableItem`: effective 5/13, else worn match.
  `isBodyPartItem` (d5c): effective 13 **or state-resolved slot
  is a body part**, else worn body-part match. Consequence:
  clothing flags 0 → state SHAPE → body-part item.
- Callers mirrored as decisions: COF link invType 18 for
  effective 5/13 else resolved invType; outfit classification
  slot-first, else effective 6/49 attachment at attach point
  **0x80** (was 0); COF replace sweep order link-folder stale →
  body-part keep → incoming-target keep → slot/clothing stale →
  object/mesh detach+stale → keep; applied worn record uses
  target id, resolved asset (null UUID fallback; **d5c:
  still-unresolved AT_LINK always null, never the link's
  target id**), resolved name (blank → slot label), same-target
  re-apply un-marks removal; COF sweep reads existing COF from
  the same inventory snapshot (d5c); `takeOffOrDetachItem`
  (**d5c: mandatory-body-part pre-refusal with notice, before
  anything; wearable tries target id, then item id only if
  different — no double attempt**), else detaches target;
  body-part/RLVa refusal notice text
  exact; `attachInventoryItem` routes on effective type of the
  *resolved* item; save-outfit dedupes by target id, skips link
  folders, then supplements unlinked worn entries at invType 18
  (null id skipped), count = links actually sent.

## Source-verified quirk (do not silently fix)

Step 2 is unguarded, so direct clothing with `flags & 0xFF == 0`
resolves SHAPE via `resolveWearableSlot`, and a body-part asset
with a clothing code resolves that clothing slot — the guarded
session resolver would return SHIRT/SHAPE respectively. d5c did
NOT fix this; its `isBodyPartItem` change makes clothing
flags 0 a body-part item (take-off pre-refused as Shape).
Mirrored exactly; flag for Android loop (G-420-2).

## Gaps

- G-420-1: landing blocked s896; queue …418→419→420.
- G-420-2: quirk above — Android decision needed before any
  iOS-side divergence.
- G-420-3: live wiring pending: inventory/worn single source,
  deterministic worn iteration order (Android map-values order
  unspecified), SwiftUI outfit/touch surface, notices/RLVa/
  packet execution, iOS lifecycle. No macOS copy.
- G-420-4: no Xcode — Apple proof pending, UNVERIFIED-ON-APPLE.
  Texture-upload + teleport-history hunks not mirrored here.

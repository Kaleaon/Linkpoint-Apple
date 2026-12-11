# AgentWearablesUpdate / COF foundation — iOS contract (cycle 423, STAGED)

Source: Android merge `46ea14d6dba81f3f0d77d3616222c9c693d20d64`
(PR #59, +1346/−100, parents `e66ea600` + `ed023207`), read
exactly via PAT (GH_LIMIT=1000000, STATUS 200): ViewerSession
+480/−41, Messages +45, Wire +1, Models +11, RlvaEngine +5/−1,
UI InfoScreens +51/−12 / OutfitBomDialogs +22/−7 /
OutfitsAppearanceScreen +115/−32 / ThemedToolChrome +13/−7,
test AgentWearablesAndCofTest +603.

## Audit vs staged queue (…419 → 420 → 422)

- 419 (voice): unrelated.
- 420 (wearable resolution, later Android): slot resolution,
  link invType, take-off routing — adjacent, assumes a worn
  map/wire it does not stage.
- 422 (PR #69 delta): parse guard, serial reset, synthesized
  link target, AIS/UDP createLink v2, COF mutex, detach
  routing — explicitly assumes this foundation (G-422-2).
- Gap filled here: Low 381/382/383 wire, worn map + serial,
  request-once, transmit, foundation link/slot resolution,
  RLVa add/remove split, wear/take-off/attach routes, COF
  sync core (AT_LINK 24 / AT_LINK_FOLDER 25, FT 46), outfit
  replace/batch rules, Take Off UI decisions. Supersessions
  by 420/422 are noted in the policy; landing must reconcile
  all three, in queue order …420 → 422 → 423 staged (423 is
  the prerequisite content, staged last).

## Contract (PR #59 foundation, exact)

- Wire: `AgentWearablesUpdate` Low 382 (NotTrusted, Zerocoded);
  outbound agent/session/serial-u32/count-u8 (take 255 first),
  entries itemId+assetId+type-u8 (`code & 0xFF`), 33 B/entry.
  Inbound unknown type codes dropped-but-consumed, name "".
- Worn map `Map<WearableType, WornWearable>` (assetId default
  NULL, name default ""); inbound replaces whole map only for
  self/NULL agentId, skips NULL itemIds, duplicate slot
  last-wins, name = entry → inventory → existing same-item →
  slot label; serial = max(cur, inbound+1), starts 1, no
  reset in PR59 (422 adds reset-to-1). Login/disconnect reset
  clears map + synced flag. One-shot Low 381 request on
  connect (flag set before send; missing circuit consumes it).
- Transmit sorted by slot code, serial getAndIncrement, then
  `AgentIsNowWearing` Low 383 same order; no circuit = no
  send, serial unconsumed. Appearance sync Low 84 guarded
  CONNECTED+circuit, existing params else defaults.
- Foundation resolveLinkedItem: loaded target only, else the
  link itself (422 synthesizes). resolveWearableType: 13 →
  body-part code else SHAPE; 5 → clothing code else SHIRT
  (flags 0 clothing never overwrites SHAPE); else nil.
  420's guarded resolver is later — reconcile, don't stack.
- RLVa: `canAddOutfit(layer)` / `canRemoveOutfit(layer)` split
  (@addoutfit/@remoutfit, global + per-layer);
  `canModifyOutfit` = both.
- wearItem / takeOffWearable / takeOffWearableItem /
  attachInventoryItem routes incl. mandatory refusal text,
  COF-only take-off-item path (no transmit — mirrored),
  clothing/body-part attach → wear, 6/49 → attach.
- COF core: FT_CURRENT_OUTFIT 46 (My Outfits 48);
  createInventoryLink AIS-first (`InventoryAPIv3`, links
  payload, 254 truncation, unparseable → random UUID, any
  exception → UDP LinkInventoryItem → random UUID; 422
  changes truncation + returned-id rules); removeCofLinkItems
  best-effort delete + local filter (422 adds mutex);
  syncCofAddItems stale-replaced removal, already-linked vs
  pre-add snapshot (intra-call duplicate links twice — quirk),
  linkInvType 18 for 5/13 else target's, base-folder
  AT_LINK_FOLDER/8/flags 0 replacing all old folder links.
- Outfit folder: replace gate canModify / add gate canAdd;
  replace preserves mandatory body parts, COF stale/detach
  classification; per-item RLVa skip; transmit iff applied
  or removed; attachments at point 0. Batch folder wear:
  transmit iff applied > 0, count = applied + attachments.
- UI (iOS touch translation): worn list slot-sorted, Take Off
  disabled for mandatory with the exact supporting text, Wear
  row slot label, worn total dedups attachments already
  counted as wearables. SwiftUI list/sheet, 44pt targets,
  safe areas shell-owned; no macOS parameters.

## Gaps

- G-423-1: landing blocked s896; queue …419→420→422→423.
- G-423-2: reconcile 420 guarded resolver + 422 delta over
  this foundation at landing (noted per-rule in policy).
- G-423-3: quirks mirrored, Android decision: request-once
  consumed without circuit, COF-only take-off-item no
  transmit, intra-call duplicate COF links, blank inventory
  name wins name resolution, random-UUID link ids (PR59 form).
- G-423-4: live wiring (circuit/AIS/UDP execution, worn-map
  owner, SwiftUI touch surface, lifecycle) + base-candidate
  (commonMain once U-67 clears; base untouched) + no Xcode,
  UNVERIFIED-ON-APPLE.

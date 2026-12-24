# Mirror cycle 1016 - iOS leg

Gesture target already landed by s1890 (ba49619f,
Android a830c4a5 sentinel gesture steps), so this leg
took the newest Android delta instead: 4a689822 outfit
BoM sentinel thumbnail ids skipped in outfit
resolution.

Audit at ba49619f: the synced slot was already
BoM-masked via LlsdXmlCodec.normalizeThumbnailId
(s1880) in syncOutfitLookbookThumbnails and the
lookbook store, but iOS had no legacy texture-link
fall-through - a legacy-only outfit thumbnail never
resolved, and a BoM synced id cleared instead of
falling through.

Landed: OutfitRemoteTexturePolicy in
InventoryThumbnailLogic.swift (synced first, then
legacy texture scan with link resolution and
effective-type check; BoM/null skipped in both slots,
scan continues past a BoM legacy candidate, blank/
invisible kept; normalizedRemoteId defense for direct
callers), wired into syncOutfitLookbookThumbnails,
Mirror1016 tests with Android vectors, this doc.

Owed: gesture step-execution host, async resolver
background-task host, bake-policy host wiring, TLS
identity, companion alt, editor-sheet wiring, macro
engine, hop deep-link/QR, deselect base-first, scene
hooks, on-device. UNVERIFIED-ON-APPLE (Linux, no
Xcode).

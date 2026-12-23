# Mirror cycle 950 (iOS) — BoM sentinel UUID typo fix

s1807 landed 2c97053a (shape-XML import codec) mid-leg;
lock cleared, c950 claimed. Apple delta c50dfe7a..afc18b63
(s1806 XML labels) + s1807 codec are iOS-origin, verified
already, not duplicated. Android c5bf8469..4da7d291 is the
Stitch train; no new bounded iOS contract taken from it.

Chunk: the BoM sentinel typo flagged at c949, verified live
against Android AvatarAppearance.kt @4da7d291 and its
BomSentinelUuidTest pin. Two of eleven iOS literals in
PredictiveTexturePreloader.swift AvatarTextureSlots had
drifted from the official IMG_USE_BAKED table:

- bomHead 5a9f4a74-30f2-821c-b88d-70499d3e7a83
  -> 5a9f4a74-30f2-821c-b88d-70499d3e7183
- bomLeftLeg 8e915e25-31d1-cc95-ae08-d58a47489fd0
  -> 8e915e25-31d1-cc95-ae08-d58a47488251

The other nine matched verbatim. Effect of the typos:
bomUUIDToSlot lookups for real head/left-leg BoM sentinel
faces missed, so those faces never resolved to the baked
slot. Wrong literals existed nowhere else in the repo
(code search, 1 hit each, this file).

Added BomSentinelUuid950Tests pinning all eleven UUIDs
plus bomUUIDToSlot count/head/left-leg slots, mirroring
Android BomSentinelUuidTest. iOS parameters unchanged:
pure data correction in the existing single-window shell;
no touch/safe-area/lifecycle surface touched.

UNVERIFIED-ON-APPLE (no Xcode; swift_balance + replica).
Catch-up: XML file picker/apply caller + export half,
catalog resolver wiring, hover signed-metres, wizard
rootView placement, scene adapter/hooks, on-device.
Mirror out: macOS/Windows/Linux check their BoM tables
against the same eleven at their gates.

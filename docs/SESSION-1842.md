# Session 1842 (iOS)

CI: d8fed539 Lint + Swift Lint failure, Appetize
queued; fd38fed4 all three failure. Android
12b94e8a..c8dbb6f6 ahead 61 (Stitch train: sketchpad,
voice bubbles, OXP export, GLES mirror probe), no iOS
contract taken.

Landed other-prim local-texture promotion dispatch,
owed since s1840. Audit first: `SceneCullObject`
carries no texture entry and `makeBuildStudioTarget`
never passes `initialTextureEntry`, so no live source
of another prim's current `TextureEntry` exists yet --
fabricating one would clobber that prim's other faces
on the grid. So the dispatch is built honestly around
that gap:

- `BuildStudioWorkingState.promotedEntry` extracted
  from the s1840 target entry (same all-faces / per-face
  swap, appearance params preserved), shared by both.
- `otherPrimPromotionEntries` groups promotions per
  other prim in first-seen order, excludes the sheet
  target, and skips any prim whose current entry the
  provider cannot supply.
- Store seam `onTextureEntryForObject` +
  `textureEntryForObject(localId:)` for the scene
  adapter to supply entries when it can read them back;
  nil today, so live behaviour is unchanged.
- Sheet dispatches one entry per other prim after the
  target dispatch (through `onApplyLegacyTexture` when
  set, else the store verb) and claims promoted status
  when any bound prim actually dispatched.

1 XCTest (grouping, target exclusion, unknown prim
skipped, glow preserved, no provider fabricates
nothing).

Still owed: scene adapter supplying
`onTextureEntryForObject` (and `initialTextureEntry`),
deselect verb+signal (base verb first), scene adapter
hooks, on-device.

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror
out: macOS other-prim promotion dispatch owed at the
mac gate, in macOS parameters, never copied.

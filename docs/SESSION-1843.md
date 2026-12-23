# Session 1843 (iOS)

CI: 3d207541 Lint failure, Appetize + Swift Lint
queued; d8fed539 all three failure. Android
c8dbb6f6..e423b15b ahead 50 (Stitch train: icon
migration, radar pane, sit-state lock), no iOS
contract taken.

Landed scene texture-entry supply, owed since s1842.
Audit correction: `SceneCullObject` indeed carries no
entry, but the base scene does -- `SessionBridge`
already reads `SimObject.textures` (base
`TextureEntry`: default face + explicit faces) in
`resolveFaceAppearances`, and `session.scene.get`
is the established lookup. So no fabrication and no
lossy rebuild from `WorldPrimFaceAppearance` (which
drops `hasMedia` and the default face's params):

- `SessionBridge` assigns
  `commerceInventoryStore.onTextureEntryForObject`,
  converting the base entry field for field
  (`swiftTextureEntry(from:)`: texture id, colour,
  repeat/offset/rotation, glow, fullbright, bump,
  shiny, hasMedia, texGen; default + explicit faces).
  No session / unknown prim / no wire entry -> nil,
  and s1842 dispatch still skips rather than invents.
- `makeBuildStudioTarget` (world + self-attachment
  branches) now seeds `initialTextureEntry` from the
  store, so Build Studio opens on the prim's real
  entry instead of the blank default.
- Store seam comment updated to the live state.

1 XCTest: supplied-shape entry (explicit media face)
survives the ObjectImage encode/parse round trip with
untouched faces preserved -- also the first `parse`
coverage.

Still owed: deselect verb+signal (base verb first),
scene adapter hooks, on-device.

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror
out: macOS scene entry supply + target seeding owed
at the mac gate, in macOS parameters, never copied.

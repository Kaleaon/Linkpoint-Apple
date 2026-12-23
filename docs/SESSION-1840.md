# Session 1840 — multi-face promotion wire dispatch

CI: 3fddc7d8 Lint + Swift Lint failure (standing),
Appetize in progress; 1d410443 Appetize/Lint cancelled,
Swift Lint failure. Android e30ab171..910ba578 ahead8
(staging caches, bounded asset batches, icon migration),
no iOS contract taken.

Gap fixed: promoting a local texture bound to several
faces of the sheet's prim only dispatched `ObjectImage`
for the selected face; the other bound faces rebound
locally, so the grid kept their original textures and
anyone else saw the pre-preview face.
`BuildStudioWorkingState.updatedTextureEntry
(forPromotions:...)` now folds every promotion on the
target prim into the single dispatched entry, each face
keeping its own appearance parameters (only the texture
id changes); an all-faces promotion swaps the default
and every explicit face, matching the engine override.
The promoted status is claimed only when the dispatch
actually went out with a bound face on this prim in it
— previously a missing session's error status was
overwritten by the promoted claim.

Still owed: promotions bound on other prims (no scene
`TextureEntry` accessor to build their dispatch from
without clobbering their other faces), base
select/deselect verb, scene adapter hooks.

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror out:
macOS multi-face promotion dispatch owed at the mac gate.

# Session 1841 (iOS)

CI: fd38fed4 Lint failure standing, Swift Lint/Appetize
pending; 94354c77 Lint + Swift Lint failure, Appetize
queued. Android 3ff35a5f..12b94e8a ahead 5 (PlacesDrawer
import cleanup / FavoritesBar extract), no iOS contract.

Landed the rez caller wiring the c975 promotion
sequencer was waiting on. `StudioPlanRezSessionSupplier`
gains injected `uploadLocalTexture` /
`promoteLocalTexture` closures (nil upload verb keeps
the pre-s1841 fail-closed behaviour). When upload is
requested and the plan references local textures, rez
now: emits uploadingTextures progress, runs
`StudioPlanLocalTexturePromotion.run` (sequential
upload -> promote, synthetic/equal server id never
promoted), rewrites the plan's texture refs through
the mapping (`rewrittenPlan`: default face, explicit
faces, spotlight; appearance params preserved), then
rezzes the rewritten plan and reports
`uploadedTexturesCount`. A failed upload fails closed
with zero prims created; completed promotions stay
promoted for retry. The scene adapter supplies the
store verbs: payload resolution mirrors the quoter
(embedded wins, session registry fallback, missing
payload fails the upload), `uploadAsset(kind: .image,
name:, description: "Uploaded from <plan>", bytes:)`,
and `promoteLocalTexture`.

1 XCTest (success rewrite incl. glow preservation,
second-upload failure creates no prim, unwired verb
fails closed).

Still owed: deselect verb+signal (base verb first),
scene adapter/hooks, other-prim promotion dispatch,
on-device.

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror
out: macOS rez upload wiring + plan rewrite owed at
the mac gate, in macOS parameters, never copied.

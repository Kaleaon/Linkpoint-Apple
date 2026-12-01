# Material pass — iOS mirror note (cycle 31)

## Result

**LANDED** — the E-3 material pass (design §6) shell-side
piece is on Kaleaon/Linkpoint-Apple remote main `6675be35`
(local `4437437`, tree `f9a37765`, parent `80e104d3`
re-read immediately before pushing, remote tree verified ==
local parent tree `cdce9453` — no push race; 422 on ref
create, PATCHed; remote head re-read after = `6675be35`).

## What landed (Linkpoint-Apple only)

- `Linkpoint/SpotProjector.swift` — `ProjectorCandidate`
  (spec + image + rotation + scale) +
  `selectBoundProjector(candidates:textureWidth:)` (first
  resident textured spot in selection order; nil otherwise)
  + `ProjectorMaterialBinding` (the `Materials.reproject`
  analogue: 18 uniforms in reproject order when bound, the
  use flag alone when unbound; `shadow` always 1.0) +
  header updated (material pass landed; V orientation /
  on-screen / live proof / specular lobe still open).
- `Linkpoint/FilamentLights.swift` —
  `FilamentLightSync.sync(..., suppressedLocalId:)` — the
  bound projector never joins `keep` (the stale sweep
  destroys any entity it had) and is excluded from the spot
  shadow winners; header updated.
- `Linkpoint/SessionBridge.swift` — `syncFilamentLights`
  reordered (specs → prefetch → selection → sync with
  suppression → winners → publish, the trunk's order);
  candidate build from specs + registry (image/rotation/
  scale); `@Published projectorMaterialBinding` (cleared in
  `clearLights()`); `updateLight(scale:)`.
- `Linkpoint/PunctualLight.swift` — `LightCandidate.scale`
  (optional, nil until the Filament view supplies the scene
  object's scale; a scaleless candidate is ineligible for
  binding, never resolved against a guessed default).
- `docs/SPOT-PROJECTOR-MATERIAL-IOS.md` (new parity spec:
  M1–M25 + P1–P10) + `docs/SPOT-PROJECTOR-IOS.md`
  (O-SP-3 → landed) + README (E-3 paragraph).

No `.mat` files were copied into this repo: the iOS
renderer uses the same compiled `.filamat` set as Android
(README "Stack"), so the trunk's `prim_lit.mat` /
`prim_lit_mask.mat` at committed `6175a1d` IS the pinned
material source; this chunk is the shell-side bind +
selection + suppression.

## Verification

- `cycle31-ios-material-vectors.py` — 39/39 pass
  (M1–M25 + P1–P10): ProjectorSelectTest 6/6 and
  SpotProjectorMaterialTest 9/9 transliterated; numeric
  term evaluation at hand-computed fragments (M16 0.393975,
  M17 0.147727, M18 0.031621 — the sRGB→linear decode);
  suppression decisions (no create, stale destroy, winner
  exclusion, unbound); binding uniform list; source pins;
  pbxproj (45 Swift files, ids unique, Sources == files on
  disk — no new files this cycle); Swift balance on all
  four changed files.
- Local OpenSim answering on `http://127.0.0.1:9000/`
  (HTTP 404 = grid listening).
- First run was 37/39: P7 caught a stale "next chunk"
  sentence in `SpotProjector.swift` (fixed) and P9 caught
  the pbxproj id length (16-hex here, not 24) plus the
  double-counted Sources entries (fixed in the script,
  not in the repo).

No Xcode compile — Apple proof pending. No live projector
leg (no world view yet; the binding is computed but
nothing is rendered, never faked). No live prefetch leg
(the provider is nil until the Filament view wires it; no
scale is supplied until the view wires that either, so
the bound selection is unexercised live).

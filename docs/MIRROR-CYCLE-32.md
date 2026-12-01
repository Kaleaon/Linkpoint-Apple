# Water fog — iOS mirror note (cycle 32)

## Result

**LANDED** — the E-4 water-fog term (design §6) shell-side
piece is on Kaleaon/Linkpoint-Apple remote main `f9c79b11`
(local `100b6fb`, tree `eebbc0b8`, parent `7bd079d7`
re-read immediately before pushing, remote tree verified ==
local parent tree `0f59f97f` — no push race; ref PATCHed;
remote head re-read after = `f9c79b11`).

## What landed (Linkpoint-Apple only)

- `Linkpoint/WaterFog.swift` (new) — `WaterFog`
  (camera-under-water detection, modified density,
  waterFogKS, `getWaterFogViewNoClip` in world space,
  `applyWaterFog`, `srgbToLinear`) + `WaterFogParameters`
  (the per-sync resolve — the `EnvironmentRenderer` fog
  feed) + `WaterFogSettings` (the feed shape, defaults =
  `Env.DEFAULT_WATER`, blurMultiplier carried for the
  pending glint chunk) + `WaterFogBinding` (the
  `Materials.refog` analogue: the five fog uniforms in
  refog order, blend + masked-lit instances only).
- `Linkpoint/SessionBridge.swift` —
  `waterFogSettings` store (defaults) +
  `updateWaterSettings` feed point (base EEP
  water-settings port) + `@Published waterFogBinding`
  refreshed in `syncFilamentLights` (after the projector
  bind, eye = `cameraPosition`, `lightDirectionZ`
  parameter defaulting to 0.85) + cleared in
  `clearLights()` (defaults + placeholder eye).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `WaterFog.swift` added (build file `A1B2C3D4E5F600B8`,
  file ref `A1B2C3D4E5F600B9`; 46 Swift files, ids unique,
  Sources == files on disk).
- `docs/WATER-FOG-IOS.md` (new parity spec: W1–W25 +
  O-WF-1–O-WF-6) + README (E-4 paragraph).

No `.mat` files were copied into this repo: the iOS
renderer uses the same compiled `.filamat` set as Android
(README "Stack"), so the trunk's `prim_blend.mat` /
`prim_lit_mask.mat` at committed `d137723` IS the pinned
material source; this chunk is the shell-side resolver +
refog bind + per-sync resolve. The gUnderWaterProgram
surface variant + PBR glint were NOT built (pending, not
landed).

## Verification

- `cycle32-ios-water-fog-vectors.py` — 33/33 pass
  (W1–W25 + P1–P8): `WaterFogTest` 14/14 and
  `WaterFogMaterialTest` 6/6 transliterated (numeric term
  evaluation at hand-computed fragments — W8 D 0.667608,
  W9 D 0.817073, W13 (0.668206, 0.677230, 0.693009));
  binding uniform list + defaults + underwater resolve;
  bridge wiring; source pins; pbxproj (46 Swift files,
  ids unique, Sources == files on disk); Swift balance
  with the proper scanner (comments / strings /
  interpolation handled — the cycle-31 regex stripper
  miscounts `//` inside string literals, e.g. the login
  URLs, and was replaced).
- Local OpenSim answering on `http://127.0.0.1:9000/`
  (HTTP 404 = grid listening).
- First run was 31/33: W21 scoped its order check to the
  uniforms property (the `uEyePos` name also appears in
  the `eye` field's doc comment) and P7 needed the proper
  scanner (the regex stripper counted 100/96 parens on
  the pre-existing SessionBridge — the imbalance was the
  scanner's, not the file's; the proper scanner balances
  it 684/684).

No Xcode compile — Apple proof pending. No live fog leg
(no world view yet; the binding is computed but nothing
is rendered, never faked). No live water-settings leg
(the base EEP water-settings port has not landed, so the
defaults stand; no light-direction z is supplied until
the Filament view wires `EnvironmentLight`).
